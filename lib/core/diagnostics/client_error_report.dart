import 'client_error_sanitizer.dart';
import 'client_error_session.dart';

const clientErrorMessageMax = 1000;
const clientErrorStackMax = 16000;
const clientErrorScreenMax = 120;

/// Loại báo cáo; app chỉ dùng `flutter`, `dart`, `startup`.
enum ClientErrorKind {
  flutter('flutter'),
  dart('dart'),
  startup('startup');

  const ClientErrorKind(this.wire);
  final String wire;

  static ClientErrorKind? fromWire(Object? value) {
    for (final kind in values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }
}

/// Một báo cáo lỗi đã lọc chữ nhạy cảm. `id` cố định cho cả đời báo cáo để
/// gửi lại không bị nhân đôi ở máy chủ. [session] chỉ lưu trên máy (chọn tài
/// khoản / workspace để gửi), không gửi lên máy chủ.
final class ClientErrorReport {
  const ClientErrorReport({
    required this.id,
    required this.kind,
    required this.fatal,
    required this.message,
    required this.stack,
    required this.platform,
    required this.appVersion,
    required this.occurredAt,
    this.buildNumber,
    this.osVersion,
    this.deviceModel,
    this.screen,
    this.session,
  });

  /// Dựng báo cáo từ lỗi thô: lọc chữ nhạy cảm rồi mới cắt độ dài.
  factory ClientErrorReport.fromError({
    required String id,
    required ClientErrorKind kind,
    required bool fatal,
    required String message,
    required String stack,
    required String platform,
    required String appVersion,
    required DateTime occurredAt,
    String? buildNumber,
    String? osVersion,
    String? deviceModel,
    String? screen,
    ClientErrorSession? session,
  }) {
    String? clean(String? value, int max) {
      final text = value == null ? '' : sanitizeErrorText(value).trim();
      return text.isEmpty ? null : truncateErrorText(text, max);
    }

    return ClientErrorReport(
      id: id,
      kind: kind,
      fatal: fatal,
      message: truncateErrorText(
        sanitizeErrorText(message).trim(),
        clientErrorMessageMax,
      ),
      stack: truncateErrorText(
        sanitizeErrorText(stack).trim(),
        clientErrorStackMax,
      ),
      platform: platform,
      appVersion: truncateErrorText(appVersion, 40),
      buildNumber: clean(buildNumber, 32),
      osVersion: clean(osVersion, 60),
      deviceModel: clean(deviceModel, 120),
      screen: clean(screen, clientErrorScreenMax),
      occurredAt: occurredAt.toUtc(),
      session: session != null && session.isValid ? session : null,
    );
  }

  final String id;
  final ClientErrorKind kind;
  final bool fatal;
  final String message;
  final String stack;
  final String platform;
  final String appVersion;
  final String? buildNumber;
  final String? osVersion;
  final String? deviceModel;
  final String? screen;
  final DateTime occurredAt;

  /// Phiên lúc lỗi xảy ra; `null` = lỗi trước khi từng đăng nhập (gửi bằng
  /// phiên kế tiếp).
  final ClientErrorSession? session;

  /// Cùng tài khoản + cùng loại + dòng lỗi đầu + 3 khung stack đầu (đã bỏ số,
  /// mã hex, UUID như máy chủ gộp nhóm) = cùng một lỗi.
  String get dedupeKey {
    final frames = stack
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .take(3)
        .map(normalizeErrorLine);
    final owner = session == null
        ? '-'
        : '${session!.instanceScopeId}/${session!.userId}';
    return [
      owner,
      kind.wire,
      normalizeErrorLine(_firstLine(message)),
      ...frames,
    ].join('\n');
  }

  ClientErrorReport withSession(ClientErrorSession? value) => ClientErrorReport(
    id: id,
    kind: kind,
    fatal: fatal,
    message: message,
    stack: stack,
    platform: platform,
    appVersion: appVersion,
    occurredAt: occurredAt,
    buildNumber: buildNumber,
    osVersion: osVersion,
    deviceModel: deviceModel,
    screen: screen,
    session: value,
  );

  /// Thân gửi lên máy chủ (không kèm phiên).
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.wire,
    'fatal': fatal,
    'message': message,
    'stack': stack,
    'platform': platform,
    'app_version': appVersion,
    'build_number': ?buildNumber,
    'os_version': ?osVersion,
    'device_model': ?deviceModel,
    'screen': ?screen,
    'occurred_at': occurredAt.toUtc().toIso8601String(),
  };

  /// Bản lưu trên máy: thêm phiên.
  Map<String, Object?> toStorageJson() => {
    ...toJson(),
    'session': ?session?.toJson(),
  };

  /// Đọc từ tệp trên máy; bản ghi hỏng / thiếu trường bắt buộc thì `null` (bỏ).
  static ClientErrorReport? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = ClientErrorKind.fromWire(raw['kind']);
    final id = raw['id'];
    final occurred = DateTime.tryParse('${raw['occurred_at']}');
    final platform = raw['platform'];
    final version = raw['app_version'];
    if (kind == null ||
        id is! String ||
        id.isEmpty ||
        occurred == null ||
        platform is! String ||
        version is! String) {
      return null;
    }
    String? optional(String key) {
      final value = raw[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    return ClientErrorReport(
      id: id,
      kind: kind,
      fatal: raw['fatal'] == true,
      message: '${raw['message'] ?? ''}',
      stack: '${raw['stack'] ?? ''}',
      platform: platform,
      appVersion: version,
      buildNumber: optional('build_number'),
      osVersion: optional('os_version'),
      deviceModel: optional('device_model'),
      screen: optional('screen'),
      occurredAt: occurred.toUtc(),
      session: ClientErrorSession.tryFromJson(raw['session']),
    );
  }
}

String _firstLine(String text) {
  for (final line in text.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return '';
}
