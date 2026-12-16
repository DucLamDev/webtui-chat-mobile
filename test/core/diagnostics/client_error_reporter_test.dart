import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/diagnostics/client_error_background.dart';
import 'package:webtui_chat/core/diagnostics/client_error_report.dart';
import 'package:webtui_chat/core/diagnostics/client_error_reporter.dart';
import 'package:webtui_chat/core/diagnostics/client_error_session.dart';
import 'package:webtui_chat/core/diagnostics/client_error_store.dart';
import 'package:webtui_chat/core/diagnostics/client_error_sync.dart';
import 'package:webtui_chat/core/network/self_hosted_server_discovery.dart';

import 'client_error_fakes.dart';

const _sessionA = ClientErrorSession(
  instanceScopeId: 'scope-a',
  userId: 'user-a',
  workspaceId: 'ws-a',
);
const _sessionB = ClientErrorSession(
  instanceScopeId: 'scope-b',
  userId: 'user-b',
  workspaceId: 'ws-b',
);
const _on = SelfHostedCapabilities(clientErrors: true);

void main() {
  late Directory dir;
  var clock = DateTime.utc(2026, 12, 16, 10);
  var seq = 0;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('client_errors_test');
    clock = DateTime.utc(2026, 12, 16, 10);
    seq = 0;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  ClientErrorReporter newReporter() => ClientErrorReporter(
    clock: () => clock,
    newId: () => 'id-${seq++}',
    // Test tự gọi persistNow; hẹn giờ không được tự chạy giữa chừng.
    persistDelay: const Duration(hours: 1),
  );

  Future<ClientErrorReporter> reporter() async {
    final value = newReporter();
    await value.configure(
      appVersion: '1.2.3',
      directory: dir,
      platform: 'android',
    );
    return value;
  }

  void record(ClientErrorReporter r, String message, {bool fatal = false}) =>
      r.record(
        kind: ClientErrorKind.dart,
        error: StateError(message),
        stack: StackTrace.fromString('#0 f (package:webtui_chat/a.dart:1:1)'),
        fatal: fatal,
      );

  List<Map<String, Object?>> savedReports() {
    final file = File('${dir.path}/client_error_reports.json');
    final saved = jsonDecode(file.readAsStringSync()) as Map;
    return (saved['reports'] as List).cast<Map<String, Object?>>();
  }

  Future<int> sync(
    ClientErrorReporter r,
    FakeClientErrorApi api, {
    ClientErrorSession session = _sessionA,
    SelfHostedCapabilities capabilities = _on,
  }) => syncClientErrors(
    reporter: r,
    api: api,
    capabilities: capabilities,
    session: session,
  );

  group('khởi động', () {
    test('lỗi trước configure được giữ, gắn phiên cuối rồi gửi sau', () async {
      ClientErrorStore(dir).writeSession(_sessionA);
      final value = newReporter();
      value.record(
        kind: ClientErrorKind.startup,
        error: StateError('trắng màn hình'),
        fatal: true,
      );
      expect(value.queuedCount, 0);
      await value.configure(
        appVersion: '1.2.3',
        directory: dir,
        platform: 'ios',
      );
      await value.persistNow();
      expect(value.queuedCount, 1);
      final saved = savedReports().single;
      expect(saved['kind'], 'startup');
      expect(saved['fatal'], isTrue);
      expect(saved['platform'], 'ios');
      expect((saved['session'] as Map)['user_id'], 'user-a');

      final api = FakeClientErrorApi();
      expect(await sync(value, api), 1);
      expect(api.calls.single.path, '/api/v1/workspaces/ws-a/client-errors');
      expect(value.queuedCount, 0);
    });

    test('Android không gửi chuỗi nhân Linux làm phiên bản hệ điều hành', () {
      expect(defaultClientErrorOsVersion('android'), 'Android');
      expect(defaultClientErrorOsVersion(null), isNull);
    });

    test('máy không phải ios / android thì không ghi gì', () async {
      final value = newReporter();
      await value.configure(appVersion: '1', directory: dir, platform: null);
      if (!Platform.isAndroid && !Platform.isIOS) {
        record(value, 'x');
        expect(value.queuedCount, 0);
      }
    });
  });

  group('công tắc và tệp hỏng', () {
    test('chưa có tệp: bật; tệp công tắc hỏng: tắt', () async {
      expect((await reporter()).enabled, isTrue);
      File('${dir.path}/client_error_settings.json').writeAsStringSync('{hỏng');
      final value = await reporter();
      expect(value.enabled, isFalse);
      record(value, 'không ghi');
      expect(value.queuedCount, 0);
    });

    test(
      'tệp hàng chờ hỏng chỉ làm rỗng hàng chờ, không đụng công tắc',
      () async {
        final first = await reporter();
        first.setEnabled(false);
        File(
          '${dir.path}/client_error_reports.json',
        ).writeAsStringSync('{hỏng');
        final again = await reporter();
        expect(again.enabled, isFalse);
        again.setEnabled(true);
        File(
          '${dir.path}/client_error_reports.json',
        ).writeAsStringSync('{hỏng');
        final third = await reporter();
        expect(third.enabled, isTrue);
        expect(third.queuedCount, 0);
        record(third, 'vẫn ghi được');
        expect(third.queuedCount, 1);
      },
    );

    test(
      'tắt công tắc thì xoá hàng chờ và hộp thư, không ghi, không gửi',
      () async {
        final value = await reporter();
        value.setSession(_sessionA);
        record(value, 'một');
        record(value, 'sập', fatal: true);
        expect(value.queuedCount, 2);
        value.setEnabled(false);
        expect(value.queuedCount, 0);
        expect(ClientErrorStore(dir).takeInbox(), isEmpty);
        record(value, 'hai');
        expect(value.queuedCount, 0);
        final api = FakeClientErrorApi();
        expect(await sync(value, api), 0);
        expect(api.calls, isEmpty);
        final again = await reporter();
        expect(again.enabled, isFalse);
      },
    );
  });

  group('chống lũ', () {
    test('cùng lỗi trong một lượt chạy chỉ tăng đếm, không ghi thêm', () async {
      final value = await reporter();
      for (var i = 0; i < 500; i++) {
        clock = clock.add(const Duration(minutes: 2));
        record(value, 'RenderFlex overflowed by $i pixels');
      }
      expect(value.queuedCount, 1);
      expect(value.occurrencesOf(value.queuedReports.single), 500);
    });

    test('tối đa 30 báo cáo mới mỗi lượt chạy', () async {
      final value = await reporter();
      for (var i = 0; i < 40; i++) {
        record(value, 'lỗi ${String.fromCharCode(0x41 + i)}');
      }
      expect(value.queuedCount, clientErrorRunLimit);
    });

    test('ghi đĩa gom lại, lỗi sập ghi ngay vào hộp thư', () async {
      final value = await reporter();
      final file = File('${dir.path}/client_error_reports.json');
      record(value, 'một');
      record(value, 'hai');
      expect(file.existsSync(), isFalse);
      record(value, 'sập', fatal: true);
      // Bản sập đã nằm trên đĩa trước khi luồng ghi chạy.
      final inbox = Directory('${dir.path}/client_error_inbox').listSync();
      expect(inbox, hasLength(1));
      await value.persistNow();
      expect(savedReports(), hasLength(3));
      // Lần mở sau: bản trong hộp thư trùng mã với hàng chờ, không nhân đôi.
      final again = await reporter();
      expect(again.queuedCount, 3);
    });
  });

  group('phiên', () {
    test('không gửi báo cáo của tài khoản / máy chủ khác', () async {
      final value = await reporter();
      value.setSession(_sessionA);
      record(value, 'của A');
      value.setSession(_sessionB);
      record(value, 'của B');
      final api = FakeClientErrorApi();
      expect(await sync(value, api, session: _sessionB), 1);
      expect(api.calls.single.path, '/api/v1/workspaces/ws-b/client-errors');
      expect(value.queuedCount, 1);
      expect(value.queuedReports.single.session?.userId, 'user-a');
    });

    test('báo cáo chưa gắn phiên gửi bằng phiên kế tiếp', () async {
      final value = await reporter();
      record(value, 'trước đăng nhập');
      final api = FakeClientErrorApi();
      expect(await sync(value, api, session: _sessionB), 1);
      expect(api.calls.single.path, '/api/v1/workspaces/ws-b/client-errors');
    });

    test('gửi vào đúng workspace lúc ghi; 403 / 404 thì bỏ', () async {
      final value = await reporter();
      value.setSession(_sessionA);
      record(value, 'ở ws-a');
      const other = ClientErrorSession(
        instanceScopeId: 'scope-a',
        userId: 'user-a',
        workspaceId: 'ws-c',
      );
      final api = FakeClientErrorApi(statuses: [404]);
      await sync(value, api, session: other);
      expect(api.calls.single.path, '/api/v1/workspaces/ws-a/client-errors');
      expect(value.queuedCount, 0);
    });

    test('dấu phiên lưu cho lần mở sau và isolate nền', () async {
      final value = await reporter();
      value.setSession(_sessionA);
      expect(ClientErrorStore(dir).readSession(), _sessionA);
      final again = await reporter();
      expect(again.session, _sessionA);
    });

    test('đăng xuất xoá báo cáo và dấu phiên của máy chủ ấy', () async {
      final value = await reporter();
      value.setSession(_sessionB);
      record(value, 'của B');
      value.setSession(_sessionA);
      record(value, 'của A');
      record(value, 'A sập', fatal: true);
      await value.clearSession('scope-a');
      expect(value.session, isNull);
      expect(ClientErrorStore(dir).readSession(), isNull);
      expect(value.queuedReports.map((r) => r.session?.userId), ['user-b']);
      final again = await reporter();
      expect(again.queuedReports.map((r) => r.session?.userId), ['user-b']);
    });
  });

  group('gửi', () {
    test('chỉ gửi khi máy chủ có cờ, lô ≤ 20, đúng đường dẫn', () async {
      final value = await reporter();
      for (var i = 0; i < 25; i++) {
        record(value, 'lỗi ${String.fromCharCode(0x41 + i)}');
      }
      final api = FakeClientErrorApi();
      final none = await sync(
        value,
        api,
        capabilities: const SelfHostedCapabilities(),
      );
      expect(none, 0);
      expect(api.calls, isEmpty);
      expect(value.queuedCount, 25);
      const spaced = ClientErrorSession(
        instanceScopeId: 's',
        userId: 'u',
        workspaceId: 'ws 1',
      );
      expect(await sync(value, api, session: spaced), 25);
      expect(api.calls.map((c) => c.size), [20, 5]);
      expect(api.calls.first.path, '/api/v1/workspaces/ws%201/client-errors');
      expect(value.queuedCount, 0);
    });

    test('mã 4xx bỏ lô, lỗi mạng / 500 giữ lại để lần sau', () async {
      final value = await reporter();
      value.setSession(_sessionA);
      for (final status in [400, 403, 404, 413]) {
        record(value, 'b ${String.fromCharCode(0x41 + status % 26)}');
        await sync(value, FakeClientErrorApi(statuses: [status]));
        expect(value.queuedCount, 0, reason: '$status');
      }
      record(value, 'mạng');
      final offline = FakeClientErrorApi(statuses: [null]);
      await sync(value, offline);
      expect(value.queuedCount, 1);
      await sync(value, FakeClientErrorApi(statuses: [500]));
      expect(value.queuedCount, 1);
      final retry = FakeClientErrorApi();
      await sync(value, retry);
      expect(retry.calls.single.ids, offline.calls.single.ids);
      expect(value.queuedCount, 0);
    });
  });

  group('isolate nền', () {
    test('ghi hộp thư theo dấu phiên; isolate chính gom rồi xoá', () async {
      ClientErrorStore(dir).writeSession(_sessionA);
      await recordBackgroundClientError(
        StateError('lỗi lúc nhận cuộc gọi, gọi 0912345678'),
        StackTrace.fromString('#0 h (package:webtui_chat/b.dart:2:2)'),
        source: 'background:call',
        directory: dir,
        platform: 'android',
        clock: () => clock,
        newId: () => 'bg-1',
      );
      File(
        '${dir.path}/client_error_inbox/broken.json',
      ).writeAsStringSync('{hỏng');
      final value = await reporter();
      final report = value.queuedReports.single;
      expect(report.id, 'bg-1');
      expect(report.screen, 'background:call');
      expect(report.message, isNot(contains('0912345678')));
      expect(report.session, _sessionA);
      expect(Directory('${dir.path}/client_error_inbox').listSync(), isEmpty);
    });

    test('tắt công tắc thì isolate nền không ghi; hộp thư tối đa 20', () async {
      ClientErrorStore(dir).writeEnabled(false);
      await recordBackgroundClientError(
        StateError('x'),
        StackTrace.empty,
        source: 'background:push',
        directory: dir,
        platform: 'android',
      );
      expect(Directory('${dir.path}/client_error_inbox').existsSync(), isFalse);
      ClientErrorStore(dir).writeEnabled(true);
      for (var i = 0; i < 25; i++) {
        await recordBackgroundClientError(
          StateError('x $i'),
          StackTrace.empty,
          source: 'background:push',
          directory: dir,
          platform: 'android',
          newId: () => 'bg-$i',
        );
      }
      expect(
        Directory('${dir.path}/client_error_inbox').listSync(),
        hasLength(clientErrorInboxLimit),
      );
    });

    test('bọc trình xử lý nền vẫn ném lại lỗi', () async {
      await expectLater(
        runReportingBackgroundErrors<void>(
          'background:push',
          () async => throw StateError('nền'),
        ),
        throwsStateError,
      );
    });
  });

  group('móc lỗi toàn cục', () {
    test('cùng một đối tượng lỗi tới hai đường chỉ tính một lần', () async {
      final value = await reporter();
      final error = StateError('một lần');
      value.record(kind: ClientErrorKind.startup, error: error, fatal: true);
      clock = clock.add(const Duration(minutes: 5));
      value.record(kind: ClientErrorKind.dart, error: error);
      expect(value.queuedCount, 1);
    });

    test('vẫn gọi trình xử lý cũ; FormatException không kèm nguồn', () async {
      final value = await reporter();
      final seen = <Object>[];
      final original = FlutterError.onError;
      final originalPlatform = PlatformDispatcher.instance.onError;
      addTearDown(() {
        value.uninstallHandlers();
        FlutterError.onError = original;
        PlatformDispatcher.instance.onError = originalPlatform;
      });
      FlutterError.onError = (details) => seen.add(details.exception);
      value.installHandlers();
      FlutterError.onError!(
        FlutterErrorDetails(
          exception: const FormatException(
            'Unexpected',
            '{"body":"bí mật"}',
            3,
          ),
          stack: StackTrace.current,
        ),
      );
      expect(seen, hasLength(1));
      expect(value.queuedReports.single.message, isNot(contains('bí mật')));
      final handled = PlatformDispatcher.instance.onError!(
        StateError('bất đồng bộ'),
        StackTrace.current,
      );
      expect(handled, isFalse);
      expect(value.queuedCount, 2);
    });

    test('lỗi im lặng (ảnh không tải được lúc mất mạng) không báo', () async {
      final value = await reporter();
      final seen = <Object>[];
      final original = FlutterError.onError;
      final originalPlatform = PlatformDispatcher.instance.onError;
      addTearDown(() {
        value.uninstallHandlers();
        FlutterError.onError = original;
        PlatformDispatcher.instance.onError = originalPlatform;
      });
      FlutterError.onError = (details) => seen.add(details.exception);
      value.installHandlers();
      FlutterError.onError!(
        FlutterErrorDetails(
          exception: const SocketException('Mất mạng'),
          stack: StackTrace.current,
          silent: true,
        ),
      );
      // Trình xử lý cũ vẫn nhận, chỉ không thành báo cáo.
      expect(seen, hasLength(1));
      expect(value.queuedCount, 0);
    });
  });
}
