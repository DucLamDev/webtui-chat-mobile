import 'package:flutter/material.dart';

import '../../../../../design_system/tokens/webtui_colors.dart';
import '../../../../../design_system/tokens/webtui_typography.dart';
import '../../../../../l10n/app_strings.dart';
import '../../../domain/entities/message_sticker.dart';

/// Kích thước nhãn dán trong dòng tin (không khung bong bóng).
const stickerMessageSize = 120.0;

/// Ảnh nhãn dán trong phòng chat. Giờ / trạng thái gửi do dòng trạng thái của
/// tin vẽ ngay dưới, như tin thường.
class StickerMessageView extends StatelessWidget {
  const StickerMessageView({required this.sticker, super.key});

  final StickerDefinition sticker;

  @override
  Widget build(BuildContext context) {
    final label = tr(sticker.viLabel, sticker.enLabel);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      image: true,
      label: label,
      child: Image.asset(
        reduce ? sticker.stillAssetPath : sticker.assetPath,
        key: ValueKey('sticker_${sticker.pack}_${sticker.id}'),
        width: stickerMessageSize,
        height: stickerMessageSize,
        // Ảnh gốc 320: giải mã ở 2x kích thước hiển thị cho đỡ tốn bộ nhớ.
        cacheWidth: (stickerMessageSize * 2).round(),
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        gaplessPlayback: reduce,
        errorBuilder: (context, error, stackTrace) => SizedBox(
          width: stickerMessageSize,
          height: stickerMessageSize,
          child: Center(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: WebTuiTypography.bodyMedium.copyWith(
                color: WebTuiColors.of(context).textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
