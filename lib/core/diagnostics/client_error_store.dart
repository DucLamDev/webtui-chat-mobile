import 'dart:convert';
import 'dart:io';

import 'client_error_report.dart';
import 'client_error_session.dart';

/// Hộp thư tối đa 20 tệp (mỗi tệp một báo cáo).
const clientErrorInboxLimit = 20;

/// Các tệp báo lỗi trong thư mục dữ liệu của app:
///
/// - `client_error_reports.json`: hàng chờ, chỉ isolate chính ghi (qua một
///   luồng ghi duy nhất của [ClientErrorReporter]).
/// - `client_error_settings.json`: công tắc "Tự gửi báo lỗi" (tệp riêng để
///   hàng chờ hỏng không đụng tới lựa chọn của người dùng).
/// - `client_error_session.json`: dấu phiên đang dùng, để lỗi lúc khởi động và
///   lỗi ở isolate nền gắn đúng tài khoản.
/// - `client_error_inbox/`: mỗi báo cáo một tệp, cho isolate nền và lỗi làm
///   sập app (ghi ngay, không chờ luồng ghi). Isolate chính gom vào hàng chờ.
///
/// Mọi lỗi đọc / ghi tệp đều bị nuốt: báo lỗi không bao giờ được tự gây lỗi.
final class ClientErrorStore {
  ClientErrorStore(this.directory, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Directory directory;
  final DateTime Function() _clock;
  var _tempCounter = 0;

  File get reportsFile => File('${directory.path}/client_error_reports.json');
  File get settingsFile => File('${directory.path}/client_error_settings.json');
  File get sessionFile => File('${directory.path}/client_error_session.json');
  Directory get inboxDirectory =>
      Directory('${directory.path}/client_error_inbox');

  // --- Công tắc ---

  /// Chưa có tệp: bật (mặc định). Tệp hỏng / không đọc được: TẮT (không đoán
  /// ngược lựa chọn của người dùng).
  bool readEnabled() {
    try {
      if (!settingsFile.existsSync()) return true;
      final decoded = jsonDecode(settingsFile.readAsStringSync());
      if (decoded is Map && decoded['enabled'] is bool) {
        return decoded['enabled'] as bool;
      }
      return false;
    } on Object {
      return false;
    }
  }

  void writeEnabled(bool enabled) {
    _writeSync(settingsFile, jsonEncode({'enabled': enabled}));
  }

  // --- Dấu phiên ---

  ClientErrorSession? readSession() {
    try {
      if (!sessionFile.existsSync()) return null;
      return ClientErrorSession.tryFromJson(
        jsonDecode(sessionFile.readAsStringSync()),
      );
    } on Object {
      return null;
    }
  }

  /// `null` = xoá dấu phiên.
  void writeSession(ClientErrorSession? session) {
    if (session == null) {
      try {
        if (sessionFile.existsSync()) sessionFile.deleteSync();
      } on Object {
        // Không xoá được thì thôi.
      }
      return;
    }
    _writeSync(sessionFile, jsonEncode(session.toJson()));
  }

  // --- Hàng chờ ---

  /// Tệp hỏng: hàng chờ rỗng (lần ghi sau ghi đè), công tắc không đổi.
  List<ClientErrorReport> readReports() {
    try {
      if (!reportsFile.existsSync()) return const [];
      final decoded = jsonDecode(reportsFile.readAsStringSync());
      final raw = decoded is Map ? decoded['reports'] : null;
      if (raw is! List) return const [];
      return [for (final item in raw) ?ClientErrorReport.tryFromJson(item)];
    } on Object {
      return const [];
    }
  }

  /// Ghi cả hàng chờ (tệp tạm rồi đổi tên). Chỉ gọi từ một luồng ghi.
  Future<void> writeReports(List<ClientErrorReport> reports) async {
    try {
      await directory.create(recursive: true);
      final temp = File(
        '${reportsFile.path}.${_tempCounter++}.${_clock().microsecondsSinceEpoch}.tmp',
      );
      await temp.writeAsString(
        jsonEncode({
          'reports': [for (final report in reports) report.toStorageJson()],
        }),
        flush: true,
      );
      await temp.rename(reportsFile.path);
    } on Object {
      // Không ghi được thì thôi.
    }
  }

  // --- Hộp thư ---

  /// Ghi ngay một báo cáo thành tệp riêng (lỗi làm sập app). `false` khi hộp
  /// thư đã đầy hoặc không ghi được.
  bool addToInboxSync(ClientErrorReport report) {
    try {
      final inbox = inboxDirectory;
      inbox.createSync(recursive: true);
      if (_inboxCount(inbox) >= clientErrorInboxLimit) return false;
      final temp = File('${inbox.path}/.${report.id}.tmp');
      temp.writeAsStringSync(jsonEncode(report.toStorageJson()), flush: true);
      temp.renameSync('${inbox.path}/${report.id}.json');
      return true;
    } on Object {
      return false;
    }
  }

  /// Bản bất đồng bộ cho isolate nền.
  Future<bool> addToInbox(ClientErrorReport report) async {
    try {
      final inbox = inboxDirectory;
      await inbox.create(recursive: true);
      if (_inboxCount(inbox) >= clientErrorInboxLimit) return false;
      final temp = File('${inbox.path}/.${report.id}.tmp');
      await temp.writeAsString(jsonEncode(report.toStorageJson()), flush: true);
      await temp.rename('${inbox.path}/${report.id}.json');
      return true;
    } on Object {
      return false;
    }
  }

  /// Lấy hết báo cáo trong hộp thư rồi xoá tệp; tệp hỏng cũng bị xoá. Tệp tạm
  /// bỏ dở quá một giờ (isolate chết giữa chừng) bị dọn.
  List<ClientErrorReport> takeInbox() {
    final reports = <ClientErrorReport>[];
    try {
      final inbox = inboxDirectory;
      if (!inbox.existsSync()) return reports;
      final staleBefore = _clock().subtract(const Duration(hours: 1));
      for (final entity in inbox.listSync()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        try {
          if (name.endsWith('.json') && !name.startsWith('.')) {
            final report = ClientErrorReport.tryFromJson(
              jsonDecode(entity.readAsStringSync()),
            );
            if (report != null) reports.add(report);
            entity.deleteSync();
          } else if (name.endsWith('.tmp') &&
              entity.lastModifiedSync().isBefore(staleBefore)) {
            entity.deleteSync();
          }
        } on Object {
          try {
            entity.deleteSync();
          } on Object {
            // Bỏ qua tệp không xoá được.
          }
        }
      }
    } on Object {
      // Không đọc được thư mục: để lần sau.
    }
    reports.sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    return reports;
  }

  /// Xoá cả hộp thư (tắt công tắc).
  void clearInbox() {
    try {
      final inbox = inboxDirectory;
      if (inbox.existsSync()) inbox.deleteSync(recursive: true);
    } on Object {
      // Bỏ qua.
    }
  }

  int _inboxCount(Directory inbox) {
    var count = 0;
    for (final entity in inbox.listSync()) {
      final name = entity.uri.pathSegments.last;
      if (name.endsWith('.json') && !name.startsWith('.')) count++;
    }
    return count;
  }

  void _writeSync(File file, String contents) {
    try {
      directory.createSync(recursive: true);
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync(contents, flush: true);
      temp.renameSync(file.path);
    } on Object {
      // Không ghi được thì thôi.
    }
  }
}
