import 'package:flutter/material.dart';

import '../../../../design_system/components/webtui_components.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_radii.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/message_sticker.dart';

/// Bảng dưới chọn nhãn dán: hàng trên chọn bộ, bấm một nhãn là đóng bảng và trả
/// nhãn đó (nơi gọi gửi ngay). `null` = đóng bảng không chọn.
Future<StickerDefinition?> showStickerPickerSheet(BuildContext context) {
  return showWebTuiSheet<StickerDefinition>(
    context: context,
    builder: (context) => const StickerPickerSheet(),
  );
}

/// Bộ mở gần nhất từ lúc mở app: bảng đóng sau mỗi lần gửi, mở lại vẫn ở đúng
/// bộ đó.
String _lastPackId = stickerPackCatFox;

class StickerPickerSheet extends StatefulWidget {
  const StickerPickerSheet({super.key});

  @override
  State<StickerPickerSheet> createState() => _StickerPickerSheetState();
}

class _StickerPickerSheetState extends State<StickerPickerSheet> {
  late int _index = stickerPacks
      .indexWhere((pack) => pack.id == _lastPackId)
      .clamp(0, stickerPacks.length - 1);

  void _select(int index) {
    _lastPackId = stickerPacks[index].id;
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final pack = stickerPacks[_index];
    // Cao cố định: đổi bộ ít / nhiều hình thì bảng không nhảy.
    return SizedBox(
      height: media.size.height * 0.6,
      child: Column(
        children: [
          WebTuiSheetHeader(title: tr('Nhãn dán', 'Stickers')),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              WebTuiSpacing.lg,
              0,
              WebTuiSpacing.lg,
              WebTuiSpacing.sm,
            ),
            child: Row(
              key: const Key('sticker_pack_tabs'),
              children: [
                for (final (index, item) in stickerPacks.indexed) ...[
                  if (index > 0) const SizedBox(width: WebTuiSpacing.xs),
                  Expanded(
                    child: _PackButton(
                      pack: item,
                      selected: index == _index,
                      onTap: () => _select(index),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: GridView.builder(
              // Khoá theo bộ: đổi bộ thì cuộn về đầu.
              key: Key('sticker_picker_grid_${pack.id}'),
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
              itemCount: pack.stickers.length,
              itemBuilder: (context, index) =>
                  _StickerTile(sticker: pack.stickers[index]),
            ),
          ),
        ],
      ),
    );
  }
}

class _PackButton extends StatelessWidget {
  const _PackButton({
    required this.pack,
    required this.selected,
    required this.onTap,
  });

  final StickerPack pack;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = WebTuiColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? colors.primarySoft : Colors.transparent,
        borderRadius: BorderRadius.circular(WebTuiRadii.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(WebTuiRadii.md),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: WebTuiSpacing.xs),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image.asset(
                    pack.stickers.first.stillAssetPath,
                    width: 26,
                    height: 26,
                    cacheWidth: 78,
                    excludeFromSemantics: true,
                    errorBuilder: (context, error, stackTrace) =>
                        const SizedBox.shrink(),
                  ),
                  const SizedBox(width: WebTuiSpacing.xs),
                  Flexible(
                    // Cỡ chữ lớn: co cho vừa ô, cắt thành "Mèo …" thì hai bộ giống nhau.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        tr(pack.viName, pack.enName),
                        maxLines: 1,
                        style: WebTuiTypography.bodySmall.copyWith(
                          color: selected
                              ? colors.primary
                              : colors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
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

class _StickerTile extends StatelessWidget {
  const _StickerTile({required this.sticker});

  final StickerDefinition sticker;

  @override
  Widget build(BuildContext context) {
    final label = tr(sticker.viLabel, sticker.enLabel);
    final reduce = MediaQuery.disableAnimationsOf(context);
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
                    reduce ? sticker.stillAssetPath : sticker.assetPath,
                    cacheWidth: 192,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                    errorBuilder: (context, error, stackTrace) =>
                        const SizedBox.shrink(),
                  ),
                ),
                // Nhãn động đã có chữ trong hình.
                if (!sticker.animated)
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
