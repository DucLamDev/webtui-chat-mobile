import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/platform/biometric_auth_service.dart';
import 'package:webtui_chat/core/privacy/background_privacy.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/core/security/active_call_tracker.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/design_system/tokens/webtui_colors.dart';
import 'package:webtui_chat/features/auth/presentation/widgets/app_lock_gate.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_access.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_bridge_dispatcher.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_callback_inbox.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_device_confirmation.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_device_keys.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_entry_log.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_load_stats.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_prompter.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_providers.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_rate_limiter.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_session_cleaner.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_use_cases.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_view.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_view_session.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_device_key.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_failure.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_host_policy.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_launch.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_ports.dart';
import 'package:webtui_chat/features/ide_web/presentation/controllers/ide_web_controller.dart';
import 'package:webtui_chat/features/ide_web/presentation/screens/ide_web_screen.dart';
import 'package:webtui_chat/features/ide_web/presentation/widgets/ide_web_buttons.dart';
import 'package:webtui_chat/features/ide_web/presentation/widgets/ide_web_entering_view.dart';
import 'package:webtui_chat/features/ide_web/presentation/widgets/ide_web_floating_back.dart';
import 'package:webtui_chat/features/ide_web/presentation/widgets/ide_web_mic_chip.dart';
import 'package:webtui_chat/features/ide_web/presentation/widgets/ide_web_prompt_sheet.dart';
import 'package:webtui_chat/features/ide_web/presentation/widgets/ide_web_top_bar.dart';
import 'package:webtui_chat/l10n/app_strings.dart';

import '../../support/system_font.dart';
import 'support/fakes.dart';

/// Đổi được lúc chạy để giả lập tắt khẩn.
final _enabled = StateProvider<bool>((_) => true);
final _token = StateProvider<String?>((_) => 'token');

final class _Rig {
  final repository = FakeIdeWebRepository(launch: Success(testDirectLaunch()));
  final pending = FakePendingStore();
  final tokens = FakeTokenRepository();
  final browser = FakeBrowser();
  final files = FakeFileSaver();
  final mic = FakeMicPermission();
  final data = FakeDataCleaner();
  final launcher = FakeLauncher();
  final inbox = IdeWebCallbackInbox();
  final views = <FakeIdeWebView>[];
  final chip = FakeKeyChip();
  final locked = ValueNotifier<bool>(false);

  /// Hộp hỏi chủ máy: mặc định xác nhận ngay; xếp sẵn kết quả / Completer để
  /// thử huỷ, chờ.
  final ownerAnswers = <Future<DeviceConfirmResult>>[];
  int ownerAsks = 0;
  final fallbackAnswers = <Future<DeviceConfirmResult>>[];
  int fallbackAsks = 0;

  /// Loại sinh trắc máy báo (chọn hình / lời trên nút mở khoá).
  DeviceBiometry biometry = DeviceBiometry.none;
  Duration monotonic = const Duration(hours: 1);
  DateTime wall = DateTime.utc(2026, 12, 2, 9);
  // Hạn ngắn để thử cơ chế; hạn thật là [ideConfirmWindow].
  late final confirmation = IdeDeviceConfirmation(
    monotonic: () => monotonic,
    wall: () => wall,
    window: const Duration(minutes: 5),
  );
  void elapse(Duration by) {
    monotonic += by;
    wall = wall.add(by);
  }

  bool supported = true;
  bool viewThrows = false;

  /// Trang giả báo tải xong ngay khi mở.
  bool autoShow = true;

  /// Đo lần tải / ghi nhật ký lần vào: có hẹn giờ đo, nên chỉ bật ở test số
  /// liệu (đặt trước khi [open]).
  bool loadStats = false;
  late final markers = MemoryMarkerStore();
  late final cleaner = IdeWebSessionCleaner(data: data, markers: markers);
  late final ProviderContainer container = ProviderContainer(
    overrides: [
      ideWebLoadStatsEnabledProvider.overrideWithValue(loadStats),
      ideWebEnabledProvider.overrideWith((ref) => ref.watch(_enabled)),
      ideWebHostPolicyProvider.overrideWith(
        (ref) => ref.watch(_enabled)
            ? IdeWebHostPolicy(testBase, testAuthBase)
            : null,
      ),
      authAccessTokenProvider.overrideWith((ref) async => ref.watch(_token)),
      ideWebRepositoryProvider.overrideWithValue(repository),
      ideWebPendingStoreProvider.overrideWithValue(pending),
      ideWebSessionReaderProvider.overrideWithValue(
        IdeWebSessionReader(
          tokens: tokens,
          currentUserId: () async => 'user-1',
        ),
      ),
      ideWebSessionCleanerProvider.overrideWithValue(cleaner),
      ideWebDeviceKeysProvider.overrideWithValue(
        IdeWebDeviceKeys(chip: chip, store: MemoryKeyStore()),
      ),
      ideWebAppInfoProvider.overrideWithValue(
        const IdeWebAppInfo(
          appVersion: '1',
          platform: 'android',
          osVersion: '15',
        ),
      ),
      ideWebBrowserProvider.overrideWithValue(browser),
      ideWebCallbackInboxProvider.overrideWithValue(inbox),
      ideWebRateLimiterProvider.overrideWithValue(IdeWebRateLimiter()),
      ideWebFileSaverFactoryProvider.overrideWithValue(() => files),
      ideWebMicPermissionProvider.overrideWithValue(mic),
      ideDeviceConfirmationProvider.overrideWithValue(confirmation),
      ideDeviceBiometryProvider.overrideWith((ref) async => biometry),
      ideDeviceConfirmerProvider.overrideWithValue((_) {
        ownerAsks++;
        return ownerAnswers.isEmpty
            ? Future.value(DeviceConfirmResult.ok)
            : ownerAnswers.removeAt(0);
      }),
      ideDeviceFallbackProvider.overrideWithValue((_) {
        fallbackAsks++;
        return fallbackAnswers.isEmpty
            ? Future.value(DeviceConfirmResult.ok)
            : fallbackAnswers.removeAt(0);
      }),
      externalUrlLauncherProvider.overrideWithValue(launcher),
      ideWebViewFactoryProvider.overrideWithValue((_) {
        if (viewThrows) throw UnsupportedError('WebView');
        final view = FakeIdeWebView()
          ..supported = supported
          ..autoShow = autoShow;
        views.add(view);
        return view;
      }),
    ],
  );

  /// Lần mở đầu của máy luôn xoá một lần trước khi tạo WebView.
  static const firstOpenClears = 1;

  FakeIdeWebView get view => views.last;

  Future<void> open(
    WidgetTester tester, {
    bool dark = false,
    double textScale = 1,
    bool settle = true,
    bool tap = true,
  }) async {
    addTearDown(container.dispose);
    WebTuiColors.apply(dark ? Brightness.dark : Brightness.light);
    addTearDown(() => WebTuiColors.apply(Brightness.light));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: dark ? WebTuiTheme.dark() : WebTuiTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: ValueListenableBuilder<bool>(
              valueListenable: locked,
              builder: (_, value, _) =>
                  AppLockScope(obscured: value, child: child!),
            ),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const IdeWebScreen(),
                    ),
                  ),
                  child: const Text('mở'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!tap) return;
    await tester.tap(find.text('mở'));
    await pump(tester);
  }

  IdeWebController get controller =>
      container.read(ideWebControllerProvider.notifier);

  /// Vòng xoay chạy mãi nên không dùng pumpAndSettle.
  Future<void> pump(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
}

Finder _key(String value) => find.byKey(Key(value));

void main() {
  setUpAll(loadSystemRobotoForTests);

  testWidgets('mở thẳng: gắn lớp native khi đã nghe sự kiện, rồi mới tải', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.open(tester);
    expect(_key('ide_web_view'), findsOneWidget);
    expect(rig.view.log.take(2), ['attach:true:true', 'open']);
    expect(rig.markers.value!.isUsedBy(testOwner), isTrue);
  });

  testWidgets(
    'trang IDE phủ kín màn, không thanh trên; chỉ nút tròn quay lại',
    (tester) async {
      for (final textScale in [1.0, 2.0]) {
        final rig = _Rig();
        await rig.open(tester, textScale: textScale);
        expect(find.byType(IdeWebTopBar), findsNothing);
        expect(find.text('VPSTTT IDE'), findsNothing);
        expect(
          tester.getTopLeft(_key('ide_web_view')).dy,
          0,
          reason: 'trang IDE sát mép trên, không dải trống (cỡ chữ $textScale)',
        );
        final back = tester.getRect(_key('ide_web_back'));
        final screen = tester.getRect(find.byType(IdeWebScreen));
        expect(back.width, greaterThanOrEqualTo(48));
        expect(back.height, greaterThanOrEqualTo(48));
        expect(back.left, lessThan(screen.width / 2), reason: 'góc trái');
        expect(back.top, greaterThan(screen.height / 2), reason: 'góc dưới');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets('IDE hiện: đo đúng một lần rồi provider có số liệu', (
    tester,
  ) async {
    final rig = _Rig()..loadStats = true;
    await rig.open(tester);
    // Đợi trang complete + 1,5 giây rồi mới chạy đoạn đo.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final state = rig.container.read(ideWebLoadStatsProvider);
    expect(state, isA<IdeWebLoadReady>());
    final stats = (state as IdeWebLoadReady).stats;
    expect(stats.reading.files, 40);
    expect(stats.reading.cached, 10);
    expect(
      rig.view.jsCalls.where((js) => js != 'document.readyState'),
      hasLength(1),
    );
  });

  group('kéo nút quay lại', () {
    testWidgets(
      'kéo sang phải: hít mép phải, không rời trang; vào lại vẫn ở đó',
      (tester) async {
        final rig = _Rig();
        await rig.open(tester);
        final screen = tester.getRect(find.byType(IdeWebScreen));
        final before = tester.getRect(_key('ide_web_back'));
        await tester.drag(_key('ide_web_back'), const Offset(500, -200));
        await rig.pump(tester);
        expect(_key('ide_web_view'), findsOneWidget, reason: 'kéo không rời');
        expect(find.text('mở'), findsNothing);
        final after = tester.getRect(_key('ide_web_back'));
        expect(after.right, moreOrLessEquals(screen.right - 12));
        expect(after.top, moreOrLessEquals(before.top - 200));
        expect(rig.container.read(ideWebBackDockProvider).right, isTrue);

        await tester.tap(_key('ide_web_back'));
        await rig.pump(tester);
        expect(find.text('mở'), findsOneWidget, reason: 'bấm vẫn quay lại');
        await tester.tap(find.text('mở'));
        await rig.pump(tester);
        expect(tester.getRect(_key('ide_web_back')), after);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('kéo quá mép: nút vẫn nằm trọn trong màn', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      final screen = tester.getRect(find.byType(IdeWebScreen));
      await tester.drag(_key('ide_web_back'), const Offset(-300, -2000));
      await rig.pump(tester);
      final back = tester.getRect(_key('ide_web_back'));
      expect(back.left, moreOrLessEquals(12));
      expect(back.top, moreOrLessEquals(screen.top + 12));
      expect(rig.container.read(ideWebBackDockProvider).right, isFalse);
    });

    testWidgets('nút bên phải: chỉ báo thu nằm phía trái nút', (tester) async {
      final rig = _Rig();
      rig.container.read(ideWebBackDockProvider.notifier).state =
          const IdeWebBackDock(right: true, y: 0.5);
      await rig.open(tester);
      rig.view.add(
        IdeWebPermissionAsked(
          microphoneOnly: true,
          mainUrl: '$testOrigin/appchat/',
          resolve: ({required granted}) async {},
        ),
      );
      await rig.pump(tester);
      await tester.tap(_key('ide_web_prompt_ok'));
      await rig.pump(tester);
      rig.view.add(const IdeWebCaptureChanged(active: true, any: true));
      await rig.pump(tester);
      final back = tester.getRect(_key('ide_web_back'));
      final chip = tester.getRect(_key('ide_web_mic_chip'));
      expect(chip.right, lessThanOrEqualTo(back.left));
      expect(chip.left, greaterThanOrEqualTo(0));
      expect(chip.center.dy, moreOrLessEquals(back.center.dy, epsilon: 1));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('màn trạng thái vẫn có thanh trên gọn 52 với nút đóng', (
    tester,
  ) async {
    for (final textScale in [1.0, 2.0]) {
      final rig = _Rig()
        ..repository.launchResult = Success(testBrowserLaunch());
      await rig.open(tester, textScale: textScale);
      expect(_key('ide_web_waiting'), findsOneWidget);
      expect(tester.getRect(find.byType(IdeWebTopBar)).height, 52);
      expect(_key('ide_web_close'), findsOneWidget);
      expect(_key('ide_web_back'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      rig.container.dispose();
      await rig.pump(tester);
    }
  });

  group('trạng thái', () {
    testWidgets('trình duyệt: chờ, callback về thì mở', (tester) async {
      final rig = _Rig()
        ..repository.launchResult = Success(testBrowserLaunch());
      await rig.open(tester);
      expect(_key('ide_web_waiting'), findsOneWidget);
      expect(rig.browser.opened.single.host, 'ide.example.net');
      expect(rig.browser.opened.single.queryParameters['flow'], 've');
      rig.inbox.deliver(callbackUri(state: 'la'));
      await rig.pump(tester);
      expect(_key('ide_web_waiting'), findsOneWidget);
      rig.inbox.deliver(callbackUri());
      rig.inbox.deliver(callbackUri());
      await rig.pump(tester);
      expect(_key('ide_web_view'), findsOneWidget);
      expect(rig.repository.completes, hasLength(1));
      expect(rig.views, hasLength(1));
    });

    testWidgets('trình duyệt: hoàn tất bị rút quyền (IDE_WEB_NOT_ALLOWED) khi '
        'chưa có trang thì vẫn XOÁ dữ liệu IDE', (tester) async {
      // Máy còn cookie của các lần mở IDE trước.
      final rig = _Rig()
        ..markers.value = IdeWebDataMarker.usedBy(testOwner.digest)
        ..repository.launchResult = Success(testBrowserLaunch())
        ..repository.completeResult = failResult(
          FailureKind.forbidden,
          code: 'IDE_WEB_NOT_ALLOWED',
        );
      await rig.open(tester);
      expect(_key('ide_web_waiting'), findsOneWidget);
      final before = rig.data.calls;
      rig.inbox.deliver(callbackUri());
      await rig.pump(tester);
      expect(_key('ide_web_not_allowed'), findsOneWidget);
      expect(rig.data.calls, before + 1);
      expect(rig.views, isEmpty);
    });

    testWidgets('trình duyệt: hoàn tất bị 403 không rõ mã thì KHÔNG xoá', (
      tester,
    ) async {
      final rig = _Rig()
        ..markers.value = IdeWebDataMarker.usedBy(testOwner.digest)
        ..repository.launchResult = Success(testBrowserLaunch())
        ..repository.completeResult = failResult(FailureKind.forbidden);
      await rig.open(tester);
      final before = rig.data.calls;
      rig.inbox.deliver(callbackUri());
      await rig.pump(tester);
      expect(rig.data.calls, before);
    });

    testWidgets('iOS: callback trả ngay; người dùng huỷ thì về màn trước', (
      tester,
    ) async {
      final rig = _Rig()
        ..repository.launchResult = Success(testBrowserLaunch())
        ..browser.result = IdeWebBrowserCallback(callbackUri());
      await rig.open(tester);
      expect(_key('ide_web_view'), findsOneWidget);
      await tester.tap(_key('ide_web_back'));
      await rig.pump(tester);
      expect(find.text('mở'), findsOneWidget);
      expect(rig.repository.cancelled, isEmpty, reason: 'trang được giữ');
      await tester.pumpWidget(const SizedBox());

      final cancelled = _Rig()
        ..repository.launchResult = Success(testBrowserLaunch())
        ..browser.result = const IdeWebBrowserCancelled();
      await cancelled.open(tester);
      expect(find.text('mở'), findsOneWidget);
      expect(find.byType(IdeWebScreen), findsNothing);
      expect(cancelled.repository.cancelled, ['launch-1']);
      expect(cancelled.views, isEmpty);
    });

    testWidgets('mở lạnh với callback có sẵn: hoàn tất, không mở lượt mới', (
      tester,
    ) async {
      final rig = _Rig()
        ..pending.value = PendingIdeWebLaunch(
          launchId: 'cu',
          state: testState,
          codeVerifier: 'v',
          scopeId: 'scope-1',
          userId: 'user-1',
          expiresAt: DateTime.now().add(const Duration(minutes: 5)),
        )
        ..inbox.deliver(callbackUri());
      await rig.open(tester);
      expect(_key('ide_web_view'), findsOneWidget);
      expect(rig.repository.launches, isEmpty);
      expect(rig.repository.completes.single['launch_id'], 'cu');
    });

    testWidgets('mở lạnh với callback lạ: mở lượt mới', (tester) async {
      final rig = _Rig()..inbox.deliver(callbackUri(state: 'la'));
      await rig.open(tester);
      expect(rig.repository.launches, hasLength(1));
      expect(_key('ide_web_view'), findsOneWidget);
    });

    testWidgets('chờ trình duyệt quá 10 phút: hết hạn, mở lại lượt mới', (
      tester,
    ) async {
      final rig = _Rig()
        ..repository.launchResult = Success(testBrowserLaunch());
      await rig.open(tester);
      await tester.pump(ideWebLaunchTtl);
      await rig.pump(tester);
      expect(_key('ide_web_expired'), findsOneWidget);
      expect(rig.repository.cancelled, ['launch-1']);
      await tester.tap(_key('ide_web_retry'));
      await rig.pump(tester);
      expect(rig.repository.launches, hasLength(2));
      await tester.tap(_key('ide_web_cancel'));
      await rig.pump(tester);
    });

    testWidgets('TC5: lỗi mạng, Thử lại mở lượt mới', (tester) async {
      final rig = _Rig()
        ..repository.launchResult = failResult(FailureKind.network);
      await rig.open(tester);
      expect(find.text('Chưa kết nối được VPSTTT IDE'), findsOneWidget);
      rig.repository.launchResult = Success(testDirectLaunch());
      await tester.tap(find.text('Thử lại'));
      await rig.pump(tester);
      expect(_key('ide_web_view'), findsOneWidget);
      expect(rig.repository.launches, hasLength(2));
      expect(
        rig.repository.launches.map((l) => l.codeChallenge).toSet(),
        hasLength(2),
      );
    });

    testWidgets('không tạo được WebView: báo chưa kết nối được', (
      tester,
    ) async {
      final rig = _Rig()..viewThrows = true;
      await rig.open(tester);
      expect(_key('ide_web_unavailable'), findsOneWidget);
    });

    testWidgets('thiếu cầu nối an toàn chỉ chặn khi máy chủ bật cầu nối', (
      tester,
    ) async {
      final rig = _Rig()..supported = false;
      await rig.open(tester);
      expect(_key('ide_web_too_old'), findsOneWidget);
      expect(rig.view.log, isNot(contains('open')));
      await tester.tap(_key('ide_web_close_action'));
      await rig.pump(tester);
      rig.repository.launchResult = Success(
        testDirectLaunch(entry: testEntry(bridge: false)),
      );
      await tester.tap(find.text('mở'));
      await rig.pump(tester);
      expect(_key('ide_web_view'), findsOneWidget);
    });

    testWidgets('chưa xoá được dữ liệu người trước: không tạo WebView', (
      tester,
    ) async {
      final rig = _Rig()
        ..markers.value = IdeWebDataMarker.usedBy(otherOwner.digest)
        ..data.error = StateError('native');
      await rig.open(tester);
      expect(_key('ide_web_unavailable'), findsOneWidget);
      expect(rig.views, isEmpty);
    });

    testWidgets('màn tự kiểm quyền: tắt thì không gọi máy chủ', (tester) async {
      final rig = _Rig()..container.read(_enabled.notifier).state = false;
      await rig.open(tester);
      expect(_key('ide_web_disabled'), findsOneWidget);
      expect(rig.repository.launches, isEmpty);
    });

    testWidgets('huỷ lúc đang tải: về màn trước, lượt về muộn bị bỏ', (
      tester,
    ) async {
      final rig = _Rig()..repository.launchGate = Completer<void>();
      await rig.open(tester);
      expect(_key('ide_web_loading'), findsOneWidget);
      await tester.tap(_key('ide_web_cancel'));
      await rig.pump(tester);
      rig.repository.launchGate!.complete();
      await rig.pump(tester);
      expect(find.byType(IdeWebScreen), findsNothing);
      expect(rig.views, isEmpty);
      expect(rig.repository.cancelled, ['l']);
    });
  });

  group('khi đang mở', () {
    testWidgets('401 / 403 / 410 ở cổng: mở lượt mới một lần, KHÔNG xoá '
        'cookie (phiên IDE và khoá Face ID còn nguyên)', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      final first = rig.view;
      first.add(const IdeWebPageFailed(IdeWebFailureKind.expired));
      await rig.pump(tester);
      expect(first.log.last, 'dispose');
      expect(rig.views, hasLength(2));
      expect(_key('ide_web_view'), findsOneWidget);
      expect(rig.data.calls, _Rig.firstOpenClears);
    });

    testWidgets('cổng hết hạn lại ngay sau khi mở lượt mới: hiện Hết hạn, vẫn '
        'không xoá cookie', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.view.add(const IdeWebPageFailed(IdeWebFailureKind.expired));
      await rig.pump(tester);
      expect(rig.views, hasLength(2));
      rig.view.add(const IdeWebPageFailed(IdeWebFailureKind.expired));
      await rig.pump(tester);
      expect(rig.views, hasLength(2));
      expect(_key('ide_web_expired'), findsOneWidget);
      expect(rig.view.log.last, 'dispose');
      expect(rig.data.calls, _Rig.firstOpenClears);
    });

    testWidgets('bị rút quyền lúc đang mở: cổng báo lỗi, mở lại bị '
        'IDE_WEB_NOT_ALLOWED thì XOÁ cookie', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.repository.launchResult = failResult(
        FailureKind.forbidden,
        code: 'IDE_WEB_NOT_ALLOWED',
      );
      rig.view.add(const IdeWebPageFailed(IdeWebFailureKind.expired));
      await rig.pump(tester);
      expect(_key('ide_web_not_allowed'), findsOneWidget);
      expect(rig.views, hasLength(1));
      expect(rig.data.calls, _Rig.firstOpenClears + 1);
    });

    testWidgets('mở lại bị lỗi tạm (503): không xoá cookie', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.repository.launchResult = failResult(FailureKind.server);
      rig.view.add(const IdeWebPageFailed(IdeWebFailureKind.expired));
      await rig.pump(tester);
      expect(_key('ide_web_unavailable'), findsOneWidget);
      expect(rig.data.calls, _Rig.firstOpenClears);
    });

    testWidgets('chưa từng mở IDE mà bị IDE_WEB_NOT_ALLOWED: không chạm '
        'WebView', (tester) async {
      final rig = _Rig();
      rig.repository.launchResult = failResult(
        FailureKind.forbidden,
        code: 'IDE_WEB_NOT_ALLOWED',
      );
      await rig.open(tester);
      expect(_key('ide_web_not_allowed'), findsOneWidget);
      expect(rig.data.calls, 0);
    });

    testWidgets('mất mạng: chỉ ngắt người xem, giữ dữ liệu', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.view.add(const IdeWebPageFailed(IdeWebFailureKind.unavailable));
      await rig.pump(tester);
      expect(_key('ide_web_unavailable'), findsOneWidget);
      expect(rig.data.calls, _Rig.firstOpenClears);
      expect(rig.repository.ended, 0);
    });

    testWidgets(
      'tiến trình WebView chết khi đang xem: tự mở lại, giữ dữ liệu',
      (tester) async {
        final rig = _Rig();
        await rig.open(tester);
        final first = rig.view;
        first.add(const IdeWebRenderGone());
        await rig.pump(tester);
        expect(first.log.last, 'dispose');
        expect(rig.views, hasLength(2));
        expect(_key('ide_web_view'), findsOneWidget);
        expect(
          rig.data.calls,
          _Rig.firstOpenClears,
          reason: 'không xoá cookie / bộ nhớ trang: phiên IDE còn nguyên',
        );
      },
    );

    testWidgets(
      'trang chết lại ngay sau khi tự mở lại: thôi tự mở, hiện Thử lại',
      (tester) async {
        final rig = _Rig();
        await rig.open(tester);
        rig.view.add(const IdeWebRenderGone());
        await rig.pump(tester);
        expect(rig.views, hasLength(2));
        rig.view.add(const IdeWebRenderGone());
        await rig.pump(tester);
        expect(rig.views, hasLength(2));
        expect(_key('ide_web_unavailable'), findsOneWidget);
        expect(rig.data.calls, _Rig.firstOpenClears);
        await tester.tap(_key('ide_web_retry'));
        await rig.pump(tester);
        expect(rig.views, hasLength(3));
        expect(_key('ide_web_view'), findsOneWidget);
      },
    );

    testWidgets('trang chết lúc app nằm nền: quay lại app thì tự mở lại', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      rig.view.add(const IdeWebRenderGone());
      await rig.pump(tester);
      expect(rig.views, hasLength(1), reason: 'không mở trang khi app ở nền');
      // Ở nền Flutter không vẽ khung mới: kiểm trang cũ đã đóng.
      expect(rig.views.single.log.last, 'dispose');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 2));
      await rig.pump(tester);
      expect(rig.views, hasLength(2));
      expect(_key('ide_web_view'), findsOneWidget);
      expect(rig.data.calls, _Rig.firstOpenClears);
    });

    testWidgets(
      'trang chết lúc ở nền, quay lại gặp khoá app: mở khoá xong mới mở',
      (tester) async {
        final rig = _Rig();
        await rig.open(tester);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        rig.view.add(const IdeWebRenderGone());
        await rig.pump(tester);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        // Khoá app bật ở khung vẽ sau lượt báo quay lại (như AppLockGate).
        rig.locked.value = true;
        // Máy thật vẽ khung kế tiếp (~16 ms) trước hạn tự mở lại.
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await rig.pump(tester);
        expect(rig.views, hasLength(1), reason: 'không mở trang dưới lớp khoá');
        rig.locked.value = false;
        await tester.pump(const Duration(seconds: 2));
        await rig.pump(tester);
        expect(rig.views, hasLength(2));
        expect(_key('ide_web_view'), findsOneWidget);
        expect(rig.data.calls, _Rig.firstOpenClears);
      },
    );

    testWidgets('trang chết lúc app nằm nền rồi đăng xuất: không tự mở lại', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      rig.view.add(const IdeWebRenderGone());
      await rig.pump(tester);
      unawaited(rig.cleaner.clearAll());
      await rig.pump(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 2));
      await rig.pump(tester);
      expect(rig.views, hasLength(1));
      expect(_key('ide_web_view'), findsNothing);
    });

    testWidgets('tắt khẩn (hoặc máy chủ chat báo nhầm chốc lát): đóng trang, '
        'KHÔNG xoá cookie', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.container.read(_enabled.notifier).state = false;
      await rig.pump(tester);
      expect(_key('ide_web_disabled'), findsOneWidget);
      expect(rig.view.log.last, 'dispose');
      expect(rig.data.calls, _Rig.firstOpenClears);
    });

    testWidgets('TC4: phiên chat kết thúc: màn đóng rồi mới xoá dữ liệu', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      unawaited(rig.cleaner.clearAll());
      await rig.pump(tester);
      expect(find.byType(IdeWebScreen), findsNothing);
      expect(rig.view.log.last, 'dispose');
      expect(rig.data.calls, _Rig.firstOpenClears + 1);
      expect(rig.view.emitted, contains('session.closing'));
    });

    testWidgets('token mất: màn đóng', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.container.read(_token.notifier).state = null;
      // Buộc Riverpod tính lại ngay (bộ lập lịch không chạy trong FakeAsync).
      expect(rig.container.read(authAccessTokenProvider).isLoading, isTrue);
      await rig.pump(tester);
      expect(find.byType(IdeWebScreen), findsNothing);
    });

    Future<void> leave(_Rig rig, WidgetTester tester) async {
      await tester.tap(_key('ide_web_back'));
      await rig.pump(tester);
      expect(find.byType(IdeWebScreen), findsNothing);
    }

    testWidgets('quay lại app: trang IDE được giữ, vào lại không mở lượt mới', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      final first = rig.view;
      await leave(rig, tester);
      expect(rig.repository.ended, 0);
      expect(rig.repository.cancelled, isEmpty);
      expect(rig.files.disposed, 0);
      expect(first.log, isNot(contains('dispose')));
      expect(first.log, isNot(contains('blank')));
      await tester.tap(find.text('mở'));
      await rig.pump(tester);
      expect(_key('ide_web_view'), findsOneWidget);
      expect(rig.views, [first]);
      expect(rig.repository.launches, hasLength(1));
      expect(first.log.where((e) => e == 'open'), hasLength(1));
      expect(rig.data.calls, _Rig.firstOpenClears);
      // Vào lại rồi quay lại lần nữa vẫn giữ.
      await leave(rig, tester);
      expect(first.log, isNot(contains('dispose')));
    });

    testWidgets(
      'rời màn: trang nhận "xuống nền", âm thanh dừng; vào lại thì "lên"',
      (tester) async {
        final rig = _Rig();
        await rig.open(tester);
        await leave(rig, tester);
        expect(rig.view.log, contains('pauseMedia'));
        expect(rig.view.emitted, ['app.background']);
        await tester.tap(find.text('mở'));
        await rig.pump(tester);
        expect(rig.view.emitted, ['app.background', 'app.foreground']);
      },
    );

    testWidgets('bấm quay lại hai lần liên tiếp chỉ đóng màn IDE', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      await tester.tap(_key('ide_web_back'));
      await tester.tap(_key('ide_web_back'), warnIfMissed: false);
      await rig.pump(tester);
      expect(find.byType(IdeWebScreen), findsNothing);
      expect(find.text('mở'), findsOneWidget);
      expect(rig.view.log, isNot(contains('dispose')));
    });

    testWidgets('bàn phím mở: ẩn nút quay lại, Back vẫn về app', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await rig.pump(tester);
      expect(_key('ide_web_back'), findsNothing);
      await tester.binding.handlePopRoute();
      await rig.pump(tester);
      expect(find.byType(IdeWebScreen), findsNothing);
      expect(rig.view.log, isNot(contains('dispose')));
    });

    testWidgets('màn đang mở che trang tới khi trang tải xong rồi mờ đi', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final rig = _Rig()..autoShow = false;
      await rig.open(tester);
      // Trang đã gắn (đang tải) nhưng còn bị che, chưa có nút nổi.
      expect(_key('ide_web_view'), findsOneWidget);
      expect(_key('ide_web_loading'), findsOneWidget);
      expect(_key('ide_web_back'), findsNothing);
      // Chờ các dòng lệnh gõ xong tới bước tải trang.
      await tester.pump(const Duration(seconds: 2));
      expect(
        find.bySemanticsLabel('Đang tải không gian làm việc…'),
        findsOneWidget,
      );
      expect(_key('ide_web_loading_progress'), findsOneWidget);
      rig.view.add(const IdeWebPageProgress(60));
      await rig.pump(tester);
      expect(find.text('60%'), findsOneWidget);
      // Tiến độ không lùi khi trang chuyển mã nhường chỗ cho trang thật.
      rig.view.add(const IdeWebPageProgress(10));
      await rig.pump(tester);
      expect(find.text('60%'), findsOneWidget);
      semantics.dispose();
      rig.view.add(const IdeWebPageShown());
      await rig.pump(tester);
      expect(_key('ide_web_loading'), findsNothing);
      expect(_key('ide_web_back'), findsOneWidget);
      expect(find.text('VPSTTT IDE'), findsNothing);
    });

    testWidgets('trang không báo tải xong: quá hạn vẫn bỏ màn đang mở', (
      tester,
    ) async {
      final rig = _Rig()..autoShow = false;
      await rig.open(tester);
      expect(_key('ide_web_loading'), findsOneWidget);
      await tester.pump(ideWebRevealTimeout);
      await rig.pump(tester);
      expect(_key('ide_web_loading'), findsNothing);
      expect(_key('ide_web_back'), findsOneWidget);
    });

    testWidgets('huỷ lúc trang đang tải: về màn trước', (tester) async {
      final rig = _Rig()..autoShow = false;
      await rig.open(tester);
      await tester.tap(_key('ide_web_cancel'));
      await rig.pump(tester);
      expect(find.byType(IdeWebScreen), findsNothing);
      // Trang được giữ chạy ngầm (vào lại nhanh) nên hẹn giờ bỏ màn chờ vẫn
      // chạy: cho nó hết hạn, không để test kết thúc khi còn hẹn giờ.
      await tester.pump(ideWebRevealTimeout);
    });

    testWidgets('giảm chuyển động: màn đang mở đứng yên, vẫn bỏ được', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final rig = _Rig()..autoShow = false;
      await rig.open(tester);
      expect(_key('ide_web_loading'), findsOneWidget);
      // Không còn khung hình nào chờ vẽ: chữ không gõ dần, vòng chờ đứng.
      expect(tester.binding.hasScheduledFrame, isFalse);
      rig.view.add(const IdeWebPageShown());
      await tester.pump();
      expect(_key('ide_web_loading'), findsNothing);
    });

    testWidgets('màn đang mở: kết nối xong mới có dấu xong và thời gian', (
      tester,
    ) async {
      Widget host(int? percent) => MaterialApp(
        theme: WebTuiTheme.light(),
        home: IdeWebEnteringView(onCancel: () {}, percent: percent),
      );
      await tester.pumpWidget(host(null));
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      // Chữ đã gõ hết nhưng máy chủ chưa trả lời: vẫn chờ, chưa báo xong.
      await tester.pump(const Duration(seconds: 2));
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      expect(find.textContaining('giây'), findsNothing);
      await tester.pumpWidget(host(0));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.textContaining('giây'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      // Các ô của thanh tiến độ có chiều cao thật (ô rỗng dễ bị cao 0).
      final cell = find.descendant(
        of: _key('ide_web_loading_progress'),
        matching: find.byType(DecoratedBox),
      );
      expect(tester.getSize(cell.first).height, 10);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('đang giữ ngầm mà tính năng bị tắt: đóng trang, giữ cookie', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      await leave(rig, tester);
      rig.container.read(_enabled.notifier).state = false;
      await rig.pump(tester);
      expect(rig.view.log.last, 'dispose');
      expect(rig.data.calls, _Rig.firstOpenClears);
      await tester.tap(find.text('mở'));
      await rig.pump(tester);
      expect(_key('ide_web_disabled'), findsOneWidget);
      expect(rig.views, hasLength(1));
    });

    testWidgets('đang giữ ngầm mà mất token: đóng trang', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      await leave(rig, tester);
      rig.container.read(_token.notifier).state = null;
      expect(rig.container.read(authAccessTokenProvider).isLoading, isTrue);
      await rig.pump(tester);
      expect(rig.view.log.last, 'dispose');
    });

    testWidgets('đang giữ ngầm mà phiên chat kết thúc: đóng rồi mới xoá', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      await leave(rig, tester);
      final gate = rig.view.disposeGate = Completer<void>();
      unawaited(rig.cleaner.clearAll());
      await rig.pump(tester);
      expect(rig.data.calls, _Rig.firstOpenClears, reason: 'trang chưa ngừng');
      gate.complete();
      await rig.pump(tester);
      expect(rig.view.log.last, 'dispose');
      expect(rig.data.calls, _Rig.firstOpenClears + 1);
      expect(rig.view.emitted, contains('session.closing'));
    });

    testWidgets('đang giữ ngầm mà trang chết: lần sau mở lượt mới', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      final first = rig.view;
      await leave(rig, tester);
      first.add(const IdeWebRenderGone());
      await rig.pump(tester);
      expect(first.log.last, 'dispose');
      expect(rig.data.calls, _Rig.firstOpenClears, reason: 'giữ dữ liệu');
      await tester.tap(find.text('mở'));
      await rig.pump(tester);
      expect(_key('ide_web_view'), findsOneWidget);
      expect(rig.views, hasLength(2));
      expect(rig.repository.launches, hasLength(2));
    });

    testWidgets(
      'đang giữ ngầm: trang không hỏi, không mở liên kết, không đóng',
      (tester) async {
        final rig = _Rig();
        await rig.open(tester);
        await leave(rig, tester);
        rig.view.add(IdeWebExternalLink(Uri.parse('https://example.com')));
        rig.view.add(
          IdeWebPermissionAsked(
            microphoneOnly: true,
            mainUrl: '$testOrigin/appchat/',
            resolve: ({required granted}) async {},
          ),
        );
        rig.view.add(
          const IdeWebBridgeMessage(
            replyId: 'n-1',
            json: '{"v":1,"id":"p-1","method":"app.close"}',
            isMainFrame: true,
            origin: testOrigin,
          ),
        );
        await rig.pump(tester);
        expect(find.byType(IdeWebPromptSheet), findsNothing);
        expect(rig.launcher.opened, isEmpty);
        expect(rig.mic.asked, 0);
        final (_, payload) = rig.view.replies.single;
        expect(payload['ok'], isFalse);
        expect(rig.view.log, isNot(contains('dispose')));
        expect(find.text('mở'), findsOneWidget);
      },
    );

    testWidgets('nút Quay lại: lùi trong IDE trước, hết thì đóng', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.view.canGoBack = true;
      await tester.binding.handlePopRoute();
      await rig.pump(tester);
      expect(_key('ide_web_view'), findsOneWidget);
      rig.view.canGoBack = false;
      await tester.binding.handlePopRoute();
      await rig.pump(tester);
      expect(find.byType(IdeWebScreen), findsNothing);
    });

    testWidgets('cầu nối: trả đúng replyId và id của trang', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.view.add(
        const IdeWebBridgeMessage(
          replyId: 'n-1',
          json: '{"v":1,"id":"p-1","method":"app.info"}',
          isMainFrame: true,
          origin: testOrigin,
        ),
      );
      await rig.pump(tester);
      final (replyId, payload) = rig.view.replies.single;
      expect(replyId, 'n-1');
      expect(payload['id'], 'p-1');
      expect(payload['ok'], isTrue);
    });

    testWidgets('đổi trang khi đang hỏi: hộp tự đóng, trang nhận cancelled', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.view.add(
        const IdeWebBridgeMessage(
          replyId: 'n-1',
          json:
              '{"v":1,"id":"p-1","method":"device.create","params":{"purpose":"possession","challenge":"$testChallenge"}}',
          isMainFrame: true,
          origin: testOrigin,
        ),
      );
      await rig.pump(tester);
      expect(find.byType(IdeWebPromptSheet), findsOneWidget);
      rig.view.add(const IdeWebPageStarted());
      await rig.pump(tester);
      expect(find.byType(IdeWebPromptSheet), findsNothing);
      expect((rig.view.replies.single.$2['error'] as Map)['code'], 'cancelled');
      expect(rig.chip.keys, isEmpty);
    });

    testWidgets('liên kết ngoài luôn hỏi trước', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      final uri = Uri.parse('https://example.com/x');
      rig.view.add(IdeWebExternalLink(uri));
      rig.view.add(IdeWebExternalLink(uri));
      await rig.pump(tester);
      expect(find.text('example.com'), findsOneWidget);
      await tester.tap(_key('ide_web_prompt_cancel'));
      await rig.pump(tester);
      expect(rig.launcher.opened, isEmpty);
      rig.view.add(IdeWebExternalLink(uri));
      await rig.pump(tester);
      await tester.tap(_key('ide_web_prompt_ok'));
      await rig.pump(tester);
      expect(rig.launcher.opened, ['$uri']);
    });

    Future<bool> grantMic(_Rig rig, WidgetTester tester) async {
      bool? granted;
      rig.view.add(
        IdeWebPermissionAsked(
          microphoneOnly: true,
          mainUrl: '$testOrigin/appchat/',
          resolve: ({required granted}) async {},
        ),
      );
      await rig.pump(tester);
      await tester.tap(_key('ide_web_prompt_ok'));
      await rig.pump(tester);
      rig.view.add(
        IdeWebPermissionAsked(
          microphoneOnly: true,
          mainUrl: '$testOrigin/appchat/',
          resolve: ({required bool granted}) async {},
        ),
      );
      await rig.pump(tester);
      granted = rig.mic.asked >= 2;
      rig.view.add(const IdeWebCaptureChanged(active: true, any: true));
      await rig.pump(tester);
      return granted;
    }

    testWidgets('TC8: mic hỏi một lần, có chỉ báo, dừng khi xuống nền', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      expect(await grantMic(rig, tester), isTrue);
      expect(_key('ide_web_mic_chip'), findsOneWidget);
      // `inactive` (hộp Face ID, thanh thông báo) không dừng.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await rig.pump(tester);
      expect(rig.view.log, isNot(contains('stopCapture')));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(rig.view.log, contains('stopCapture'));
      expect(rig.view.emitted, ['app.background']);
      rig.view.add(const IdeWebCaptureChanged(active: false, any: false));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 2));
      await rig.pump(tester);
      expect(rig.view.emitted, ['app.background', 'app.foreground']);
      expect(_key('ide_web_mic_chip'), findsNothing);
    });

    testWidgets(
      'trang trống không tải lại được khi quay lại: mở lượt mới, giữ dữ liệu',
      (tester) async {
        final rig = _Rig();
        await rig.open(tester);
        expect(await grantMic(rig, tester), isTrue);
        final first = rig.view;
        // Trang không chịu dừng thu: xuống nền thì bị tải trang trống.
        first.capture = true;
        first.reloadError = StateError('webview hỏng');
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump(const Duration(seconds: 2));
        expect(first.log, contains('blank'));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump(const Duration(seconds: 2));
        await rig.pump(tester);
        expect(first.log, containsAll(['home', 'dispose']));
        expect(rig.views, hasLength(2));
        expect(_key('ide_web_view'), findsOneWidget);
        expect(
          rig.data.calls,
          _Rig.firstOpenClears,
          reason: 'không coi là hết phiên: không xoá cookie / bộ nhớ trang',
        );
      },
    );

    testWidgets('mic dừng khi có cuộc gọi, âm thanh trong trang dừng', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      await grantMic(rig, tester);
      rig.container.read(activeCallTrackerProvider.notifier).begin('c');
      await rig.pump(tester);
      expect(rig.view.log, containsAll(['stopCapture', 'pauseMedia']));
      rig.view.add(const IdeWebCaptureChanged(active: false, any: false));
      await tester.pump(const Duration(seconds: 2));
      var granted = true;
      rig.view.add(
        IdeWebPermissionAsked(
          microphoneOnly: true,
          mainUrl: '$testOrigin/appchat/',
          resolve: ({required bool granted}) async {},
        ),
      );
      await rig.pump(tester);
      granted = rig.mic.asked > 2;
      expect(granted, isFalse);
    });

    testWidgets('chặn chụp / quay khi màn IDE đang hiện, thôi khi rời màn', (
      tester,
    ) async {
      BackgroundPrivacyController.resetSecureHolds();
      addTearDown(BackgroundPrivacyController.resetSecureHolds);
      final rig = _Rig();
      await rig.open(tester);
      expect(BackgroundPrivacyController.secureHolds, 1);
      unawaited(
        Navigator.of(
          tester.element(find.byType(IdeWebScreen)),
        ).push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
      );
      await rig.pump(tester);
      expect(BackgroundPrivacyController.secureHolds, 0);
      Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
      await rig.pump(tester);
      expect(BackgroundPrivacyController.secureHolds, 1);
      await tester.pumpWidget(const SizedBox());
      rig.container.dispose();
      await rig.pump(tester);
      expect(BackgroundPrivacyController.secureHolds, 0);
    });

    testWidgets('mic dừng khi màn khác che và khi rời màn', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      await grantMic(rig, tester);
      unawaited(
        Navigator.of(
          tester.element(find.byType(IdeWebScreen)),
        ).push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
      );
      await rig.pump(tester);
      expect(rig.view.log, contains('stopCapture'));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('quay lại app khi đang thu: mic dừng, trang vẫn giữ', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      await grantMic(rig, tester);
      expect(_key('ide_web_back'), findsOneWidget);
      expect(find.byType(IdeWebMicChip), findsOneWidget);
      await tester.tap(_key('ide_web_back'));
      await rig.pump(tester);
      expect(rig.view.log, contains('stopCapture'));
      expect(rig.view.log, isNot(contains('dispose')));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('màn khác đè lên cả hộp hỏi: coi là rời màn, dừng mic', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      await grantMic(rig, tester);
      rig.view.add(IdeWebExternalLink(Uri.parse('https://example.com')));
      await rig.pump(tester);
      expect(find.byType(IdeWebPromptSheet), findsOneWidget);
      expect(rig.view.log, isNot(contains('stopCapture')));
      unawaited(
        Navigator.of(
          tester.element(find.byType(IdeWebScreen)),
        ).push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
      );
      await rig.pump(tester);
      expect(rig.view.log, contains('stopCapture'));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('liên kết ngoài hỏi có hạn', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      for (var i = 0; i < 5; i++) {
        rig.view.add(IdeWebExternalLink(Uri.parse('https://example.com')));
        await rig.pump(tester);
        await tester.tap(_key('ide_web_prompt_cancel'));
        await rig.pump(tester);
      }
      rig.view.add(IdeWebExternalLink(Uri.parse('https://example.com')));
      await rig.pump(tester);
      expect(find.byType(IdeWebPromptSheet), findsNothing);
      expect(rig.launcher.opened, isEmpty);
    });

    final authUrl = Uri.parse('$testAuthOrigin/appchat/auth/?flow=pin');
    final downloadUrl = Uri.parse('$testAuthOrigin/appchat/download/ve');

    testWidgets('lượt webview giữ lượt chờ để nâng quyền', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      expect(rig.pending.value?.launchId, 'l');
      expect(rig.pending.value?.elevation, isTrue);
      // Quay lại app: trang còn giữ nên lượt chờ cũng giữ, không huỷ ở máy chủ.
      await tester.tap(_key('ide_web_back'));
      await rig.pump(tester);
      expect(rig.repository.cancelled, isEmpty);
      expect(rig.pending.value?.elevation, isTrue);
    });

    testWidgets('PIN (iOS): mở trình duyệt không hỏi, callback thì nạp lại', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      final first = rig.view;
      rig.browser.result = IdeWebBrowserCallback(callbackUri());
      rig.view.add(IdeWebAuthLink(authUrl));
      await rig.pump(tester);
      expect(find.byType(IdeWebPromptSheet), findsNothing);
      expect(rig.browser.opened, [authUrl]);
      expect(rig.repository.completes.single['launch_id'], 'l');
      expect(rig.repository.completes.single['state'], testState);
      expect(rig.views, hasLength(2));
      expect(first.log.last, 'dispose');
      expect(rig.view.log, contains('open'));
      expect(_key('ide_web_view'), findsOneWidget);
      expect(rig.repository.launches, hasLength(1));
      expect(rig.repository.cancelled, isEmpty);
    });

    testWidgets('PIN (Android): mở trình duyệt, callback về qua deep link', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.view.add(IdeWebAuthLink(authUrl));
      await rig.pump(tester);
      expect(rig.browser.opened, [authUrl]);
      // Vẫn giữ màn nhúng, không chuyển sang màn chờ trình duyệt.
      expect(_key('ide_web_view'), findsOneWidget);
      expect(_key('ide_web_waiting'), findsNothing);
      // Trình duyệt còn mở: yêu cầu thứ hai không mở thêm.
      rig.view.add(IdeWebAuthLink(authUrl));
      await rig.pump(tester);
      expect(rig.browser.opened, hasLength(1));
      rig.inbox.deliver(callbackUri());
      await rig.pump(tester);
      expect(rig.repository.completes, hasLength(1));
      expect(rig.views, hasLength(2));
      expect(_key('ide_web_view'), findsOneWidget);
    });

    testWidgets(
      'PIN xong lúc trang đang giữ ngầm: app mở màn, màn nhận kết quả',
      (tester) async {
        final rig = _Rig();
        await rig.open(tester);
        final first = rig.view;
        rig.view.add(IdeWebAuthLink(authUrl));
        await rig.pump(tester);
        await tester.tap(_key('ide_web_back'));
        await rig.pump(tester);
        // Trang giữ không nhận thay: hộp báo app phải mở màn IDE.
        expect(rig.inbox.deliver(callbackUri()), isTrue);
        await rig.pump(tester);
        expect(rig.repository.completes, isEmpty);
        expect(first.log, isNot(contains('dispose')));
        await tester.tap(find.text('mở'));
        await rig.pump(tester);
        expect(rig.repository.completes.single['launch_id'], 'l');
        expect(rig.views, hasLength(2));
        expect(first.log.last, 'dispose');
        expect(_key('ide_web_view'), findsOneWidget);
        // Màn đang hiện thì nhận lại như thường.
        expect(rig.inbox.deliver(callbackUri()), isFalse);
      },
    );

    for (final result in const <IdeWebBrowserResult>[
      IdeWebBrowserCancelled(),
      IdeWebBrowserFailed(),
    ]) {
      testWidgets(
        'trình duyệt ${result.runtimeType}: giữ nguyên trang, không huỷ lượt',
        (tester) async {
          final rig = _Rig();
          await rig.open(tester);
          rig.browser.result = result;
          rig.view.add(IdeWebAuthLink(authUrl));
          await rig.pump(tester);
          expect(rig.browser.opened, [authUrl]);
          expect(_key('ide_web_view'), findsOneWidget);
          expect(rig.views, hasLength(1));
          expect(rig.view.log, isNot(contains('dispose')));
          expect(rig.repository.cancelled, isEmpty);
          expect(rig.repository.completes, isEmpty);
          expect(rig.pending.value?.launchId, 'l');
          // Mở lại được ngay (chỉ đặt PIN, không có callback).
          rig.view.add(IdeWebAuthLink(authUrl));
          await rig.pump(tester);
          expect(rig.browser.opened, hasLength(2));
        },
      );
    }

    testWidgets(
      'Android: người dùng đóng trình duyệt quay về thì mở lại được',
      (tester) async {
        final rig = _Rig();
        await rig.open(tester);
        rig.view.add(IdeWebAuthLink(authUrl));
        await rig.pump(tester);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await rig.pump(tester);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await rig.pump(tester);
        expect(_key('ide_web_view'), findsOneWidget);
        rig.view.add(IdeWebAuthLink(authUrl));
        await rig.pump(tester);
        expect(rig.browser.opened, hasLength(2));
        await tester.pump(const Duration(minutes: 3));
      },
    );

    testWidgets('hai yêu cầu liền nhau chỉ mở một trình duyệt', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.browser.gate = Completer<IdeWebBrowserResult>();
      rig.view.add(IdeWebAuthLink(authUrl));
      rig.view.add(IdeWebAuthLink(authUrl));
      await rig.pump(tester);
      expect(rig.browser.opened, hasLength(1));
      rig.browser.gate!.complete(const IdeWebBrowserCancelled());
      await rig.pump(tester);
      expect(_key('ide_web_view'), findsOneWidget);
    });

    testWidgets('nâng quyền lỗi ở máy chủ: đóng trang cũ, báo lỗi', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.repository.completeResult = failResult(FailureKind.network);
      rig.browser.result = IdeWebBrowserCallback(callbackUri());
      rig.view.add(IdeWebAuthLink(authUrl));
      await rig.pump(tester);
      expect(_key('ide_web_unavailable'), findsOneWidget);
      expect(rig.view.log.last, 'dispose');
    });

    testWidgets('nâng quyền bị 403 không rõ mã: đóng trang, KHÔNG xoá cookie', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.repository.completeResult = failResult(FailureKind.forbidden);
      rig.browser.result = IdeWebBrowserCallback(callbackUri());
      rig.view.add(IdeWebAuthLink(authUrl));
      await rig.pump(tester);
      expect(rig.view.log.last, 'dispose');
      expect(rig.data.calls, _Rig.firstOpenClears);
    });

    testWidgets('nâng quyền bị thu hồi quyền IDE (IDE_WEB_NOT_ALLOWED): xoá '
        'cookie', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.repository.completeResult = failResult(
        FailureKind.forbidden,
        code: 'IDE_WEB_NOT_ALLOWED',
      );
      rig.browser.result = IdeWebBrowserCallback(callbackUri());
      rig.view.add(IdeWebAuthLink(authUrl));
      await rig.pump(tester);
      expect(_key('ide_web_not_allowed'), findsOneWidget);
      expect(rig.data.calls, _Rig.firstOpenClears + 1);
    });

    testWidgets('trang đăng nhập có hạn riêng, không ăn vào hạn hộp hỏi', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.browser.result = const IdeWebBrowserCancelled();
      for (var i = 0; i < 6; i++) {
        rig.view.add(IdeWebAuthLink(authUrl));
        await rig.pump(tester);
      }
      expect(rig.browser.opened, hasLength(5));
      for (var i = 0; i < 12; i++) {
        rig.view.add(IdeWebDownloadLink(downloadUrl));
        await rig.pump(tester);
      }
      expect(rig.launcher.opened, hasLength(10));
      expect(find.byType(IdeWebPromptSheet), findsNothing);
      // Hộp hỏi liên kết ngoài vẫn còn đủ hạn.
      rig.view.add(IdeWebExternalLink(Uri.parse('https://example.com')));
      await rig.pump(tester);
      expect(find.byType(IdeWebPromptSheet), findsOneWidget);
      await tester.tap(_key('ide_web_prompt_cancel'));
      await rig.pump(tester);
    });

    testWidgets('tải tệp bằng vé: mở trình duyệt, không hỏi', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.view.add(IdeWebDownloadLink(downloadUrl));
      await rig.pump(tester);
      expect(find.byType(IdeWebPromptSheet), findsNothing);
      expect(rig.launcher.opened, ['$downloadUrl']);
      expect(rig.browser.opened, isEmpty);
      expect(_key('ide_web_view'), findsOneWidget);
    });

    testWidgets('khoá app: không mở trang đăng nhập / tải tệp', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.locked.value = true;
      await rig.pump(tester);
      rig.view.add(IdeWebAuthLink(authUrl));
      rig.view.add(IdeWebDownloadLink(downloadUrl));
      await rig.pump(tester);
      expect(rig.browser.opened, isEmpty);
      expect(rig.launcher.opened, isEmpty);
    });

    testWidgets('màn khác đang đè lên: không đóng nhầm màn đó', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      final navigator = Navigator.of(tester.element(find.byType(IdeWebScreen)));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('màn cuộc gọi')),
          ),
        ),
      );
      await rig.pump(tester);
      // Trang không được đóng thay người dùng khi đang bị che.
      rig.view.add(
        const IdeWebBridgeMessage(
          replyId: 'r',
          json: '{"v":1,"id":"a","method":"app.close"}',
          isMainFrame: true,
          origin: testOrigin,
        ),
      );
      await rig.pump(tester);
      expect(
        (rig.view.replies.single.$2['error'] as Map<String, dynamic>)['code'],
        'cancelled',
      );
      expect(find.text('màn cuộc gọi'), findsOneWidget);
      // Phiên chat kết thúc: trang đóng ngay, màn IDE đợi tới lượt rồi tự rời.
      unawaited(rig.cleaner.clearAll());
      await rig.pump(tester);
      expect(rig.view.log, contains('dispose'));
      expect(find.text('màn cuộc gọi'), findsOneWidget);
      navigator.pop();
      await rig.pump(tester);
      expect(find.byType(IdeWebScreen), findsNothing);
      expect(find.text('mở'), findsOneWidget);
    });

    testWidgets('đang đóng dở mà đăng xuất: xoá dữ liệu sau khi trang ngừng', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      final calls = rig.data.calls;
      rig.view.disposeGate = Completer<void>();
      // Trang chết lúc đang giữ ngầm: phiên đang đóng dở thì đăng xuất.
      await tester.tap(_key('ide_web_back'));
      await rig.pump(tester);
      rig.view.add(const IdeWebRenderGone());
      await rig.pump(tester);
      unawaited(rig.cleaner.clearAll());
      await rig.pump(tester);
      expect(rig.data.calls, calls);
      rig.view.disposeGate!.complete();
      await rig.pump(tester);
      expect(rig.data.calls, calls + 1);
    });

    testWidgets('khoá app: gỡ khung native, dừng mic, đóng hộp hỏi', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      await grantMic(rig, tester);
      rig.view.add(IdeWebExternalLink(Uri.parse('https://example.com')));
      await rig.pump(tester);
      expect(find.byType(IdeWebPromptSheet), findsOneWidget);
      rig.locked.value = true;
      await rig.pump(tester);
      expect(_key('ide_web_view'), findsNothing);
      expect(find.byType(IdeWebPromptSheet), findsNothing);
      expect(rig.view.log, contains('stopCapture'));
      expect(rig.view.log, isNot(contains('dispose')));
      rig.view.add(const IdeWebCaptureChanged(active: false, any: false));
      await tester.pump(const Duration(seconds: 2));
      rig.locked.value = false;
      await rig.pump(tester);
      expect(_key('ide_web_view'), findsOneWidget);
    });
  });

  group('tải sẵn trang IDE (chưa vào)', () {
    Future<_Rig> warmed(WidgetTester tester) async {
      final rig = _Rig();
      await rig.open(tester, tap: false);
      // Giữ controller như màn app / cổng Face ID đang đọc nó.
      final sub = rig.container.listen(ideWebControllerProvider, (_, _) {});
      addTearDown(sub.close);
      expect(rig.controller.prewarm(), isTrue);
      await rig.pump(tester);
      return rig;
    }

    testWidgets('tải trang ngầm, không hiện màn IDE; vào thì dùng luôn', (
      tester,
    ) async {
      final rig = await warmed(tester);
      expect(rig.views, hasLength(1));
      expect(rig.repository.launches, hasLength(1));
      expect(rig.view.log, contains('open'));
      expect(find.byType(IdeWebScreen), findsNothing);
      expect(rig.controller.prewarm(), isFalse, reason: 'không mở thêm');

      await tester.tap(find.text('mở'));
      await rig.pump(tester);
      expect(_key('ide_web_view'), findsOneWidget);
      expect(rig.views, hasLength(1), reason: 'không tạo trang mới');
      expect(
        rig.repository.launches,
        hasLength(1),
        reason: 'không mở lượt mới',
      );
    });

    void askSign(_Rig rig) => rig.view.add(
      const IdeWebBridgeMessage(
        replyId: 'n-sign',
        json:
            '{"v":1,"id":"p-sign","method":"device.sign","params":'
            '{"key_id":"00000000-0000-4000-8000-000000000000",'
            '"challenge":"$testChallenge"}}',
        isMainFrame: true,
        origin: testOrigin,
      ),
    );

    testWidgets('lệnh ký đăng nhập chờ tới khi vào màn IDE', (tester) async {
      final rig = await warmed(tester);
      askSign(rig);
      await rig.pump(tester);
      expect(rig.view.replies, isEmpty, reason: 'không ký khi chưa vào');
      await tester.tap(find.text('mở'));
      await rig.pump(tester);
      final (replyId, payload) = rig.view.replies.single;
      expect(replyId, 'n-sign');
      // Khoá giả không có: tới được bước tìm khoá = lệnh đã được thả ra.
      expect((payload['error'] as Map)['code'], 'key_missing');
    });

    testWidgets('chờ ký quá lâu: huỷ lệnh, vào thì tải lại trang đăng nhập', (
      tester,
    ) async {
      final rig = await warmed(tester);
      askSign(rig);
      await tester.pump(ideWebSignHold);
      await rig.pump(tester);
      final (_, payload) = rig.view.replies.single;
      expect((payload['error'] as Map)['code'], 'cancelled');
      expect(rig.view.log, isNot(contains('home')));
      await tester.tap(find.text('mở'));
      await rig.pump(tester);
      expect(rig.view.log, contains('home'));
      expect(rig.repository.launches, hasLength(1), reason: 'cùng lượt mở');
    });

    testWidgets('huỷ Face ID ở cổng: đóng trang tải sẵn', (tester) async {
      final rig = await warmed(tester);
      await rig.controller.abandonPrewarm();
      await rig.pump(tester);
      expect(rig.view.log.last, 'dispose');
    });

    testWidgets('đã vào rồi thì huỷ muộn không đóng trang', (tester) async {
      final rig = await warmed(tester);
      await tester.tap(find.text('mở'));
      await rig.pump(tester);
      await rig.controller.abandonPrewarm();
      await rig.pump(tester);
      expect(rig.view.log.last, isNot('dispose'));
      expect(_key('ide_web_view'), findsOneWidget);
    });

    testWidgets('đăng xuất / mất token: đóng trang tải sẵn', (tester) async {
      final rig = await warmed(tester);
      rig.container.read(_token.notifier).state = null;
      await rig.pump(tester);
      expect(rig.view.log.last, 'dispose');
    });

    testWidgets('mất quyền IDE: đóng trang tải sẵn', (tester) async {
      final rig = await warmed(tester);
      rig.container.read(_enabled.notifier).state = false;
      await rig.pump(tester);
      expect(rig.view.log.last, 'dispose');
    });

    testWidgets('phiên chat kết thúc: đóng rồi mới xoá dữ liệu', (
      tester,
    ) async {
      final rig = await warmed(tester);
      final before = rig.data.calls;
      unawaited(rig.cleaner.clearAll());
      await rig.pump(tester);
      expect(rig.view.log.last, 'dispose');
      expect(rig.data.calls, before + 1);
    });

    testWidgets('không ai vào trong 10 phút: tự đóng', (tester) async {
      final rig = await warmed(tester);
      await tester.pump(ideWebPrewarmIdle);
      await rig.pump(tester);
      expect(rig.view.log.last, 'dispose');
    });

    testWidgets('lối vào IDE: đã xác nhận còn hạn thì không tải sẵn', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester, tap: false);
      final sub = rig.container.listen(ideWebControllerProvider, (_, _) {});
      addTearDown(sub.close);
      rig.confirmation.markConfirmed();
      expect(await rig.container.read(ideWebEntryProvider)(), isTrue);
      expect(rig.views, isEmpty);
      expect(rig.repository.launches, isEmpty);
    });

    testWidgets('lối vào IDE: tải trong lúc quét, huỷ quét thì đóng trang', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester, tap: false);
      final sub = rig.container.listen(ideWebControllerProvider, (_, _) {});
      addTearDown(sub.close);
      final answer = Completer<DeviceConfirmResult>();
      rig.ownerAnswers.add(answer.future);
      final entry = rig.container.read(ideWebEntryProvider)();
      await rig.pump(tester);
      expect(rig.views, hasLength(1), reason: 'trang tải trong lúc quét');
      expect(rig.repository.launches, hasLength(1));
      answer.complete(DeviceConfirmResult.cancelled);
      expect(await entry, isFalse);
      await rig.pump(tester);
      expect(rig.view.log.last, 'dispose');
    });

    testWidgets('trang đã tải sẵn trên Wi-Fi, huỷ quét ở cổng: vẫn đóng', (
      tester,
    ) async {
      final rig = await warmed(tester);
      rig.ownerAnswers.add(Future.value(DeviceConfirmResult.cancelled));
      expect(await rig.container.read(ideWebEntryProvider)(), isFalse);
      await rig.pump(tester);
      expect(rig.view.log.last, 'dispose');
      expect(rig.repository.launches, hasLength(1), reason: 'không mở thêm');
    });

    testWidgets(
      'huỷ trang tải sẵn: không ghi là một lần vào, số liệu không treo',
      (tester) async {
        final rig = _Rig()..loadStats = true;
        await rig.open(tester, tap: false);
        final sub = rig.container.listen(ideWebControllerProvider, (_, _) {});
        addTearDown(sub.close);
        rig.repository.launchGate = Completer<void>();
        expect(rig.controller.prewarm(), isTrue);
        await rig.pump(tester);
        expect(rig.container.read(ideWebEntryLogProvider), hasLength(1));
        expect(
          rig.container.read(ideWebLoadStatsProvider),
          isA<IdeWebLoadMeasuring>(),
        );
        await rig.controller.abandonPrewarm();
        await rig.pump(tester);
        expect(rig.container.read(ideWebEntryLogProvider), isEmpty);
        expect(
          rig.container.read(ideWebLoadStatsProvider),
          isA<IdeWebLoadNone>(),
        );
        rig.repository.launchGate!.complete();
        await rig.pump(tester);
      },
    );

    testWidgets('bấm ô IDE lần nữa lúc đang quét: không đóng trang đang tải', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester, tap: false);
      final sub = rig.container.listen(ideWebControllerProvider, (_, _) {});
      addTearDown(sub.close);
      final answer = Completer<DeviceConfirmResult>();
      rig.ownerAnswers.add(answer.future);
      final entry = rig.container.read(ideWebEntryProvider);
      final first = entry();
      await rig.pump(tester);
      expect(await entry(), isFalse, reason: 'lượt bấm thứ hai bỏ qua');
      await rig.pump(tester);
      expect(rig.view.log, isNot(contains('dispose')));
      answer.complete(DeviceConfirmResult.ok);
      expect(await first, isTrue);
      await rig.pump(tester);
      expect(rig.views, hasLength(1));
      expect(rig.repository.launches, hasLength(1), reason: 'không mở thêm');
      expect(rig.view.log, isNot(contains('dispose')));
      // Ở đây không có màn IDE nhận trang: hết 10 phút thì trang tự đóng.
      await tester.pump(ideWebPrewarmIdle);
      await rig.pump(tester);
      expect(rig.view.log.last, 'dispose');
    });

    testWidgets('tải sẵn hỏng: không ghi là một lần vào', (tester) async {
      final rig = _Rig()..loadStats = true;
      await rig.open(tester, tap: false);
      final sub = rig.container.listen(ideWebControllerProvider, (_, _) {});
      addTearDown(sub.close);
      rig.repository.launchResult = failResult(FailureKind.timeout);
      expect(rig.controller.prewarm(), isTrue);
      await rig.pump(tester);
      expect(rig.container.read(ideWebEntryLogProvider), isEmpty);
    });

    testWidgets('màn IDE đang mở, app ở nền quá lâu khi trang xin ký: quay '
        'lại thì tải lại trang đăng nhập', (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      askSign(rig);
      await tester.pump(ideWebSignHold);
      await rig.pump(tester);
      final (_, payload) = rig.view.replies.single;
      expect((payload['error'] as Map)['code'], 'cancelled');
      expect(rig.view.log, isNot(contains('home')));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await rig.pump(tester);
      expect(rig.view.log, contains('home'));
      expect(rig.repository.launches, hasLength(1), reason: 'cùng lượt mở');
    });
  });

  group('TC9: 8 trạng thái × sáng / tối × chữ to', () {
    final states = <String, void Function(_Rig)>{
      'ide_web_loading': (rig) => rig.repository.launchGate = Completer<void>(),
      'ide_web_waiting': (rig) =>
          rig.repository.launchResult = Success(testBrowserLaunch()),
      'ide_web_view': (_) {},
      'ide_web_unavailable': (rig) =>
          rig.repository.launchResult = failResult(FailureKind.timeout),
      'ide_web_disabled': (rig) => rig.repository.launchResult = failResult(
        FailureKind.forbidden,
        code: 'IDE_WEB_DISABLED',
      ),
      'ide_web_not_allowed': (rig) => rig.repository.launchResult = failResult(
        FailureKind.forbidden,
        code: 'IDE_WEB_NOT_ALLOWED',
      ),
      'ide_web_expired': (rig) => rig.repository.launchResult = failResult(
        FailureKind.unknown,
        code: 'IDE_WEB_LAUNCH_EXPIRED',
      ),
      'ide_web_too_old': (rig) => rig.supported = false,
    };
    for (final entry in states.entries) {
      for (final dark in [false, true]) {
        for (final english in [false, true]) {
          testWidgets(
            '${entry.key} ${dark ? 'tối' : 'sáng'} ${english ? 'en' : 'vi'}',
            (tester) async {
              tester.view
                ..physicalSize = const Size(320, 568)
                ..devicePixelRatio = 1;
              addTearDown(tester.view.reset);
              if (english) AppStrings.current = const AppStringsEn();
              addTearDown(() => AppStrings.current = const AppStringsVi());
              for (final scale in [1.0, 2.0]) {
                final rig = _Rig();
                entry.value(rig);
                await rig.open(tester, dark: dark, textScale: scale);
                expect(tester.takeException(), isNull);
                expect(_key(entry.key), findsOneWidget);
                if (entry.key == 'ide_web_view') {
                  // Trang IDE phủ kín: chỉ còn nút tròn quay lại.
                  expect(find.text('VPSTTT IDE'), findsNothing);
                  expect(
                    tester.getSize(_key('ide_web_back')).height,
                    greaterThanOrEqualTo(48),
                  );
                } else {
                  expect(find.text('VPSTTT IDE'), findsOneWidget);
                }
                // Mọi nút đủ 48 và chạm tới được (cuộn nếu cần).
                for (final button
                    in find
                        .descendant(
                          of: _key(entry.key),
                          matching: find.byWidgetPredicate(
                            (w) => w is ButtonStyleButton,
                          ),
                        )
                        .evaluate()) {
                  expect(button.size!.height, greaterThanOrEqualTo(48));
                  await tester.ensureVisible(find.byWidget(button.widget));
                  await tester.pump();
                }
                expect(tester.takeException(), isNull);
                await tester.pumpWidget(const SizedBox());
                rig.container.dispose();
                await rig.pump(tester);
              }
            },
          );
        }
      }
    }

    testWidgets('hộp hỏi khoá giữ máy: nói rõ 10 phút tính từ lần quét', (
      tester,
    ) async {
      Future<void> show(TargetPlatform platform) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: WebTuiTheme.light(),
              home: IdeWebPromptSheet(
                prompt: const IdeWebCreateKeyPrompt(
                  IdeWebKeyPurpose.possession,
                ),
                host: testBase.host,
              ),
            ),
          );
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }

      await show(TargetPlatform.iOS);
      expect(
        find.text(
          'Cho phép vào lại VPSTTT IDE trong 10 phút mà không phải quét Face ID?',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Tính từ lần quét Face ID gần nhất. Quá 10 phút thì quét lại.',
        ),
        findsOneWidget,
      );
      await show(TargetPlatform.android);
      expect(
        find.text(
          'Cho phép vào lại VPSTTT IDE trong 10 phút mà không phải quét vân tay / khuôn mặt?',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Tính từ lần quét vân tay / khuôn mặt gần nhất. Quá 10 phút thì quét lại.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Face ID'), findsNothing);
    });

    testWidgets('hộp xác nhận không tràn ở chữ to', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final prompt in [
        const IdeWebCreateKeyPrompt(IdeWebKeyPurpose.biometric),
        const IdeWebCreateKeyPrompt(IdeWebKeyPurpose.possession),
        IdeWebSaveFilePrompt(name: 'a' * 120, bytes: 2 * 1024 * 1024),
        IdeWebOpenSavedFilePrompt('b' * 120),
        const IdeWebMicrophonePrompt(),
        IdeWebExternalLinkPrompt(Uri.parse('https://${'c' * 60}.example')),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: WebTuiTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 568),
                textScaler: TextScaler.linear(2),
              ),
              child: IdeWebPromptSheet(prompt: prompt, host: testBase.host),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: '$prompt');
        // Nút không cắt chữ, đủ lớn, cuộn tới được.
        for (final key in ['ide_web_prompt_ok', 'ide_web_prompt_cancel']) {
          final button = _key(key);
          await tester.ensureVisible(button);
          await tester.pump();
          expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
          final label = tester.renderObject<RenderParagraph>(
            find.descendant(of: button, matching: find.byType(RichText)),
          );
          expect(label.didExceedMaxLines, isFalse, reason: '$prompt $key');
        }
      }
    });

    testWidgets('chữ trên nút cùng phông với phần còn lại', (tester) async {
      String? family(Finder text) =>
          tester.renderObject<RenderParagraph>(text).text.style?.fontFamily;

      final rig = _Rig();
      rig.repository.launchResult = failResult(
        FailureKind.network,
        code: 'IDE_WEB_UNAVAILABLE',
      );
      await rig.open(tester);
      final screenFamily = family(find.text('VPSTTT IDE'));
      expect(screenFamily, isNotNull);
      expect(family(find.text('Thử lại')), screenFamily);
      expect(family(find.text('Đóng')), screenFamily);

      await tester.pumpWidget(
        MaterialApp(
          theme: WebTuiTheme.light(),
          home: IdeWebPromptSheet(
            prompt: const IdeWebMicrophonePrompt(),
            host: testBase.host,
          ),
        ),
      );
      for (final key in ['ide_web_prompt_ok', 'ide_web_prompt_cancel']) {
        expect(
          family(find.descendant(of: _key(key), matching: find.byType(Text))),
          screenFamily,
        );
      }
      rig.container.dispose();
      await rig.pump(tester);
    });

    for (final dark in [false, true]) {
      testWidgets('chữ nhỏ và nút đủ tương phản, ${dark ? 'tối' : 'sáng'}', (
        tester,
      ) async {
        final theme = dark ? WebTuiTheme.dark() : WebTuiTheme.light();
        Color ink(Finder text) =>
            tester.renderObject<RenderParagraph>(text).text.style!.color!;
        Color fill(Finder text) =>
            (tester
                        .widget<Container>(
                          find
                              .ancestor(
                                of: text,
                                matching: find.byType(Container),
                              )
                              .first,
                        )
                        .decoration!
                    as BoxDecoration)
                .color!;

        final rig = _Rig();
        rig.repository.launchResult = Success(testBrowserLaunch());
        await rig.open(tester, dark: dark);
        final step = find.text('1');
        expect(_contrast(ink(step), fill(step)), greaterThanOrEqualTo(4.5));
        await tester.pumpWidget(const SizedBox());
        rig.container.dispose();
        await rig.pump(tester);

        // Chỉ báo thu: nền nhạt phủ lên nền thanh trên.
        final capturing = ValueNotifier(true);
        addTearDown(capturing.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(body: IdeWebMicChip(capturing: capturing)),
          ),
        );
        final time = find.text('0:00');
        final surface = WebTuiColors.of(tester.element(time)).surface;
        expect(
          _contrast(ink(time), Color.alphaBlend(fill(time), surface)),
          greaterThanOrEqualTo(4.5),
        );
        capturing.value = false;
        await tester.pump();

        // Nút chính, kể cả nút nguy hiểm (chưa hộp nào dùng, kiểm thẳng nút).
        for (final destructive in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: IdeWebButton.primary(
                  IdeWebAction(
                    key: const Key('ide_web_prompt_ok'),
                    label: 'OK',
                    destructive: destructive,
                    onPressed: () {},
                  ),
                ),
              ),
            ),
          );
          final button = _key('ide_web_prompt_ok');
          final style = tester.widget<FilledButton>(button).style!;
          expect(
            _contrast(
              style.foregroundColor!.resolve(const {})!,
              style.backgroundColor!.resolve(const {})!,
            ),
            greaterThanOrEqualTo(4.5),
            reason: 'destructive=$destructive',
          );
        }
      });
    }

    testWidgets(
      'chữ to: chỉ báo thu còn biểu tượng, nằm gọn cạnh nút quay lại',
      (tester) async {
        tester.view
          ..physicalSize = const Size(320, 568)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final rig = _Rig();
        await rig.open(tester, textScale: 1.6);
        rig.view.add(
          IdeWebPermissionAsked(
            microphoneOnly: true,
            mainUrl: '$testOrigin/appchat/',
            resolve: ({required granted}) async {},
          ),
        );
        await rig.pump(tester);
        await tester.tap(_key('ide_web_prompt_ok'));
        await rig.pump(tester);
        rig.view.add(const IdeWebCaptureChanged(active: true, any: true));
        await rig.pump(tester);
        expect(_key('ide_web_mic_chip'), findsOneWidget);
        expect(find.text('Đang thu'), findsNothing);
        expect(find.bySemanticsLabel('Đang thu micro'), findsOneWidget);
        final back = tester.getRect(_key('ide_web_back'));
        final chip = tester.getRect(_key('ide_web_mic_chip'));
        expect(chip.left, greaterThanOrEqualTo(back.right));
        expect(chip.right, lessThanOrEqualTo(320));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('xác nhận chủ máy trước khi hiện IDE', () {
    testWidgets('chưa xác nhận: che trang, chưa mở IDE; xác nhận xong mới mở', (
      tester,
    ) async {
      final rig = _Rig();
      final answer = Completer<DeviceConfirmResult>();
      rig.ownerAnswers.add(answer.future);
      await rig.open(tester);
      expect(rig.ownerAsks, 1, reason: 'tự hỏi khi vào');
      expect(_key('ide_web_confirm'), findsOneWidget);
      expect(_key('ide_web_view'), findsNothing);
      expect(rig.views, isEmpty);
      expect(rig.repository.launches, isEmpty, reason: 'chưa mở IDE');
      // Hộp hỏi của hệ thống đang mở: lớp che không thanh trên (như khoá app
      // của hệ thống), nút mở khoá báo đang chờ và không bấm được; vẫn còn
      // Quay lại để thoát nếu hộp của hệ thống không trả lời.
      expect(
        tester.widget<InkWell>(_key('ide_web_confirm_button')).onTap,
        isNull,
      );
      expect(find.text('Đang chờ xác nhận…'), findsOneWidget);
      await tester.tap(_key('ide_web_confirm_button'), warnIfMissed: false);
      await tester.pump();
      expect(rig.ownerAsks, 1, reason: 'không bấm được Mở khoá khi đang hỏi');
      expect(_key('ide_web_confirm_close').hitTestable(), findsOneWidget);
      expect(find.byType(IdeWebTopBar), findsNothing);
      expect(find.text('VPSTTT IDE'), findsOneWidget);

      answer.complete(DeviceConfirmResult.ok);
      await rig.pump(tester);
      expect(_key('ide_web_confirm'), findsNothing);
      expect(_key('ide_web_view'), findsOneWidget);
      expect(rig.repository.launches, hasLength(1));
      expect(rig.confirmation.isFresh, isTrue);
    });

    testWidgets('huỷ: không hỏi lặp; bấm Mở khoá thì hỏi lại', (tester) async {
      final rig = _Rig();
      rig.ownerAnswers.add(Future.value(DeviceConfirmResult.cancelled));
      await rig.open(tester);
      await rig.pump(tester);
      expect(rig.ownerAsks, 1);
      expect(_key('ide_web_confirm'), findsOneWidget);
      expect(find.text('Mở khoá'), findsOneWidget);
      expect(_key('ide_web_confirm_close'), findsOneWidget);
      expect(rig.repository.launches, isEmpty);

      final button = tester.getRect(_key('ide_web_confirm_button'));
      expect(button.height, greaterThanOrEqualTo(44));
      await tester.tap(_key('ide_web_confirm_button'));
      await rig.pump(tester);
      expect(rig.ownerAsks, 2);
      expect(_key('ide_web_view'), findsOneWidget);
    });

    testWidgets('nút mở khoá theo loại sinh trắc của máy', (tester) async {
      const labels = {
        DeviceBiometry.faceId: 'Mở khoá bằng Face ID',
        DeviceBiometry.touchId: 'Mở khoá bằng Touch ID',
        DeviceBiometry.face: 'Mở khoá bằng khuôn mặt',
        DeviceBiometry.fingerprint: 'Mở khoá bằng vân tay',
        DeviceBiometry.none: 'Mở khoá',
      };
      for (final MapEntry(key: kind, value: label) in labels.entries) {
        final rig = _Rig()..biometry = kind;
        rig.ownerAnswers.add(Future.value(DeviceConfirmResult.cancelled));
        await rig.open(tester);
        await rig.pump(tester);
        expect(find.text(label), findsOneWidget, reason: '$kind');
        expect(
          find.bySemanticsLabel(label),
          findsOneWidget,
          reason: 'đọc màn hình đọc đúng lời nút',
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('máy chưa đặt khoá màn hình: báo cách đặt, không mở', (
      tester,
    ) async {
      final rig = _Rig();
      rig.ownerAnswers.add(Future.value(DeviceConfirmResult.noLock));
      await rig.open(tester);
      expect(find.text('Chưa đặt khoá màn hình'), findsOneWidget);
      expect(
        find.textContaining('Đặt khoá màn hình trong Cài đặt'),
        findsOneWidget,
      );
      expect(find.text('Thử lại'), findsOneWidget);
      expect(rig.repository.launches, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'lúc bấm mở máy đã báo không hỏi được: báo luôn, không hỏi lần hai',
      (tester) async {
        final rig = _Rig();
        rig.confirmation.noteEntryFailure(DeviceConfirmResult.unavailable);
        await rig.open(tester);
        await rig.pump(tester);
        expect(rig.ownerAsks, 0, reason: 'vừa hỏi lúc bấm ô rồi');
        expect(
          find.text('Chưa hỏi được vân tay hoặc mã mở máy. Thử lại nhé.'),
          findsOneWidget,
        );
        expect(rig.repository.launches, isEmpty);

        await tester.tap(find.text('Thử lại'));
        await rig.pump(tester);
        expect(rig.ownerAsks, 1);
        expect(_key('ide_web_view'), findsOneWidget);
      },
    );

    testWidgets('Face ID trục trặc: giữ phiên, có Thử lại và nút đăng nhập lại '
        'bằng mật khẩu (phải xác nhận mới xoá phiên)', (tester) async {
      final rig = _Rig();
      rig.ownerAnswers.add(Future.value(DeviceConfirmResult.biometricFailed));
      await rig.open(tester);
      await rig.pump(tester);
      expect(rig.ownerAsks, 1);
      expect(find.textContaining('Phiên IDE vẫn giữ nguyên'), findsOneWidget);
      expect(_key('ide_web_confirm_fallback'), findsOneWidget);
      expect(rig.repository.launches, isEmpty);

      // Bấm nút phụ: hỏi lại cho chắc, Huỷ thì không làm gì.
      await tester.tap(_key('ide_web_confirm_fallback'));
      await rig.pump(tester);
      expect(find.text('Đăng nhập lại bằng mật khẩu?'), findsOneWidget);
      await tester.tap(find.text('Huỷ'));
      await rig.pump(tester);
      expect(rig.fallbackAsks, 0);
      expect(rig.repository.launches, isEmpty);

      // Đồng ý: đi lối đăng nhập lại (xoá phiên ở cổng), rồi mở IDE.
      await tester.tap(_key('ide_web_confirm_fallback'));
      await rig.pump(tester);
      await tester.tap(_key('ide_web_confirm_fallback_ok'));
      await rig.pump(tester);
      expect(rig.fallbackAsks, 1);
      expect(rig.ownerAsks, 1);
      expect(_key('ide_web_view'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Face ID trục trặc rồi bấm Thử lại: hỏi Face ID lần nữa, không '
        'đi lối mật khẩu', (tester) async {
      final rig = _Rig();
      rig.ownerAnswers.add(Future.value(DeviceConfirmResult.biometricFailed));
      await rig.open(tester);
      await rig.pump(tester);
      await tester.tap(_key('ide_web_confirm_button'));
      await rig.pump(tester);
      expect(rig.ownerAsks, 2);
      expect(rig.fallbackAsks, 0);
      expect(_key('ide_web_view'), findsOneWidget);
    });

    testWidgets('đang hỏi mà bấm Quay lại: đóng màn, không mở IDE', (
      tester,
    ) async {
      final rig = _Rig();
      rig.ownerAnswers.add(Completer<DeviceConfirmResult>().future);
      await rig.open(tester);
      expect(rig.ownerAsks, 1);
      await tester.tap(_key('ide_web_confirm_close'));
      await rig.pump(tester);
      expect(find.text('mở'), findsOneWidget);
      expect(rig.repository.launches, isEmpty);
    });

    testWidgets('quay lại khi chưa xác nhận: đóng màn, không mở IDE', (
      tester,
    ) async {
      final rig = _Rig();
      rig.ownerAnswers.add(Future.value(DeviceConfirmResult.cancelled));
      await rig.open(tester);
      await tester.tap(_key('ide_web_confirm_close'));
      await rig.pump(tester);
      expect(find.text('mở'), findsOneWidget);
      expect(rig.repository.launches, isEmpty);
      expect(rig.confirmation.isFresh, isFalse);
    });

    testWidgets('vào lại trong 5 phút thì khỏi hỏi; quá 5 phút thì hỏi', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      expect(rig.ownerAsks, 1);
      await tester.tap(_key('ide_web_back'));
      await rig.pump(tester);

      rig.elapse(const Duration(minutes: 4));
      await tester.tap(find.text('mở'));
      await rig.pump(tester);
      expect(rig.ownerAsks, 1, reason: 'mới rời 4 phút');
      expect(_key('ide_web_view'), findsOneWidget);
      await tester.tap(_key('ide_web_back'));
      await rig.pump(tester);

      rig.elapse(const Duration(minutes: 6));
      rig.ownerAnswers.add(Completer<DeviceConfirmResult>().future);
      await tester.tap(find.text('mở'));
      await rig.pump(tester);
      expect(rig.ownerAsks, 2);
      expect(_key('ide_web_confirm'), findsOneWidget);
      expect(_key('ide_web_view'), findsNothing, reason: 'trang giữ bị che');
    });

    testWidgets('ở nền quá 5 phút: che lại, dừng micro, hỏi lại', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      expect(_key('ide_web_view'), findsOneWidget);

      // Dưới 5 phút: không hỏi.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      rig.elapse(const Duration(minutes: 3));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await rig.pump(tester);
      expect(rig.ownerAsks, 1);
      expect(_key('ide_web_view'), findsOneWidget);

      // Quá 5 phút: che và hỏi lại.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      rig.elapse(const Duration(minutes: 6));
      final answer = Completer<DeviceConfirmResult>();
      rig.ownerAnswers.add(answer.future);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await rig.pump(tester);
      expect(rig.ownerAsks, 2);
      expect(_key('ide_web_confirm'), findsOneWidget);
      expect(_key('ide_web_view'), findsNothing);
      expect(rig.views, hasLength(1), reason: 'trang vẫn sống, chỉ bị che');

      answer.complete(DeviceConfirmResult.ok);
      await rig.pump(tester);
      expect(_key('ide_web_view'), findsOneWidget);
      expect(rig.views, hasLength(1), reason: 'không mở lại trang');
    });

    /// Quay lại sau hơn 5 phút; lúc đang hỏi, cổng không quét được vân tay
    /// nên xoá phiên IDE (đóng trang, xoá dữ liệu) rồi mới hỏi mã mở máy.
    Future<Completer<DeviceConfirmResult>> regateWithReset(
      WidgetTester tester,
      _Rig rig,
    ) async {
      await rig.open(tester);
      expect(rig.views, hasLength(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      rig.elapse(const Duration(minutes: 6));
      final answer = Completer<DeviceConfirmResult>();
      rig.ownerAnswers.add(answer.future);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await rig.pump(tester);
      expect(rig.ownerAsks, 2);
      bool? cleared;
      unawaited(rig.cleaner.clearAll().then((value) => cleared = value));
      await rig.pump(tester);
      expect(cleared, isTrue, reason: 'màn đang hỏi không làm treo lượt đóng');
      expect(rig.views.single.log, contains('dispose'));
      expect(rig.data.calls, _Rig.firstOpenClears + 1);
      expect(
        _key('ide_web_confirm'),
        findsOneWidget,
        reason: 'trang bị đóng lúc đang hỏi: màn chờ kết quả, không tự đóng',
      );
      return answer;
    }

    testWidgets('cổng xoá phiên lúc hỏi, xác nhận xong: mở lượt mới', (
      tester,
    ) async {
      final rig = _Rig();
      final answer = await regateWithReset(tester, rig);
      answer.complete(DeviceConfirmResult.ok);
      await rig.pump(tester);
      expect(rig.views, hasLength(2), reason: 'trang mới (đăng nhập lại)');
      expect(_key('ide_web_view'), findsOneWidget);
    });

    testWidgets('cổng xoá phiên lúc hỏi, huỷ: đóng màn IDE', (tester) async {
      final rig = _Rig();
      final answer = await regateWithReset(tester, rig);
      answer.complete(DeviceConfirmResult.cancelled);
      await rig.pump(tester);
      expect(find.text('mở'), findsOneWidget);
      expect(rig.views, hasLength(1));
    });

    testWidgets('cổng xoá phiên lúc hỏi rồi bấm Quay lại: đóng màn ngay', (
      tester,
    ) async {
      final rig = _Rig();
      final answer = await regateWithReset(tester, rig);
      await tester.tap(_key('ide_web_confirm_close'));
      await rig.pump(tester);
      expect(find.text('mở'), findsOneWidget, reason: 'không treo ở màn hỏi');
      answer.complete(DeviceConfirmResult.ok);
      await rig.pump(tester);
      expect(rig.views, hasLength(1), reason: 'rời rồi thì không mở lại');
    });

    testWidgets('dùng IDE liền hơn 5 phút rồi xuống nền chốc lát: khỏi hỏi', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.elapse(const Duration(minutes: 20));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      rig.elapse(const Duration(minutes: 1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await rig.pump(tester);
      expect(rig.ownerAsks, 1, reason: 'vừa dùng IDE 1 phút trước');
      expect(_key('ide_web_view'), findsOneWidget);

      // Dùng tiếp 10 phút rồi quay lại app, vào lại ngay: vẫn khỏi hỏi.
      rig.elapse(const Duration(minutes: 10));
      await tester.tap(_key('ide_web_back'));
      await rig.pump(tester);
      await tester.tap(find.text('mở'));
      await rig.pump(tester);
      expect(rig.ownerAsks, 1);
      expect(_key('ide_web_view'), findsOneWidget);
    });

    testWidgets('rời màn khi chưa xác nhận: bỏ kết quả đăng nhập đang chờ', (
      tester,
    ) async {
      final rig = _Rig()..inbox.deliver(callbackUri());
      rig.ownerAnswers.add(Future.value(DeviceConfirmResult.cancelled));
      await rig.open(tester);
      expect(rig.repository.completes, isEmpty);
      await tester.tap(_key('ide_web_confirm_close'));
      await rig.pump(tester);
      expect(find.text('mở'), findsOneWidget);
      // Không giữ mã đăng nhập cũ: kết quả mới vẫn mở được màn IDE, lần sau
      // vào không nhận nhầm kết quả cũ.
      expect(rig.inbox.take(), isNull);
    });

    testWidgets(
      'vào lại trang đang giữ khi chưa xác nhận: trang vẫn giữ ngầm',
      (tester) async {
        final rig = _Rig();
        await rig.open(tester);
        final first = rig.view;
        await tester.tap(_key('ide_web_back'));
        await rig.pump(tester);

        rig.elapse(const Duration(minutes: 6));
        rig.ownerAnswers.add(Future.value(DeviceConfirmResult.cancelled));
        await tester.tap(find.text('mở'));
        await rig.pump(tester);
        expect(_key('ide_web_confirm'), findsOneWidget);
        expect(_key('ide_web_view'), findsNothing);
        // Còn giữ ngầm: kết quả đăng nhập không bị trang nhận thay.
        expect(rig.inbox.deliver(callbackUri()), isTrue);
        expect(rig.repository.completes, isEmpty);
        expect(first.log, isNot(contains('dispose')));
        expect(
          rig.repository.launches,
          hasLength(1),
          reason: 'không mở lượt mới',
        );
      },
    );

    testWidgets(
      'lần xác nhận bị xoá khi màn đang mở: quay lại app là hỏi lại',
      (tester) async {
        final rig = _Rig();
        await rig.open(tester);
        expect(rig.ownerAsks, 1);
        rig.confirmation.clear();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(
          rig.confirmation.isFresh,
          isFalse,
          reason: 'màn cũ không gia hạn',
        );
        rig.ownerAnswers.add(Completer<DeviceConfirmResult>().future);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await rig.pump(tester);
        expect(rig.ownerAsks, 2);
        expect(_key('ide_web_confirm'), findsOneWidget);
        expect(_key('ide_web_view'), findsNothing);
      },
    );

    Future<void> cover(WidgetTester tester, _Rig rig) async {
      unawaited(
        Navigator.of(
          tester.element(find.byType(IdeWebScreen)),
        ).push(MaterialPageRoute<void>(builder: (_) => const Text('màn đè'))),
      );
      await rig.pump(tester);
      expect(find.text('màn đè'), findsOneWidget);
    }

    Future<void> uncover(WidgetTester tester, _Rig rig) async {
      Navigator.of(tester.element(find.text('màn đè'))).pop();
      await rig.pump(tester);
    }

    testWidgets(
      'màn khác (cuộc gọi) đè lên IDE quá 5 phút: gỡ ra thì hỏi lại',
      (tester) async {
        final rig = _Rig();
        await rig.open(tester);
        rig.elapse(const Duration(minutes: 20));
        await cover(tester, rig);
        rig.elapse(const Duration(minutes: 3));
        await uncover(tester, rig);
        expect(rig.ownerAsks, 1, reason: 'mới rời IDE 3 phút');

        await cover(tester, rig);
        rig.elapse(const Duration(minutes: 6));
        rig.ownerAnswers.add(Completer<DeviceConfirmResult>().future);
        await uncover(tester, rig);
        expect(rig.ownerAsks, 2);
        expect(_key('ide_web_confirm'), findsOneWidget);
        expect(_key('ide_web_view'), findsNothing);
      },
    );

    testWidgets('xuống nền lúc màn khác đang đè: không tự gia hạn', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.open(tester);
      await cover(tester, rig);
      rig.elapse(const Duration(minutes: 4));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      rig.elapse(const Duration(minutes: 2));
      expect(rig.confirmation.isFresh, isFalse);
    });

    testWidgets('lần xác nhận bị xoá trong lúc đang hỏi: kết quả không tính', (
      tester,
    ) async {
      final rig = _Rig();
      final answer = Completer<DeviceConfirmResult>();
      rig.ownerAnswers.add(answer.future);
      await rig.open(tester);
      rig.confirmation.clear();
      answer.complete(DeviceConfirmResult.ok);
      await rig.pump(tester);
      expect(_key('ide_web_confirm'), findsOneWidget);
      expect(_key('ide_web_view'), findsNothing);
      expect(rig.confirmation.isFresh, isFalse);
      expect(rig.repository.launches, isEmpty);
    });

    testWidgets('màn khác vừa xác nhận còn hạn: hiện lại thì nhận luôn', (
      tester,
    ) async {
      final rig = _Rig();
      rig.ownerAnswers.add(Future.value(DeviceConfirmResult.cancelled));
      await rig.open(tester);
      expect(_key('ide_web_confirm'), findsOneWidget);
      await cover(tester, rig);
      rig.confirmation.markConfirmed();
      await uncover(tester, rig);
      expect(rig.ownerAsks, 1);
      expect(_key('ide_web_view'), findsOneWidget);
      expect(rig.repository.launches, hasLength(1));
    });

    testWidgets('lớp khoá app đang che: chờ gỡ khoá rồi mới hỏi', (
      tester,
    ) async {
      final rig = _Rig();
      rig.locked.value = true;
      await rig.open(tester);
      expect(rig.ownerAsks, 0);
      rig.locked.value = false;
      await rig.pump(tester);
      expect(rig.ownerAsks, 1);
      expect(_key('ide_web_view'), findsOneWidget);
    });

    testWidgets('màn xác nhận: nền tối, chữ to không tràn', (tester) async {
      for (final dark in [false, true]) {
        for (final textScale in [1.0, 2.0]) {
          final rig = _Rig();
          rig.ownerAnswers.add(Future.value(DeviceConfirmResult.noLock));
          await rig.open(tester, dark: dark, textScale: textScale);
          expect(_key('ide_web_confirm'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        }
      }
    });
  });
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
