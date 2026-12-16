/// Trạng thái hội thoại riêng của người dùng như máy chủ lưu (ghim / ẩn / xoá
/// phía mình). `null` = không bật.
final class ConversationUserState {
  const ConversationUserState({
    required this.channelId,
    this.pinnedAt,
    this.hiddenAt,
    this.clearedAt,
  });

  final String channelId;
  final DateTime? pinnedAt;
  final DateTime? hiddenAt;
  final DateTime? clearedAt;
}
