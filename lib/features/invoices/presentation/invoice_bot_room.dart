import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/app_strings.dart';
import '../../conversations/presentation/controllers/conversation_home_controller.dart';

/// Mã cố định của kênh nguồn Bot Kế toán.
const invoiceBotChannelSlug = 'bot-ke-toan';

/// Đường dẫn mở một phòng chat với bot (tới đúng tin nếu có [messageId]).
String invoiceChatLocation({
  required String workspaceId,
  required String channelId,
  String messageId = '',
}) => Uri(
  path: '/conversations/${Uri.encodeComponent(channelId)}',
  queryParameters: <String, String>{
    'workspaceId': workspaceId,
    'title': tr('Bot Kế toán', 'Accounting bot'),
    if (messageId.isNotEmpty) 'messageId': messageId,
  },
).toString();

/// Mở phòng riêng của mình với Bot Kế toán qua kênh nguồn.
Future<void> openInvoiceBot(
  BuildContext context,
  WidgetRef ref,
  String workspaceId,
) async {
  final provider = conversationHomeControllerProvider(workspaceId);
  final messenger = ScaffoldMessenger.of(context);
  // Giữ bộ điều khiển sống trong lúc chờ (màn này có thể mở từ thông báo).
  final subscription = ref.listenManual(provider, (_, _) {});
  try {
    final controller = ref.read(provider.notifier);
    var channel = ref
        .read(provider)
        .channels
        .where((item) => item.slug == invoiceBotChannelSlug)
        .firstOrNull;
    if (channel == null) {
      await controller.syncSilently();
      channel = ref
          .read(provider)
          .channels
          .where((item) => item.slug == invoiceBotChannelSlug)
          .firstOrNull;
    }
    final room = channel == null ? null : await controller.openChannel(channel);
    if (!context.mounted) return;
    if (room == null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Chưa mở được Bot Kế toán. Bạn tìm trong tab Tin nhắn.',
              'Couldn\'t open the accounting bot. Find it in the Messages tab.',
            ),
          ),
        ),
      );
      return;
    }
    await context.push<void>(
      invoiceChatLocation(workspaceId: workspaceId, channelId: room.channelId),
    );
  } finally {
    subscription.close();
  }
}
