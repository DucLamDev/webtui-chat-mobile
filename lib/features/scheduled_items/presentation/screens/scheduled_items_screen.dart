import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:webtui_chat/l10n/app_strings.dart';

import '../../../../design_system/components/webtui_dialogs.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../conversations/presentation/controllers/conversation_home_controller.dart';
import '../../../conversations/presentation/widgets/message_cards/card_common.dart';
import '../../../work_hub/presentation/widgets/work_common.dart';
import '../../domain/entities/scheduled_items.dart';
import '../controllers/scheduled_items_controller.dart';

/// Tên hội thoại theo mã kênh, để hiện "gửi vào đâu". Kênh lạ thì để trống.
final scheduledChannelTitlesProvider = Provider.autoDispose
    .family<Map<String, String>, String>((ref, workspaceId) {
      final home = ref.watch(conversationHomeControllerProvider(workspaceId));
      return {
        for (final item in [...home.conversations, ...home.channels])
          item.channelId: item.title,
      };
    });

/// Đường dẫn mở màn này (từ ô trong lưới ứng dụng hoặc nút "Xem" sau khi hẹn giờ).
String scheduledItemsLocation(String workspaceId) => Uri(
  path: '/scheduled',
  queryParameters: {'workspaceId': workspaceId},
).toString();

typedef OpenScheduledTarget =
    void Function(String channelId, String title, {String? messageId});

/// "Hẹn giờ & nhắc": tin mình hẹn giờ gửi và lời nhắc về tin, xem / mở / huỷ.
class ScheduledItemsScreen extends ConsumerWidget {
  const ScheduledItemsScreen({
    required this.workspaceId,
    this.onOpen,
    super.key,
  });

  final String workspaceId;

  /// Chỉ để test; mặc định mở phòng chat bằng go_router.
  final OpenScheduledTarget? onOpen;

  void _open(
    BuildContext context,
    String channelId,
    String title, {
    String? messageId,
  }) {
    final handler = onOpen;
    if (handler != null) {
      handler(channelId, title, messageId: messageId);
      return;
    }
    context.push(
      Uri(
        path: '/conversations/${Uri.encodeComponent(channelId)}',
        queryParameters: {
          'workspaceId': workspaceId,
          if (title.isNotEmpty) 'title': title,
          if (messageId != null && messageId.isNotEmpty) 'messageId': messageId,
        },
      ).toString(),
    );
  }

  Future<void> _confirmCancel(
    BuildContext context,
    WidgetRef ref,
    ScheduledMessageItem item,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showWebTuiConfirmDialog(
      context,
      title: tr('Huỷ tin hẹn giờ?', 'Cancel scheduled message?'),
      message: tr(
        'Tin này sẽ không được gửi nữa.',
        'This message won\'t be sent.',
      ),
      confirmLabel: tr('Huỷ tin', 'Cancel message'),
      cancelLabel: tr('Giữ lại', 'Keep'),
      destructive: true,
    );
    if (!confirmed) return;
    final error = await ref
        .read(scheduledItemsControllerProvider(workspaceId).notifier)
        .cancelScheduled(item.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            error ?? tr('Đã huỷ tin hẹn giờ.', 'Scheduled message cancelled.'),
          ),
        ),
      );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    MessageReminderItem item,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showWebTuiConfirmDialog(
      context,
      title: tr('Xoá lời nhắc?', 'Delete reminder?'),
      message: tr(
        'Bạn sẽ không được nhắc về tin này nữa.',
        'You won\'t be reminded about this message.',
      ),
      confirmLabel: tr('Xoá', 'Delete'),
      cancelLabel: tr('Giữ lại', 'Keep'),
      destructive: true,
    );
    if (!confirmed) return;
    final error = await ref
        .read(scheduledItemsControllerProvider(workspaceId).notifier)
        .deleteReminder(item.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(error ?? tr('Đã xoá lời nhắc.', 'Reminder deleted.')),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(scheduledItemsControllerProvider(workspaceId));
    final controller = ref.read(
      scheduledItemsControllerProvider(workspaceId).notifier,
    );
    final titles = ref.watch(scheduledChannelTitlesProvider(workspaceId));
    String titleOf(String channelId) =>
        titles[channelId] ?? tr('Hội thoại', 'Conversation');

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Hẹn giờ & nhắc', 'Scheduled & reminders')),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => controller.load(silent: true),
          child: ListView(
            key: const Key('scheduled_items_list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
            children: [
              _SectionTitle(tr('Tin hẹn giờ', 'Scheduled messages')),
              ..._section<ScheduledMessageItem>(
                keyPrefix: 'scheduled',
                section: state.scheduled,
                onRetry: controller.load,
                emptyMessage: tr(
                  'Chưa có tin hẹn giờ. Mở một cuộc trò chuyện, soạn tin rồi chọn Hẹn giờ gửi.',
                  'No scheduled messages. Open a chat, write a message and choose Schedule send.',
                ),
                emptyIcon: WebTuiIcons.scheduleSend,
                builder: (item) => _ScheduledCard(
                  item: item,
                  channelTitle: titleOf(item.channelId),
                  busy: state.busyIds.contains(item.id),
                  onOpen: () =>
                      _open(context, item.channelId, titleOf(item.channelId)),
                  onCancel: () => _confirmCancel(context, ref, item),
                ),
              ),
              const SizedBox(height: 8),
              _SectionTitle(tr('Lời nhắc', 'Reminders')),
              ..._section<MessageReminderItem>(
                keyPrefix: 'reminder',
                section: state.reminders,
                onRetry: controller.load,
                emptyMessage: tr(
                  'Chưa có lời nhắc. Nhấn giữ một tin nhắn rồi chọn Nhắc sau 1 giờ.',
                  'No reminders. Long-press a message and choose Remind in 1 hour.',
                ),
                emptyIcon: WebTuiIcons.reminder,
                builder: (item) => _ReminderCard(
                  item: item,
                  channelTitle: titleOf(item.channelId),
                  busy: state.busyIds.contains(item.id),
                  onOpen: () => _open(
                    context,
                    item.channelId,
                    titleOf(item.channelId),
                    messageId: item.messageId,
                  ),
                  onDelete: () => _confirmDelete(context, ref, item),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _section<T>({
    required String keyPrefix,
    required ScheduledSection<T> section,
    required VoidCallback onRetry,
    required String emptyMessage,
    required IconData emptyIcon,
    required Widget Function(T item) builder,
  }) {
    switch (section.phase) {
      case ScheduledSectionPhase.loading:
        return [
          WorkSkeleton(
            key: Key('${keyPrefix}_loading'),
            height: 84,
            radius: 18,
          ),
        ];
      case ScheduledSectionPhase.unsupported:
        return [
          WorkEmptyBox(
            key: Key('${keyPrefix}_unsupported'),
            icon: Icons.cloud_off_rounded,
            message: tr(
              'Máy chủ chưa hỗ trợ tính năng này.',
              'The server doesn\'t support this yet.',
            ),
          ),
        ];
      case ScheduledSectionPhase.error:
        return [
          // Còn danh sách cũ thì vẫn hiện bên dưới lỗi.
          WorkErrorBox(
            key: Key('${keyPrefix}_error'),
            message: section.error.isEmpty
                ? tr('Không tải được danh sách.', 'Couldn\'t load the list.')
                : section.error,
            onRetry: onRetry,
          ),
          for (final item in section.items) builder(item),
        ];
      case ScheduledSectionPhase.loaded:
        if (section.items.isEmpty) {
          return [
            WorkEmptyBox(
              key: Key('${keyPrefix}_empty'),
              icon: emptyIcon,
              message: emptyMessage,
            ),
          ];
        }
        return [for (final item in section.items) builder(item)];
    }
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: WebTuiTypography.titleMedium.copyWith(
            fontWeight: FontWeight.w800,
            color: WebTuiColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// Khung chung của một mục: tiêu đề + giờ + nội dung, nút hành động bên dưới.
class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.cardKey,
    required this.title,
    required this.time,
    required this.body,
    required this.actionKey,
    required this.actionLabel,
    required this.actionIcon,
    required this.busy,
    required this.onOpen,
    required this.onAction,
    this.warning,
  });

  final Key cardKey;
  final String title;
  final String time;
  final String body;
  final Key actionKey;
  final String actionLabel;
  final IconData actionIcon;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onAction;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: WorkCard(
        key: cardKey,
        onTap: onOpen,
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        radius: 18,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: WebTuiTypography.bodyMedium.copyWith(
                fontWeight: FontWeight.w800,
                color: WebTuiColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              time,
              style: WebTuiTypography.bodySmall.copyWith(
                color: WebTuiColors.textSecondary,
              ),
            ),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                body,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: WebTuiTypography.bodyMedium.copyWith(
                  color: WebTuiColors.textPrimary,
                ),
              ),
            ],
            if (warning != null) ...[
              const SizedBox(height: 6),
              Text(
                warning!,
                style: WebTuiTypography.bodySmall.copyWith(
                  color: WebTuiColors.danger,
                ),
              ),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: actionKey,
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  foregroundColor: WebTuiColors.danger,
                ),
                onPressed: busy ? null : onAction,
                icon: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(actionIcon, size: 18),
                label: Text(actionLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScheduledCard extends StatelessWidget {
  const _ScheduledCard({
    required this.item,
    required this.channelTitle,
    required this.busy,
    required this.onOpen,
    required this.onCancel,
  });

  final ScheduledMessageItem item;
  final String channelTitle;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return _ItemCard(
      cardKey: Key('scheduled_${item.id}'),
      title: tr('Gửi vào $channelTitle', 'To $channelTitle'),
      time: tr(
        'Hẹn lúc ${formatCardDateTime(item.scheduledFor)}',
        'Set for ${formatCardDateTime(item.scheduledFor)}',
      ),
      body: item.encrypted ? tr('Tin mã hoá', 'Encrypted message') : item.body,
      warning: item.isFailed
          ? tr('Gửi không thành công.', 'Sending failed.')
          : null,
      actionKey: Key('scheduled_cancel_${item.id}'),
      actionLabel: tr('Huỷ', 'Cancel'),
      actionIcon: Icons.close_rounded,
      busy: busy,
      onOpen: onOpen,
      onAction: onCancel,
    );
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({
    required this.item,
    required this.channelTitle,
    required this.busy,
    required this.onOpen,
    required this.onDelete,
  });

  final MessageReminderItem item;
  final String channelTitle;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return _ItemCard(
      cardKey: Key('reminder_${item.id}'),
      title: tr('Tin trong $channelTitle', 'Message in $channelTitle'),
      time: tr(
        'Nhắc lúc ${formatCardDateTime(item.remindAt)}',
        'Remind at ${formatCardDateTime(item.remindAt)}',
      ),
      body: item.note,
      actionKey: Key('reminder_delete_${item.id}'),
      actionLabel: tr('Xoá', 'Delete'),
      actionIcon: Icons.delete_outline_rounded,
      busy: busy,
      onOpen: onOpen,
      onAction: onDelete,
    );
  }
}
