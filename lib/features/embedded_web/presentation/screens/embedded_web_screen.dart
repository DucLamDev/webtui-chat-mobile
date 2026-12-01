import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../design_system/components/webtui_dialogs.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../../auth/presentation/widgets/app_lock_gate.dart';
import '../../../ide_web/application/ide_web_providers.dart';
import '../../../ide_web/presentation/widgets/ide_web_back_button.dart';
import '../../../ide_web/presentation/widgets/ide_web_floating_back.dart';
import '../../application/embedded_web_access.dart';
import '../../application/embedded_web_view.dart';
import '../../domain/embedded_web_page.dart';

/// Chỗ đậu nút quay lại, nhớ riêng cho từng trang nhúng suốt lúc app chạy.
final embeddedWebBackDockProvider =
    StateProvider.family<IdeWebBackDock, String>(
      (_, _) => IdeWebBackDock.initial,
    );

/// Vì sao trang chưa hiện được.
enum EmbeddedWebProblem {
  /// Tính năng tắt / không có quyền / nền tảng không có WebView.
  unavailable,

  /// Phiên chat đã hết.
  signedOut,

  /// Chưa xoá được dữ liệu trang của tài khoản trước trên máy.
  cleanup,

  /// Mất mạng.
  offline,

  /// Máy chủ của trang không trả lời / chứng chỉ sai.
  server,

  /// Tiến trình dựng trang đã chết.
  crashed,

  /// Trang tự chuyển sang địa chỉ ngoài phạm vi, app đã dừng.
  leftScope,
}

/// Màn trang web nhúng (trang quản trị, AutoSocial): trang chiếm trọn màn,
/// nút tròn quay lại kéo được như màn IDE. Người dùng đăng nhập ngay trong trang
/// (phiên lưu trong WebView); đăng xuất / đổi tài khoản chat thì app đóng màn và
/// xoá dữ liệu WebView (bộ dọn chung với IDE).
class EmbeddedWebScreen extends ConsumerStatefulWidget {
  const EmbeddedWebScreen({required this.pageProvider, super.key});

  /// Trang cần mở; `null` = tính năng tắt / không có quyền.
  final ProviderListenable<EmbeddedWebPage?> pageProvider;

  @override
  ConsumerState<EmbeddedWebScreen> createState() => _EmbeddedWebScreenState();
}

class _EmbeddedWebScreenState extends ConsumerState<EmbeddedWebScreen>
    implements EmbeddedWebDialogs {
  /// Tối đa 3 hộp thoại (và 3 lần mở trình duyệt) của trang trong 10 giây; quá
  /// thì bỏ qua (trang gọi `alert` liên tục không giam được người dùng).
  static const _dialogBurst = 3;
  static const _dialogWindow = Duration(seconds: 10);
  static const _maxDialogChars = 2000;

  EmbeddedWebPage? _page;
  EmbeddedWebView? _view;
  StreamSubscription<EmbeddedWebEvent>? _events;
  void Function()? _unregisterCleaner;
  EmbeddedWebProblem? _problem;
  Uri? _leftUri;
  bool _opening = true;
  bool _loading = true;
  int _progress = 0;
  bool _locked = false;
  bool _popping = false;

  /// Phải đóng nhưng màn khác (phòng chat mở từ thông báo, cuộc gọi...) đang đè
  /// lên: đợi màn đó rời đi rồi mới pop (go_router chỉ biết trang bị bỏ qua pop;
  /// gỡ thẳng bằng removeRoute thì nó dựng lại màn này khi người dùng lùi).
  bool _closeWhenCurrent = false;
  bool _dialogOpen = false;
  DialogRoute<Object?>? _dialogRoute;
  final _dialogTimes = <DateTime>[];
  final _externalTimes = <DateTime>[];
  final _noCapture = ValueNotifier<bool>(false);

  /// Tăng mỗi lần mở lại / huỷ: bước bất đồng bộ cũ không được ghi đè.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_open());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _locked = AppLockScope.isObscured(context);
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    if (_closeWhenCurrent && current) {
      _closeWhenCurrent = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _close());
    }
  }

  @override
  void dispose() {
    _generation++;
    _unregisterCleaner?.call();
    _unregisterCleaner = null;
    unawaited(_teardownView());
    _noCapture.dispose();
    super.dispose();
  }

  bool _isCurrent(int generation) => mounted && generation == _generation;

  Future<void> _open() async {
    final generation = ++_generation;
    await _teardownView();
    if (!_isCurrent(generation)) return;
    setState(() {
      _problem = null;
      _leftUri = null;
      _opening = true;
      _loading = true;
      _progress = 0;
    });
    final page = ref.read(widget.pageProvider);
    if (page == null) {
      _fail(EmbeddedWebProblem.unavailable);
      return;
    }
    _page = page;
    final session = await ref.read(ideWebSessionReaderProvider).capture();
    if (!_isCurrent(generation)) return;
    if (session == null) {
      _fail(EmbeddedWebProblem.signedOut);
      return;
    }
    final cleaner = ref.read(ideWebSessionCleanerProvider);
    // Dữ liệu WebView của tài khoản khác (hoặc lần xoá dở) phải xoá xong trước
    // khi tạo WebView; đánh dấu "đang dùng" để đăng xuất thì xoá.
    final prepared = await cleaner.prepareFor(session.owner);
    if (!_isCurrent(generation)) return;
    if (!prepared) {
      _fail(EmbeddedWebProblem.cleanup);
      return;
    }
    // Đăng xuất / đổi tài khoản trong lúc đang dọn: không tạo WebView cho
    // phiên đã hết (bộ dọn vừa xoá xong dữ liệu).
    final stillSignedIn = await ref
        .read(ideWebSessionReaderProvider)
        .isCurrent(session);
    if (!_isCurrent(generation)) return;
    if (!stillSignedIn) {
      _fail(EmbeddedWebProblem.signedOut);
      return;
    }
    _unregisterCleaner ??= cleaner.registerOpenView(_closeForSignOut);
    final view = ref.read(embeddedWebViewFactoryProvider)(page);
    _view = view;
    _events = view.events.listen(_onEvent);
    try {
      await view.attach(this);
      if (!_isCurrent(generation)) return;
      await view.load(page.startUri);
    } on Object {
      if (_isCurrent(generation)) _fail(EmbeddedWebProblem.server);
      return;
    }
    if (_isCurrent(generation)) setState(() => _opening = false);
  }

  Future<void> _teardownView() async {
    final view = _view;
    final events = _events;
    _view = null;
    _events = null;
    // Ngừng nhận sự kiện ngay (phần đồng bộ của cancel); không đợi kết quả
    // trước khi huỷ WebView: trang phải dừng càng sớm càng tốt.
    unawaited(events?.cancel());
    await view?.dispose();
  }

  void _fail(EmbeddedWebProblem problem, {Uri? left}) {
    if (!mounted) return;
    setState(() {
      _problem = problem;
      _leftUri = left;
      _opening = false;
      _loading = false;
    });
  }

  void _onEvent(EmbeddedWebEvent event) {
    if (!mounted) return;
    switch (event) {
      case EmbeddedWebProgress(:final percent):
        setState(() {
          _progress = percent.clamp(0, 100);
          _loading = percent < 100;
        });
      case EmbeddedWebLoaded():
        setState(() {
          _loading = false;
          // Tải lại được sau lỗi mạng / máy chủ: bỏ thông báo lỗi.
          if (_problem == EmbeddedWebProblem.offline ||
              _problem == EmbeddedWebProblem.server) {
            _problem = null;
          }
        });
      case EmbeddedWebLoadFailed(:final offline):
        _fail(offline ? EmbeddedWebProblem.offline : EmbeddedWebProblem.server);
      case EmbeddedWebOpenExternal(:final uri):
        // Trang tự chuyển hướng ra ngoài liên tục (lỗi / trang xấu) không được
        // mở trình duyệt dồn dập, nhất là khi màn đang bị che.
        if (_allowBurst(_externalTimes)) unawaited(_openExternal(uri));
      case EmbeddedWebCloseRequested():
        _close();
      case EmbeddedWebLeftScope(:final uri):
        _fail(EmbeddedWebProblem.leftScope, left: uri);
      case EmbeddedWebRendererGone():
        _fail(EmbeddedWebProblem.crashed);
        // Huỷ ở nhịp sau: đang ở trong lúc WebView phát sự kiện.
        scheduleMicrotask(() => unawaited(_teardownView()));
      case EmbeddedWebDownloadBlocked():
        _snack(
          tr(
            'Chưa tải được tệp ngay trong app. Hãy mở trang này trên máy tính để tải.',
            'Downloads are not supported in the app yet. Open this page on a computer to download.',
          ),
        );
    }
  }

  Future<void> _openExternal(Uri uri) async {
    final opened = await ref
        .read(externalUrlLauncherProvider)
        .open(uri.toString());
    if (!opened && mounted) {
      _snack(tr('Không mở được liên kết.', 'Could not open the link.'));
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _retry() async {
    final view = _view;
    final problem = _problem;
    if (view != null &&
        (problem == EmbeddedWebProblem.offline ||
            problem == EmbeddedWebProblem.server)) {
      setState(() {
        _problem = null;
        _loading = true;
        _progress = 0;
      });
      try {
        await view.reload();
      } on Object {
        _fail(EmbeddedWebProblem.server);
      }
      return;
    }
    await _open();
  }

  /// Về trang đầu sau khi trang chạy ra ngoài phạm vi: tạo WebView mới để lịch
  /// sử lùi không còn trang lạ (Android lùi về trang cũ không qua luật điều
  /// hướng). Phiên đăng nhập nằm trong kho WebView nên không mất.
  Future<void> _backToStart() => _open();

  Future<void> _onBack() async {
    final view = _view;
    if (view != null && _problem == null && await view.goBack()) return;
    _close();
  }

  /// Đăng xuất / đổi tài khoản chat: dừng trang trước khi bộ dọn xoá dữ liệu
  /// (trang còn sống có thể ghi lại cookie), rồi đóng màn.
  Future<void> _closeForSignOut() async {
    _generation++;
    await _teardownView();
    if (mounted) _close();
  }

  void _close() {
    if (!mounted || _popping) return;
    _dismissDialog();
    if (ModalRoute.of(context)?.isCurrent == false) {
      // Màn khác đang đè lên: không pop nhầm màn trên; đóng khi màn này lại ở
      // trên cùng (đăng xuất thì WebView đã huỷ trước, không còn gì chạy ngầm).
      _closeWhenCurrent = true;
      return;
    }
    final navigator = Navigator.of(context);
    _popping = true;
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      // Màn mở thẳng (không có màn trước): về trang chủ.
      context.go('/');
    }
  }

  /// Gỡ hộp thoại của trang đang mở (nếu có), không đụng màn khác.
  void _dismissDialog() {
    final route = _dialogRoute;
    _dialogRoute = null;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  Future<T?> _showPageDialog<T>(WidgetBuilder builder) {
    final route = DialogRoute<T>(context: context, builder: builder);
    _dialogRoute = route;
    return Navigator.of(context, rootNavigator: true).push(route).whenComplete(
      () {
        if (identical(_dialogRoute, route)) _dialogRoute = null;
      },
    );
  }

  bool _allowDialog() => !_dialogOpen && _allowBurst(_dialogTimes);

  /// Màn khác (cuộc gọi, khoá app...) đang đè lên thì trang không được bật hộp
  /// thoại / trình duyệt lên trên; màn đang hiện thì tối đa [_dialogBurst] lần
  /// trong [_dialogWindow].
  bool _allowBurst(List<DateTime> times) {
    if (!mounted || _locked || ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final now = DateTime.now();
    times.removeWhere((t) => now.difference(t) > _dialogWindow);
    if (times.length >= _dialogBurst) return false;
    times.add(now);
    return true;
  }

  String _dialogTitle() => tr(
    'Trang ${_page?.host ?? ''} cho biết',
    'The page ${_page?.host ?? ''} says',
  );

  static String _trimMessage(String message) => message.length > _maxDialogChars
      ? '${message.substring(0, _maxDialogChars)}…'
      : message;

  @override
  Future<void> alert(String message) async {
    if (!_allowDialog()) return;
    _dialogOpen = true;
    try {
      await _showPageDialog<void>(
        (context) => WebTuiDialog(
          title: _dialogTitle(),
          message: _trimMessage(message),
          actions: [
            WebTuiDialogAction(
              key: const Key('embedded_web_alert_ok'),
              label: tr('Đã hiểu', 'OK'),
              primary: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      );
    } finally {
      _dialogOpen = false;
    }
  }

  @override
  Future<bool> confirm(String message) async {
    if (!_allowDialog()) return false;
    _dialogOpen = true;
    try {
      final confirmed = await _showPageDialog<bool>(
        (context) => WebTuiDialog(
          title: _dialogTitle(),
          message: _trimMessage(message),
          actions: [
            WebTuiDialogAction(
              key: const Key('webtui_dialog_cancel'),
              label: tr('Huỷ', 'Cancel'),
              onPressed: () => Navigator.of(context).pop(false),
            ),
            WebTuiDialogAction(
              key: const Key('webtui_dialog_confirm'),
              label: tr('Đồng ý', 'OK'),
              primary: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      );
      return confirmed ?? false;
    } finally {
      _dialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final page = _page ?? ref.watch(widget.pageProvider);
    final view = _view;
    final problem = _problem;
    // Lỗi tải (mạng, máy chủ, ra ngoài phạm vi) phủ lên trang; trang vẫn sống
    // để thử lại. Các lỗi khác chưa có trang.
    final showView = view != null && !_locked;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_onBack());
      },
      child: Scaffold(
        backgroundColor: c.background,
        body: SafeArea(
          child: Semantics(
            label: page?.title,
            container: true,
            explicitChildNodes: true,
            child: Stack(
              children: [
                if (showView)
                  Positioned.fill(
                    child: KeyedSubtree(
                      key: Key('embedded_web_view_${page?.id ?? ''}'),
                      child: view.build(),
                    ),
                  ),
                if (showView && _loading && problem == null)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: LinearProgressIndicator(
                      key: const Key('embedded_web_progress'),
                      minHeight: 2,
                      value: _progress > 0 ? _progress / 100 : null,
                      color: c.primary,
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                if (_opening && problem == null)
                  Center(
                    child: CircularProgressIndicator(
                      key: const Key('embedded_web_opening'),
                      color: c.primary,
                    ),
                  ),
                if (problem != null)
                  Positioned.fill(
                    child: ColoredBox(
                      color: c.background,
                      child: _ProblemView(
                        problem: problem,
                        title: page?.title ?? '',
                        leftUri: _leftUri,
                        onRetry: () => unawaited(_retry()),
                        onBackToStart: () => unawaited(_backToStart()),
                        onOpenExternal: (uri) => unawaited(_openExternal(uri)),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: IdeWebFloatingBack(
                    onPressed: _close,
                    capturing: _noCapture,
                    // Bàn phím mở: nút không che ô nhập của trang (Back của
                    // máy vẫn dùng được).
                    showBack: !keyboardOpen,
                    dockProvider: embeddedWebBackDockProvider(page?.id ?? ''),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProblemView extends StatelessWidget {
  const _ProblemView({
    required this.problem,
    required this.title,
    required this.leftUri,
    required this.onRetry,
    required this.onBackToStart,
    required this.onOpenExternal,
  });

  final EmbeddedWebProblem problem;
  final String title;
  final Uri? leftUri;
  final VoidCallback onRetry;
  final VoidCallback onBackToStart;
  final ValueChanged<Uri> onOpenExternal;

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final (icon, heading, message) = switch (problem) {
      EmbeddedWebProblem.unavailable => (
        Icons.block_rounded,
        tr('Chưa mở được $title', 'Cannot open $title').trim(),
        tr(
          'Tính năng này chưa bật cho tài khoản hoặc máy chủ của bạn.',
          'This feature is not enabled for your account or server.',
        ),
      ),
      EmbeddedWebProblem.signedOut => (
        Icons.lock_outline_rounded,
        tr('Phiên đăng nhập đã hết', 'Your session has ended'),
        tr(
          'Đăng nhập lại ứng dụng rồi mở lại trang.',
          'Sign in to the app again, then reopen the page.',
        ),
      ),
      EmbeddedWebProblem.cleanup => (
        Icons.cleaning_services_rounded,
        tr('Chưa dọn xong dữ liệu cũ', 'Old data not cleared yet'),
        tr(
          'App cần xoá dữ liệu trang của tài khoản trước trên máy này rồi mới mở. Thử lại sau giây lát.',
          'The app must clear the previous account\'s page data on this device first. Try again in a moment.',
        ),
      ),
      EmbeddedWebProblem.offline => (
        Icons.wifi_off_rounded,
        tr('Không có kết nối mạng', 'No network connection'),
        tr(
          'Kiểm tra mạng của máy rồi thử lại.',
          'Check your network connection and try again.',
        ),
      ),
      EmbeddedWebProblem.server => (
        Icons.cloud_off_rounded,
        tr('Trang chưa trả lời', 'The page is not responding'),
        tr(
          '$title đang không truy cập được. Thử lại sau ít phút.',
          '$title cannot be reached right now. Try again in a few minutes.',
        ),
      ),
      EmbeddedWebProblem.crashed => (
        Icons.refresh_rounded,
        tr('Trang đã dừng', 'The page stopped'),
        tr(
          'Trang bị đóng do thiếu bộ nhớ hoặc gặp lỗi. Mở lại để tiếp tục.',
          'The page was closed because of low memory or an error. Reopen it to continue.',
        ),
      ),
      EmbeddedWebProblem.leftScope => (
        Icons.open_in_new_rounded,
        tr('Trang chuyển ra ngoài app', 'The page moved outside the app'),
        tr(
          'Trang vừa chuyển sang địa chỉ khác nên app đã dừng lại. Bạn có thể mở địa chỉ đó bằng trình duyệt.',
          'The page moved to another address, so the app stopped it. You can open that address in a browser.',
        ),
      ),
    };
    final left = leftUri;
    final canRetry =
        problem != EmbeddedWebProblem.unavailable &&
        problem != EmbeddedWebProblem.signedOut;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          WebTuiSpacing.xl,
          WebTuiSpacing.xl,
          WebTuiSpacing.xl,
          // Chừa chỗ cho nút tròn quay lại ở góc dưới.
          IdeWebBackButton.size + WebTuiSpacing.xl * 2,
        ),
        child: Column(
          key: Key('embedded_web_problem_${problem.name}'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: c.textMuted),
            const SizedBox(height: WebTuiSpacing.md),
            Text(
              heading,
              textAlign: TextAlign.center,
              style: WebTuiTypography.titleMedium.copyWith(
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: WebTuiSpacing.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: WebTuiTypography.bodyMedium.copyWith(color: c.textMuted),
            ),
            const SizedBox(height: WebTuiSpacing.lg),
            if (problem == EmbeddedWebProblem.leftScope) ...[
              if (left != null &&
                  (left.scheme == 'https' || left.scheme == 'http'))
                FilledButton(
                  key: const Key('embedded_web_open_external'),
                  onPressed: () => onOpenExternal(left),
                  child: Text(tr('Mở bằng trình duyệt', 'Open in browser')),
                ),
              const SizedBox(height: WebTuiSpacing.sm),
              TextButton(
                key: const Key('embedded_web_back_to_start'),
                onPressed: onBackToStart,
                child: Text(tr('Về trang đầu', 'Back to start')),
              ),
            ] else if (canRetry)
              FilledButton(
                key: const Key('embedded_web_retry'),
                onPressed: onRetry,
                child: Text(
                  problem == EmbeddedWebProblem.crashed
                      ? tr('Mở lại', 'Reopen')
                      : tr('Thử lại', 'Retry'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
