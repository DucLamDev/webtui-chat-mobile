import 'package:flutter/material.dart';

import '../../../../design_system/components/webtui_components.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_density.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../../conversations/presentation/widgets/chat_call_history_card.dart';
import '../../domain/entities/call_history_item.dart';
import '../models/call_history_display.dart';

/// Một dòng cuộc gọi: ảnh, tên (đỏ khi gọi đến nhỡ), biểu tượng hướng gọi +
/// loại, câu kết quả, giờ; cuối dòng là nút gọi lại (chỉ cuộc gọi 1-1).
class CallHistoryTile extends StatelessWidget {
  const CallHistoryTile({
    required this.item,
    required this.now,
    required this.onOpen,
    this.onCallBack,
    super.key,
  });

  final CallHistoryItem item;
  final DateTime now;
  final VoidCallback? onOpen;

  /// `null` = không gọi lại được (gọi nhóm, thiếu người kia).
  final VoidCallback? onCallBack;

  IconData get _icon {
    if (item.isMissedIncoming) {
      return item.isVideo ? WebTuiIcons.videoOff : WebTuiIcons.phoneMissed;
    }
    if (item.isVideo) return WebTuiIcons.video;
    return item.direction == CallHistoryDirection.outgoing
        ? WebTuiIcons.phoneOutgoing
        : WebTuiIcons.phoneIncoming;
  }

  @override
  Widget build(BuildContext context) {
    final missed = item.isMissedIncoming;
    final tone = missed ? callCardMissedColor : WebTuiColors.textSecondary;
    final result = callResultLabel(item);
    final time = callTimeLabel(item.createdAt, now);
    final isGroup = item.kind == CallHistoryKind.group;
    final title = item.title.trim().isEmpty
        ? tr('Không rõ tên', 'Unknown')
        : item.title.trim();
    final callBackLabel = item.isVideo
        ? tr('Gọi video lại cho $title', 'Video call $title back')
        : tr('Gọi lại cho $title', 'Call $title back');
    return Semantics(
      container: true,
      label: [title, result, time].where((part) => part.isNotEmpty).join(', '),
      child: Material(
        color: WebTuiColors.page,
        child: InkWell(
          onTap: onOpen,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                WebTuiListDensity.rowPadding,
                8,
                4,
                8,
              ),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: WebTuiAvatar(
                      label: title,
                      imageUrl: item.avatarUrl,
                      size: WebTuiListDensity.avatarSize,
                      gender: isGroup ? null : WebTuiAvatarGender.neutral,
                    ),
                  ),
                  const SizedBox(width: WebTuiListDensity.avatarGap),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: WebTuiTypography.bodyMedium.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: missed
                                  ? callCardMissedColor
                                  : WebTuiColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Icon(_icon, size: 16, color: tone),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  result,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: WebTuiTypography.bodySmall.copyWith(
                                    color: tone,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (time.isNotEmpty)
                            Text(
                              time,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: WebTuiTypography.bodySmall.copyWith(
                                fontSize: 12,
                                color: WebTuiColors.textMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (onCallBack != null)
                    IconButton(
                      key: ValueKey('call-history-callback-${item.id}'),
                      tooltip: callBackLabel,
                      onPressed: onCallBack,
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: Icon(
                        item.isVideo ? WebTuiIcons.video : WebTuiIcons.phone,
                        color: WebTuiColors.primary,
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
