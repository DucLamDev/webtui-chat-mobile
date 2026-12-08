import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import 'ide_web_code_window.dart';
import 'ide_web_load_stats_sheet.dart';

/// Màn đang mở VPSTTT IDE, kiểu cửa sổ lệnh (luôn tối): dòng lệnh gõ dần, rồi
/// từng bước in ra như terminal. Bước đang chờ có vòng chấm xoay và vệt sáng
/// lướt qua chữ; xong thì dấu ✓ bật ra kèm thời gian thật. Bước tải trang có
/// thanh ô vuông theo tiến độ thật của WebView. Che trang IDE tới khi tải xong.
class IdeWebEnteringView extends StatefulWidget {
  const IdeWebEnteringView({required this.onCancel, this.percent, super.key});

  /// Tiến độ tải trang IDE (0–100); `null` = còn đang kết nối máy chủ.
  final int? percent;
  final VoidCallback onCancel;

  @override
  State<IdeWebEnteringView> createState() => _IdeWebEnteringViewState();
}

/// Màu chữ trong cửa sổ lệnh (nền [IdeWebInk.window]); chữ đều ≥ 4,5:1.
abstract final class _Term {
  static const text = Color(0xFFE6ECF5);
  static const soft = Color(0xFFC3CEDF);
  static const dim = Color(0xFF8C9AB3);
  static const close = Color(0xFFFF5F57);
  static const minimize = Color(0xFFFEBC2E);
  static const zoom = Color(0xFF28C840);
}

class _IdeWebEnteringViewState extends State<IdeWebEnteringView>
    with SingleTickerProviderStateMixin {
  // Nhịp gõ: lệnh chậm như người gõ, các dòng bước nhanh như máy in ra.
  static const _command = 'vpsttt ide open';
  static const _typeDelay = Duration(milliseconds: 220);
  static const _commandCharMs = 42;
  static const _lineCharMs = 22;
  static const _lineGap = Duration(milliseconds: 160);
  static const _cells = 20;

  late final Ticker _ticker = createTicker(_onTick);

  /// Giờ thật, để ghi "xong trong 0,8 giây" đúng kể cả khi tắt hiệu ứng.
  final _clock = Stopwatch()..start();

  /// Thời điểm trên trục hiệu ứng (đứng yên khi giảm chuyển động).
  Duration _now = Duration.zero;
  Duration _base = Duration.zero;
  Duration? _connectedAt;
  Duration? _connectTook;
  double _bar = 0;
  bool _still = false;

  @override
  void initState() {
    super.initState();
    // Mở thẳng vào bước tải trang: bước kết nối coi như đã xong.
    if (widget.percent != null) _connectedAt = Duration.zero;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      if (_ticker.isActive) _ticker.stop();
    } else if (!_ticker.isActive) {
      _base = _now;
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(IdeWebEnteringView old) {
    super.didUpdateWidget(old);
    if (_connectedAt == null && widget.percent != null) {
      _connectedAt = _now;
      _connectTook = _clock.elapsed;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  double get _target => (widget.percent ?? 0).clamp(0, 100) / 100;

  void _onTick(Duration elapsed) {
    final now = _base + elapsed;
    final dt = (now - _now).inMicroseconds / Duration.microsecondsPerSecond;
    // Thanh đuổi theo tiến độ thật cho mượt, không nhảy cóc.
    _bar += (_target - _bar) * (1 - math.exp(-dt / 0.12));
    setState(() => _now = now);
  }

  static Duration _ms(int value) => Duration(milliseconds: value);

  static int _len(String text) => text.characters.length;

  /// Số ký tự đã gõ của [text] (gõ từ [start], [perChar] ms một ký tự).
  int _typed(String text, Duration? start, int perChar) {
    if (start == null) return 0;
    if (_still) return _len(text);
    if (_now < start) return 0;
    return math.min(_len(text), (_now - start).inMilliseconds ~/ perChar + 1);
  }

  /// Tiến độ 0–1 của một hiệu ứng dài [ms] bắt đầu từ [start].
  double _since(Duration? start, int ms) {
    if (start == null) return 0;
    if (_still) return 1;
    return ((_now - start).inMilliseconds / ms).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;

    final connectLabel = tr('Kết nối máy chủ', 'Connecting to server');
    final loadLabel = tr('Tải không gian làm việc', 'Loading workspace');

    // Trục thời gian: lệnh → bước kết nối → (khi đã kết nối) bước tải trang.
    // Bước kết nối chỉ "xong" khi đã gõ hết dòng, để chữ không bị cắt ngang.
    final commandEnd = _typeDelay + _ms(_len(_command) * _commandCharMs);
    final connectStart = commandEnd + _lineGap;
    final connectTyped = connectStart + _ms(_len(connectLabel) * _lineCharMs);
    final connectedAt = _connectedAt;
    final Duration? connectDone;
    final Duration? loadStart;
    if (connectedAt == null) {
      connectDone = null;
      loadStart = null;
    } else if (_still) {
      connectDone = Duration.zero;
      loadStart = Duration.zero;
    } else {
      connectDone = connectedAt > connectTyped ? connectedAt : connectTyped;
      loadStart = connectDone + _lineGap;
    }

    final commandN = _typed(_command, _typeDelay, _commandCharMs);
    final connectN = _typed(
      connectLabel,
      _still || _now >= connectStart ? connectStart : null,
      _lineCharMs,
    );
    final loadShown = loadStart != null && (_still || _now >= loadStart);
    final loadN = _typed(loadLabel, loadShown ? loadStart : null, _lineCharMs);
    final isConnected = connectDone != null && (_still || _now >= connectDone);

    // Con trỏ ở cuối dòng mới nhất: đang gõ thì sáng liền, chờ thì nhấp nháy.
    final cursorRow = loadShown ? 2 : (connectN > 0 ? 1 : 0);
    final typing = switch (cursorRow) {
      0 => commandN < _len(_command),
      1 => connectN < _len(connectLabel),
      _ => loadN < _len(loadLabel),
    };
    final cursorOn = _still || typing || (_now.inMilliseconds ~/ 530).isEven;

    final phase = loadShown
        ? tr('Đang tải không gian làm việc…', 'Loading your workspace…')
        : tr('Đang kết nối máy chủ…', 'Connecting to the server…');
    final enter = Curves.easeOutCubic.transform(_since(Duration.zero, 360));
    final shimmer = _still ? null : (_now.inMilliseconds % 1600) / 1600;
    final spinStep = _still ? 0 : _now.inMilliseconds ~/ 90;
    final took = _connectTook;

    final mono = TextStyle(
      fontFamily: WebTuiTypography.monoFamily,
      fontSize: 14,
      height: 1.7,
      color: _Term.text,
    );

    final window = DecoratedBox(
      decoration: BoxDecoration(
        color: IdeWebInk.window,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
        boxShadow: [
          BoxShadow(
            color: c.primary.withValues(alpha: dark ? 0.30 : 0.24),
            blurRadius: 48,
            offset: const Offset(0, 18),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.35 : 0.16),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TitleBar(style: mono),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Row(
                    slot: Text(
                      r'$',
                      style: mono.copyWith(
                        color: IdeWebInk.mint,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    full: _command,
                    shown: commandN,
                    style: mono,
                    cursor: cursorRow == 0 && cursorOn,
                  ),
                  _Row(
                    slot: connectN == 0
                        ? null
                        : isConnected
                        ? _Check(pop: _since(connectDone, 280))
                        : _Spinner(step: spinStep),
                    full: connectLabel,
                    shown: connectN,
                    style: mono.copyWith(
                      color: isConnected ? _Term.soft : IdeWebInk.sky,
                    ),
                    shimmer: isConnected || connectN < _len(connectLabel)
                        ? null
                        : shimmer,
                    cursor: cursorRow == 1 && cursorOn,
                    trailing: isConnected && took != null
                        ? Opacity(
                            opacity: _since(connectDone, 240),
                            child: Text(
                              _seconds(took),
                              style: mono.copyWith(
                                fontSize: 12,
                                color: _Term.dim,
                              ),
                            ),
                          )
                        : null,
                  ),
                  _Row(
                    slot: loadN == 0 ? null : _Spinner(step: spinStep),
                    full: loadLabel,
                    shown: loadN,
                    style: mono.copyWith(color: IdeWebInk.sky),
                    shimmer: loadN < _len(loadLabel) ? null : shimmer,
                    cursor: cursorRow == 2 && cursorOn,
                  ),
                  const SizedBox(height: 6),
                  Opacity(
                    opacity: loadShown ? _since(loadStart, 260) : 0,
                    child: Padding(
                      padding: const EdgeInsets.only(left: _Row.slotWidth),
                      child: Row(
                        children: [
                          Expanded(
                            child: _Cells(
                              key: const Key('ide_web_loading_progress'),
                              value: _still ? _target : _bar,
                              count: _cells,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '${widget.percent ?? 0}%',
                            style: mono.copyWith(
                              fontSize: 12,
                              color: _Term.dim,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    // Nền đặc: màn này che trang IDE đang tải bên dưới. Cùng nền với lớp khoá.
    return ColoredBox(
      color: c.background,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: ideWebGlow(c.primary, background: c.background, dark: dark),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 424),
              child: CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
                      child: Column(
                        children: [
                          const Spacer(flex: 3),
                          // Trình đọc màn hình nghe một câu gọn thay cho chữ
                          // đang gõ dở.
                          // Nhấn giữ cửa sổ: xem số liệu lần tải IDE.
                          Semantics(
                            container: true,
                            liveRegion: true,
                            label: phase,
                            onLongPress: () =>
                                showIdeWebLoadStatsSheet(context),
                            onLongPressHint: tr(
                              'Xem số liệu lần tải IDE',
                              'View IDE load stats',
                            ),
                            child: GestureDetector(
                              key: const Key('ide_web_entering_window'),
                              behavior: HitTestBehavior.opaque,
                              onLongPress: () =>
                                  showIdeWebLoadStatsSheet(context),
                              child: ExcludeSemantics(
                                child: Opacity(
                                  opacity: enter,
                                  child: Transform.translate(
                                    offset: Offset(0, (1 - enter) * 14),
                                    child: Transform.scale(
                                      scale: 0.97 + 0.03 * enter,
                                      child: window,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const Spacer(flex: 4),
                          TextButton(
                            key: const Key('ide_web_cancel'),
                            onPressed: widget.onCancel,
                            style: TextButton.styleFrom(
                              foregroundColor: c.textSecondary,
                              minimumSize: const Size(120, 48),
                            ),
                            child: Text(
                              tr('Huỷ', 'Cancel'),
                              style: WebTuiTypography.bodyMedium.copyWith(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: c.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _seconds(Duration took) {
    final value = (took.inMilliseconds / 1000).toStringAsFixed(1);
    return tr('${value.replaceAll('.', ',')} giây', '$value s');
  }
}

/// Thanh tiêu đề cửa sổ: ba chấm kiểu macOS + tên ở giữa.
class _TitleBar extends StatelessWidget {
  const _TitleBar({required this.style});

  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    Widget dot(Color color) => Container(
      width: 10,
      height: 10,
      margin: const EdgeInsets.only(right: 7),
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
    return ColoredBox(
      color: IdeWebInk.windowBar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          children: [
            dot(_Term.close),
            dot(_Term.minimize),
            dot(_Term.zoom),
            Expanded(
              child: Text(
                'VPSTTT IDE',
                textAlign: TextAlign.center,
                style: style.copyWith(
                  fontSize: 12,
                  height: 1.4,
                  color: _Term.dim,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            // Cân với ba chấm bên trái để tên nằm đúng giữa.
            const SizedBox(width: 51),
          ],
        ),
      ),
    );
  }
}

/// Một dòng của cửa sổ lệnh. Giữ sẵn chỗ cho cả dòng (chữ đủ nhưng trong suốt)
/// để cửa sổ không đổi cỡ khi chữ được gõ ra.
class _Row extends StatelessWidget {
  const _Row({
    required this.full,
    required this.shown,
    required this.style,
    required this.cursor,
    this.slot,
    this.shimmer,
    this.trailing,
  });

  static const slotWidth = 24.0;

  final String full;
  final int shown;
  final TextStyle style;
  final bool cursor;
  final Widget? slot;

  /// Vị trí vệt sáng (0–1); `null` = không chạy.
  final double? shimmer;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final lineHeight = (style.fontSize ?? 14) * (style.height ?? 1.7);
    final cursorBox = Container(
      width: 8,
      height: (style.fontSize ?? 14) * 1.15,
      color: cursor ? IdeWebInk.sky : Colors.transparent,
    );
    Widget text = Text.rich(
      TextSpan(
        text: full.characters.take(shown).toString(),
        children: [
          const TextSpan(text: ' '),
          WidgetSpan(alignment: PlaceholderAlignment.middle, child: cursorBox),
        ],
      ),
      style: style,
    );
    final shimmer = this.shimmer;
    if (shimmer != null) {
      final base = style.color ?? IdeWebInk.sky;
      text = ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (bounds) => LinearGradient(
          colors: [base, Colors.white, base],
          stops: const [0.35, 0.5, 0.65],
          transform: _Slide(shimmer),
        ).createShader(bounds),
        child: text,
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: slotWidth,
          height: lineHeight,
          child: Align(alignment: Alignment.centerLeft, child: slot),
        ),
        Expanded(
          child: Stack(
            children: [
              Text('$full  ', style: style.copyWith(color: Colors.transparent)),
              text,
            ],
          ),
        ),
        if (trailing case final trailing?) ...[
          const SizedBox(width: 8),
          SizedBox(
            height: lineHeight,
            child: Center(child: trailing),
          ),
        ],
      ],
    );
  }
}

/// Dời dải màu theo bề ngang: vệt sáng đi từ trái sang phải.
class _Slide extends GradientTransform {
  const _Slide(this.t);

  final double t;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * (t * 2 - 1), 0, 0);
}

/// Dấu ✓ bật ra (phóng quá đà một chút rồi về cỡ thật).
class _Check extends StatelessWidget {
  const _Check({required this.pop});

  final double pop;

  @override
  Widget build(BuildContext context) => Transform.scale(
    scale: Curves.easeOutBack.transform(pop),
    child: const Icon(Icons.check_rounded, size: 17, color: IdeWebInk.mint),
  );
}

/// Vòng 8 chấm: chấm đầu sáng nhất, các chấm sau mờ dần.
class _Spinner extends StatelessWidget {
  const _Spinner({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(14),
    painter: _SpinnerPainter(step: step % 8),
  );
}

class _SpinnerPainter extends CustomPainter {
  const _SpinnerPainter({required this.step});

  final int step;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 1.8;
    for (var i = 0; i < 8; i++) {
      final angle = -math.pi / 2 + i * math.pi / 4;
      final age = (step - i) % 8;
      canvas.drawCircle(
        center + Offset(math.cos(angle), math.sin(angle)) * radius,
        1.6,
        Paint()..color = IdeWebInk.sky.withValues(alpha: 1 - age * 0.11),
      );
    }
  }

  @override
  bool shouldRepaint(_SpinnerPainter old) => old.step != step;
}

/// Thanh tiến độ kiểu terminal: dãy ô vuông, ô đang lấp sáng dần.
class _Cells extends StatelessWidget {
  const _Cells({required this.value, required this.count, super.key});

  final double value;
  final int count;

  @override
  Widget build(BuildContext context) {
    final filled = value.clamp(0.0, 1.0) * count;
    return SizedBox(
      height: 10,
      child: Row(
        // Ô không có con: phải kéo đủ cao, không thì cao 0.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  color: Color.lerp(
                    IdeWebInk.line,
                    IdeWebInk.sky,
                    (filled - i).clamp(0.0, 1.0),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
