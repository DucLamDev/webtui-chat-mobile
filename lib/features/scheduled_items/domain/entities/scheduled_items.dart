/// Tin nhắn hẹn giờ gửi của mình (`scheduled_messages` ở máy chủ).
final class ScheduledMessageItem {
  const ScheduledMessageItem({
    required this.id,
    required this.channelId,
    required this.body,
    required this.scheduledFor,
    required this.status,
    this.encrypted = false,
    this.lastError,
  });

  final String id;
  final String channelId;

  /// Nội dung; rỗng với tin mã hoá (máy chủ không đọc được).
  final String body;
  final DateTime scheduledFor;

  /// `pending`, `sent`, `cancelled`, `failed`.
  final String status;

  /// Tin mã hoá đầu cuối: chỉ ghi "Tin mã hoá", không hiện nội dung.
  final bool encrypted;
  final String? lastError;

  bool get isPending => status == 'pending';
  bool get isFailed => status == 'failed';
}

/// Lời nhắc về một tin (`message_reminders` ở máy chủ).
final class MessageReminderItem {
  const MessageReminderItem({
    required this.id,
    required this.channelId,
    required this.messageId,
    required this.remindAt,
    required this.status,
    this.note = '',
  });

  final String id;
  final String channelId;
  final String messageId;
  final DateTime remindAt;

  /// `pending`, `sent`, `cancelled`.
  final String status;
  final String note;

  bool get isPending => status == 'pending';
}
