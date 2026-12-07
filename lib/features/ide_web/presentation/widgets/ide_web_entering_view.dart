import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import 'ide_web_app_icon.dart';

/// Màn đang mở VPSTTT IDE: nối tiếp lớp khoá (cùng nền ánh màu, biểu tượng đứng
/// đúng chỗ cũ). Quanh biểu tượng là vòng xoay, bóng biểu tượng "thở"; dưới chữ
/// là thanh tiến độ: bước kết nối máy chủ nhích tới khoảng 30%, bước tải trang
/// đi theo tiến độ thật của WebView. Che trang IDE tới khi trang tải xong.
class IdeWebEnteringView extends StatelessWidget {
  const IdeWebEnteringView({required this.onCancel, this.percent, super.key});

  /// Tiến độ tải trang IDE (0–100); `null` = còn đang kết nối máy chủ.
  final int? percent;
  final VoidCallback onCancel;

  /// Phần thanh tiến độ dành cho bước kết nối máy chủ.
  static const _connectShare = 0.3;

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final still = MediaQuery.disableAnimationsOf(context);
    final percent = this.percent;
    final loadingPage = percent != null;
    final target = loadingPage
        ? (_connectShare + (1 - _connectShare) * percent / 100).clamp(0.0, 0.98)
        : _connectShare;
    final phase = loadingPage
        ? tr('Đang tải không gian làm việc…', 'Loading your workspace…')
        : tr('Đang kết nối máy chủ…', 'Connecting to the server…');
    // Nền đặc rồi mới phủ ánh màu: màn này che trang IDE đang tải bên dưới
    // (`gradient` của BoxDecoration bỏ qua `color`).
    return ColoredBox(
      color: c.background,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.45),
            radius: 1.1,
            colors: [
              c.primary.withValues(alpha: dark ? 0.22 : 0.14),
              c.primary.withValues(alpha: dark ? 0.05 : 0.03),
              c.background.withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ),
        ),
        // Cùng khung với lớp khoá (`IdeWebConfirmView`) để biểu tượng không nhảy.
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 424),
              child: CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(32, 16, 32, 12),
                      child: Column(
                        children: [
                          const Spacer(flex: 3),
                          const _SpinningMark(),
                          const SizedBox(height: 24),
                          Text(
                            'VPSTTT IDE',
                            textAlign: TextAlign.center,
                            style: WebTuiTypography.titleLarge.copyWith(
                              fontSize: 26,
                              height: 1.25,
                              letterSpacing: -0.4,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Semantics(
                            liveRegion: true,
                            child: AnimatedSwitcher(
                              duration: still
                                  ? Duration.zero
                                  : const Duration(milliseconds: 200),
                              child: Text(
                                phase,
                                key: ValueKey(loadingPage),
                                textAlign: TextAlign.center,
                                style: WebTuiTypography.bodyMedium.copyWith(
                                  fontSize: 15,
                                  height: 1.45,
                                  color: c.textSecondary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: target),
                            duration: still
                                ? Duration.zero
                                : loadingPage
                                ? const Duration(milliseconds: 350)
                                : const Duration(milliseconds: 2400),
                            curve: Curves.easeOutCubic,
                            builder: (context, value, _) => SizedBox(
                              width: 200,
                              child: LinearProgressIndicator(
                                key: const Key('ide_web_loading_progress'),
                                value: value,
                                minHeight: 4,
                                borderRadius: BorderRadius.circular(2),
                                color: c.primary,
                                backgroundColor: c.primary.withValues(
                                  alpha: dark ? 0.22 : 0.14,
                                ),
                                semanticsLabel: tr(
                                  'Tiến độ mở VPSTTT IDE',
                                  'VPSTTT IDE opening progress',
                                ),
                              ),
                            ),
                          ),
                          const Spacer(flex: 4),
                          // Chỗ của nút mở khoá trên lớp khoá: giữ để biểu tượng
                          // đứng đúng chỗ cũ khi chuyển màn.
                          const SizedBox(height: 144),
                          const SizedBox(height: 20),
                          TextButton(
                            key: const Key('ide_web_cancel'),
                            onPressed: onCancel,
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
}

/// Biểu tượng app với vòng xoay quanh và bóng "thở". Giảm chuyển động thì đứng
/// yên (vòng vẫn vẽ một cung để biết là đang chờ).
class _SpinningMark extends StatefulWidget {
  const _SpinningMark();

  @override
  State<_SpinningMark> createState() => _SpinningMarkState();
}

class _SpinningMarkState extends State<_SpinningMark>
    with SingleTickerProviderStateMixin {
  // Một vòng xoay 1,2 giây; bóng thở một lần mỗi vòng.
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  static const _ring = 124.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _spin
        ..stop()
        ..value = 0;
    } else if (!_spin.isAnimating) {
      _spin.repeat();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    const icon = IdeWebAppIcon.size;
    // Cùng ô 102 với biểu tượng + ổ khoá của lớp khoá; vòng tràn ra ngoài ô.
    return ExcludeSemantics(
      child: SizedBox(
        width: icon + 10,
        height: icon + 10,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: icon / 2 - _ring / 2,
              top: icon / 2 - _ring / 2,
              width: _ring,
              height: _ring,
              child: AnimatedBuilder(
                animation: _spin,
                builder: (context, _) {
                  final t = _spin.value;
                  // Lên rồi xuống trong một vòng: liền mạch khi vòng lặp lại.
                  final wave = math.sin(math.pi * t);
                  final glow = _spin.isAnimating ? wave * wave : 0.0;
                  return CustomPaint(
                    painter: _RingPainter(
                      turn: t,
                      color: c.primary,
                      track: c.primary.withValues(alpha: dark ? 0.2 : 0.12),
                    ),
                    child: Center(child: IdeWebAppIcon(glow: glow)),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.turn,
    required this.color,
    required this.track,
  });

  /// Phần vòng đã quay (0–1).
  final double turn;
  final Color color;
  final Color track;

  static const _stroke = 3.0;
  static const _sweep = math.pi * 0.6;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arc = rect.deflate(_stroke / 2);
    canvas.drawOval(
      arc,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..color = track,
    );
    final start = -math.pi / 2 + turn * 2 * math.pi;
    // Đuôi mờ dần, đầu tròn đặc. Không dùng đầu tròn của nét: phần tròn ở đuôi
    // rơi ra ngoài dải màu nên hiện thành chấm đậm.
    canvas.drawArc(
      arc,
      start,
      _sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: _sweep,
          colors: [color.withValues(alpha: 0), color],
          transform: GradientRotation(start),
        ).createShader(rect),
    );
    final head = start + _sweep;
    final radius = arc.width / 2;
    canvas.drawCircle(
      arc.center + Offset(math.cos(head), math.sin(head)) * radius,
      _stroke / 2,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.turn != turn || old.color != color || old.track != track;
}
