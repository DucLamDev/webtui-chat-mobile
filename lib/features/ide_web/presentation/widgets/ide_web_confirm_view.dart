import 'package:flutter/material.dart';

import '../../../../core/platform/biometric_auth_service.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import 'ide_web_code_window.dart';

/// Che VPSTTT IDE tới khi chủ máy xác nhận (vân tay / khuôn mặt / mã mở máy):
/// ai cầm được máy đã mở khoá cũng không vào thẳng được terminal.
///
/// Theo lớp khoá của app lớn (khoá app của iOS, app ngân hàng, app mật khẩu):
/// nền có ánh màu thương hiệu, biểu tượng app ở giữa kèm ổ khoá nhỏ, nút mở
/// khoá tròn ở dưới đúng loại sinh trắc của máy (Face ID / vân tay). Hộp hỏi của
/// hệ thống hiện đè lên; lúc đó nút toả sóng và không bấm được, chỉ còn
/// "Quay lại" làm lối thoát.
class IdeWebConfirmView extends StatelessWidget {
  const IdeWebConfirmView({
    required this.busy,
    required this.failure,
    required this.onConfirm,
    required this.onClose,
    this.onFallback,
    this.biometry = DeviceBiometry.none,
    super.key,
  });

  /// Hộp hỏi của hệ thống đang mở.
  final bool busy;

  /// Lần hỏi trước không xong (`null`: chưa hỏi / người dùng tự huỷ).
  final DeviceConfirmResult? failure;

  /// Loại sinh trắc của máy: chọn hình và lời trên nút.
  final DeviceBiometry biometry;
  final VoidCallback onConfirm;
  final VoidCallback onClose;

  /// "Đăng nhập lại bằng mật khẩu": chỉ hiện khi quét sinh trắc trục trặc
  /// ([DeviceConfirmResult.biometricFailed]).
  final VoidCallback? onFallback;

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final noLock = failure == DeviceConfirmResult.noLock;
    final amber = dark ? c.accentAmber : IdeWebInk.alertAmber;
    final title = noLock
        ? tr('Chưa đặt khoá màn hình', 'No screen lock set')
        : 'VPSTTT IDE';
    final subtitle = switch (failure) {
      DeviceConfirmResult.noLock => tr(
        'VPSTTT IDE cần vân tay, khuôn mặt hoặc mã mở máy. Đặt khoá màn hình trong Cài đặt của máy rồi thử lại.',
        'VPSTTT IDE needs a fingerprint, face or device passcode. Set a screen lock in your phone settings, then try again.',
      ),
      DeviceConfirmResult.unavailable => tr(
        'Chưa hỏi được vân tay hoặc mã mở máy. Thử lại nhé.',
        'Could not ask for your fingerprint or passcode. Please try again.',
      ),
      DeviceConfirmResult.resetFailed => tr(
        'Chưa xoá được phiên IDE cũ trên máy nên chưa đăng nhập lại được. Thử lại nhé.',
        'Could not clear the old IDE session on this phone, so you cannot sign in again yet. Please try again.',
      ),
      DeviceConfirmResult.biometricFailed => tr(
        'Chưa xác nhận được bằng Face ID / vân tay. Phiên IDE vẫn giữ nguyên, thử lại nhé.',
        'Face ID / fingerprint did not work. Your IDE session is kept, please try again.',
      ),
      _ => tr('Đã khoá để bảo vệ terminal', 'Locked to protect your terminal'),
    };
    final glow = noLock ? amber : c.primary;
    return DecoratedBox(
      key: const Key('ide_web_confirm'),
      decoration: BoxDecoration(
        color: c.background,
        gradient: RadialGradient(
          center: const Alignment(0, -0.45),
          radius: 1.1,
          colors: [
            glow.withValues(alpha: dark ? 0.22 : 0.14),
            glow.withValues(alpha: dark ? 0.05 : 0.03),
            c.background.withValues(alpha: 0),
          ],
          stops: const [0, 0.45, 1],
        ),
      ),
      // Giới hạn bề ngang đặt ngoài phần cuộn: SliverFillRemaining đo chiều cao
      // nội dung theo bề ngang của nó, đặt bên trong thì đo sai (chữ to bị tràn).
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
                        _AppMark(warning: noLock ? amber : null),
                        const SizedBox(height: 24),
                        Semantics(
                          container: true,
                          liveRegion: true,
                          child: Column(
                            children: [
                              Text(
                                title,
                                textAlign: TextAlign.center,
                                style: WebTuiTypography.titleLarge.copyWith(
                                  fontSize: noLock ? 22 : 26,
                                  height: 1.25,
                                  letterSpacing: -0.4,
                                  fontWeight: FontWeight.w700,
                                  color: c.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                subtitle,
                                textAlign: TextAlign.center,
                                style: WebTuiTypography.bodyMedium.copyWith(
                                  fontSize: 15,
                                  height: 1.45,
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(flex: 4),
                        const SizedBox(height: 24),
                        _UnlockButton(
                          busy: busy,
                          biometry: biometry,
                          retry: failure != null,
                          onPressed: onConfirm,
                        ),
                        if (failure == DeviceConfirmResult.biometricFailed &&
                            onFallback != null) ...[
                          const SizedBox(height: 12),
                          TextButton(
                            key: const Key('ide_web_confirm_fallback'),
                            onPressed: busy ? null : onFallback,
                            style: TextButton.styleFrom(
                              foregroundColor: c.primary,
                              minimumSize: const Size(120, 48),
                            ),
                            child: Text(
                              tr(
                                'Đăng nhập lại bằng mật khẩu',
                                'Sign in again with password',
                              ),
                              textAlign: TextAlign.center,
                              style: WebTuiTypography.bodyMedium.copyWith(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: c.primary,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        TextButton(
                          key: const Key('ide_web_confirm_close'),
                          onPressed: onClose,
                          style: TextButton.styleFrom(
                            foregroundColor: c.textSecondary,
                            minimumSize: const Size(120, 48),
                          ),
                          child: Text(
                            tr('Quay lại', 'Back'),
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
    );
  }
}

/// Biểu tượng app (ô bo kiểu iOS, nền chuyển màu thương hiệu) kèm ổ khoá nhỏ.
class _AppMark extends StatelessWidget {
  const _AppMark({this.warning});

  /// Màu cảnh báo cho ổ khoá (máy chưa đặt khoá màn hình).
  final Color? warning;

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    const size = 92.0;
    return ExcludeSemantics(
      child: SizedBox(
        width: size + 10,
        height: size + 10,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: Container(
                width: size,
                height: size,
                decoration: ShapeDecoration(
                  shape: const ContinuousRectangleBorder(
                    borderRadius: BorderRadius.all(Radius.circular(46)),
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: dark
                        ? const [Color(0xFF2F7DF0), Color(0xFF1B4FA8)]
                        : const [Color(0xFF2F86F2), Color(0xFF0A55B8)],
                  ),
                  shadows: [
                    BoxShadow(
                      color: c.primary.withValues(alpha: dark ? 0.35 : 0.32),
                      blurRadius: 24,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.terminal_rounded,
                  size: 46,
                  color: Colors.white,
                ),
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: c.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.background, width: 3),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? 0.4 : 0.12),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.lock_rounded,
                  size: 17,
                  color: warning ?? c.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Nút mở khoá tròn: hình Face ID / vân tay của máy, lời ở dưới. Hộp hỏi của
/// hệ thống đang mở thì toả sóng (tắt khi máy giảm chuyển động) và không bấm.
class _UnlockButton extends StatefulWidget {
  const _UnlockButton({
    required this.busy,
    required this.biometry,
    required this.retry,
    required this.onPressed,
  });

  final bool busy;
  final DeviceBiometry biometry;
  final bool retry;
  final VoidCallback onPressed;

  @override
  State<_UnlockButton> createState() => _UnlockButtonState();
}

class _UnlockButtonState extends State<_UnlockButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  static const _size = 76.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant _UnlockButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPulse();
  }

  void _syncPulse() {
    final animate = widget.busy && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!animate && _pulse.isAnimating) {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Widget _glyph(Color color) => switch (widget.biometry) {
    DeviceBiometry.faceId ||
    DeviceBiometry.face => _FaceScanGlyph(size: 36, color: color),
    DeviceBiometry.touchId || DeviceBiometry.fingerprint => Icon(
      Icons.fingerprint_rounded,
      size: 40,
      color: color,
    ),
    // Không có sinh trắc: hỏi lại thì hình "thử lại", lần đầu là ổ khoá mở.
    DeviceBiometry.none => Icon(
      widget.retry ? Icons.refresh_rounded : Icons.lock_open_rounded,
      size: 36,
      color: color,
    ),
  };

  String get _label {
    if (widget.busy) return tr('Đang chờ xác nhận…', 'Waiting for you…');
    if (widget.retry) return tr('Thử lại', 'Try again');
    return switch (widget.biometry) {
      DeviceBiometry.faceId => tr(
        'Mở khoá bằng Face ID',
        'Unlock with Face ID',
      ),
      DeviceBiometry.touchId => tr(
        'Mở khoá bằng Touch ID',
        'Unlock with Touch ID',
      ),
      DeviceBiometry.face => tr('Mở khoá bằng khuôn mặt', 'Unlock with face'),
      DeviceBiometry.fingerprint => tr(
        'Mở khoá bằng vân tay',
        'Unlock with fingerprint',
      ),
      DeviceBiometry.none => tr('Mở khoá', 'Unlock'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final busy = widget.busy;
    final ring = c.primary;
    final circle = SizedBox(
      width: _size + 40,
      height: _size + 40,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Sóng toả khi hộp hỏi của hệ thống đang mở.
          AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) {
              if (!busy) return const SizedBox.shrink();
              final t = _pulse.value;
              return Container(
                width: _size + 36 * t,
                height: _size + 36 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: ring.withValues(alpha: 0.45 * (1 - t)),
                    width: 2,
                  ),
                ),
              );
            },
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: _size,
            height: _size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dark ? c.primarySoft : c.surface,
              border: Border.all(
                color: ring.withValues(alpha: busy ? 0.7 : 0.28),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: ring.withValues(alpha: dark ? 0.25 : 0.18),
                  blurRadius: 20,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Center(child: _glyph(c.primary)),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      enabled: !busy,
      label: _label,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const Key('ide_web_confirm_button'),
          onTap: busy ? null : widget.onPressed,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                circle,
                Text(
                  _label,
                  textAlign: TextAlign.center,
                  style: WebTuiTypography.bodyMedium.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: busy ? c.textSecondary : c.primary,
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

/// Hình quét khuôn mặt (bốn góc khung + mặt) cho máy mở khoá bằng khuôn mặt;
/// bộ biểu tượng Material không có hình này.
class _FaceScanGlyph extends StatelessWidget {
  const _FaceScanGlyph({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _FaceScanPainter(color));
}

class _FaceScanPainter extends CustomPainter {
  const _FaceScanPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.075
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final r = s * 0.2;
    final arm = s * 0.12;
    final inset = paint.strokeWidth / 2;
    final a = inset;
    final b = s - inset;
    // Bốn góc khung.
    canvas
      ..drawPath(
        Path()
          ..moveTo(a, a + r + arm)
          ..lineTo(a, a + r)
          ..arcToPoint(Offset(a + r, a), radius: Radius.circular(r))
          ..lineTo(a + r + arm, a),
        paint,
      )
      ..drawPath(
        Path()
          ..moveTo(b - r - arm, a)
          ..lineTo(b - r, a)
          ..arcToPoint(Offset(b, a + r), radius: Radius.circular(r))
          ..lineTo(b, a + r + arm),
        paint,
      )
      ..drawPath(
        Path()
          ..moveTo(b, b - r - arm)
          ..lineTo(b, b - r)
          ..arcToPoint(Offset(b - r, b), radius: Radius.circular(r))
          ..lineTo(b - r - arm, b),
        paint,
      )
      ..drawPath(
        Path()
          ..moveTo(a + r + arm, b)
          ..lineTo(a + r, b)
          ..arcToPoint(Offset(a, b - r), radius: Radius.circular(r))
          ..lineTo(a, b - r - arm),
        paint,
      )
      // Mắt, mũi, miệng.
      ..drawLine(Offset(s * 0.34, s * 0.36), Offset(s * 0.34, s * 0.44), paint)
      ..drawLine(Offset(s * 0.66, s * 0.36), Offset(s * 0.66, s * 0.44), paint)
      ..drawPath(
        Path()
          ..moveTo(s * 0.5, s * 0.36)
          ..lineTo(s * 0.5, s * 0.56)
          ..lineTo(s * 0.45, s * 0.56),
        paint,
      )
      ..drawPath(
        Path()
          ..moveTo(s * 0.35, s * 0.67)
          ..quadraticBezierTo(s * 0.5, s * 0.78, s * 0.65, s * 0.67),
        paint,
      );
  }

  @override
  bool shouldRepaint(_FaceScanPainter oldDelegate) =>
      oldDelegate.color != color;
}
