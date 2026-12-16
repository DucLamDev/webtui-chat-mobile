/// Một người trong danh sách "ai đã xem / đã nhận" tin mình gửi.
final class ReceiptPerson {
  const ReceiptPerson({
    required this.userId,
    required this.name,
    this.avatarUrl,
  });

  final String userId;
  final String name;
  final String? avatarUrl;
}

/// Ba nhóm rời nhau: người đã xem không nằm trong [delivered].
final class MessageReceipts {
  const MessageReceipts({
    required this.messageId,
    this.seen = const [],
    this.delivered = const [],
    this.pending = const [],
  });

  final String messageId;
  final List<ReceiptPerson> seen;
  final List<ReceiptPerson> delivered;
  final List<ReceiptPerson> pending;

  int get total => seen.length + delivered.length + pending.length;
}
