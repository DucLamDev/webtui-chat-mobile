import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../design_system/components/webtui_components.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_radii.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../application/chat_message_extras.dart';
import '../../domain/entities/link_preview.dart';

/// Vùng bấm tối thiểu (dp) cho mọi nút trong các widget dưới đây.
const _minTap = 44.0;

// ---------------------------------------------------------------------------
// Vạch "Tin nhắn chưa đọc"
// ---------------------------------------------------------------------------

class UnreadMessagesDivider extends StatelessWidget {
  const UnreadMessagesDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final line = Expanded(
      child: Container(
        height: 1,
        color: WebTuiColors.primary.withValues(alpha: 0.35),
      ),
    );
    return Padding(
      key: const Key('unread_messages_divider'),
      padding: const EdgeInsets.symmetric(vertical: WebTuiSpacing.sm),
      child: Row(
        children: [
          line,
          Container(
            margin: const EdgeInsets.symmetric(horizontal: WebTuiSpacing.sm),
            padding: const EdgeInsets.symmetric(
              horizontal: WebTuiSpacing.md,
              vertical: WebTuiSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: WebTuiColors.primarySoft,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              tr('Tin nhắn chưa đọc', 'Unread messages'),
              style: WebTuiTypography.labelSmall.copyWith(
                color: WebTuiColors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          line,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Nút nổi "↓" (về tin mới nhất) và "@" (tin nhắc mình)
// ---------------------------------------------------------------------------

class ChatJumpButtons extends StatelessWidget {
  const ChatJumpButtons({
    required this.showLatest,
    required this.newCount,
    required this.mentionCount,
    required this.onLatest,
    required this.onMention,
    this.busy = false,
    super.key,
  });

  final bool showLatest;
  final int newCount;
  final int mentionCount;
  final VoidCallback onLatest;
  final VoidCallback onMention;

  /// Đang tải đoạn tin để nhảy tới: hiện vòng xoay trên nút.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (mentionCount > 0)
          _JumpButton(
            key: const Key('chat_jump_mention'),
            label: tr(
              'Tới tin nhắc bạn, còn $mentionCount',
              'Go to mention, $mentionCount left',
            ),
            count: mentionCount,
            onPressed: onMention,
            child: Text(
              '@',
              style: WebTuiTypography.titleMedium.copyWith(
                color: WebTuiColors.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        if (mentionCount > 0 && showLatest)
          const SizedBox(height: WebTuiSpacing.sm),
        if (showLatest)
          _JumpButton(
            key: const Key('chat_jump_latest'),
            label: newCount > 0
                ? tr(
                    'Về tin mới nhất, $newCount tin mới',
                    'Go to latest, $newCount new',
                  )
                : tr('Về tin mới nhất', 'Go to latest'),
            count: newCount,
            onPressed: onLatest,
            child: busy
                ? SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: WebTuiColors.primary,
                    ),
                  )
                : Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 28,
                    color: WebTuiColors.primary,
                  ),
          ),
      ],
    );
  }
}

class _JumpButton extends StatelessWidget {
  const _JumpButton({
    required this.label,
    required this.count,
    required this.onPressed,
    required this.child,
    super.key,
  });

  final String label;
  final int count;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Viền mảnh + bóng nhẹ (nền sáng không còn vòng xám đậm); nền tối
          // dùng viền sáng hơn nền để nút vẫn tách khỏi khung chat.
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: WebTuiColors.brightness == Brightness.dark
                    ? WebTuiColors.border
                    : WebTuiColors.hairline,
                width: 0.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: WebTuiColors.brightness == Brightness.dark
                        ? 0.35
                        : 0.08,
                  ),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Material(
              color: WebTuiColors.surface,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onPressed,
                child: SizedBox.square(
                  dimension: _minTap,
                  child: Center(child: child),
                ),
              ),
            ),
          ),
          if (count > 0)
            Positioned(
              top: -6,
              right: -4,
              child: IgnorePointer(
                child: Container(
                  constraints: const BoxConstraints(minWidth: 20),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: WebTuiColors.danger,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    textAlign: TextAlign.center,
                    style: WebTuiTypography.labelSmall.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Gợi ý nhắc tên trên ô soạn
// ---------------------------------------------------------------------------

class MentionSuggestionPanel extends StatelessWidget {
  const MentionSuggestionPanel({
    required this.candidates,
    required this.memberCount,
    required this.onSelected,
    super.key,
  });

  final List<MentionCandidate> candidates;

  /// Số thành viên hiện ở phụ đề "@All · N thành viên".
  final int memberCount;
  final ValueChanged<MentionCandidate> onSelected;

  @override
  Widget build(BuildContext context) {
    if (candidates.isEmpty) return const SizedBox.shrink();
    return Material(
      key: const Key('mention_suggestions'),
      color: WebTuiColors.surface,
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: WebTuiColors.hairline)),
        ),
        constraints: const BoxConstraints(maxHeight: 220),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: WebTuiSpacing.xs),
          children: [
            for (final candidate in candidates)
              _MentionTile(
                candidate: candidate,
                memberCount: memberCount,
                onTap: () => onSelected(candidate),
              ),
          ],
        ),
      ),
    );
  }
}

class _MentionTile extends StatelessWidget {
  const _MentionTile({
    required this.candidate,
    required this.memberCount,
    required this.onTap,
  });

  final MentionCandidate candidate;
  final int memberCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isAll = candidate.isAll;
    return InkWell(
      key: Key(isAll ? 'mention_all' : 'mention_${candidate.userId}'),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: WebTuiSpacing.lg,
            vertical: WebTuiSpacing.xs,
          ),
          child: Row(
            children: [
              if (isAll)
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: WebTuiColors.primarySoft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    WebTuiIcons.group,
                    size: 20,
                    color: WebTuiColors.primary,
                  ),
                )
              else
                WebTuiAvatar(
                  label: candidate.name,
                  imageUrl: candidate.avatarUrl,
                  gender: WebTuiAvatarGender.parse(candidate.gender),
                  size: 36,
                ),
              const SizedBox(width: WebTuiSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isAll
                          ? tr('Nhắc cả nhóm', 'Mention everyone')
                          : candidate.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WebTuiTypography.bodyMedium.copyWith(
                        color: WebTuiColors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (isAll)
                      Text(
                        memberCount > 0
                            ? tr(
                                '@All · $memberCount thành viên',
                                '@All · $memberCount members',
                              )
                            : '@All',
                        style: WebTuiTypography.bodySmall.copyWith(
                          color: WebTuiColors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Xem trước liên kết
// ---------------------------------------------------------------------------

/// Ảnh nhỏ của bản xem trước, tải kèm xác thực qua máy chủ.
class _LinkPreviewImage extends ConsumerWidget {
  const _LinkPreviewImage({
    required this.workspaceId,
    required this.previewId,
    required this.size,
  });

  final String workspaceId;
  final String previewId;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final load = ref.watch(loadLinkPreviewImageUseCaseProvider);
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    final target = (size * ratio).ceil().clamp(1, 1024);
    final placeholder = ColoredBox(
      color: WebTuiColors.backgroundMuted,
      child: Icon(
        WebTuiIcons.externalLink,
        size: 20,
        color: WebTuiColors.textMuted,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(WebTuiRadii.sm),
      child: SizedBox.square(
        dimension: size,
        child: WebTuiOwnedDecodedImage(
          key: ValueKey('link_preview_image_$previewId'),
          requestKey: '$workspaceId/$previewId/$target',
          loadBytes: () =>
              load.execute(workspaceId: workspaceId, previewId: previewId),
          maxEncodedBytes: 512 * 1024,
          decodeTargetWidth: target,
          decodeTargetHeight: target,
          width: size,
          height: size,
          fit: BoxFit.cover,
          loading: placeholder,
          fallback: placeholder,
        ),
      ),
    );
  }
}

/// Thẻ xem trước dưới bong bóng tin: ảnh nhỏ, tiêu đề (2 dòng), mô tả (2 dòng),
/// tên miền. Bấm thẻ = bấm liên kết.
class LinkPreviewCard extends StatelessWidget {
  const LinkPreviewCard({
    required this.workspaceId,
    required this.preview,
    required this.outgoing,
    required this.onOpen,
    super.key,
  });

  final String workspaceId;
  final LinkPreview preview;
  final bool outgoing;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final title = preview.title.isNotEmpty ? preview.title : preview.domain;
    final site = preview.siteName.isNotEmpty
        ? preview.siteName
        : preview.domain;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 300),
      child: Material(
        color: outgoing ? WebTuiColors.messageOutgoing : WebTuiColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(WebTuiRadii.md),
          side: BorderSide(
            color: outgoing
                ? WebTuiColors.messageOutgoingBorder
                : WebTuiColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('link_preview_card_${preview.id}'),
          onTap: () => onOpen(preview.url),
          child: Semantics(
            link: true,
            label: tr('Liên kết: $title', 'Link: $title'),
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minTap),
              child: Padding(
                padding: const EdgeInsets.all(WebTuiSpacing.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (preview.hasImage) ...[
                      _LinkPreviewImage(
                        workspaceId: workspaceId,
                        previewId: preview.id,
                        size: 64,
                      ),
                      const SizedBox(width: WebTuiSpacing.sm),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: WebTuiTypography.bodyMedium.copyWith(
                              color: WebTuiColors.textPrimary,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                            ),
                          ),
                          if (preview.description.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              preview.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: WebTuiTypography.bodySmall.copyWith(
                                color: WebTuiColors.textSecondary,
                              ),
                            ),
                          ],
                          const SizedBox(height: 2),
                          Text(
                            site,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: WebTuiTypography.labelSmall.copyWith(
                              color: WebTuiColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Thanh xem trước nhỏ trên ô soạn (đang tải / bản xem trước / lỗi) có nút ×.
class ComposerLinkPreviewBar extends StatelessWidget {
  const ComposerLinkPreviewBar({
    required this.workspaceId,
    required this.url,
    required this.preview,
    required this.loading,
    required this.failed,
    required this.onDismiss,
    super.key,
  });

  final String workspaceId;
  final String url;
  final LinkPreview? preview;
  final bool loading;
  final bool failed;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final value = preview;
    final Widget leading;
    final String title;
    final String subtitle;
    if (loading) {
      leading = SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: WebTuiColors.primary,
        ),
      );
      title = tr('Đang tải xem trước…', 'Loading preview…');
      subtitle = url;
    } else if (value != null) {
      leading = value.hasImage
          ? _LinkPreviewImage(
              workspaceId: workspaceId,
              previewId: value.id,
              size: 40,
            )
          : Icon(WebTuiIcons.externalLink, color: WebTuiColors.primary);
      title = value.title.isNotEmpty ? value.title : value.domain;
      subtitle = value.siteName.isNotEmpty ? value.siteName : value.domain;
    } else {
      leading = Icon(WebTuiIcons.warning, color: WebTuiColors.textMuted);
      title = tr('Không tải được xem trước', "Couldn't load the preview");
      subtitle = url;
    }
    return Container(
      key: const Key('composer_link_preview'),
      decoration: BoxDecoration(
        color: WebTuiColors.surface,
        border: Border(top: BorderSide(color: WebTuiColors.hairline)),
      ),
      padding: const EdgeInsets.only(left: WebTuiSpacing.lg),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 36,
            color: WebTuiColors.primary,
            margin: const EdgeInsets.only(right: WebTuiSpacing.sm),
          ),
          SizedBox(width: 40, child: Center(child: leading)),
          const SizedBox(width: WebTuiSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WebTuiTypography.bodySmall.copyWith(
                    color: WebTuiColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WebTuiTypography.labelSmall.copyWith(
                    color: WebTuiColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const Key('composer_link_preview_dismiss'),
            tooltip: tr('Bỏ xem trước liên kết', 'Remove link preview'),
            constraints: const BoxConstraints(
              minWidth: _minTap,
              minHeight: _minTap,
            ),
            onPressed: onDismiss,
            icon: Icon(
              WebTuiIcons.close,
              size: 20,
              color: WebTuiColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Chọn nhiều tin
// ---------------------------------------------------------------------------

/// Thanh trên khi đang chọn nhiều: "Đã chọn N" + nút thoát.
class MessageSelectionAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  const MessageSelectionAppBar({
    required this.count,
    required this.onClose,
    super.key,
  });

  final int count;
  final VoidCallback onClose;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) {
    final dark = WebTuiColors.brightness == Brightness.dark;
    return AppBar(
      key: const Key('message_selection_bar'),
      toolbarHeight: 64,
      backgroundColor: WebTuiColors.surface,
      foregroundColor: WebTuiColors.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      ),
      shape: Border(bottom: BorderSide(color: WebTuiColors.hairline)),
      automaticallyImplyLeading: false,
      leading: IconButton(
        key: const Key('message_selection_close'),
        tooltip: tr('Thoát chọn nhiều', 'Exit selection'),
        onPressed: onClose,
        icon: const Icon(WebTuiIcons.close, size: 26),
      ),
      titleSpacing: 0,
      title: Text(
        tr('Đã chọn $count', '$count selected'),
        style: WebTuiTypography.titleMedium.copyWith(
          color: WebTuiColors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Thanh thao tác đáy khi chọn nhiều: Chuyển tiếp, Sao chép, Xoá ở phía tôi,
/// Thu hồi (chỉ bật khi được phép).
class MessageSelectionActionBar extends StatelessWidget {
  const MessageSelectionActionBar({
    required this.count,
    required this.canForward,
    required this.canRecall,
    required this.onForward,
    required this.onCopy,
    required this.onHide,
    required this.onRecall,
    this.busy = false,
    super.key,
  });

  final int count;
  final bool canForward;
  final bool canRecall;
  final VoidCallback onForward;
  final VoidCallback onCopy;
  final VoidCallback onHide;
  final VoidCallback onRecall;

  /// Đang chạy một thao tác: khoá các nút.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final enabled = count > 0 && !busy;
    return Container(
      key: const Key('message_selection_actions'),
      decoration: BoxDecoration(
        color: WebTuiColors.surface,
        border: Border(top: BorderSide(color: WebTuiColors.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: WebTuiSpacing.xs),
          child: Row(
            children: [
              _SelectionAction(
                key: const Key('selection_forward'),
                icon: WebTuiIcons.forwardMessage,
                label: tr('Chuyển tiếp', 'Forward'),
                onPressed: enabled && canForward ? onForward : null,
              ),
              _SelectionAction(
                key: const Key('selection_copy'),
                icon: WebTuiIcons.copy,
                label: tr('Sao chép', 'Copy'),
                onPressed: enabled ? onCopy : null,
              ),
              _SelectionAction(
                key: const Key('selection_hide'),
                icon: WebTuiIcons.hidePreview,
                label: tr('Xoá ở phía tôi', 'Delete for me'),
                onPressed: enabled ? onHide : null,
              ),
              _SelectionAction(
                key: const Key('selection_recall'),
                icon: WebTuiIcons.delete,
                label: tr('Thu hồi', 'Unsend'),
                danger: true,
                onPressed: enabled && canRecall ? onRecall : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectionAction extends StatelessWidget {
  const _SelectionAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.danger = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final base = danger ? WebTuiColors.danger : WebTuiColors.primary;
    final color = enabled
        ? base
        : WebTuiColors.textMuted.withValues(alpha: 0.6);
    return Expanded(
      child: Semantics(
        button: true,
        enabled: enabled,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(WebTuiRadii.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 22, color: color),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WebTuiTypography.labelSmall.copyWith(
                    color: enabled ? WebTuiColors.textPrimary : color,
                    fontWeight: FontWeight.w600,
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

/// Ô tròn chọn tin ở đầu dòng khi đang chọn nhiều (vùng bấm 44).
class MessageSelectionCheck extends StatelessWidget {
  const MessageSelectionCheck({
    required this.selected,
    required this.onTap,
    super.key,
  });

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: selected,
      label: tr('Chọn tin nhắn', 'Select message'),
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox.square(
          dimension: _minTap,
          child: Center(
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? WebTuiColors.primary : Colors.transparent,
                border: Border.all(
                  color: selected
                      ? WebTuiColors.primary
                      : WebTuiColors.textMuted,
                  width: 2,
                ),
              ),
              child: selected
                  ? Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: WebTuiColors.textOnPrimary,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
