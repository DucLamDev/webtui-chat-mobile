import 'chat_message.dart';

/// Một tin chưa đọc có nhắc tên mình (`GET .../messages/unread-mentions`).
final class UnreadMention {
  const UnreadMention({required this.id, required this.createdAt});

  final String id;
  final DateTime createdAt;
}

/// Kết quả chuyển tiếp nhiều tin tới một nơi nhận.
final class ForwardedBatch {
  const ForwardedBatch({required this.targetChannelId, required this.messages});

  final String targetChannelId;
  final List<ChatMessage> messages;
}

/// Mốc đã đọc của mình và quyền nhắc cả nhóm trong một hội thoại, lấy lúc mở
/// phòng chat.
final class ChannelReadMarker {
  const ChannelReadMarker({this.lastReadMessageId, this.canMentionAll = false});

  final String? lastReadMessageId;
  final bool canMentionAll;
}
