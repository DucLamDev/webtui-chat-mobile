import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/design_system/tokens/webtui_colors.dart';
import 'package:webtui_chat/features/auth/presentation/widgets/app_lock_gate.dart';
import 'package:webtui_chat/features/embedded_web/application/embedded_web_access.dart';
import 'package:webtui_chat/features/embedded_web/application/embedded_web_view.dart';
import 'package:webtui_chat/features/embedded_web/domain/embedded_web_page.dart';
import 'package:webtui_chat/features/embedded_web/presentation/screens/embedded_web_screen.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_providers.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_session_cleaner.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_use_cases.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_owner.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_ports.dart';

import '../../support/system_font.dart';
import '../ide_web/support/fakes.dart';

final _page = EmbeddedWebPage(
  id: 'autosocial',
  title: 'AutoSocial',
  startUri: Uri.parse('https://autosocial.vpsttt.vn'),
);

/// Trang của màn trong test (null = tắt / không quyền).
final _pageProvider = StateProvider<EmbeddedWebPage?>((_) => _page);

final class _FakeView implements EmbeddedWebView {
  _FakeView(this._log);

  final List<String> _log;
  // Phát sự kiện bất đồng bộ như WebView thật.
  final controller = StreamController<EmbeddedWebEvent>.broadcast();
  EmbeddedWebDialogs? dialogs;
  bool canGoBack = false;
  bool disposed = false;

  void add(EmbeddedWebEvent event) => controller.add(event);

  @override
  Widget build() => const SizedBox.expand(key: Key('fake_web'));

  @override
  Stream<EmbeddedWebEvent> get events => controller.stream;

  @override
  Future<void> attach(EmbeddedWebDialogs dialogs) async {
    this.dialogs = dialogs;
    _log.add('attach');
  }

  @override
  Future<void> load(Uri uri) async => _log.add('load:$uri');

  @override
  Future<void> reload() async => _log.add('reload');

  @override
  Future<bool> goBack() async {
    _log.add('goBack:$canGoBack');
    return canGoBack;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    _log.add('dispose');
    unawaited(controller.close());
  }
}

/// Bộ xoá dữ liệu WebView ghi vào cùng sổ với WebView để kiểm thứ tự.
final class _LoggedDataCleaner implements IdeWebDataCleaner {
  _LoggedDataCleaner(this._log);

  final List<String> _log;
  Object? error;

  @override
  Future<void> clearSession() async => _log.add('clearSession');

  @override
  Future<void> clearAll() async {
    _log.add('clear');
    if (error != null) throw error!;
  }
}

final class _Rig {
  final log = <String>[];
  final views = <_FakeView>[];
  final tokens = FakeTokenRepository();
  final launcher = FakeLauncher();
  final markers = MemoryMarkerStore();
  final locked = ValueNotifier<bool>(false);
  late final data = _LoggedDataCleaner(log);
  late final cleaner = IdeWebSessionCleaner(data: data, markers: markers);
  late final ProviderContainer container = ProviderContainer(
    overrides: [
      ideWebSessionReaderProvider.overrideWithValue(
        IdeWebSessionReader(
          tokens: tokens,
          currentUserId: () async => 'user-1',
        ),
      ),
      ideWebSessionCleanerProvider.overrideWithValue(cleaner),
      externalUrlLauncherProvider.overrideWithValue(launcher),
      embeddedWebViewFactoryProvider.overrideWithValue((page) {
        final view = _FakeView(log);
        views.add(view);
        return view;
      }),
    ],
  );

  _FakeView get view => views.last;

  Future<void> open(WidgetTester tester, {bool dark = false}) async {
    addTearDown(container.dispose);
    WebTuiColors.apply(dark ? Brightness.dark : Brightness.light);
    addTearDown(() => WebTuiColors.apply(Brightness.light));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: dark ? WebTuiTheme.dark() : WebTuiTheme.light(),
          builder: (context, child) => ValueListenableBuilder<bool>(
            valueListenable: locked,
            builder: (_, value, _) =>
                AppLockScope(obscured: value, child: child!),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          EmbeddedWebScreen(pageProvider: _pageProvider),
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
    await tester.tap(find.text('mở'));
    await pump(tester);
  }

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

  testWidgets('mở: dọn dữ liệu WebView rồi mới tạo, gắn và tải trang đầu', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.open(tester);
    expect(_key('fake_web'), findsOneWidget);
    expect(_key('ide_web_back'), findsOneWidget);
    // Máy chưa có dấu ai dùng WebView: xoá một lần trước khi tạo.
    expect(rig.log, ['clear', 'attach', 'load:https://autosocial.vpsttt.vn']);
    expect(rig.markers.value!.isUsedBy(testOwner), isTrue);
  });

  testWidgets('cùng người mở lại: không xoá phiên đã đăng nhập', (
    tester,
  ) async {
    final rig = _Rig();
    rig.markers.value = IdeWebDataMarker.usedBy(testOwner.digest);
    await rig.open(tester);
    expect(rig.log, ['attach', 'load:https://autosocial.vpsttt.vn']);
  });

  testWidgets('tài khoản khác dùng WebView trước đó: xoá trước khi mở', (
    tester,
  ) async {
    final rig = _Rig();
    const other = IdeWebOwner(scopeId: 'scope-1', userId: 'user-2');
    rig.markers.value = IdeWebDataMarker.usedBy(other.digest);
    await rig.open(tester);
    expect(rig.log.first, 'clear');
    expect(rig.markers.value!.isUsedBy(testOwner), isTrue);
  });

  testWidgets('nút tròn quay lại đóng màn và huỷ WebView', (tester) async {
    final rig = _Rig();
    await rig.open(tester);
    await tester.tap(_key('ide_web_back'));
    await rig.pump(tester);
    expect(find.text('mở'), findsOneWidget);
    expect(rig.view.disposed, isTrue);
  });

  testWidgets('nút Back của máy lùi trang trước, hết trang thì đóng màn', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.open(tester);
    rig.view.canGoBack = true;
    await tester.binding.handlePopRoute();
    await rig.pump(tester);
    expect(rig.log.last, 'goBack:true');
    expect(_key('fake_web'), findsOneWidget);

    rig.view.canGoBack = false;
    await tester.binding.handlePopRoute();
    await rig.pump(tester);
    expect(find.text('mở'), findsOneWidget);
  });

  testWidgets('trang gửi webtui://chat ("Về giao diện chat"): đóng màn', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.open(tester);
    rig.view.add(const EmbeddedWebCloseRequested());
    await rig.pump(tester);
    expect(find.text('mở'), findsOneWidget);
  });

  testWidgets('liên kết ra ngoài mở bằng trình duyệt hệ thống', (tester) async {
    final rig = _Rig();
    await rig.open(tester);
    rig.view.add(
      EmbeddedWebOpenExternal(Uri.parse('https://www.facebook.com/x')),
    );
    await rig.pump(tester);
    expect(rig.launcher.opened, ['https://www.facebook.com/x']);
    expect(_key('fake_web'), findsOneWidget);
  });

  testWidgets(
    'trang tự chuyển ra ngoài liên tục: mở trình duyệt tối đa 3 lần',
    (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      for (var i = 0; i < 6; i++) {
        rig.view.add(
          EmbeddedWebOpenExternal(Uri.parse('https://x.example/$i')),
        );
      }
      await rig.pump(tester);
      expect(rig.launcher.opened, [
        'https://x.example/0',
        'https://x.example/1',
        'https://x.example/2',
      ]);
    },
  );

  testWidgets('mất mạng: báo lỗi, Thử lại thì tải lại, tải xong thì ẩn lỗi', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.open(tester);
    rig.view.add(const EmbeddedWebLoadFailed(offline: true));
    await rig.pump(tester);
    expect(_key('embedded_web_problem_offline'), findsOneWidget);
    await tester.tap(_key('embedded_web_retry'));
    await rig.pump(tester);
    expect(rig.log.last, 'reload');
    rig.view.add(const EmbeddedWebLoaded());
    await rig.pump(tester);
    expect(_key('embedded_web_problem_offline'), findsNothing);
  });

  testWidgets(
    'trang tự chuyển ra ngoài: mời mở trình duyệt hoặc về trang đầu',
    (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.view.add(
        EmbeddedWebLeftScope(Uri.parse('https://evil.example/login')),
      );
      await rig.pump(tester);
      expect(_key('embedded_web_problem_leftScope'), findsOneWidget);
      await tester.tap(_key('embedded_web_open_external'));
      await rig.pump(tester);
      expect(rig.launcher.opened, ['https://evil.example/login']);
      final first = rig.view;
      await tester.tap(_key('embedded_web_back_to_start'));
      await rig.pump(tester);
      // WebView mới: lịch sử lùi không còn trang lạ.
      expect(first.disposed, isTrue);
      expect(rig.views, hasLength(2));
      expect(rig.log.last, 'load:https://autosocial.vpsttt.vn');
      expect(_key('embedded_web_problem_leftScope'), findsNothing);
    },
  );

  testWidgets('tiến trình trang chết: huỷ WebView cũ, Mở lại tạo WebView mới', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.open(tester);
    final first = rig.view;
    first.add(const EmbeddedWebRendererGone());
    await rig.pump(tester);
    expect(first.disposed, isTrue);
    expect(_key('embedded_web_problem_crashed'), findsOneWidget);
    expect(_key('fake_web'), findsNothing);
    await tester.tap(_key('embedded_web_retry'));
    await rig.pump(tester);
    expect(rig.views, hasLength(2));
    expect(rig.log.last, 'load:https://autosocial.vpsttt.vn');
    expect(_key('fake_web'), findsOneWidget);
  });

  testWidgets('đăng xuất chat: huỷ WebView, đóng màn rồi mới xoá dữ liệu', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.open(tester);
    rig.log.clear();
    // Bộ dọn có hẹn giờ chờ: chạy song song với các nhịp vẽ của test.
    final cleared = rig.cleaner.clearAll();
    await rig.pump(tester);
    await cleared;
    expect(rig.log, ['dispose', 'clear']);
    expect(find.text('mở'), findsOneWidget);
    expect(rig.markers.value, isNull);
  });

  testWidgets(
    'đăng xuất khi màn khác đè lên: gỡ đúng màn trang nhúng, màn trên giữ nguyên',
    (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('phòng chat')),
          ),
        ),
      );
      await rig.pump(tester);
      final cleared = rig.cleaner.clearAll();
      await rig.pump(tester);
      await cleared;
      expect(rig.view.disposed, isTrue);
      expect(find.text('phòng chat'), findsOneWidget);
      navigator.pop();
      await rig.pump(tester);
      // Màn trang nhúng đã bị gỡ: lùi một lần là về màn đầu.
      expect(find.text('mở'), findsOneWidget);
      expect(_key('fake_web'), findsNothing);
    },
  );

  testWidgets('đăng xuất khi hộp thoại của trang đang mở: gỡ cả hộp lẫn màn', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.open(tester);
    final confirmed = rig.view.dialogs!.confirm('Đăng bài này?');
    await rig.pump(tester);
    expect(find.text('Đăng bài này?'), findsOneWidget);
    final cleared = rig.cleaner.clearAll();
    await rig.pump(tester);
    await cleared;
    expect(find.text('Đăng bài này?'), findsNothing);
    expect(find.text('mở'), findsOneWidget);
    expect(await confirmed, isFalse);
  });

  testWidgets('không có trang (tắt / không quyền): không tạo WebView', (
    tester,
  ) async {
    final rig = _Rig();
    rig.container.read(_pageProvider.notifier).state = null;
    await rig.open(tester);
    expect(_key('embedded_web_problem_unavailable'), findsOneWidget);
    expect(rig.views, isEmpty);
    expect(_key('embedded_web_retry'), findsNothing);
  });

  testWidgets('phiên chat đã hết: không tạo WebView', (tester) async {
    final rig = _Rig();
    rig.tokens.guard = null;
    await rig.open(tester);
    expect(_key('embedded_web_problem_signedOut'), findsOneWidget);
    expect(rig.views, isEmpty);
  });

  testWidgets('phiên chat vừa hết trong lúc dọn dữ liệu: không tạo WebView', (
    tester,
  ) async {
    final rig = _Rig();
    // Còn dấu phiên nhưng token đã bị thu hồi (đăng xuất ở nơi khác).
    rig.tokens.token = null;
    await rig.open(tester);
    expect(_key('embedded_web_problem_signedOut'), findsOneWidget);
    expect(rig.views, isEmpty);
  });

  testWidgets(
    'màn khác đè lên trang (vd cuộc gọi): trang không bật được hộp thoại',
    (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      final dialogs = rig.view.dialogs!;
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('màn cuộc gọi')),
          ),
        ),
      );
      await rig.pump(tester);
      final result = dialogs.confirm('Xoá bài?');
      await rig.pump(tester);
      expect(find.text('Xoá bài?'), findsNothing);
      expect(await result, isFalse);
      expect(find.text('màn cuộc gọi'), findsOneWidget);
    },
  );

  testWidgets('chưa xoá được dữ liệu người trước: không tạo WebView', (
    tester,
  ) async {
    final rig = _Rig();
    rig.data.error = StateError('xoá hỏng');
    await rig.open(tester);
    expect(_key('embedded_web_problem_cleanup'), findsOneWidget);
    expect(rig.views, isEmpty);
    // Xoá được rồi thì Thử lại mở bình thường.
    rig.data.error = null;
    await tester.tap(_key('embedded_web_retry'));
    await rig.pump(tester);
    expect(_key('fake_web'), findsOneWidget);
  });

  testWidgets(
    'khoá app đang che: gỡ khung web khỏi cây, mở khoá thì hiện lại',
    (tester) async {
      final rig = _Rig();
      await rig.open(tester);
      rig.locked.value = true;
      await rig.pump(tester);
      expect(_key('fake_web'), findsNothing);
      rig.locked.value = false;
      await rig.pump(tester);
      expect(_key('fake_web'), findsOneWidget);
      expect(rig.views, hasLength(1));
    },
  );

  testWidgets('hộp thoại của trang: nêu tên trang, trả đúng lựa chọn', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.open(tester);
    final dialogs = rig.view.dialogs!;

    final alerted = dialogs.alert('Đã lưu bài');
    await rig.pump(tester);
    expect(find.textContaining('autosocial.vpsttt.vn'), findsOneWidget);
    expect(find.text('Đã lưu bài'), findsOneWidget);
    await tester.tap(_key('embedded_web_alert_ok'));
    await rig.pump(tester);
    await alerted;

    final confirmed = dialogs.confirm('Xoá bài này?');
    await rig.pump(tester);
    await tester.tap(_key('webtui_dialog_confirm'));
    await rig.pump(tester);
    expect(await confirmed, isTrue);

    final cancelled = dialogs.confirm('Xoá bài khác?');
    await rig.pump(tester);
    await tester.tap(_key('webtui_dialog_cancel'));
    await rig.pump(tester);
    expect(await cancelled, isFalse);
  });

  testWidgets('trang gọi hộp thoại dồn dập: từ hộp thứ 4 trong 10 giây bị bỏ', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.open(tester);
    final dialogs = rig.view.dialogs!;
    for (var i = 0; i < 3; i++) {
      final result = dialogs.confirm('Lần $i');
      await rig.pump(tester);
      await tester.tap(_key('webtui_dialog_confirm'));
      await rig.pump(tester);
      expect(await result, isTrue);
    }
    final fourth = dialogs.confirm('Lần 4');
    await rig.pump(tester);
    expect(find.text('Lần 4'), findsNothing);
    expect(await fourth, isFalse);
  });

  testWidgets('trang muốn tải tệp: báo chưa hỗ trợ, trang vẫn mở', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.open(tester);
    rig.view.add(const EmbeddedWebDownloadBlocked());
    await rig.pump(tester);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(_key('fake_web'), findsOneWidget);
  });

  testWidgets('nền tối: màn lỗi vẫn đọc được, không vỡ bố cục', (tester) async {
    final rig = _Rig();
    await rig.open(tester, dark: true);
    rig.view.add(const EmbeddedWebLoadFailed(offline: false));
    await rig.pump(tester);
    expect(_key('embedded_web_problem_server'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
