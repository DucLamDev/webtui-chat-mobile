import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/bootstrap.dart';
import 'package:webtui_chat/app/flavor/app_flavor.dart';
import 'package:webtui_chat/app/startup_failure_app.dart';
import 'package:webtui_chat/core/diagnostics/client_error_report.dart';
import 'package:webtui_chat/core/diagnostics/client_error_reporter.dart';
import 'package:webtui_chat/core/diagnostics/client_error_session.dart';
import 'package:webtui_chat/core/diagnostics/client_error_store.dart';
import 'package:webtui_chat/core/diagnostics/client_error_sync.dart';
import 'package:webtui_chat/core/network/self_hosted_server_discovery.dart';
import 'package:webtui_chat/core/security/protected_data_gate.dart';

import '../core/diagnostics/client_error_fakes.dart';

/// Lỗi màn trắng: app đã tắt, có người gọi tới lúc iPhone đang khoá. Push VoIP
/// mở app ở nền, bước khởi động đọc keychain (chế độ "khi mở khoá") nên plugin
/// ném lỗi -25308, `runApp` không bao giờ chạy. Người dùng bấm Nghe, mở khoá,
/// mở app: chỉ thấy màn khởi động trắng.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const storageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late bool locked;
  late bool keychainBroken;
  late List<String> keychainCallsWhileLocked;
  late List<String> keychainCalls;
  late List<Widget> shown;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    locked = false;
    keychainBroken = false;
    keychainCallsWhileLocked = [];
    keychainCalls = [];
    shown = [];
    // Giả lập plugin keychain iPhone đúng như thật: máy khoá thì đọc / ghi /
    // xoá đều ném lỗi, không trả rỗng.
    messenger.setMockMethodCallHandler(storageChannel, (call) async {
      if (call.method == 'isProtectedDataAvailable') return !locked;
      keychainCalls.add(call.method);
      if (locked) {
        keychainCallsWhileLocked.add(call.method);
        throw PlatformException(
          code: 'Unexpected security result code',
          message: 'Code: -25308, Message: User interaction is not allowed.',
          details: -25308,
        );
      }
      if (keychainBroken) {
        throw PlatformException(
          code: 'Unexpected security result code',
          message: 'Code: -34018, Message: A required entitlement is missing.',
          details: -34018,
        );
      }
      return null; // Máy chưa lưu máy chủ nào.
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(storageChannel, null);
  });

  test('push VoIP mở app lúc iPhone khoá: không chạm keychain, mở khoá xong '
      'dựng app thật, không đứng ở màn trắng', () async {
    locked = true;
    final launching = launchApp(
      flavor: AppFlavor.dev,
      show: shown.add,
      gate: const ProtectedDataGate(pollInterval: Duration(milliseconds: 1)),
    );

    // Máy còn khoá một lúc (người dùng đang nghe trên màn khoá).
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(shown, isEmpty);
    expect(keychainCallsWhileLocked, isEmpty);

    locked = false;
    await launching;

    expect(shown, hasLength(1));
    expect(shown.single, isA<ProviderScope>());
    expect(keychainCalls, isNotEmpty);
    expect(keychainCallsWhileLocked, isEmpty);
  });

  test('keychain lỗi khi máy đang mở khoá: hiện màn Thử lại (không trắng); '
      'hết lỗi thì Thử lại dựng app thật', () async {
    keychainBroken = true;
    await launchApp(
      flavor: AppFlavor.dev,
      show: shown.add,
      gate: const ProtectedDataGate(pollInterval: Duration(milliseconds: 1)),
    );

    expect(shown.single, isA<StartupFailureApp>());

    keychainBroken = false;
    await (shown.single as StartupFailureApp).onRetry();

    expect(shown, hasLength(2));
    expect(shown.last, isA<ProviderScope>());
  });

  test('keychain lỗi lúc mở app: lỗi khởi động được giữ tới khi biết chỗ '
      'lưu, gắn phiên cuối và gửi khi đã vào app', () async {
    final dir = Directory.systemTemp.createTempSync('startup_error_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    const session = ClientErrorSession(
      instanceScopeId: 'scope',
      userId: 'user',
      workspaceId: 'ws',
    );
    ClientErrorStore(dir).writeSession(session);
    final reporter = ClientErrorReporter(
      persistDelay: const Duration(hours: 1),
    );
    keychainBroken = true;
    await launchApp(
      flavor: AppFlavor.dev,
      show: shown.add,
      gate: const ProtectedDataGate(pollInterval: Duration(milliseconds: 1)),
      reporter: reporter,
    );
    expect(shown.single, isA<StartupFailureApp>());
    expect(reporter.queuedCount, 0);

    await reporter.configure(
      appVersion: '1.2.3',
      directory: dir,
      platform: 'ios',
    );
    final report = reporter.queuedReports.single;
    expect(report.kind, ClientErrorKind.startup);
    expect(report.fatal, isTrue);
    expect(report.session, session);
    expect(report.message, contains('PlatformException'));

    final api = FakeClientErrorApi();
    final sent = await syncClientErrors(
      reporter: reporter,
      api: api,
      capabilities: const SelfHostedCapabilities(clientErrors: true),
      session: session,
    );
    expect(sent, 1);
    expect(api.calls.single.path, '/api/v1/workspaces/ws/client-errors');
  });
}
