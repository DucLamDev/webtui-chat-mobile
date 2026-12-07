import 'package:flutter/material.dart';

import '../../../../design_system/tokens/webtui_colors.dart';

/// Biểu tượng VPSTTT IDE (ô bo liền kiểu iOS, nền chuyển màu thương hiệu, hình
/// terminal trắng). Dùng chung cho lớp khoá và màn đang mở để biểu tượng đứng
/// yên một chỗ khi chuyển từ màn này sang màn kia.
class IdeWebAppIcon extends StatelessWidget {
  const IdeWebAppIcon({this.glow = 0, super.key});

  static const size = 92.0;

  /// Bóng màu toả thêm (0–1): màn đang mở cho bóng "thở".
  final double glow;

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? 0.35 : 0.32;
    return Container(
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
            color: c.primary.withValues(alpha: base + 0.18 * glow),
            blurRadius: 24 + 14 * glow,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: const Icon(Icons.terminal_rounded, size: 46, color: Colors.white),
    );
  }
}
