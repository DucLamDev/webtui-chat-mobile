import 'package:flutter/material.dart';

import '../../../../design_system/components/webtui_components.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_radii.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/message_sticker.dart';

/// Bảng dưới chọn nhãn dán gói "Mèo Cam": bấm một nhãn là đóng bảng và trả nhãn
/// đó (nơi gọi gửi ngay). `null` = đóng bảng không chọn.
Future<StickerDefinition?> showStickerPickerSheet(BuildContext context) {
  return showWebTuiSheet<StickerDefinition>(
    context: context,
    builder: (context) => const StickerPickerSheet(),
  );
}

class StickerPickerSheet extends StatelessWidget {
  const StickerPickerSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: media.size.height * 0.6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          WebTuiSheetHeader(
            title: tr('Nhãn dán', 'Stickers'),
            subtitle: tr('Mèo Cam', 'Orange Cat'),
          ),
          Flexible(
            child: GridView.builder(
              key: const Key('sticker_picker_grid'),
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(
                WebTuiSpacing.lg,
                0,
                WebTuiSpacing.lg,
                WebTuiSpacing.lg + media.padding.bottom,
              ),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 96,
                mainAxisSpacing: WebTuiSpacing.sm,
                crossAxisSpacing: WebTuiSpacing.sm,
              ),
              itemCount: catFoxStickers.length,
              itemBuilder: (context, index) =>
                  _StickerTile(sticker: catFoxStickers[index]),
            ),
          ),
        ],
      ),
    );
  }
}

class _StickerTile extends StatelessWidget {
  const _StickerTile({required this.sticker});

  final StickerDefinition sticker;

  @override
  Widget build(BuildContext context) {
    final label = tr(sticker.viLabel, sticker.enLabel);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: WebTuiColors.of(context).backgroundMuted,
        borderRadius: BorderRadius.circular(WebTuiRadii.md),
        child: InkWell(
          key: ValueKey('sticker_pick_${sticker.id}'),
          borderRadius: BorderRadius.circular(WebTuiRadii.md),
          onTap: () => Navigator.of(context).pop(sticker),
          child: Padding(
            padding: const EdgeInsets.all(WebTuiSpacing.xs),
            child: Column(
              children: [
                Expanded(
                  child: Image.asset(
                    sticker.assetPath,
                    cacheWidth: 192,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                    errorBuilder: (context, error, stackTrace) =>
                        const SizedBox.shrink(),
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WebTuiTypography.labelSmall.copyWith(
                    color: WebTuiColors.of(context).textSecondary,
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
