import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/logging/redacting_logger.dart';
import '../../../../core/media/exclusive_media_playback.dart';
import '../../../../core/platform/external_url_launcher.dart';
import '../../../../core/result/result.dart';
import '../../application/ide_web_access.dart';
import '../../application/ide_web_bridge_dispatcher.dart';
import '../../application/ide_web_callback_inbox.dart';
import '../../application/ide_web_device_confirmation.dart';
import '../../application/ide_web_device_keys.dart';
import '../../application/ide_web_entry_log.dart';
import '../../application/ide_web_load_stats.dart';
import '../../application/ide_web_mic_guard.dart';
import '../../application/ide_web_prompter.dart';
import '../../application/ide_web_providers.dart';
import '../../application/ide_web_rate_limiter.dart';
import '../../application/ide_web_session_cleaner.dart';
import '../../application/ide_web_use_cases.dart';
import '../../application/ide_web_view.dart';
import '../../application/ide_web_view_session.dart';
import '../../domain/ide_web_failure.dart';
import '../../domain/ide_web_host_policy.dart';
import '../../domain/ide_web_launch.dart';
import '../../domain/ide_web_ports.dart';
import 'ide_web_prewarmer.dart';

sealed class IdeWebState {
  const IdeWebState();
}

final class IdeWebLoading extends IdeWebState {
  const IdeWebLoading();
}

final class IdeWebWaitingBrowser extends IdeWebState {
  const IdeWebWaitingBrowser();
}

final class IdeWebReady extends IdeWebState {
  const IdeWebReady(this.session);

  final IdeWebViewSession session;
}

final class IdeWebUnavailable extends IdeWebState {
  const IdeWebUnavailable({this.rateLimited = false});

  final bool rateLimited;
}

final class IdeWebDisabled extends IdeWebState {
  const IdeWebDisabled();
}

final class IdeWebNotAllowed extends IdeWebState {
  const IdeWebNotAllowed();
}

final class IdeWebExpired extends IdeWebState {
  const IdeWebExpired();
}

final class IdeWebViewTooOld extends IdeWebState {
  const IdeWebViewTooOld();
}

/// Màn phải đóng (người dùng huỷ, phiên chat kết thúc).
final class IdeWebClosed extends IdeWebState {
  const IdeWebClosed();
}

/// Mọi thứ màn IDE cần, gom một chỗ để test thay được từng phần.
final class IdeWebControllerDeps {
  const IdeWebControllerDeps({
    required this.start,
    required this.complete,
    required this.cancel,
    required this.sessions,
    required this.cleaner,
    required this.inbox,
    required this.browser,
    required this.keys,
    required this.newFileSaver,
    required this.micPermission,
    required this.limiter,
    required this.viewFactory,
    required this.policy,
    required this.appInfo,
    required this.launcher,
    required this.logger,
    this.loadStats,
    this.entryLog,
    this.loadStatsSettle = const Duration(milliseconds: 1500),
    this.loadStatsPoll = const Duration(milliseconds: 500),
    this.signHold = ideWebSignHold,
  });

  final StartIdeWebUseCase start;
  final CompleteIdeWebUseCase complete;
  final CancelIdeWebUseCase cancel;
  final IdeWebSessionReader sessions;
  final IdeWebSessionCleaner cleaner;
  final IdeWebCallbackInbox inbox;
  final IdeWebBrowser browser;
  final IdeWebDeviceKeys keys;
  final IdeWebFileSaver Function() newFileSaver;
  final IdeWebMicPermission micPermission;
  final IdeWebRateLimiter limiter;
  final IdeWebViewFactory viewFactory;
  final IdeWebHostPolicy? Function() policy;
  final IdeWebAppInfo appInfo;
  final ExternalUrlLauncher launcher;
  final RedactingLogger logger;

  /// Nơi ghi số liệu lần tải (chỉ trong bộ nhớ); `null` = không đo.
  final IdeWebLoadStatsNotifier? loadStats;

  /// Nhật ký các lần vào IDE (chỉ trong bộ nhớ); `null` = không ghi.
  final IdeWebEntryLogNotifier? entryLog;
  final Duration loadStatsSettle;
  final Duration loadStatsPoll;

  /// Lệnh ký đăng nhập lúc màn không được xem chờ tối đa chừng này.
  final Duration signHold;
}

/// Trang tải sẵn / đang giữ xin ký đăng nhập khi người dùng chưa xem IDE: giữ
/// lệnh ký chừng này để chờ người dùng vào (thử thách của IDE sống khoảng 2
/// phút). Quá hạn thì huỷ, lần vào sau tải lại trang đăng nhập để có thử
/// thách mới.
const ideWebSignHold = Duration(seconds: 90);

/// Bắt đầu tải trang sẵn mà người dùng không vào thì đóng sau chừng này (tiết
/// kiệm pin / bộ nhớ, và trang đăng nhập cũng hết hạn).
const ideWebPrewarmIdle = Duration(minutes: 10);

/// Trang chết lại trong khoảng này sau lần tự mở lại: thôi tự mở, chờ người
/// dùng bấm Thử lại (tránh vòng mở / chết liên tục).
const ideWebPageGoneRetryWindow = Duration(minutes: 1);

/// Quay lại app thì đợi chừng này rồi mới tự mở lại trang: lớp khoá app chỉ vào
/// trạng thái màn ở khung vẽ sau lượt báo "đã quay lại".
const ideWebReopenDelay = Duration(milliseconds: 300);

final ideWebControllerDepsProvider = Provider.autoDispose<IdeWebControllerDeps>(
  (ref) => IdeWebControllerDeps(
    start: ref.watch(startIdeWebUseCaseProvider),
    complete: ref.watch(completeIdeWebUseCaseProvider),
    cancel: ref.watch(cancelIdeWebUseCaseProvider),
    sessions: ref.watch(ideWebSessionReaderProvider),
    cleaner: ref.watch(ideWebSessionCleanerProvider),
    inbox: ref.watch(ideWebCallbackInboxProvider),
    browser: ref.watch(ideWebBrowserProvider),
    keys: ref.watch(ideWebDeviceKeysProvider),
    newFileSaver: ref.watch(ideWebFileSaverFactoryProvider),
    micPermission: ref.watch(ideWebMicPermissionProvider),
    limiter: ref.watch(ideWebRateLimiterProvider),
    viewFactory: ref.watch(ideWebViewFactoryProvider),
    policy: () => ref.read(ideWebHostPolicyProvider),
    appInfo: ref.watch(ideWebAppInfoProvider),
    launcher: ref.watch(externalUrlLauncherProvider),
    logger: ref.watch(redactingLoggerProvider),
    loadStats: ref.read(ideWebLoadStatsEnabledProvider)
        ? ref.read(ideWebLoadStatsProvider.notifier)
        : null,
    entryLog: ref.read(ideWebLoadStatsEnabledProvider)
        ? ref.read(ideWebEntryLogProvider.notifier)
        : null,
  ),
);

final ideWebControllerProvider =
    StateNotifierProvider.autoDispose<IdeWebController, IdeWebState>((ref) {
      // `read`: làm mới discovery / mạng không được dựng lại màn đang mở.
      final controller = IdeWebController(
        ref.read(ideWebControllerDepsProvider),
      );
      // Trang đang giữ sau khi rời màn: không còn màn nào canh quyền / phiên
      // chat, nên provider tự canh.
      KeepAliveLink? link;
      controller._onParkedChanged = (parked) {
        if (parked) {
          link ??= ref.keepAlive();
        } else {
          link?.close();
          link = null;
        }
      };
      ref.listen<bool>(ideWebEnabledProvider, (_, enabled) {
        if (!enabled) unawaited(controller.onAccessLost());
      });
      ref.listen<AsyncValue<String?>>(authAccessTokenProvider, (_, next) {
        if (next.hasValue && !next.isLoading && (next.value ?? '').isEmpty) {
          unawaited(controller.cancel(IdeWebCloseReason.signedOut));
        }
      });
      return controller;
    });

/// Bấm mở VPSTTT IDE: bắt đầu tải trang ngay (giữ ngầm, chưa ký đăng nhập) rồi
/// mới hỏi chủ máy ([ideEntryConfirmProvider]), nên lúc quét Face ID xong trang
/// đã tải gần xong. Người dùng huỷ / không vào thì đóng trang vừa tải. Còn hạn
/// xác nhận thì không hỏi, màn IDE mở ngay như cũ.
final ideWebEntryProvider = Provider<Future<bool> Function()>((ref) {
  // Bấm ô IDE lần nữa khi lượt trước còn đang hỏi: bỏ qua, không đụng tới
  // trang lượt trước đang tải.
  var entering = false;
  return () async {
    if (entering) return false;
    entering = true;
    try {
      return await _enterIde(ref);
    } finally {
      entering = false;
    }
  };
});

Future<bool> _enterIde(Ref ref) async {
  final confirm = ref.read(ideEntryConfirmProvider);
  final fresh = ref.read(ideDeviceConfirmationProvider).isFresh;
  IdeWebController? warmed;
  if (!fresh && ref.read(ideWebEnabledProvider)) {
    try {
      // Cả khi đã có trang tải sẵn trên Wi-Fi (prewarm() trả `false`): huỷ
      // Face ID thì vẫn đóng trang đó.
      final controller = ref.read(ideWebControllerProvider.notifier);
      warmed = controller;
      if (controller.prewarm()) {
        ref.read(ideWebPrewarmerProvider).noteStarted();
      }
    } on Object catch (error) {
      // Tải sẵn chỉ để vào nhanh hơn: hỏng thì vẫn hỏi rồi vào như cũ.
      debugPrint('Không tải sẵn được trang IDE: ${error.runtimeType}');
    }
  }
  var ok = false;
  try {
    ok = await confirm();
    return ok;
  } finally {
    if (!ok) await warmed?.abandonPrewarm();
  }
}

/// Điều phối một lần mở màn IDE. Mọi bước bất đồng bộ mang số lượt [_run]: lượt
/// cũ về muộn bị bỏ.
final class IdeWebController extends StateNotifier<IdeWebState>
    implements IdeWebPrompter {
  IdeWebController(this._deps) : super(const IdeWebLoading()) {
    _listenInbox();
    _unregister = _deps.cleaner.registerOpenView(_closeForCleanup);
  }

  final IdeWebControllerDeps _deps;
  void Function()? _unlisten;
  late final void Function() _unregister;
  IdeWebPrompter? _prompter;
  IdeWebViewSession? _session;

  /// Lượt đóng trang đang chạy: dọn dữ liệu phải đợi trang cũ ngừng hẳn.
  Future<void>? _closing;
  Timer? _waitingTimer;
  int _run = 0;
  bool _started = false;
  bool _completing = false;

  /// Đang có một lượt trình duyệt nâng quyền (PIN / 2FA) mở từ màn nhúng.
  bool _authOpen = false;

  /// Màn đã rời nhưng trang IDE còn sống (xem [leave]).
  bool _parked = false;
  void Function(bool parked)? _onParkedChanged;
  Timer? _authTimer;

  /// Lần gần nhất tiến trình trang chết (xem [_onPageGone]).
  DateTime? _lastPageGone;

  /// Trang chết lúc màn không được xem (app nền, khoá app): tự mở lại khi màn
  /// được xem trở lại.
  bool _reopenWhenActive = false;
  Timer? _reopenTimer;
  IdeWebScreenStatus _status = const IdeWebScreenStatus(
    visible: false,
    resumed: true,
    locked: false,
    inCall: false,
  );

  bool _isCurrent(int run) => mounted && run == _run;

  /// Đồng hồ của lượt mở hiện tại (từ lúc bấm mở tới lúc IDE hiện).
  Stopwatch? _loadWatch;

  final _loadTimers = <Timer>{};

  /// Đợi có thể huỷ: bỏ controller thì không để lại hẹn giờ treo.
  Future<void> _waitForLoadStats(Duration d) {
    final done = Completer<void>();
    late final Timer timer;
    timer = Timer(d, () {
      _loadTimers.remove(timer);
      done.complete();
    });
    _loadTimers.add(timer);
    return done.future;
  }

  /// Lượt đã gắn đo (mỗi lượt mở chỉ đo một lần).
  int _measuredRun = -1;

  /// Lần vào đang ghi trong nhật ký ([IdeWebControllerDeps.entryLog]).
  int? _entryId;

  /// Lần vào đã thuộc về một lần người dùng mở màn (trang tải sẵn thì chưa).
  bool _entryClaimed = false;

  /// Trang của lượt hiện tại đã hiện.
  bool _entryShown = false;

  /// Đồng hồ từ lúc màn IDE hiện ra (sau Face ID), xem [begin].
  Stopwatch? _screenWatch;

  /// Đang tải sẵn và trang chưa sẵn sàng: giữ provider sống dù chưa có màn.
  bool _prewarming = false;
  Timer? _prewarmIdle;

  /// Lệnh ký đăng nhập đang chờ màn được xem (xem [_waitUntilActive]).
  final _activeWaiters = <Completer<bool>, Timer>{};

  /// Một lệnh ký đã bị huỷ vì chờ quá lâu: trang đăng nhập đang giữ có thử
  /// thách cũ, lần vào sau tải lại.
  bool _signStale = false;

  /// Đổi nhật ký sau một nhịp: không đổi provider khác trong lúc dựng giao diện
  /// / huỷ provider. Các lần đổi vẫn theo đúng thứ tự gọi.
  void _later(void Function(IdeWebEntryLogNotifier log) change) {
    final log = _deps.entryLog;
    if (log != null) unawaited(Future.microtask(() => change(log)));
  }

  /// Ghi một mốc cho lần vào đang mở; [ms] tính từ lúc bắt đầu mở trang.
  void _markEntry(
    IdeWebEntryRecord Function(IdeWebEntryRecord r, int ms) change,
  ) {
    final id = _entryId;
    final watch = _loadWatch;
    if (id == null || watch == null) return;
    final ms = watch.elapsedMilliseconds;
    _later((log) => log.update(id, (r) => change(r, ms)));
  }

  /// Bắt đầu đo một lượt mở mới. Gọi trì hoãn một nhịp để không đổi provider
  /// trong lúc dựng giao diện.
  void _beginLoadStats(IdeWebEntryKind kind) {
    _loadWatch = Stopwatch()..start();
    _entryShown = false;
    _entryClaimed = kind != IdeWebEntryKind.prewarmed;
    final stats = _deps.loadStats;
    if (stats != null) unawaited(Future.microtask(stats.begin));
    final log = _deps.entryLog;
    if (log == null) {
      _entryId = null;
      return;
    }
    final id = _entryId = log.newId();
    _later((log) => log.add(id, kind));
  }

  /// IDE đã hiện: ghi mốc, đợi trang tải xong rồi đo một lần. Không chặn luồng
  /// vào IDE, không ném lỗi; lượt mới chen vào / trang đóng thì bỏ lặng lẽ.
  void _watchLoadStats(int run, IdeWebViewSession view) {
    final stats = _deps.loadStats;
    final watch = _loadWatch;
    if ((stats == null && _deps.entryLog == null) ||
        watch == null ||
        _measuredRun == run) {
      return;
    }
    _measuredRun = run;
    void start() {
      final totalMs = watch.elapsedMilliseconds;
      _entryShown = true;
      _markEntry((r, ms) => r.copyWith(shownMs: ms));
      final screen = _screenWatch;
      if (_entryClaimed && screen != null) {
        final waitMs = screen.elapsedMilliseconds;
        _markEntry((r, _) => r.copyWith(waitMs: waitMs));
      }
      bool gone() => !_isCurrent(run) || view.isClosed;
      unawaited(
        measureIdeWebLoad(
          view.view,
          cancelled: gone,
          settle: _deps.loadStatsSettle,
          poll: _deps.loadStatsPoll,
          wait: _waitForLoadStats,
        ).then((out) {
          if (out.aborted || gone()) return;
          stats?.finish(out.reading, totalMs: totalMs);
          final reading = out.reading;
          if (reading != null) {
            _markEntry(
              (r, _) => r.copyWith(
                network: reading.files - reading.cached,
                cached: reading.cached,
              ),
            );
          }
        }, onError: (Object _) {}),
      );
    }

    if (view.shown.value) {
      start();
      return;
    }
    void listener() {
      if (!view.shown.value) return;
      view.shown.removeListener(listener);
      if (_isCurrent(run) && !view.isClosed) start();
    }

    view.shown.addListener(listener);
  }

  void attachPrompter(IdeWebPrompter prompter) => _prompter = prompter;

  void detachPrompter(IdeWebPrompter prompter) {
    if (identical(_prompter, prompter)) _prompter = null;
  }

  /// Lần đầu màn hiện: callback tới trước (app vừa được mở lại) thì hoàn tất
  /// lượt cũ, không thì mở lượt mới. Trang đang giữ từ lần trước thì hiện lại
  /// đúng trang đó, không mở lượt mới (khỏi đăng nhập lại).
  Future<void> begin() async {
    _screenWatch = Stopwatch()..start();
    if (_started) {
      // Màn đã nhận trang tải sẵn (nếu có): thôi hẹn đóng.
      _prewarming = false;
      _prewarmIdle?.cancel();
      _prewarmIdle = null;
      // Gọi sau khung đầu: màn mới đã nghe provider, thả giữ không làm huỷ.
      _setParked(false);
      // Kết quả đăng nhập về lúc trang đang giữ: app đã mở màn này để nhận.
      final callback = _deps.inbox.take();
      if (callback != null && await _complete(callback)) return;
      if (!mounted) return;
      // Trang đang tải sẵn (lúc quét Face ID / trên Wi-Fi) hoặc đang giữ: dùng
      // tiếp, không mở lượt mới.
      if (state is IdeWebReady || state is IdeWebLoading) {
        _claimEntry();
        _reloadIfSignStale();
        return;
      }
      // Trang giữ vừa hỏng / bị đóng mà provider chưa kịp huỷ: mở lượt mới.
      await open();
      return;
    }
    _started = true;
    final callback = _deps.inbox.take();
    if (callback == null || _deps.policy() == null) {
      await open();
      return;
    }
    final run = ++_run;
    if (!await _complete(callback) && _isCurrent(run)) await open();
  }

  /// Ghi lần vào này vào nhật ký: trang tải sẵn chưa có chủ thì nhận làm lần
  /// vào này; trang đang giữ từ lần trước thì ghi "dùng lại".
  void _claimEntry() {
    if (!_entryClaimed) {
      _entryClaimed = true;
      // Lượt tải sẵn đã bỏ qua bước này lúc mở.
      unawaited(ExclusiveMediaPlayback.pauseAll());
      final id = _entryId;
      if (id != null && _entryShown) {
        _later((log) => log.update(id, (r) => r.copyWith(waitMs: 0)));
      }
      return;
    }
    if (state is! IdeWebReady) return;
    final log = _deps.entryLog;
    if (log == null) return;
    final reused = log.newId();
    _later((log) => log.add(reused, IdeWebEntryKind.reused, waitMs: 0));
  }

  /// Tải sẵn trang IDE khi người dùng chưa vào: lúc đang quét Face ID ở cổng
  /// mở IDE, hoặc trên Wi-Fi khi mở app. Trang ở trạng thái giữ ngầm như sau
  /// [leave]: lệnh ký đăng nhập chờ tới khi màn IDE hiện (không hỏi Face ID
  /// ngầm), hộp hỏi / tải tệp / micro bị chặn; mọi lối đăng xuất, mất quyền,
  /// đổi người vẫn đóng trang. Không ai vào trong [ideWebPrewarmIdle] thì đóng.
  /// `false` = đã có trang / lượt đang mở, không mở thêm.
  bool prewarm() {
    if (!mounted) return false;
    if (_started) {
      // Trang đang giữ có thử thách đăng nhập cũ: tải lại ngay để kịp xong
      // trước khi người dùng quét Face ID xong.
      _reloadIfSignStale();
      return false;
    }
    _started = true;
    _prewarming = true;
    _setParked(true);
    _prewarmIdle = Timer(ideWebPrewarmIdle, () {
      _prewarmIdle = null;
      if (mounted && _parked && !_entryClaimed) {
        unawaited(cancel(IdeWebCloseReason.prewarmIdle));
      }
    });
    unawaited(open(kind: IdeWebEntryKind.prewarmed));
    return true;
  }

  /// Người dùng thôi vào sau khi trang đã được tải sẵn cho lần vào này (huỷ
  /// Face ID): đóng trang nếu chưa màn nào nhận.
  Future<void> abandonPrewarm() async {
    if (!mounted || _entryClaimed || !_parked) return;
    await cancel(IdeWebCloseReason.entryCancelled);
  }

  /// Lệnh ký đăng nhập lúc màn không được xem: chờ màn được xem trở lại, tối
  /// đa [IdeWebControllerDeps.signHold]. `false` = hết lượt chờ / trang đóng.
  Future<bool> _waitUntilActive() {
    if (!mounted) return Future.value(false);
    if (_status.active) return Future.value(true);
    final done = Completer<bool>();
    _activeWaiters[done] = Timer(_deps.signHold, () {
      if (_activeWaiters.remove(done) == null) return;
      _signStale = true;
      done.complete(false);
    });
    return done.future;
  }

  void _releaseWaiters(bool active) {
    if (_activeWaiters.isEmpty) return;
    final waiters = Map.of(_activeWaiters);
    _activeWaiters.clear();
    waiters.forEach((done, timer) {
      timer.cancel();
      done.complete(active);
    });
  }

  /// Trang đang giữ có lệnh ký đã bị huỷ vì chờ quá lâu: tải lại trang chính
  /// của IDE (cùng phiên cổng) để trang xin thử thách mới.
  void _reloadIfSignStale() {
    final session = _session;
    if (!_signStale || session == null || session.isClosed) return;
    _signStale = false;
    unawaited(
      session.view.reloadHome().catchError((Object _) {
        // Trang đã đóng: lượt sau mở mới.
      }),
    );
  }

  /// Mở (lại) bằng một lượt mới; lượt đang chờ trình duyệt bị bỏ. [reason]:
  /// vì sao trang đang mở (nếu có) bị thay, để ghi nhật ký.
  Future<void> open({
    IdeWebEntryKind kind = IdeWebEntryKind.fresh,
    IdeWebCloseReason reason = IdeWebCloseReason.reopened,
  }) async {
    final run = ++_run;
    if (_session != null) _later((log) => log.noteClosed(reason));
    _beginLoadStats(kind);
    _reopenWhenActive = false;
    // Lượt trình duyệt nâng quyền của trang cũ (nếu còn) không thuộc lượt này.
    _releaseAuth();
    _waitingTimer?.cancel();
    if (_deps.policy() == null) {
      await _failWith(IdeWebFailureKind.disabled);
      return;
    }
    state = const IdeWebLoading();
    // Tải sẵn khi người dùng chưa vào: không dừng nhạc / tin thoại đang phát.
    if (kind != IdeWebEntryKind.prewarmed) {
      unawaited(ExclusiveMediaPlayback.pauseAll());
    }
    await _closeSession();
    await _deps.cancel.execute();
    if (!_isCurrent(run)) return;
    final result = await _deps.start.execute();
    if (!_isCurrent(run)) return;
    _markEntry((r, ms) => r.copyWith(launchMs: ms));
    switch (result) {
      case Success(value: IdeWebStartBrowser()) when !_entryClaimed:
        // Lượt cần đăng nhập bằng trình duyệt hệ thống: không mở trình duyệt
        // khi người dùng chưa vào; lần vào sau mở lượt mới như thường.
        await cancel(IdeWebCloseReason.failed);
      case FailureResult(:final failure):
        final kind = ideWebFailureKindOf(failure);
        _show(kind);
        // Mất quyền thật (khoá tài khoản, rời không gian): xoá cookie / bộ nhớ
        // trang IDE còn trong máy, kể cả khi lượt này chưa kịp tạo WebView
        // (cổng báo 403 rồi mở lại, hay mở từ đầu sau khi bị rút quyền).
        if (ideWebFailureIsRevocation(failure)) {
          await _deps.cleaner.clearAll();
          if (_isCurrent(run)) _show(kind);
        }
      case Success(value: IdeWebStartView(:final entry, :final session)):
        await _enter(run, entry, session);
      case Success(value: IdeWebStartBrowser(:final url)):
        await _openBrowser(run, url);
    }
    // Tải sẵn hỏng (mạng, máy chủ) khi chưa ai vào: thôi giữ, lần vào sau mở
    // lượt mới như thường.
    if (_isCurrent(run) &&
        _prewarming &&
        !_entryClaimed &&
        state is! IdeWebReady &&
        state is! IdeWebLoading) {
      _stopPrewarm();
      _setParked(false);
      _dropUnclaimedEntry();
    }
  }

  /// Trang tải sẵn mà chưa ai vào (huỷ, tải hỏng): không tính là một lần vào.
  void _dropUnclaimedEntry() {
    final unclaimed = _entryClaimed ? null : _entryId;
    if (unclaimed == null) return;
    _entryId = null;
    _later((log) => log.remove(unclaimed));
  }

  Future<void> _openBrowser(int run, Uri url) async {
    state = const IdeWebWaitingBrowser();
    _waitingTimer = Timer(ideWebLaunchTtl, () {
      if (!_isCurrent(run) || state is! IdeWebWaitingBrowser) return;
      _run++;
      unawaited(_deps.cancel.execute());
      state = const IdeWebExpired();
    });
    final result = await _deps.browser.authenticate(
      url,
      scheme: ideWebCallbackScheme,
    );
    if (!_isCurrent(run)) return;
    switch (result) {
      case IdeWebBrowserOpened():
        break;
      case IdeWebBrowserCallback(:final uri):
        await _complete(uri);
      case IdeWebBrowserCancelled():
        await cancel();
      case IdeWebBrowserFailed():
        _run++;
        _waitingTimer?.cancel();
        state = const IdeWebUnavailable();
        await _deps.cancel.execute();
    }
  }

  /// Trang nhúng chuyển tới trang đăng nhập / nâng quyền của IDE: mở bằng
  /// trình duyệt hệ thống, không hỏi, giữ nguyên màn đang hiện. Mỗi lúc một
  /// lượt, hạn riêng. Huỷ / lỗi không huỷ lượt (người dùng có thể chỉ đặt PIN
  /// rồi đóng trình duyệt, không có callback).
  Future<void> _openAuthFlow(int run, Uri url) async {
    if (_authOpen ||
        !_isCurrent(run) ||
        state is! IdeWebReady ||
        !_status.active ||
        !ideWebAllowAuthFlow(_deps.limiter)) {
      return;
    }
    _authOpen = true;
    _authTimer?.cancel();
    var keepOpen = false;
    try {
      final result = await _deps.browser.authenticate(
        url,
        scheme: ideWebCallbackScheme,
      );
      if (!_isCurrent(run)) return;
      switch (result) {
        case IdeWebBrowserCallback(:final uri):
          _releaseAuth();
          await _complete(uri);
        case IdeWebBrowserOpened():
          // Android: callback về qua deep link; nhả khi app quay lại trước.
          keepOpen = true;
          _authTimer = Timer(const Duration(minutes: 2), _releaseAuth);
        case IdeWebBrowserCancelled() || IdeWebBrowserFailed():
          break;
      }
    } on Object {
      // Không mở được trình duyệt: giữ nguyên trang.
    } finally {
      if (!keepOpen) _releaseAuth();
    }
  }

  void _releaseAuth() {
    _authOpen = false;
    _authTimer?.cancel();
    _authTimer = null;
  }

  /// `false` khi callback không thuộc lượt nào (bỏ êm), kể cả bản lặp của
  /// callback đang xử lý.
  Future<bool> _complete(Uri uri) async {
    if (!mounted || _completing) return false;
    _completing = true;
    final int run;
    final IdeWebCompletion completion;
    try {
      if (!await _deps.complete.matches(uri) || !mounted) return false;
      run = ++_run;
      if (_session != null) {
        _later((log) => log.noteClosed(IdeWebCloseReason.reopened));
      }
      _beginLoadStats(IdeWebEntryKind.fresh);
      _waitingTimer?.cancel();
      _releaseAuth();
      state = const IdeWebLoading();
      completion = await _deps.complete.execute(uri);
    } finally {
      _completing = false;
    }
    if (!_isCurrent(run)) return true;
    switch (completion) {
      case IdeWebCallbackIgnored():
        // Lượt đã bị dùng / bỏ giữa chừng.
        await _failWith(IdeWebFailureKind.expired);
      case IdeWebCompleted(:final entry, :final session):
        await _enter(run, entry, session);
      case IdeWebCompletionFailed(:final failure):
        // Nâng quyền lỗi khi màn nhúng còn mở: đóng trang cũ rồi báo lỗi. 403
        // không kèm mã IDE (tường lửa, proxy...) không đủ chắc để xoá dữ liệu.
        await _failWith(
          ideWebFailureKindOf(failure),
          clearData: ideWebFailureIsRevocation(failure),
        );
    }
    return true;
  }

  Future<void> _enter(
    int run,
    IdeWebEntry entry,
    IdeWebSessionSnapshot session,
  ) async {
    final policy = _deps.policy();
    if (policy == null) {
      await _failWith(IdeWebFailureKind.disabled);
      return;
    }
    await _closeSession();
    if (!_isCurrent(run)) return;
    // Còn dữ liệu người trước mà chưa xoá được thì không tạo WebView.
    if (!await _deps.cleaner.prepareFor(session.owner)) {
      if (_isCurrent(run)) _show(IdeWebFailureKind.unavailable);
      return;
    }
    if (!_isCurrent(run)) return;
    IdeWebViewSession? view;
    try {
      view = _newSession(run, policy, session);
      _session = view;
      final supported = await view.start(entry);
      if (!_isCurrent(run)) {
        await view.close();
        return;
      }
      if (!supported) {
        await _closeSession();
        if (_isCurrent(run)) _show(IdeWebFailureKind.webViewTooOld);
        return;
      }
      if (view.isClosed) return;
      state = IdeWebReady(view);
      // Trang tải sẵn đã có: từ đây giữ như trang đang giữ thường ([leave]).
      _prewarming = false;
      _markEntry((r, ms) => r.copyWith(viewMs: ms));
      _watchLoadStats(run, view);
      await view.onStatusChanged();
    } on Object {
      await view?.close();
      if (identical(_session, view)) _session = null;
      if (_isCurrent(run)) _show(IdeWebFailureKind.unavailable);
    }
  }

  IdeWebViewSession _newSession(
    int run,
    IdeWebHostPolicy policy,
    IdeWebSessionSnapshot session,
  ) {
    final view = _deps.viewFactory(policy);
    final files = _deps.newFileSaver();
    return IdeWebViewSession(
      view: view,
      mic: IdeWebMicGuard(
        view: view,
        policy: policy,
        prompter: this,
        permission: _deps.micPermission,
        limiter: _deps.limiter,
        status: () => _status,
      ),
      dispatcher: IdeWebBridgeDispatcher(
        owner: session.owner,
        origin: policy.origin,
        appInfo: _deps.appInfo,
        keys: _deps.keys,
        files: files,
        prompter: this,
        limiter: _deps.limiter,
        isActive: () => mounted && _status.active,
        isSessionCurrent: () => _deps.sessions.isCurrent(session),
        waitUntilActive: _waitUntilActive,
        // Chỉ tên hàm và mã: không tham số, thử thách, chữ ký.
        log: (method, code) => _deps.logger.debug('Cầu nối VPSTTT IDE', {
          'method': method,
          'code': code,
        }),
      ),
      prompter: this,
      limiter: _deps.limiter,
      disposeFiles: files.disposeTemp,
      openExternal: (uri) => _deps.launcher.open(uri.toString()),
      onAuthFlow: (uri) {
        if (_isCurrent(run)) unawaited(_openAuthFlow(run, uri));
      },
      onFailed: (kind) {
        if (!_isCurrent(run)) return;
        // Cổng báo phiên hết (401 / 403 / 410, kể cả khung con trên iOS): phiên
        // cổng chat hết, phiên IDE trong WebView thường vẫn còn. Mở lượt mới
        // như trang chết, không xoá dữ liệu.
        if (kind == IdeWebFailureKind.expired) {
          unawaited(_onPageGone(IdeWebFailureKind.expired));
        } else {
          unawaited(_failWith(kind));
        }
      },
      onPageGone: () {
        if (_isCurrent(run)) unawaited(_onPageGone());
      },
      status: () => _status,
    );
  }

  /// Hệ điều hành tắt tiến trình trang (hay gặp khi app nằm nền qua đêm) hoặc
  /// WebView hỏng. Đây không phải phiên hết hạn: KHÔNG xoá cookie / bộ nhớ
  /// trang, nên phiên IDE và khoá Face ID còn nguyên, mở lại là vào tiếp.
  /// - Màn đang được xem: tự mở lại ngay một lần.
  /// - Màn không được xem (app nền, khoá app): mở lại khi được xem trở lại.
  /// - Trang đang giữ ngầm: đóng; lần sau mở màn tự mở lượt mới ([begin]).
  /// - Chết lại trong [ideWebPageGoneRetryWindow]: thôi tự mở, hiện Thử lại.
  ///
  /// [kind] là màn hiện khi không tự mở: [IdeWebFailureKind.unavailable]
  /// (trang chết) hoặc [IdeWebFailureKind.expired] (phiên cổng hết). Cả hai
  /// đều giữ dữ liệu trang.
  Future<void> _onPageGone([
    IdeWebFailureKind kind = IdeWebFailureKind.unavailable,
  ]) async {
    final now = DateTime.now();
    final last = _lastPageGone;
    _lastPageGone = now;
    final again =
        last != null && now.difference(last) < ideWebPageGoneRetryWindow;
    final why = kind == IdeWebFailureKind.expired
        ? IdeWebCloseReason.gateExpired
        : IdeWebCloseReason.pageGone;
    if (!again && !_parked && _status.active) {
      await open(reason: why);
      return;
    }
    await _failWith(kind, reopenWhenActive: !again && !_parked, why: why);
  }

  /// Màn / app / lớp khoá / cuộc gọi đổi trạng thái.
  void updateStatus(IdeWebScreenStatus status) {
    final before = _status;
    _status = status;
    final session = _session;
    // Màn hiện lại (kể cả màn IDE khác nằm dưới): trang không còn giữ ngầm.
    final unparked = status.visible && _parked;
    if (unparked) _setParked(false);
    if (_reopenWhenActive && status.active && !_parked) _scheduleReopen();
    // Lệnh ký đăng nhập đang chờ: màn đã được xem, cho ký (lần quét Face ID
    // ở cổng mở IDE dùng luôn cho chữ ký này).
    if (status.active && mounted) _releaseWaiters(true);
    // Lệnh ký đã bị huỷ vì app ở nền quá lâu trong lúc màn IDE vẫn mở: không
    // qua begin() nữa, nên tải lại trang ngay khi màn được xem.
    if (status.active && !_parked && mounted) _reloadIfSignStale();
    if (session == null) return;
    if (unparked && status.resumed) unawaited(session.onAppForeground());
    if (before.resumed && !status.resumed) unawaited(session.onAppBackground());
    if (!before.resumed && status.resumed) {
      // Trình duyệt nâng quyền (Android) đã đóng: cho mở lượt khác.
      if (_authTimer != null) _releaseAuth();
      unawaited(session.onAppForeground());
    }
    unawaited(session.onStatusChanged());
  }

  /// Mở lại trang đã chết lúc màn không được xem ([_onPageGone]), sau
  /// [ideWebReopenDelay] và chỉ khi lúc đó màn vẫn được xem (không bị khoá).
  /// Chưa được thì giữ cờ, lần trạng thái sau hẹn lại.
  void _scheduleReopen() {
    if (_reopenTimer?.isActive ?? false) return;
    final run = _run;
    _reopenTimer = Timer(ideWebReopenDelay, () {
      if (!_isCurrent(run) || !_reopenWhenActive) return;
      if (_parked || !_status.active) return;
      _reopenWhenActive = false;
      // Người dùng chưa tự bấm Thử lại / chưa rời màn.
      if (_session == null &&
          (state is IdeWebUnavailable || state is IdeWebExpired)) {
        unawaited(open());
      }
    });
  }

  /// Máy chủ / discovery vừa tắt tính năng khi màn đang mở.
  Future<void> onAccessLost() => _failWith(IdeWebFailureKind.disabled);

  /// Đang ở trang con của IDE thì lùi một trang; `false` = nên đóng màn.
  Future<bool> goBack() async {
    try {
      return await _session?.view.goBack() ?? false;
    } on Object {
      return false;
    }
  }

  /// Người dùng quay lại app. Trang IDE đang hiện thì giữ sống, chỉ thôi hiện:
  /// đăng nhập IDE là phiên Cockpit, trang ngắt kết nối là phiên hết, lần sau
  /// phải đăng nhập lại cả 2FA. Trang giữ vẫn bị đóng như cũ khi phiên chat kết
  /// thúc, mất quyền, trang lỗi. Chưa có trang thì huỷ như [cancel].
  /// `true` = đã giữ, người gọi tự đóng màn.
  Future<bool> leave() async {
    final session = _session;
    if (!mounted ||
        state is! IdeWebReady ||
        session == null ||
        session.isClosed) {
      await cancel();
      return false;
    }
    _releaseAuth();
    _prompter?.dismiss();
    _setParked(true);
    // Trang không còn được xem: báo như app xuống nền, dừng âm thanh.
    unawaited(session.onAppBackground());
    unawaited(_pauseMedia(session));
    // Không còn màn: micro dừng, cầu nối / hộp hỏi / tải tệp bị chặn.
    updateStatus(
      IdeWebScreenStatus(
        visible: false,
        resumed: _status.resumed,
        locked: _status.locked,
        inCall: _status.inCall,
      ),
    );
    return true;
  }

  void _setParked(bool parked) {
    if (_parked == parked) return;
    _parked = parked;
    // Đang giữ: kết quả đăng nhập để app tự mở màn IDE nhận (xem [begin]),
    // không để trang giữ dùng mất khi không có màn.
    if (parked) {
      _stopInbox();
    } else {
      _listenInbox();
    }
    _onParkedChanged?.call(parked);
  }

  void _listenInbox() =>
      _unlisten ??= _deps.inbox.listen((uri) => unawaited(_complete(uri)));

  void _stopInbox() {
    _unlisten?.call();
    _unlisten = null;
  }

  static Future<void> _pauseMedia(IdeWebViewSession session) async {
    try {
      await session.view.pauseMedia();
    } on Object {
      // Trang chưa sẵn sàng / đã đóng.
    }
  }

  /// Người dùng huỷ hoặc đóng màn. [reason]: ghi nhật ký lý do trang bị đóng.
  Future<void> cancel([
    IdeWebCloseReason reason = IdeWebCloseReason.userClosed,
  ]) async {
    _run++;
    _reopenWhenActive = false;
    _stopPrewarm();
    _releaseAuth();
    _deps.start.abandon();
    _waitingTimer?.cancel();
    // Đóng trước khi IDE hiện: không để "đang đo" treo mãi.
    _deps.loadStats?.abandon();
    _dropUnclaimedEntry();
    if (mounted) state = const IdeWebClosed();
    await _closeSession(reason: reason);
    await _deps.cancel.execute();
  }

  void _stopPrewarm() {
    _prewarming = false;
    _prewarmIdle?.cancel();
    _prewarmIdle = null;
  }

  /// Đóng trang, hiện màn lỗi. Chỉ xoá cookie / bộ nhớ trang khi máy chủ báo
  /// chắc người này không còn quyền ([IdeWebFailureKind.notAllowed]: khoá tài
  /// khoản, rời không gian...). Hết phiên cổng, tắt tính năng (có thể do máy
  /// chủ đọc cấu hình lỗi chốc lát), lỗi mạng: giữ dữ liệu, nên phiên IDE và
  /// khoá Face ID còn nguyên khi mở lại. Đăng xuất / đổi tài khoản vẫn xoá ở
  /// đường riêng (bộ dọn phiên).
  Future<void> _failWith(
    IdeWebFailureKind kind, {
    bool reopenWhenActive = false,
    bool? clearData,
    IdeWebCloseReason? why,
  }) async {
    final run = ++_run;
    // Chỉ [_onPageGone] hẹn tự mở lại khi màn được xem trở lại.
    _reopenWhenActive = reopenWhenActive;
    _stopPrewarm();
    _releaseAuth();
    _deps.start.abandon();
    _waitingTimer?.cancel();
    final hadView = _session != null;
    _show(kind);
    await _closeSession(
      reason:
          why ??
          switch (kind) {
            IdeWebFailureKind.disabled ||
            IdeWebFailureKind.notAllowed => IdeWebCloseReason.accessLost,
            _ => IdeWebCloseReason.failed,
          },
    );
    // Máy chủ báo chắc mất quyền (clearData: true): xoá kể cả khi lượt này chưa
    // có WebView (hoàn tất qua trình duyệt, mở lại bằng callback), vì cookie /
    // bộ nhớ trang của các lần trước vẫn còn trong máy.
    if (clearData ?? (hadView && kind == IdeWebFailureKind.notAllowed)) {
      await _deps.cleaner.clearAll();
      // Dọn xong vẫn giữ màn trạng thái đang hiện.
      if (_isCurrent(run)) _show(kind);
    }
  }

  void _show(IdeWebFailureKind kind) {
    if (!mounted) return;
    // Lượt hỏng trước khi IDE hiện: không để "đang đo" treo mãi.
    _deps.loadStats?.abandon();
    state = switch (kind) {
      IdeWebFailureKind.disabled => const IdeWebDisabled(),
      IdeWebFailureKind.notAllowed => const IdeWebNotAllowed(),
      IdeWebFailureKind.unavailable => const IdeWebUnavailable(),
      IdeWebFailureKind.rateLimited => const IdeWebUnavailable(
        rateLimited: true,
      ),
      IdeWebFailureKind.expired => const IdeWebExpired(),
      IdeWebFailureKind.webViewTooOld => const IdeWebViewTooOld(),
      IdeWebFailureKind.cancelled => const IdeWebClosed(),
    };
  }

  /// Phiên chat kết thúc: đóng ngay trước khi dữ liệu WebView bị xoá. Gọi lúc
  /// không còn WebView (màn lỗi) thì chỉ bỏ lượt đang chờ.
  Future<void> _closeForCleanup() async {
    // Đăng xuất / đổi tài khoản: không tự mở lại trang ([_onPageGone]).
    _reopenWhenActive = false;
    _stopPrewarm();
    // Nhật ký các lần vào được xoá cùng dữ liệu IDE.
    _later((log) => log.noteClosed(IdeWebCloseReason.cleanup));
    final pendingWork =
        mounted &&
        (_session != null ||
            state is IdeWebLoading ||
            state is IdeWebWaitingBrowser ||
            state is IdeWebReady);
    if (pendingWork) {
      _run++;
      _deps.start.abandon();
      _waitingTimer?.cancel();
      _releaseAuth();
      state = const IdeWebClosed();
    }
    await _closeSession();
  }

  /// Đóng trang đang mở và đợi cả lượt đóng trước đó (nếu còn).
  Future<void> _closeSession({IdeWebCloseReason? reason}) {
    final session = _session;
    _session = null;
    _signStale = false;
    _releaseWaiters(false);
    // Không còn trang để giữ: provider được huỷ khi không màn nào nghe. Đang
    // tải sẵn (chưa có màn) thì vẫn giữ tới khi lượt mở xong / hỏng.
    if (!_prewarming) _setParked(false);
    if (session == null) return _closing ?? Future<void>.value();
    if (reason != null) _later((log) => log.noteClosed(reason));
    final previous = _closing;
    late final Future<void> closing;
    Future<void> run() async {
      await previous;
      await session.close();
    }

    return _closing = closing = run().whenComplete(() {
      if (identical(_closing, closing)) _closing = null;
    });
  }

  @override
  Future<bool> confirm(IdeWebPrompt prompt) async {
    final prompter = _prompter;
    if (prompter == null || !mounted || !_status.active) return false;
    return prompter.confirm(prompt);
  }

  @override
  void dismiss() => _prompter?.dismiss();

  @override
  void close() => unawaited(cancel());

  @override
  void dispose() {
    final waiting = state is IdeWebLoading || state is IdeWebWaitingBrowser;
    _run++;
    _deps.start.abandon();
    _waitingTimer?.cancel();
    _reopenTimer?.cancel();
    _stopPrewarm();
    _releaseWaiters(false);
    for (final t in _loadTimers) {
      t.cancel();
    }
    _loadTimers.clear();
    _releaseAuth();
    _prompter = null;
    _onParkedChanged = null;
    _parked = false;
    _stopInbox();
    // Gỡ đăng ký sau khi đóng xong: đăng xuất lúc này vẫn phải đợi trang ngừng.
    unawaited(
      _closeSession(
        reason: IdeWebCloseReason.disposed,
      ).whenComplete(_unregister),
    );
    if (waiting) unawaited(_deps.cancel.execute());
    super.dispose();
  }
}
