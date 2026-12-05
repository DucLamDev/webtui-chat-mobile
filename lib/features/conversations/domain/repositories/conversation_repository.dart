import '../../../../core/result/result.dart';
import '../entities/channel_file.dart';
import '../entities/chat_message.dart';
import '../entities/conversation_realtime_event.dart';
import '../entities/conversation_summary.dart';

abstract interface class ConversationRepository {
  Future<Result<List<ConversationSummary>>> listDirectConversations({
    required String workspaceId,
  });

  Future<Result<List<ConversationSummary>>> listChannels({
    required String workspaceId,
  });

  Future<Result<List<ContactSummary>>> listContacts();

  Future<Result<List<ContactSummary>>> listContactRequests({
    String status = 'all',
  });

  Future<Result<List<ContactSummary>>> listWorkspaceMembers({
    required String workspaceId,
  });

  Future<Result<List<PresenceSummary>>> listPresence({
    required String workspaceId,
  });

  Future<Result<void>> updatePresence({
    required String workspaceId,
    required String deviceId,
    required ConversationPresence status,
    required String platform,
  });

  Future<Result<ConversationSummary>> getChannel({
    required String workspaceId,
    required String channelId,
  });

  Future<Result<ConversationSummary>> createChannel({
    required String workspaceId,
    required String slug,
    required String name,
    required String description,
    required ChannelVisibility visibility,
  });

  Future<Result<ChannelMember>> requestJoinChannel({
    required String workspaceId,
    required String channelId,
  });

  Future<Result<ConversationSummary>> openPrivateSession({
    required String workspaceId,
    required String channelId,
  });

  Future<Result<ConversationSummary>> createDirectConversation({
    required String workspaceId,
    required List<String> participantIds,
  });

  Future<Result<void>> markRead({
    required String workspaceId,
    required String channelId,
    required String lastReadMessageId,
  });

  Future<Result<List<ChannelMember>>> listMembers({
    required String workspaceId,
    required String channelId,
  });

  Future<Result<ChannelMember>> addMember({
    required String workspaceId,
    required String channelId,
    required String userId,
  });

  Future<Result<List<ChannelMember>>> listJoinRequests({
    required String workspaceId,
    required String channelId,
  });

  Future<Result<ChannelMember>> approveJoinRequest({
    required String workspaceId,
    required String channelId,
    required String userId,
  });

  Future<Result<void>> rejectJoinRequest({
    required String workspaceId,
    required String channelId,
    required String userId,
  });

  Future<Result<List<ChatMessage>>> listMessages({
    required String workspaceId,
    required String channelId,
    int limit = 50,
    String? beforeId,
  });

  Future<Result<MessagePage>> listMessagePage({
    required String workspaceId,
    required String channelId,
    int limit = 50,
    String? beforeId,
  });

  Future<Result<List<ChatMessage>>> searchMessages({
    required String workspaceId,
    required String query,
    String? channelId,
    String? senderId,
    String? kind,
    DateTime? dateFrom,
    DateTime? dateTo,
    int limit = 30,
  });

  Future<Result<MessagePage>> searchMessagePage({
    required String workspaceId,
    required String query,
    String? channelId,
    String? senderId,
    String? kind,
    DateTime? dateFrom,
    DateTime? dateTo,
    int limit = 30,
  });

  Future<Result<MessagePage>> listThread({
    required String workspaceId,
    required String channelId,
    required String messageId,
    int limit = 50,
  });

  Future<Result<List<ChatMessage>>> listPins({
    required String workspaceId,
    required String channelId,
  });

  /// [metadata] gửi kèm tin (vd. `voice` của tin thoại); rỗng thì không gửi.
  /// [mentionedUserIds] ghép với `<@id>` trong [body]; [noLinkPreview] tắt xem
  /// trước liên kết cho tin này.
  Future<Result<ChatMessage>> sendMessage({
    required String workspaceId,
    required String channelId,
    required String body,
    String? clientMessageId,
    String? parentId,
    bool silent = false,
    Map<String, Object?> metadata = const {},
    List<String> mentionedUserIds = const [],
    bool noLinkPreview = false,
  });

  Future<Result<ChatMessage>> editMessage({
    required String workspaceId,
    required String channelId,
    required String messageId,
    required String body,
  });

  Future<Result<void>> deleteMessage({
    required String workspaceId,
    required String channelId,
    required String messageId,
  });

  Future<Result<ChatMessage>> addReaction({
    required String workspaceId,
    required String channelId,
    required String messageId,
    required String emoji,
  });

  Future<Result<ChatMessage>> removeReaction({
    required String workspaceId,
    required String channelId,
    required String messageId,
    required String emoji,
  });

  Future<Result<ChatMessage>> pinMessage({
    required String workspaceId,
    required String channelId,
    required String messageId,
  });

  Future<Result<void>> unpinMessage({
    required String workspaceId,
    required String channelId,
    required String messageId,
  });

  Future<Result<ChatMessage>> forwardMessage({
    required String workspaceId,
    required String channelId,
    required String messageId,
    required String targetChannelId,
  });

  Future<Result<List<ChannelFile>>> listFiles({
    required String workspaceId,
    int limit = 40,
  });
}

abstract interface class ConversationRealtimeRepository {
  Stream<ConversationRealtimeEvent> subscribeToUser({
    required String workspaceId,
  });

  Stream<ConversationRealtimeEvent> subscribeToChannel({
    required String workspaceId,
    required String channelId,
  });

  /// Nghe tin mới của các hội thoại trong danh sách chat (để cập nhật số chưa
  /// đọc khi chưa mở phòng). Gọi lại với danh sách mới thì rời phòng không còn.
  /// Trả `null` (không làm gì) khi kết nối chưa mở cho [workspaceId]; không
  /// tự nối hay đổi workspace.
  Stream<ConversationRealtimeEvent>? watchChannels({
    required String workspaceId,
    required Iterable<String> channelIds,
  });

  Future<void> sendTyping({
    required String workspaceId,
    required String channelId,
    required bool isTyping,
  });

  /// Đảm bảo kết nối realtime của [workspaceId] đang SỐNG trước việc cần nhận
  /// sự kiện ngay (bắt máy cuộc gọi: offer / answer chỉ đi qua realtime; app
  /// vừa về từ nền). Kết nối "đang mở" nhưng im lâu (iOS treo app khi khoá
  /// máy, kết nối chết mà app không biết) thì hỏi thử / nối lại. Chờ tối đa
  /// [timeout]; `false` nếu chưa kịp (kho vẫn tự nối lại sau).
  Future<bool> ensureConnected({
    required String workspaceId,
    Duration timeout = const Duration(seconds: 5),
  });

  Future<void> disconnect();
}

abstract interface class ConversationDraftRepository {
  Future<String> readDraft({
    required String workspaceId,
    required String channelId,
  });

  Future<void> saveDraft({
    required String workspaceId,
    required String channelId,
    required String body,
  });

  Future<void> clearDraft({
    required String workspaceId,
    required String channelId,
  });
}
