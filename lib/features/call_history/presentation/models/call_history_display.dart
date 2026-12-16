import '../../../../l10n/app_strings.dart';
import '../../../conversations/presentation/widgets/chat_call_history_card.dart';
import '../../domain/entities/call_history_item.dart';

/// Câu kết quả dưới tên: "Gọi nhỡ", "Bạn đã từ chối", "Không trả lời", thời
/// lượng khi đã nghe...
String callResultLabel(CallHistoryItem item) {
  final incoming = item.direction == CallHistoryDirection.incoming;
  switch (item.result) {
    case CallHistoryResult.answered:
      return item.durationSeconds > 0
          ? ChatCallHistoryCard.durationLabel(item.durationSeconds)
          : tr('Đã kết nối', 'Connected');
    case CallHistoryResult.missed:
      return incoming
          ? tr('Gọi nhỡ', 'Missed call')
          : tr('Không trả lời', 'No answer');
    case CallHistoryResult.declined:
      return incoming
          ? tr('Bạn đã từ chối', 'You declined')
          : tr('Bị từ chối', 'Declined');
    case CallHistoryResult.cancelled:
      return tr('Đã huỷ', 'Cancelled');
    case CallHistoryResult.noAnswer:
      return tr('Không trả lời', 'No answer');
    case CallHistoryResult.failed:
      return tr('Không kết nối được', 'Couldn\'t connect');
    case CallHistoryResult.ongoing:
      return tr('Đang diễn ra', 'In progress');
    case CallHistoryResult.unknown:
      return item.isVideo
          ? tr('Cuộc gọi video', 'Video call')
          : tr('Cuộc gọi thoại', 'Voice call');
  }
}

/// Giờ của cuộc gọi: "Hôm nay 14:05", "Hôm qua 09:00", "25/08 09:00" (thêm
/// năm nếu khác năm nay). [now] truyền vào để kiểm thử.
String callTimeLabel(DateTime? createdAt, DateTime now) {
  if (createdAt == null) return '';
  final local = createdAt.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final time = '${_two(local.hour)}:${_two(local.minute)}';
  if (day == today) return tr('Hôm nay $time', 'Today $time');
  if (day == today.subtract(const Duration(days: 1))) {
    return tr('Hôm qua $time', 'Yesterday $time');
  }
  final date = local.year == today.year
      ? '${_two(local.day)}/${_two(local.month)}'
      : '${_two(local.day)}/${_two(local.month)}/${local.year}';
  return '$date $time';
}

String _two(int value) => value.toString().padLeft(2, '0');
