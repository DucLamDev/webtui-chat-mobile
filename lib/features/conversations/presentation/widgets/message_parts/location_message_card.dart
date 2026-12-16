import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../app/providers/foundation_providers.dart';
import '../../../../../design_system/icons/webtui_icons.dart';
import '../../../../../design_system/tokens/webtui_colors.dart';
import '../../../../../design_system/tokens/webtui_radii.dart';
import '../../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../../design_system/tokens/webtui_typography.dart';
import '../../../../../l10n/app_strings.dart';
import '../../../domain/entities/message_location.dart';

/// Thẻ vị trí trong phòng chat: ghim bản đồ, nhãn, toạ độ rút gọn, độ chính xác
/// và nút "Mở bản đồ". Không nhúng bản đồ của bên thứ ba; đường dẫn dựng từ
/// toạ độ trong metadata, không lấy từ `body`.
class LocationMessageCard extends ConsumerWidget {
  const LocationMessageCard({
    required this.location,
    required this.outgoing,
    super.key,
  });

  final MessageLocation location;
  final bool outgoing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WebTuiColors.of(context);
    final title = location.label.isEmpty
        ? tr('Vị trí đã chia sẻ', 'Shared location')
        : location.label;
    final accuracy = location.accuracyText;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260, minWidth: 200),
      child: DecoratedBox(
        key: const Key('location_message_card'),
        decoration: BoxDecoration(
          color: outgoing ? colors.messageOutgoing : colors.messageIncoming,
          borderRadius: BorderRadius.circular(WebTuiRadii.lg),
          border: Border.all(
            color: outgoing ? colors.messageOutgoingBorder : colors.border,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(WebTuiSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.primarySoft,
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Icon(
                        WebTuiIcons.location,
                        size: 22,
                        color: colors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: WebTuiSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: WebTuiTypography.bodyMedium.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          location.shortCoordinates,
                          key: const Key('location_message_coordinates'),
                          style: WebTuiTypography.bodySmall.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        if (accuracy != null)
                          Text(
                            tr('Độ chính xác $accuracy', 'Accuracy $accuracy'),
                            style: WebTuiTypography.bodySmall.copyWith(
                              color: colors.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: WebTuiSpacing.sm),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('location_open_map'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 44),
                  ),
                  onPressed: () => _open(context, ref),
                  icon: const Icon(WebTuiIcons.location, size: 18),
                  label: Text(tr('Mở bản đồ', 'Open map')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final opened = await ref
        .read(externalUrlLauncherProvider)
        .open(location.mapUri.toString());
    if (!opened) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(tr('Không mở được bản đồ.', 'Could not open the map.')),
        ),
      );
    }
  }
}
