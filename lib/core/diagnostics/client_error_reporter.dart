import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'client_error_queue.dart';
import 'client_error_report.dart';
import 'client_error_sanitizer.dart';
import 'client_error_session.dart';
import 'client_error_store.dart';

/// Gửi một lô báo cáo vào [workspaceId]; ném lỗi khi không gửi được.
typedef ClientErrorSend =
    Future<void> Function(String workspaceId, List<ClientErrorReport> batch);

/// Mã trạng thái mà gửi lại cũng vô ích: bỏ cả lô thay vì thử mãi (403 / 404:
/// không còn là thành viên / workspace không còn).
const _dropBatchStatuses = {400, 403, 404, 413};

/// Tối đa số báo cáo mới mỗi lượt chạy app (chống lũ khi lỗi lặp).
const clientErrorRunLimit = 30;

/// Mã nền tảng máy chủ nhận; máy tính / bản xem thử thì `null` (không ghi).
String? currentClientErrorPlatform() {
  if (kIsWeb) return null;
  if (Platform.isIOS) return 'ios';
  if (Platform.isAndroid) return 'android';
  return null;
}

/// Phiên bản hệ điều hành gửi kèm. Android: `Platform.operatingSystemVersion`
/// là chuỗi nhân Linux (không giúp gì, có thể lộ bản dựng riêng của hãng) nên
/// chỉ gửi "Android".
String? defaultClientErrorOsVersion(String? platform) {
  try {
    return switch (platform) {
      'android' => 'Android',
      'ios' => Platform.operatingSystemVersion,
      _ => null,
    };
  } on Object {
    return null;
  }
}

/// Gom lỗi toàn cục của app thành báo cáo đã lọc chữ nhạy cảm, lưu trên máy và
/// gửi khi đã đăng nhập (xem `syncClientErrors`), chỉ bằng đúng tài khoản lúc
/// lỗi xảy ra.
///
/// Quy tắc cứng: việc báo lỗi không bao giờ được gây lỗi hay vòng lặp. Mọi
/// ngoại lệ phát sinh trong lúc ghi đều bị nuốt, đang ghi dở thì lỗi mới bị bỏ
/// qua, cùng một lỗi trong một lượt chạy chỉ ghi một lần, ghi đĩa tối đa một
/// lần mỗi [persistDelay] (trừ lỗi làm sập app: ghi ngay vào hộp thư).
final class ClientErrorReporter {
  ClientErrorReporter({
    DateTime Function()? clock,
    String Function()? newId,
    this.persistDelay = const Duration(seconds: 1),
  }) : _clock = clock ?? DateTime.now,
       _newId = newId ?? (() => const Uuid().v4());

  /// Bản dùng chung của app.
  static final ClientErrorReporter shared = ClientErrorReporter();

  final DateTime Function() _clock;
  final String Function() _newId;
  final Duration persistDelay;

  ClientErrorStore? _store;
  bool _enabled = true;
  bool _recording = false;
  bool _flushing = false;
  bool _hooked = false;
  Object? _lastRecorded;
  String? _platform;
  String _appVersion = '';
  String? _buildNumber;
  String? _osVersion;
  String? _deviceModel;
  ClientErrorSession? _session;
  FlutterExceptionHandler? _previousFlutterHandler;
  ui.ErrorCallback? _previousPlatformHandler;

  /// Hàng chờ trong bộ nhớ (bản chuẩn sau `configure`); tệp là bản sao.
  List<ClientErrorReport> _queue = const [];

  /// Số lần gặp từng lỗi trong lượt chạy này (lần sau chỉ tăng đếm).
  final _seen = <String, int>{};
  int _acceptedThisRun = 0;

  /// Mã báo cáo đã gửi trong lượt chạy này.
  final _sentIds = <String>{};

  Timer? _persistTimer;
  bool _dirty = false;
  Future<void> _writeChain = Future<void>.value();

  /// Lỗi xảy ra trước khi biết thư mục lưu: giữ tạm trong bộ nhớ.
  final _pending = <_PendingError>[];
  static const _pendingLimit = 10;

  /// Màn đang mở (mẫu đường dẫn, không kèm mã định danh); app đặt khi chuyển màn.
  String? screen;

  bool get enabled => _enabled;

  /// Phiên đang gắn cho lỗi mới.
  ClientErrorSession? get session => _session;

  /// Số lần [report] đã xảy ra trong lượt chạy này (0 nếu chưa gặp).
  @visibleForTesting
  int occurrencesOf(ClientErrorReport report) => _seen[report.dedupeKey] ?? 0;

  /// Móc vào `FlutterError.onError` và `PlatformDispatcher.onError`. Gọi sớm
  /// nhất có thể; vẫn gọi trình xử lý cũ nên log cũ không mất.
  void installHandlers() {
    if (_hooked) return;
    _hooked = true;
    _previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      final previous = _previousFlutterHandler;
      if (previous != null) {
        previous(details);
      } else {
        FlutterError.presentError(details);
      }
      // Lỗi "im lặng" (ảnh không tải được lúc mất mạng...) không phải lỗi của
      // app: báo cả loại này sẽ che mất lỗi thật.
      if (details.silent) return;
      final exception = details.exception;
      record(
        kind: ClientErrorKind.flutter,
        error: exception,
        message: exception is FormatException
            ? describeClientError(exception)
            : details.exceptionAsString(),
        stack: details.stack,
      );
    };
    final dispatcher = ui.PlatformDispatcher.instance;
    _previousPlatformHandler = dispatcher.onError;
    dispatcher.onError = (error, stack) {
      record(kind: ClientErrorKind.dart, error: error, stack: stack);
      return _previousPlatformHandler?.call(error, stack) ?? false;
    };
  }

  /// Gỡ hai móc (dùng trong test).
  @visibleForTesting
  void uninstallHandlers() {
    if (!_hooked) return;
    _hooked = false;
    FlutterError.onError = _previousFlutterHandler;
    ui.PlatformDispatcher.instance.onError = _previousPlatformHandler;
  }

  /// Cho biết nơi lưu và thông tin máy; đọc công tắc, dấu phiên lần trước,
  /// hàng chờ, hộp thư rồi ghi các lỗi đã bắt trong lúc chờ (gắn theo phiên
  /// cuối). [directory] để test; mặc định là thư mục dữ liệu app.
  Future<void> configure({
    required String appVersion,
    String? buildNumber,
    Directory? directory,
    String? platform,
    String? osVersion,
    String? deviceModel,
  }) async {
    try {
      _appVersion = appVersion;
      _buildNumber = buildNumber;
      _deviceModel = deviceModel;
      _platform = platform ?? currentClientErrorPlatform();
      _osVersion = osVersion ?? defaultClientErrorOsVersion(_platform);
      final dir = directory ?? await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      final store = ClientErrorStore(dir, clock: _clock);
      _enabled = store.readEnabled();
      _session = store.readSession();
      _queue = pruneClientErrors(store.readReports(), _clock());
      _store = store;
      if (_enabled) {
        _mergeInbox(store);
      } else {
        // Đã tắt: không giữ gì (kể cả bản isolate nền vừa ghi).
        _queue = const [];
        store.clearInbox();
      }
      final pending = List<_PendingError>.of(_pending);
      _pending.clear();
      if (_enabled) {
        for (final item in pending) {
          // Lỗi lúc khởi động (trước khi đọc được dấu phiên): gắn phiên cuối.
          _accept(item.session == null ? item.withSession(_session) : item);
        }
      }
    } on Object {
      // Không có chỗ lưu: bỏ báo lỗi, app vẫn chạy bình thường.
    }
  }

  /// Ghi một lỗi. [message] (nếu có) thay cho mô tả mặc định của [error].
  void record({
    required ClientErrorKind kind,
    required Object error,
    StackTrace? stack,
    String? message,
    bool fatal = false,
  }) {
    if (_recording) return;
    _recording = true;
    try {
      // Cùng một đối tượng lỗi tới hai đường (vd. lỗi khởi động ném lại rồi
      // rơi xuống bộ bắt lỗi chung) chỉ tính một lần.
      if (identical(error, _lastRecorded)) return;
      _lastRecorded = error;
      if (!_enabled) return;
      final pending = _PendingError(
        kind: kind,
        fatal: fatal,
        message: message ?? describeClientError(error),
        stack: (stack ?? StackTrace.empty).toString(),
        screen: screen,
        occurredAt: _clock().toUtc(),
        session: _session,
      );
      if (_store == null) {
        if (_pending.length < _pendingLimit) _pending.add(pending);
        return;
      }
      _accept(pending);
    } on Object {
      // Báo lỗi không được tự gây lỗi.
    } finally {
      _recording = false;
    }
  }

  void _accept(_PendingError pending) {
    final store = _store;
    final platform = _platform;
    // Máy tính / bản xem thử: máy chủ chỉ nhận ios / android.
    if (store == null || platform == null) return;
    final report = ClientErrorReport.fromError(
      id: _newId(),
      kind: pending.kind,
      fatal: pending.fatal,
      message: pending.message,
      stack: pending.stack,
      platform: platform,
      appVersion: _appVersion,
      buildNumber: _buildNumber,
      osVersion: _osVersion,
      deviceModel: _deviceModel,
      screen: pending.screen,
      occurredAt: pending.occurredAt,
      session: pending.session,
    );
    final key = report.dedupeKey;
    final seen = _seen[key];
    if (seen != null) {
      _seen[key] = seen + 1;
      return;
    }
    if (_acceptedThisRun >= clientErrorRunLimit) return;
    _seen[key] = 1;
    _acceptedThisRun++;
    // Lỗi làm sập app: ghi ngay một tệp nhỏ (app có thể chết trước lần ghi gom).
    if (report.fatal) store.addToInboxSync(report);
    _queue = enqueueClientError(_queue, report, _clock());
    _markDirty();
  }

  void _mergeInbox(ClientErrorStore store) {
    final incoming = store.takeInbox();
    if (incoming.isEmpty) return;
    var queue = _queue;
    for (final report in incoming) {
      // Bản lỗi sập đã gửi từ hàng chờ trong lượt này: tệp hộp thư là bản sao.
      if (_sentIds.contains(report.id)) continue;
      queue = enqueueClientError(queue, report, _clock());
    }
    _queue = queue;
    _markDirty();
  }

  void _markDirty() {
    _dirty = true;
    _persistTimer ??= Timer(persistDelay, () {
      _persistTimer = null;
      _enqueueWrite();
    });
  }

  /// Một luồng ghi duy nhất: các lần ghi nối đuôi nhau, mỗi lần ghi ảnh chụp
  /// mới nhất của hàng chờ.
  void _enqueueWrite() {
    final store = _store;
    if (!_dirty || store == null) return;
    _dirty = false;
    final snapshot = List<ClientErrorReport>.of(_queue);
    _writeChain = _writeChain.then((_) => store.writeReports(snapshot));
  }

  /// Ghi ngay phần còn chờ và đợi luồng ghi xong.
  Future<void> persistNow() async {
    _persistTimer?.cancel();
    _persistTimer = null;
    _enqueueWrite();
    try {
      await _writeChain;
    } on Object {
      // writeReports đã tự nuốt lỗi.
    }
  }

  /// Gắn phiên đang dùng (đăng nhập, đổi máy chủ / workspace) cho lỗi mới và
  /// lưu dấu phiên cho lần khởi động sau / isolate nền.
  void setSession(ClientErrorSession session) {
    if (!session.isValid || session == _session) return;
    _session = session;
    try {
      _store?.writeSession(session);
    } on Object {
      // Giữ trong bộ nhớ.
    }
  }

  /// Đăng xuất / xoá tài khoản ở máy chủ [instanceScopeId]: xoá báo cáo của
  /// phiên ấy (kể cả trong hộp thư) và dấu phiên nếu đang trỏ tới nó.
  Future<void> clearSession(String instanceScopeId) async {
    try {
      final scope = instanceScopeId.trim();
      if (scope.isEmpty) return;
      _pending.removeWhere((item) => item.session?.instanceScopeId == scope);
      final store = _store;
      if (store != null) _mergeInbox(store);
      _queue = [
        for (final report in _queue)
          if (report.session?.instanceScopeId != scope) report,
      ];
      if (_session?.instanceScopeId == scope) {
        _session = null;
        store?.writeSession(null);
      } else if (store?.readSession()?.instanceScopeId == scope) {
        store?.writeSession(null);
      }
      _markDirty();
      await persistNow();
    } on Object {
      // Báo lỗi không được làm hỏng đăng xuất.
    }
  }

  /// Công tắc "Tự gửi báo lỗi cho quản trị công ty". Tắt thì không ghi, không
  /// gửi và xoá hàng chờ (cả hộp thư).
  void setEnabled(bool value) {
    try {
      _enabled = value;
      _store?.writeEnabled(value);
      if (!value) {
        _pending.clear();
        _queue = const [];
        _store?.clearInbox();
        _markDirty();
        unawaited(persistNow());
      }
    } on Object {
      // Giữ nguyên trạng thái trong bộ nhớ.
    }
  }

  /// Số báo cáo đang chờ gửi.
  int get queuedCount => _queue.length;

  /// Báo cáo đang chờ (để test).
  @visibleForTesting
  List<ClientErrorReport> get queuedReports => List.unmodifiable(_queue);

  /// Gửi các báo cáo thuộc [session] (và báo cáo chưa gắn phiên) theo từng lô
  /// ≤ 20 bản, mỗi lô vào đúng một workspace. Thành công, hoặc máy chủ từ chối
  /// cả lô (400 / 403 / 404 / 413): bỏ lô đó. Lỗi mạng / máy chủ: giữ lại,
  /// dừng, để lần sau. Báo cáo của tài khoản khác không bao giờ được gửi.
  Future<int> flush({
    required ClientErrorSession session,
    required ClientErrorSend send,
  }) async {
    final store = _store;
    if (store == null || !_enabled || _flushing || !session.isValid) return 0;
    _flushing = true;
    var sent = 0;
    try {
      _mergeInbox(store);
      _queue = pruneClientErrors(_queue, _clock());
      // Hàng chờ tối đa 50 bản nên không bao giờ cần quá vài vòng.
      for (var round = 0; round < 10; round++) {
        if (!_enabled) break;
        final eligible = [
          for (final report in _queue)
            if (clientErrorBelongsTo(report, session) &&
                clientErrorTargetWorkspace(report, session).isNotEmpty)
              report,
        ];
        if (eligible.isEmpty) break;
        final target = clientErrorTargetWorkspace(eligible.first, session);
        final batch = nextClientErrorBatch([
          for (final report in eligible)
            if (clientErrorTargetWorkspace(report, session) == target) report,
        ]);
        final ids = {for (final report in batch) report.id};
        try {
          await send(target, batch);
          sent += batch.length;
          _sentIds.addAll(ids);
          _remove(ids);
        } on DioException catch (error) {
          if (_dropBatchStatuses.contains(error.response?.statusCode)) {
            _remove(ids);
            continue;
          }
          break;
        } on Object {
          break;
        }
      }
    } on Object {
      // Giữ nguyên hàng chờ.
    } finally {
      _flushing = false;
      await persistNow();
    }
    return sent;
  }

  void _remove(Set<String> ids) {
    _queue = [
      for (final report in _queue)
        if (!ids.contains(report.id)) report,
    ];
    _markDirty();
  }
}

final class _PendingError {
  const _PendingError({
    required this.kind,
    required this.fatal,
    required this.message,
    required this.stack,
    required this.screen,
    required this.occurredAt,
    required this.session,
  });

  final ClientErrorKind kind;
  final bool fatal;
  final String message;
  final String stack;
  final String? screen;
  final DateTime occurredAt;
  final ClientErrorSession? session;

  _PendingError withSession(ClientErrorSession? value) => _PendingError(
    kind: kind,
    fatal: fatal,
    message: message,
    stack: stack,
    screen: screen,
    occurredAt: occurredAt,
    session: value,
  );
}
