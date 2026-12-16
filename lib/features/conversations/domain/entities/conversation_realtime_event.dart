import 'call_session.dart';
import 'chat_message.dart';
import 'rich_message.dart';

enum ConversationRealtimeEventType {
  messageCreated,
  messageUpdated,
  messageDeleted,
  messagePinned,
  messageUnpinned,
  reactionChanged,
  attachmentCreated,

  /// Một đoạn chữ của tin đang chạy dần; chi tiết ở
  /// [ConversationRealtimeEvent.delta].
  messageDelta,

  /// Người dùng vừa xoá tin ở phía mình (`MessagesHidden`) / hoàn tác
  /// (`MessagesUnhidden`) trên một thiết bị của chính họ: `payload` có
  /// `channel_id`, `message_ids` (xem [payloadMessageIds]).
  messagesHidden,
  messagesUnhidden,

  /// Chép lời tin thoại đổi trạng thái (`payload` gốc có `file_id`, `status`).
  transcriptUpdated,
  typingStarted,
  typingStopped,

  /// Một thành viên vừa đọc tới đâu trong kênh 1-1 (`ChannelReadUpdated`):
  /// `payload` có `user_id`, `last_read_message_id`, `last_read_at`.
  channelReadUpdated,
  callInvited,
  callAccepted,
  callReady,
  callOffer,

  /// Bên kia xin một SDP offer mới (tín hiệu `renegotiate`, vd. vừa bật camera
  /// giữa cuộc gọi thoại). Chỉ người khởi tạo trả lời bằng `offer`.
  callRenegotiate,
  callAnswer,
  callIceCandidate,
  callRejected,
  callCancelled,
  callEnded,
  callMissed,

  /// Cuộc gọi đã được nhận ở một máy khác của chính người dùng (gửi vào room cá
  /// nhân của người nhận). Máy khác mã [ConversationRealtimeEvent.answeredDeviceId]
  /// thì tắt chuông, không ghi "cuộc gọi nhỡ".
  callAnsweredElsewhere,
  contactRequestCreated,
  contactRequestUpdated,
  contactRequestCancelled,

  /// Máy chủ vừa tạo chat bot thông báo cho người dùng (room cá nhân): làm mới
  /// danh sách hội thoại để chat bot hiện ngay, không chờ tải lại.
  noticeChannelCreated,

  /// Người dùng vừa được thêm vào một nhóm / kênh (`ChannelMemberAdded`, gửi
  /// vào room cá nhân vì họ chưa ở room kênh): `payload` có `workspace_id`,
  /// `channel_id`, `user_id`, `actor_user_id`. Làm mới danh sách hội thoại.
  channelMemberAdded,

  /// Thông tin kênh vừa đổi (`ChannelUpdated`: ảnh, tên, chế độ nhắn): `payload`
  /// có `channel_id`, `workspace_id`, `avatar_url`, `name`, `posting_mode`,
  /// `actor_user_id`. Làm mới danh sách hội thoại / màn thông tin kênh.
  channelUpdated,

  /// Vai trò một thành viên trong nhóm vừa đổi (`ChannelMemberUpdated`):
  /// `userId` là người bị đổi, `payload` có `role`, `actor_user_id`. Làm mới
  /// màn thông tin nhóm; là mình thì làm mới cả danh sách hội thoại (quyền
  /// nhắn / quản lý đổi theo vai trò).
  channelMemberUpdated,

  /// Một thành viên vừa rời nhóm (`ChannelMemberLeft`, gửi vào room kênh và
  /// room cá nhân của người rời): `userId` là người rời. Là mình thì bỏ nhóm
  /// khỏi danh sách; người khác thì làm mới số thành viên / thông tin nhóm.
  channelMemberLeft,

  /// Nhóm vừa bị xoá (lưu trữ) cho mọi thành viên (`ChannelArchived`, gửi vào
  /// room kênh và room cá nhân của từng thành viên): bỏ nhóm khỏi danh sách,
  /// đang mở thì đóng.
  channelArchived,

  /// Gọi nhóm có đổ chuông (Lõi 7), gửi vào room cá nhân: bắt đầu đổ chuông
  /// (`payload` là `GroupCall`), ngừng đổ chuông máy này
  /// (`payload.group_call_id`, `payload.reason`), cuộc gọi nhóm kết thúc.
  groupCallStarted,
  groupCallRingStopped,
  groupCallEnded,

  /// Hộp thư ticket khách đổi (phòng `workspace:<ws>:order-tickets`); chi tiết
  /// nằm trong [ConversationRealtimeEvent.payload].
  orderTicketUpdated,

  /// Phiên của chính kết nối này bị thu hồi (`SessionRevoked`, Lõi 2.1);
  /// `payload.session_id`, `payload.reason`.
  sessionRevoked,

  /// Có thiết bị mới chờ người dùng / quản trị duyệt
  /// (`DeviceApprovalRequested`, Lõi 2.3); chi tiết nằm trong `payload`.
  deviceApprovalRequested,

  /// Hộp thư khách (Lõi 6): hội thoại đổi (`InboxConversationUpdated`) / tin mới
  /// hoặc đổi trạng thái gửi (`InboxMessageCreated`); chi tiết ở `payload`.
  inboxConversationUpdated,
  inboxMessageCreated,

  /// Lịch họp đổi (`MeetingUpdated`, gửi vào room nhóm và room riêng của người
  /// tham dự): `payload` có `workspace_id`, `channel_id`, `meeting_id`,
  /// `series_id`, `change`. Tải lại danh sách / chi tiết họp đang mở.
  meetingUpdated,

  /// Hiện diện đổi (`PresenceChanged`, room riêng): `payload` có `workspace_id`,
  /// `user_id`, `status` (`online` / `offline`), `last_heartbeat_at`.
  presenceChanged,

  /// Thông báo công ty đổi (`AnnouncementChanged`, room riêng): `payload` có
  /// `workspace_id`, `announcement_id`, `action` (`published` / `withdrawn` /
  /// `updated`). Tải lại danh sách, số chờ xử lý và bài đang mở.
  announcementChanged,

  /// Kết nối realtime vừa nối lại sau khi rớt: tin trong lúc mất kết nối không
  /// được đẩy lại nên màn hình phải tự tải lại.
  reconnected,

  /// Máy chủ sắp ngắt kết nối vì máy này nhận sự kiện quá chậm: phải đồng bộ bù
  /// (`/sync`) rồi nối lại. Kho realtime tự đóng và nối lại kết nối.
  resyncRequired,
  unknown,
}

final class ConversationRealtimeEvent {
  const ConversationRealtimeEvent({
    required this.type,
    required this.workspaceId,
    required this.channelId,
    this.message,
    this.messageId,
    this.userId,
    this.timestamp,
    this.callId,
    this.callMode,
    this.callStatus,
    this.callInitiatorUserId,
    this.callTargetUserId,
    this.reason,
    this.callSdp = const {},
    this.callCandidate = const {},
    this.payload = const {},

    this.delta,

    this.eventId,
    this.targetDeviceId,
    this.answeredDeviceId,
    this.initiatorDeviceId,
  });

  final ConversationRealtimeEventType type;
  final String workspaceId;
  final String channelId;
  final ChatMessage? message;
  final String? messageId;
  final String? userId;
  final DateTime? timestamp;
  final String? callId;
  final CallMode? callMode;
  final CallStatus? callStatus;
  final String? callInitiatorUserId;
  final String? callTargetUserId;
  final String? reason;
  final Map<String, dynamic> callSdp;
  final Map<String, dynamic> callCandidate;

  /// Payload gốc, chỉ có với sự kiện ngoài hội thoại
  /// ([ConversationRealtimeEventType.orderTicketUpdated]) và
  /// [ConversationRealtimeEventType.transcriptUpdated].
  final Map<String, dynamic> payload;

  /// Chỉ có với [ConversationRealtimeEventType.messageDelta].
  final MessageStreamDelta? delta;

  /// Mã duy nhất của sự kiện (máy chủ mới) để bỏ sự kiện trùng.
  final String? eventId;

  /// Máy đích của tín hiệu WebRTC do máy chủ điền: khác máy này thì bỏ qua.
  final String? targetDeviceId;

  /// Máy đã nhận cuộc gọi (CallAccepted / CallAnsweredElsewhere).
  final String? answeredDeviceId;
  final String? initiatorDeviceId;

  bool get isCallEvent => switch (type) {
    ConversationRealtimeEventType.callInvited ||
    ConversationRealtimeEventType.callAccepted ||
    ConversationRealtimeEventType.callReady ||
    ConversationRealtimeEventType.callOffer ||
    ConversationRealtimeEventType.callRenegotiate ||
    ConversationRealtimeEventType.callAnswer ||
    ConversationRealtimeEventType.callIceCandidate ||
    ConversationRealtimeEventType.callRejected ||
    ConversationRealtimeEventType.callCancelled ||
    ConversationRealtimeEventType.callEnded ||
    ConversationRealtimeEventType.callMissed ||
    ConversationRealtimeEventType.callAnsweredElsewhere => true,
    _ => false,
  };

  bool get isContactEvent => switch (type) {
    ConversationRealtimeEventType.contactRequestCreated ||
    ConversationRealtimeEventType.contactRequestUpdated ||
    ConversationRealtimeEventType.contactRequestCancelled => true,
    _ => false,
  };

  /// `payload.message_ids` (sự kiện ẩn / hiện lại tin).
  List<String> get payloadMessageIds {
    final raw = payload['message_ids'] ?? payload['messageIds'];
    if (raw is! List) return const [];
    return [
      for (final value in raw)
        if (value is String && value.trim().isNotEmpty) value.trim(),
    ];
  }

  bool belongsTo({required String workspaceId, required String channelId}) {
    return this.workspaceId == workspaceId && this.channelId == channelId;
  }
}
