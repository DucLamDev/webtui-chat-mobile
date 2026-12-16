import '../../../conversations/domain/entities/conversation_summary.dart';
import '../../domain/entities/call_history_item.dart';

/// Hội thoại để mở khi bấm một dòng cuộc gọi: ưu tiên bản đã có trong danh
/// sách hội thoại ([known], đủ ảnh, quyền...), không có thì dựng từ chính dòng
/// cuộc gọi (đủ để mở phòng chat và gọi lại 1-1).
ConversationSummary conversationForCall({
  required CallHistoryItem item,
  required String workspaceId,
  ConversationSummary? known,
}) {
  if (known != null) return known;
  final direct = item.kind == CallHistoryKind.direct;
  final peerId = item.peer?.userId.trim() ?? '';
  return ConversationSummary(
    id: item.channelId,
    workspaceId: workspaceId,
    channelId: item.channelId,
    kind: direct ? ConversationKind.direct : ConversationKind.channel,
    title: item.title,
    preview: '',
    updatedAt: item.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    avatarLabel: item.title,
    avatarUrl: item.avatarUrl,
    peerUserId: direct && peerId.isNotEmpty ? peerId : null,
    participantIds: direct && peerId.isNotEmpty ? [peerId] : const [],
    channelVisibility: direct
        ? ChannelVisibility.direct
        : ChannelVisibility.private,
    membershipStatus: MembershipStatus.active,
  );
}
