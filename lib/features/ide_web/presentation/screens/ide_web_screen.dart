import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/platform/biometric_auth_service.dart';
import '../../../../core/privacy/background_privacy.dart';
import '../../../../core/security/active_call_tracker.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../l10n/app_strings.dart';
import '../../../auth/presentation/widgets/app_lock_gate.dart';
import '../../application/ide_web_access.dart';
import '../../application/ide_web_callback_inbox.dart';
import '../../application/ide_web_device_confirmation.dart';
import '../../application/ide_web_mic_guard.dart';
import '../../application/ide_web_prompter.dart';
import '../../application/ide_web_providers.dart';
import '../../application/ide_web_view_session.dart';
import '../controllers/ide_web_controller.dart';
import '../widgets/ide_web_confirm_view.dart';
import '../widgets/ide_web_entering_view.dart';
import '../widgets/ide_web_floating_back.dart';
import '../widgets/ide_web_prompt_sheet.dart';
import '../widgets/ide_web_state_view.dart';
import '../widgets/ide_web_top_bar.dart';

/// Màn VPSTTT IDE: các trạng thái mở và trang IDE nhúng. Màn tự kiểm lại quyền
/// (không tin việc ô có hiện hay không).
class IdeWebScreen extends ConsumerStatefulWidget {
  const IdeWebScreen({super.key});

  @override
  ConsumerState<IdeWebScreen> createState() => _IdeWebScreenState();
}

class _IdeWebScreenState extends ConsumerState<IdeWebScreen>
    with WidgetsBindingObserver
    implements IdeWebPrompter {
  late final IdeWebController _controller;
  bool _resumed = true;
  bool _locked = false;
  bool _routeCurrent = true;
  bool _popping = false;

  /// Người dùng đã quay lại app: từ đây màn không còn báo "đang hiện" (trang
  /// đang giữ ngầm không được nhận lại quyền micro / hỏi trong lúc màn đóng).
  bool _left = false;

  /// Phải đóng nhưng màn khác (cuộc gọi...) đang đè lên: đợi màn đó rời đi.
  bool _closeWhenCurrent = false;

  /// Bảng hỏi đang mở (tối đa một).
  ModalBottomSheetRoute<bool>? _dialog;

  /// Màn nhúng hiện nội dung dự án, câu trả lời AI và tệp kết quả: trong lúc
  /// màn đang hiện thì chặn chụp / quay (Android) và che khi quay (iPhone).
  static const _privacy = BackgroundPrivacyController();
  bool _secureHeld = false;

  /// Chủ máy đã xác nhận (vân tay / khuôn mặt / mã mở máy), còn hạn
  /// [ideConfirmWindow].
  /// Chưa xác nhận thì che trang như lớp khoá và chưa mở IDE.
  late final IdeDeviceConfirmation _confirmation;
  late final IdeWebCallbackInbox _inbox;

  /// Lượt của bộ đếm lúc màn này được xác nhận; bộ đếm bị xoá (đăng xuất, mất
  /// quyền IDE...) thì lượt đổi và màn coi như chưa xác nhận.
  int? _confirmedGeneration;
  bool get _confirmed => _confirmedGeneration == _confirmation.generation;

  /// Hộp hỏi của hệ thống đang mở.
  bool _confirming = false;
  DeviceConfirmResult? _confirmFailure;

  /// Đã tự hỏi một lần trong lượt che này: huỷ thì chờ người dùng bấm, không
  /// hỏi lặp.
  bool _autoAsked = false;
  bool _begun = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _resumed = !_isBackground(lifecycle);
    _confirmation = ref.read(ideDeviceConfirmationProvider);
    _inbox = ref.read(ideWebCallbackInboxProvider);
    if (_confirmation.isFresh) {
      _confirmedGeneration = _confirmation.generation;
    } else if (_confirmation.takeEntryFailure() case final failure?) {
      // Vừa hỏi lúc bấm mở mà máy không hỏi được: báo lý do, chờ người dùng
      // bấm Thử lại thay vì hỏi lần hai liền.
      _confirmFailure = failure;
      _autoAsked = true;
    }
    _controller = ref.read(ideWebControllerProvider.notifier)
      ..attachPrompter(this);
    // Vào lại trang đang giữ thì khung đầu đã có nội dung IDE: chặn chụp ngay.
    _holdSecureScreen(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _pushStatus();
      if (_confirmed) {
        _begin();
      } else {
        _maybeAskOwner();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _locked = AppLockScope.isObscured(context);
    _routeCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    _scheduleStatus();
    // Lớp khoá app vừa gỡ / màn đè lên vừa rời: giờ mới hỏi chủ máy.
    if (!_confirmed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAskOwner());
    }
    if (_closeWhenCurrent && _routeCurrent) {
      _closeWhenCurrent = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _pop());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.detachPrompter(this);
    _holdSecureScreen(false);
    _stopUsing();
    super.dispose();
  }

  /// Màn đã xác nhận và đang hiện ở trước (đang được dùng).
  bool _inUse = false;

  /// Theo dõi lúc màn thôi / bắt đầu được dùng. [front]: màn hiện ở trước, app
  /// không ở nền, không bị màn khác (cuộc gọi...) đè.
  void _trackUse(bool front) {
    if (!front) {
      _stopUsing();
      return;
    }
    if (!_inUse) {
      // Vừa hiện lại (về từ nền, màn đè vừa rời): quá hạn thì che lại; màn IDE
      // khác vừa xác nhận còn hạn thì nhận luôn, khỏi hỏi lần nữa.
      _recheckOwner();
      if (!_confirmed && !_confirming && _confirmation.isFresh) {
        _acceptConfirmation();
        // Mở IDE sau khi trạng thái "đang hiện" đã gửi đi (như lúc vào màn).
        scheduleMicrotask(() {
          if (mounted) _begin();
        });
      }
    }
    _inUse = _confirmed;
  }

  /// Màn vừa thôi được dùng (xuống nền, màn khác đè, rời màn): hạn xác nhận tính
  /// từ lúc này.
  void _stopUsing() {
    final generation = _confirmedGeneration;
    if (_inUse && generation != null) _confirmation.markUsed(generation);
    _inUse = false;
  }

  void _acceptConfirmation() {
    setState(() {
      _confirmedGeneration = _confirmation.generation;
      _confirmFailure = null;
    });
  }

  void _begin() {
    if (_begun || _left) return;
    _begun = true;
    unawaited(_controller.begin());
  }

  /// Tự hỏi một lần khi màn thật sự hiện: app ở trước, không bị lớp khoá app
  /// hay màn khác (cuộc gọi...) che.
  void _maybeAskOwner() {
    if (!mounted || _confirmed || _confirming || _autoAsked || _left) return;
    if (!_resumed || _locked || !_routeCurrent) return;
    _autoAsked = true;
    unawaited(_askOwner());
  }

  /// "Đăng nhập lại bằng mật khẩu" sau khi quét trục trặc: hỏi lại cho chắc
  /// (phiên IDE trên máy sẽ bị xoá), rồi xoá phiên và hỏi mã mở máy.
  Future<void> _fallbackOwner() async {
    if (_confirmed || _confirming || _left) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr('Đăng nhập lại bằng mật khẩu?', 'Sign in again with password?'),
        ),
        content: Text(
          tr(
            'Phiên VPSTTT IDE trên máy này sẽ bị xoá. Bạn sẽ đăng nhập lại bằng mật khẩu và mã 2 lớp, rồi bật lại Face ID / vân tay trong IDE.',
            'The VPSTTT IDE session on this phone will be removed. You will sign in again with your password and 2-step code, then turn Face ID / fingerprint back on in the IDE.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('Huỷ', 'Cancel')),
          ),
          TextButton(
            key: const Key('ide_web_confirm_fallback_ok'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Đăng nhập lại', 'Sign in again')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _askOwner(fallback: true);
  }

  Future<void> _askOwner({bool fallback = false}) async {
    if (_confirmed || _confirming || _left) return;
    final generation = _confirmation.generation;
    final wasClosed = ref.read(ideWebControllerProvider) is IdeWebClosed;
    setState(() {
      _confirming = true;
      _confirmFailure = null;
    });
    DeviceConfirmResult result;
    try {
      final ask = fallback
          ? ref.read(ideDeviceFallbackProvider)
          : ref.read(ideDeviceConfirmerProvider);
      result = await ask(ideConfirmReason());
    } on Object {
      result = DeviceConfirmResult.unavailable;
    }
    if (!mounted) return;
    setState(() => _confirming = false);
    if (_left) {
      if (ref.read(ideWebControllerProvider) is IdeWebClosed) _pop();
      return;
    }
    // Trong lúc hỏi thì đăng xuất / đổi tài khoản / mất quyền: lần xác nhận
    // này thuộc phiên cũ, không tính.
    if (_confirmation.generation != generation) {
      result = DeviceConfirmResult.cancelled;
    }
    // Trang bị đóng trong lúc hỏi (cổng xoá phiên IDE, đăng xuất...): xác nhận
    // xong thì mở lượt mới (trang đăng nhập), không thì đóng màn.
    final closed =
        !wasClosed && ref.read(ideWebControllerProvider) is IdeWebClosed;
    if (closed && result != DeviceConfirmResult.ok) {
      _pop();
      return;
    }
    if (closed) _begun = false;
    if (result != DeviceConfirmResult.ok) {
      setState(
        () => _confirmFailure = result == DeviceConfirmResult.cancelled
            ? null
            : result,
      );
      return;
    }
    _confirmation.markConfirmed();
    _acceptConfirmation();
    _pushStatus();
    _begin();
  }

  /// Quay lại khi đã quá hạn [ideConfirmWindow], hoặc lần xác nhận đã bị xoá (mất quyền
  /// IDE...): che lại và hỏi lại.
  void _recheckOwner() {
    if (_confirmedGeneration == null) return;
    if (_confirmed && _confirmation.isFresh) return;
    setState(() {
      _confirmedGeneration = null;
      _confirmFailure = null;
      _autoAsked = false;
    });
    dismiss();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAskOwner());
  }

  void _holdSecureScreen(bool hold) {
    if (hold == _secureHeld) return;
    _secureHeld = hold;
    unawaited(
      hold ? _privacy.acquireSecureScreen() : _privacy.releaseSecureScreen(),
    );
  }

  // `inactive` một mình (hộp sinh trắc, thanh thông báo) không phải xuống nền.
  static bool _isBackground(AppLifecycleState? state) =>
      state == AppLifecycleState.paused ||
      state == AppLifecycleState.hidden ||
      state == AppLifecycleState.detached;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Hạn xác nhận tính từ lúc xuống nền; quay lại thì kiểm hạn ([_trackUse]).
    if (_isBackground(state)) {
      _resumed = false;
    } else if (state == AppLifecycleState.resumed) {
      _resumed = true;
    } else {
      return;
    }
    _pushStatus();
    if (_resumed && !_confirmed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAskOwner());
    }
  }

  void _scheduleStatus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pushStatus();
    });
  }

  void _pushStatus() {
    // Hộp xác nhận của chính màn này không tính là rời màn, trừ khi màn khác
    // đè lên cả hộp.
    final shown = !_left && (_routeCurrent || (_dialog?.isCurrent ?? false));
    _holdSecureScreen(shown);
    _trackUse(shown && _resumed);
    _controller.updateStatus(
      IdeWebScreenStatus(
        // Chưa xác nhận: trang đang giữ ngầm vẫn giữ ngầm, không được báo "trở lại".
        visible: shown && _confirmed,
        resumed: _resumed,
        // Chưa xác nhận chủ máy: như lớp khoá (micro dừng, cầu nối / hộp hỏi bị chặn).
        locked: _locked || !_confirmed,
        inCall: ref.read(activeCallTrackerProvider).isNotEmpty,
      ),
    );
  }

  @override
  Future<bool> confirm(IdeWebPrompt prompt) async {
    if (!mounted || _dialog != null || !_confirmed) return false;
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = ideWebPromptRoute(
      context: context,
      prompt: prompt,
      host: ref.read(ideWebHostPolicyProvider)?.host ?? '',
      onVisibilityChanged: _scheduleStatus,
    );
    _dialog = route;
    try {
      return await navigator.push(route) ?? false;
    } finally {
      if (identical(_dialog, route)) _dialog = null;
      if (mounted) _scheduleStatus();
    }
  }

  @override
  void dismiss() {
    final route = _dialog;
    if (route == null || !route.isActive) return;
    route.navigator?.removeRoute(route);
  }

  @override
  void close() => _pop();

  void _pop() {
    if (!mounted || _popping) return;
    dismiss();
    if (ModalRoute.of(context)?.isCurrent == false) {
      // `pop` gỡ màn trên cùng, có thể là màn cuộc gọi.
      _closeWhenCurrent = true;
      return;
    }
    _popping = true;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      // Màn mở thẳng (không có màn trước): về trang chủ.
      context.go('/');
    }
  }

  Future<void> _onBack() async {
    if (_confirmed &&
        ref.read(ideWebControllerProvider) is IdeWebReady &&
        await _controller.goBack()) {
      return;
    }
    if (mounted) await _leave();
  }

  /// Quay lại app: trang IDE đang hiện thì giữ sống (lần sau vào khỏi đăng
  /// nhập), chưa có trang thì huỷ lượt; trạng thái `IdeWebClosed` tự đóng màn.
  Future<void> _leave() async {
    if (_left) return;
    _stopUsing();
    _left = true;
    // Rời màn khi chưa xác nhận: kết quả đăng nhập đang chờ chưa ai nhận, bỏ
    // đi, không để nó chặn lần đăng nhập sau hay đóng nhầm trang đang giữ.
    if (!_begun) _inbox.clear();
    final pop = await _controller.leave();
    // Trang đã đóng sẵn (cổng xoá phiên lúc đang hỏi): huỷ lượt không đổi trạng
    // thái nên không có sự kiện `IdeWebClosed` mới, tự đóng màn.
    if (pop || ref.read(ideWebControllerProvider) is IdeWebClosed) _pop();
  }

  /// Đang nối tới máy chủ, chưa có trang.
  static bool _entering(IdeWebState state) =>
      state is IdeWebLoading || state is IdeWebClosed;

  Widget _page(IdeWebViewSession session) => ValueListenableBuilder<bool>(
    valueListenable: session.shown,
    // Bàn phím đo theo màn (thân Scaffold đã trừ phần bàn phím).
    builder: (_, shown, view) => Stack(
      children: [
        Positioned.fill(child: view!),
        // Màn chờ còn che thì đã có "Huỷ"; nút nổi hiện khi trang đã hiện.
        if (shown)
          Positioned.fill(
            child: IdeWebFloatingBack(
              onPressed: () => unawaited(_leave()),
              capturing: session.capturing,
              // Bàn phím mở: nút không che ô nhập của IDE (Back vẫn dùng được);
              // chỉ báo thu vẫn hiện.
              showBack: MediaQuery.viewInsetsOf(context).bottom == 0,
            ),
          ),
      ],
    ),
    child: KeyedSubtree(
      key: const Key('ide_web_view'),
      child: session.view.build(),
    ),
  );

  /// Màn đang mở: một chỗ cố định trong cây cho cả lúc nối máy chủ lẫn lúc trang
  /// đang tải, để vòng xoay và thanh tiến độ chạy liền, không dựng lại.
  Widget _cover(IdeWebState state) {
    final session = switch (state) {
      IdeWebReady(:final session) when !_locked => session,
      _ => null,
    };
    return ListenableBuilder(
      listenable: Listenable.merge([session?.shown, session?.progress]),
      builder: (context, _) {
        final Widget child;
        if (_entering(state)) {
          child = IdeWebEnteringView(
            key: const Key('ide_web_loading'),
            onCancel: () => unawaited(_leave()),
          );
        } else if (session != null && !session.shown.value) {
          child = IdeWebEnteringView(
            key: const Key('ide_web_loading'),
            percent: session.progress.value,
            onCancel: () => unawaited(_leave()),
          );
        } else {
          child = const SizedBox.shrink();
        }
        return AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          layoutBuilder: (current, previous) =>
              Stack(fit: StackFit.expand, children: [...previous, ?current]),
          child: child,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<IdeWebState>(ideWebControllerProvider, (_, next) {
      // Đang hỏi chủ máy: cổng có thể vừa xoá phiên IDE (không quét được
      // vân tay) và đóng trang; hỏi xong [_askOwner] tự mở lại hoặc đóng màn.
      if (next is! IdeWebClosed || (_confirming && !_left)) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _pop());
    });
    ref.listen<Set<String>>(activeCallTrackerProvider, (_, _) => _pushStatus());
    // Mất quyền / phiên chat: provider của bộ điều khiển tự canh (cả khi trang
    // đang giữ mà không có màn).
    final enabled = ref.watch(ideWebEnabledProvider);
    final current = ref.watch(ideWebControllerProvider);
    final state = enabled ? current : const IdeWebDisabled();
    // Tắt / hết quyền thì báo luôn, không bắt xác nhận vô ích.
    final gated = !_confirmed && state is! IdeWebDisabled;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_onBack());
      },
      child: Scaffold(
        backgroundColor: WebTuiColors.of(context).background,
        // Trang IDE hiện thì bỏ thanh trên cho trang tràn màn; nút quay lại nổi
        // ở góc dưới trái. Lớp khoá chờ chủ máy cũng không có thanh trên (như
        // khoá app của hệ thống): "Quay lại" nằm dưới nút Mở khoá.
        appBar: _entering(state) || state is IdeWebReady || gated
            ? null
            : IdeWebTopBar(onClose: () => unawaited(_leave())),
        // Chưa xác nhận chủ máy: không dựng khung native (trang vẫn sống). Lớp
        // khoá tràn cả vùng thanh trạng thái (tự lo vùng an toàn).
        body: gated
            ? IdeWebConfirmView(
                busy: _confirming,
                failure: _confirmFailure,
                biometry:
                    ref.watch(ideDeviceBiometryProvider).valueOrNull ??
                    DeviceBiometry.none,
                onConfirm: () => unawaited(_askOwner()),
                onFallback: () => unawaited(_fallbackOwner()),
                onClose: () => unawaited(_leave()),
              )
            : Stack(
                children: [
                  Positioned.fill(
                    child: SafeArea(
                      child: switch (state) {
                        // Lớp khoá đang che: gỡ khung native khỏi cây (trang vẫn
                        // sống).
                        IdeWebReady() when _locked => const SizedBox.expand(),
                        IdeWebReady(:final session) => _page(session),
                        _ when _entering(state) => const SizedBox.expand(),
                        _ => IdeWebStateView(
                          state: state,
                          onRetry: () => unawaited(_controller.open()),
                          onClose: () => unawaited(_leave()),
                        ),
                      },
                    ),
                  ),
                  // Màn đang mở tràn cả vùng thanh trạng thái (như lớp khoá),
                  // che trang IDE tới khi trang tải xong rồi mờ dần.
                  Positioned.fill(child: _cover(state)),
                ],
              ),
      ),
    );
  }
}
