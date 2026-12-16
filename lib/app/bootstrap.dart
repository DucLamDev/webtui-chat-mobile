import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../core/diagnostics/client_error_report.dart';
import '../core/diagnostics/client_error_reporter.dart';
import '../core/logging/redacting_logger.dart';
import '../core/network/self_hosted_server_discovery.dart';
import '../core/network/self_hosted_server_discovery_client.dart';
import '../core/notifications/native_incoming_call_service.dart';
import '../core/notifications/push_notification_service.dart';
import '../core/notifications/scoped_local_notification_service.dart';
import '../core/platform/native_instance_binding_service.dart';
import '../core/security/protected_data_gate.dart';
import '../core/security/secure_key_value_store.dart';
import '../core/security/server_account_registry.dart';
import '../core/storage/outgoing_temp_files.dart';
import '../features/conversations/data/files/scoped_attachment_file_store.dart';
import 'app.dart';
import 'flavor/app_config.dart';
import 'flavor/app_flavor.dart';
import 'providers/foundation_providers.dart';
import 'startup_failure_app.dart';

Future<void> bootstrap({required AppFlavor flavor}) async {
  final reporter = ClientErrorReporter.shared;
  // Móc bắt lỗi toàn cục trước mọi bước khác: lỗi khởi động cũng được ghi.
  reporter.installHandlers();
  try {
    await _bootstrap(flavor, reporter);
  } on Object catch (error, stack) {
    reporter.record(
      kind: ClientErrorKind.startup,
      error: error,
      stack: stack,
      fatal: true,
    );
    rethrow;
  }
}

Future<void> _bootstrap(AppFlavor flavor, ClientErrorReporter reporter) async {
  WidgetsFlutterBinding.ensureInitialized();
  await reporter.configure(appVersion: AppConfig.fromFlavor(flavor).appVersion);
  silenceDebugLogsInRelease();
  // Bản rõ của tệp đã tải (giải ra để phát / mở bằng app khác) chỉ sống trong
  // một lần chạy: xoá trước khi có gì kịp mở lại.
  try {
    await clearPlaintextAttachmentCopies();
  } on Object {
    // Lần mở sau xoá lại.
  }
  // Tệp gửi đi còn sót (ảnh đại diện đã cắt, video đã nén): xoá trước khi
  // hàng chờ gửi kịp nén video mới vào cùng thư mục.
  await _clearOutgoingTempFiles();
  await ScopedLocalNotificationService.instance.initialize();
  await ScopedLocalNotificationService.instance.clearMessageNotifications(
    clearPendingTaps: false,
  );
  configureFirebaseBackgroundMessaging();
  // Nghe sự kiện CallKit trước mọi lệnh keychain: push VoIP mở app lúc máy
  // khoá thì bấm Nghe trên màn khoá vẫn phải tới được app trong lúc chờ mở khoá.
  NativeIncomingCallService.ensureStarted();
  try {
    await NativeIncomingCallService.registerBackgroundActionHandler();
  } on Object catch (error) {
    // Android: hành động gốc vẫn lưu bền, app phát lại khi mở; không được vì
    // lỗi này mà đứng ở màn khởi động.
    RedactingLogger().warning('Chưa đăng ký được xử lý cuộc gọi nền', {
      'error': error.runtimeType,
    });
  }
  // Push setup is not required to draw the first frame. The notification
  // service awaits the same idempotent initializer before it reads a token.
  unawaited(ensureFirebaseRuntime());
  await launchApp(flavor: flavor);
}

/// Đọc phiên đã lưu rồi dựng app ([show] = `runApp`; test thay để bắt widget
/// gốc). Không bao giờ để app đứng mãi ở màn khởi động (trắng): iPhone đang
/// khoá thì chờ mở khoá rồi mới đọc keychain (lỗi cũ: push VoIP mở app lúc máy
/// khoá, lệnh keychain đầu tiên ném lỗi nên `runApp` không bao giờ chạy); lỗi
/// khác thì hiện màn báo lỗi có nút Thử lại.
@visibleForTesting
Future<void> launchApp({
  required AppFlavor flavor,
  void Function(Widget app) show = runApp,
  ProtectedDataGate gate = const ProtectedDataGate(),
  ClientErrorReporter? reporter,
}) async {
  final _LaunchState launch;
  try {
    launch = await gate.run(() => _readLaunchState(flavor, gate));
  } on Object catch (error, stack) {
    RedactingLogger().warning('Không đọc được phiên đã lưu lúc mở app', {
      'error': error.runtimeType,
    });
    // App trắng màn hình / hiện màn lỗi khởi động: báo cho quản trị biết.
    (reporter ?? ClientErrorReporter.shared).record(
      kind: ClientErrorKind.startup,
      error: error,
      stack: stack,
      fatal: true,
    );
    show(
      StartupFailureApp(
        onRetry: () => launchApp(
          flavor: flavor,
          show: show,
          gate: gate,
          reporter: reporter,
        ),
      ),
    );
    return;
  }
  show(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(launch.config),
        initialServerDiscoveryProvider.overrideWithValue(
          launch.initialDiscovery,
        ),
      ],
      child: const WebTuiChatApp(),
    ),
  );
}

typedef _LaunchState = ({
  AppConfig config,
  SelfHostedServerDiscovery? initialDiscovery,
});

/// Chạy lại được an toàn: lỗi đọc keychain ném ra ngoài (không trả `null`), nên
/// chỉ dữ liệu đọc được mà sai / bản cũ mới bị xoá như trước.
Future<_LaunchState> _readLaunchState(
  AppFlavor flavor,
  ProtectedDataGate gate,
) async {
  var config = AppConfig.fromFlavor(flavor);
  const secureStorage = FlutterSecureStorage();
  const secureStore = FlutterSecureKeyValueStore(secureStorage);
  const serverAccountRegistry = SecureServerAccountRegistry(secureStore);
  const nativeInstanceBinding = NativeInstanceBindingService();
  // A prior process's successful check is never authoritative for a new cold
  // start: the server may have raised its minimum mobile version or disabled a
  // mandatory safety capability in the meantime.
  await secureStorage.delete(
    key: SecureStoreKey.liveDiscoveryValidatedScopeId.value,
  );
  // IDE native cũ đã gỡ: dọn khoá còn sót, không chặn khung hình đầu.
  unawaited(secureStore.deleteRetiredKeys().catchError((Object _) {}));
  final storedValues = await Future.wait<String?>([
    secureStorage.read(key: SecureStoreKey.instanceDiscoverySnapshot.value),
    secureStorage.read(key: SecureStoreKey.instanceId.value),
    secureStorage.read(key: SecureStoreKey.activeInstanceScopeId.value),
    secureStorage.read(key: SecureStoreKey.sessionPersistence.value),
  ]);
  final storedSnapshot = storedValues[0];
  final storedInstanceId = storedValues[1];
  final storedScopeId = storedValues[2];
  SelfHostedServerDiscovery? initialDiscovery;
  if (storedSnapshot != null && storedSnapshot.trim().isNotEmpty) {
    SelfHostedServerDiscovery? cachedDiscovery;
    try {
      cachedDiscovery = SelfHostedServerDiscovery.fromStorageSnapshot(
        encodedSnapshot: storedSnapshot,
        mobileVersion: config.appVersion,
      );
      if (storedInstanceId != cachedDiscovery.instanceId ||
          storedScopeId != cachedDiscovery.instanceScope.storageId) {
        throw const FormatException('Stored instance binding is invalid.');
      }
    } on Object {
      await _clearStoredServer(secureStorage);
      await nativeInstanceBinding.clear();
    }
    if (cachedDiscovery != null) {
      try {
        final liveDiscovery = await SelfHostedServerDiscoveryClient(
          mobileVersion: config.appVersion,
        ).discover(cachedDiscovery.apiBaseUri.toString());
        if (liveDiscovery.instanceScope != cachedDiscovery.instanceScope) {
          throw StateError('Live discovery instance binding changed.');
        }
        await secureStorage.write(
          key: SecureStoreKey.instanceDiscoverySnapshot.value,
          value: liveDiscovery.toStorageSnapshot(),
        );
        await secureStorage.write(
          key: SecureStoreKey.liveDiscoveryValidatedScopeId.value,
          value: liveDiscovery.instanceScope.storageId,
        );
        await secureStorage.write(
          key: SecureStoreKey.activeInstanceGeneration.value,
          value: const Uuid().v4(),
        );
        final durableSession =
            storedValues[3] == durableSessionPersistenceValue &&
            await serverAccountRegistry.hasDurableSessionForScopeId(
              liveDiscovery.instanceScope.storageId,
            );
        await nativeInstanceBinding.setValidatedInstance(
          liveDiscovery.instanceScope,
          durableSession: durableSession,
        );
        config = config.forServer(
          liveDiscovery.apiBaseUri,
          wsBaseUri: liveDiscovery.wsBaseUri,
        );
        initialDiscovery = liveDiscovery;
      } on Object {
        // Máy khoá lại giữa chừng (keychain ghi / đọc lỗi): để [gate] chờ mở
        // khoá rồi chạy lại cả bước, không mở app mất phiên chỉ vì lần này.
        if (!await gate.isAvailable()) rethrow;
        // Keep the signed snapshot/account record for a later retry, but do not
        // expose its tokens or construct authenticated providers in this run.
        initialDiscovery = null;
      }
    }
  } else {
    // Legacy releases stored an origin but not the server-signed instance
    // identity/capabilities. Those sessions cannot be safely restored.
    await _clearStoredServer(secureStorage);
    await nativeInstanceBinding.clear();
  }
  return (config: config, initialDiscovery: initialDiscovery);
}

Future<void> _clearStoredServer(FlutterSecureStorage storage) async {
  await Future.wait(
    [
      SecureStoreKey.instanceBaseUrl,
      SecureStoreKey.instanceWsBaseUrl,
      SecureStoreKey.instanceOrganizationName,
      SecureStoreKey.instanceOrganizationLogoUrl,
      SecureStoreKey.instanceRegistrationMode,
      SecureStoreKey.instanceAppVersion,
      SecureStoreKey.instanceId,
      SecureStoreKey.activeInstanceScopeId,
      SecureStoreKey.liveDiscoveryValidatedScopeId,
      SecureStoreKey.activeInstanceGeneration,
      SecureStoreKey.instanceDiscoverySnapshot,
      SecureStoreKey.accessToken,
      SecureStoreKey.refreshToken,
      SecureStoreKey.sessionInstanceScopeId,
      SecureStoreKey.sessionPersistence,
      SecureStoreKey.activeWorkspaceId,
      SecureStoreKey.activeWorkspaceInstanceScopeId,
    ].map((key) => storage.delete(key: key.value)),
  );
}

Future<void> _clearOutgoingTempFiles() async {
  try {
    await clearOutgoingTempFiles(await getTemporaryDirectory());
  } on Object {
    // Lần mở sau dọn lại.
  }
}
