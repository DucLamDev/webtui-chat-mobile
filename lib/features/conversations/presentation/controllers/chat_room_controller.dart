import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/result/result.dart';
import '../../../../l10n/app_strings.dart';
import '../../../profile/application/use_cases/profile_use_cases.dart';
import '../../application/chat_message_extras.dart';
import '../../application/message_attachment_memo.dart';
import '../../application/sticker_location_policy.dart';
import '../../application/use_cases/call_use_cases.dart';
import '../../application/use_cases/conversation_realtime_reducer.dart';
import '../../application/use_cases/message_attachment_use_cases.dart';
import '../../application/use_cases/message_extras_use_cases.dart';
import '../../application/use_cases/message_media_uploader.dart';
import '../../application/use_cases/message_outbox_dispatcher.dart';
import '../../application/use_cases/message_outbox_use_cases.dart';
import '../../application/use_cases/message_stream_merger.dart';
import '../../application/use_cases/message_use_cases.dart';
import '../../application/use_cases/rich_message_use_cases.dart';
import '../../domain/entities/call_session.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/conversation_realtime_event.dart';
import '../../domain/entities/message_extras.dart';
import '../../domain/entities/message_location.dart';
import '../../domain/entities/message_outbox_item.dart';
import '../../domain/entities/message_sticker.dart';
import '../../domain/entities/message_voice.dart';
import '../../domain/entities/rich_message.dart';
import 'channel_membership_events.dart';
import 'media_cache_providers.dart';

final chatRoomControllerProvider = StateNotifierProvider.autoDispose
    .family<ChatRoomController, ChatRoomState, ChatRoomScope>((ref, scope) {
      final legalPolicy = ref.watch(legalAcceptanceAccessPolicyProvider);
      final controller = ChatRoomController(
        scope: scope,
        loadMessagesUseCase: ref.watch(loadMessagesUseCaseProvider),
        sendMessageUseCase: ref.watch(sendMessageUseCaseProvider),
        editMessageUseCase: ref.watch(editMessageUseCaseProvider),
        deleteMessageUseCase: ref.watch(deleteMessageUseCaseProvider),
        toggleReactionUseCase: ref.watch(toggleReactionUseCaseProvider),
        togglePinMessageUseCase: ref.watch(togglePinMessageUseCaseProvider),
        forwardMessageUseCase: ref.watch(forwardMessageUseCaseProvider),
        loadThreadUseCase: ref.watch(loadThreadUseCaseProvider),
        searchMessagesUseCase: ref.watch(searchMessagesUseCaseProvider),
        pickMessageAttachmentUseCase: ref.watch(
          pickMessageAttachmentUseCaseProvider,
        ),
        startVoiceMessageRecordingUseCase: ref.watch(
          startVoiceMessageRecordingUseCaseProvider,
        ),
        stopVoiceMessageRecordingUseCase: ref.watch(
          stopVoiceMessageRecordingUseCaseProvider,
        ),
        cancelVoiceMessageRecordingUseCase: ref.watch(
          cancelVoiceMessageRecordingUseCaseProvider,
        ),
        messageMediaUploader: ref.watch(messageMediaUploaderProvider),
        listMessageAttachmentsUseCase: ref.watch(
          listMessageAttachmentsUseCaseProvider,
        ),
        attachmentMemo: ref.watch(messageAttachmentMemoProvider),
        evictCachedAttachments: ref.watch(
          messageAttachmentCacheEvictionProvider,
        ),
        loadMessageOutboxUseCase: ref.watch(loadMessageOutboxUseCaseProvider),
        enqueueMessageOutboxUseCase: ref.watch(
          enqueueMessageOutboxUseCaseProvider,
        ),
        outboxDispatcher: ref.watch(messageOutboxDispatcherProvider),
        workspaceResets: ref
            .watch(workspaceRefreshSignalProvider)
            .resetsFor(scope.workspaceId),
        newClientMessageIdUseCase: ref.watch(newClientMessageIdUseCaseProvider),
        newAttachmentUploadItemUseCase: ref.watch(
          newAttachmentUploadItemUseCaseProvider,
        ),
        startCallUseCase: ref.watch(startCallUseCaseProvider),
        endCallUseCase: ref.watch(endCallUseCaseProvider),
        markConversationReadUseCase: ref.watch(
          markConversationReadUseCaseProvider,
        ),
        subscribeConversationRealtimeUseCase: ref.watch(
          subscribeConversationRealtimeUseCaseProvider,
        ),
        sendTypingUseCase: ref.watch(sendTypingUseCaseProvider),
        readDraftUseCase: ref.watch(readDraftUseCaseProvider),
        saveDraftUseCase: ref.watch(saveDraftUseCaseProvider),
        clearDraftUseCase: ref.watch(clearDraftUseCaseProvider),
        loadProfileUseCase: ref.watch(loadProfileUseCaseProvider),
        resolveCurrentUserId: () =>
            ref.read(resolveCurrentUserIdUseCaseProvider).execute(),
        getMessageUseCase: ref.watch(getMessageUseCaseProvider),
        listPinsUseCase: ref.watch(listPinsUseCaseProvider),
        loadReadMarkerUseCase: ref.watch(loadReadMarkerUseCaseProvider),
        loadMessagesAfterUseCase: ref.watch(loadMessagesAfterUseCaseProvider),
        loadUnreadMentionsUseCase: ref.watch(loadUnreadMentionsUseCaseProvider),
        hideMessagesUseCase: ref.watch(hideMessagesUseCaseProvider),
        forwardMessagesUseCase: ref.watch(forwardMessagesUseCaseProvider),
        canCreateUserContent: () => legalPolicy.canCreateUserContent,
        onLegalAcceptanceRequired: legalPolicy.requireAcceptance,
        // Rời / xoá nhóm (room kênh): người khác rời thì làm mới số thành
        // viên; nhóm bị xoá / mình rời thì bỏ nhóm và đóng phòng.
        onChannelMembershipEvent: (event, currentUserId) =>
            handleChannelMembershipEvent(
              read: ref.read,
              exists: ref.exists,
              event: event,
              currentUserId: currentUserId,
            ),
      )..load();
      return controller;
    });

final class ChatRoomScope {
  const ChatRoomScope({
    required this.workspaceId,
    required this.channelId,
    required this.title,
  });

  final String workspaceId;
  final String channelId;
  final String title;

  @override
  bool operator ==(Object other) {
    return other is ChatRoomScope &&
        other.workspaceId == workspaceId &&
        other.channelId == channelId &&
        other.title == title;
  }

  @override
  int get hashCode => Object.hash(workspaceId, channelId, title);
}

final class ChatRoomState {
  const ChatRoomState({
    required this.scope,
    this.messages = const [],
    this.pins = const [],
    this.searchResults = const [],
    this.threadMessages = const [],
    this.pendingAttachments = const [],
    this.outboxItems = const [],
    this.threadRootMessage,
    this.typingUserIds = const {},
    this.draft = '',
    this.threadDraft = '',
    this.searchQuery = '',
    this.nextCursor,
    this.hasMore = false,
    this.isLoading = false,
    this.isLoadingOlder = false,
    this.isSending = false,
    this.isSendingThread = false,
    this.isSearching = false,
    this.isRecordingVoice = false,
    this.isStartingCall = false,
    this.errorMessage,
    this.noticeMessage,
    this.currentUserId,
    this.highlightedMessageId,
    this.activeCall,
    this.voiceRecordingStartedAt,
    this.replyToMessage,
    this.editingMessage,
    this.unreadAnchorId,
    this.hasNewer = false,
    this.isLoadingNewer = false,
    this.newerCursor,
    this.unreadMentions = const [],
    this.canMentionAll = false,
    this.selectionMode = false,
    this.selectedMessageIds = const [],
    this.focusRequest = 0,
    this.newerArrivals = 0,
  });

  final ChatRoomScope scope;
  final List<ChatMessage> messages;

  /// Tin đã ghim của phòng (từ `GET .../pins`): máy chủ không đánh cờ ghim
  /// trong danh sách tin nên phải giữ riêng, gồm cả tin ngoài trang đang tải.
  final List<ChatMessage> pins;
  final List<ChatMessage> searchResults;
  final List<ChatMessage> threadMessages;
  final List<MessageAttachmentUploadItem> pendingAttachments;
  final List<MessageOutboxItem> outboxItems;
  final ChatMessage? threadRootMessage;
  final Set<String> typingUserIds;
  final String draft;
  final String threadDraft;
  final String searchQuery;
  final String? nextCursor;
  final bool hasMore;
  final bool isLoading;
  final bool isLoadingOlder;
  final bool isSending;
  final bool isSendingThread;
  final bool isSearching;
  final bool isRecordingVoice;
  final bool isStartingCall;
  final String? errorMessage;
  final String? noticeMessage;
  final String? currentUserId;
  final String? highlightedMessageId;
  final CallSession? activeCall;
  final DateTime? voiceRecordingStartedAt;
  final ChatMessage? replyToMessage;
  final ChatMessage? editingMessage;

  /// Vạch "Tin nhắn chưa đọc" nằm ngay trước tin này (tính một lần lúc mở
  /// phòng, giữ tới khi rời phòng). `null` = không có tin chưa đọc.
  final String? unreadAnchorId;

  /// Danh sách đang là một đoạn giữa (mở tại tin chưa đọc): còn tin mới hơn
  /// chưa tải, tải tiếp bằng `after_id = newerCursor`.
  final bool hasNewer;
  final bool isLoadingNewer;
  final String? newerCursor;

  /// Tin nhắc tên mình chưa xem (cũ nhất trước) cho nút "@".
  final List<UnreadMention> unreadMentions;

  /// Máy chủ cho mình nhắc cả nhóm (`can_mention_all`).
  final bool canMentionAll;

  /// Chế độ chọn nhiều tin; [selectedMessageIds] theo thứ tự bấm chọn.
  final bool selectionMode;
  final List<String> selectedMessageIds;

  /// Tăng mỗi lần cần cuộn tới [highlightedMessageId] (kể cả cùng tin).
  final int focusRequest;

  /// Số tin mới đến qua realtime khi đang xem đoạn giữa (chưa chèn vào danh
  /// sách), cộng vào số trên nút "↓".
  final int newerArrivals;

  /// Tin đang chọn, theo thứ tự thời gian.
  List<ChatMessage> get selectedMessages {
    if (selectedMessageIds.isEmpty) return const [];
    final ids = selectedMessageIds.toSet();
    return messages
        .where((message) => ids.contains(message.id))
        .toList(growable: false);
  }

  bool get hasComposerContext =>
      replyToMessage != null || editingMessage != null;
  bool get hasTypingUsers => typingUserIds.isNotEmpty;
  bool get hasPendingAttachments => pendingAttachments.isNotEmpty;
  bool get hasOutboxItems => outboxItems.isNotEmpty;
  int get failedOutboxCount =>
      outboxItems.where((item) => item.isFailed).length;
  int get sendingOutboxCount =>
      outboxItems.where((item) => item.isSending).length;

  /// Còn tệp đang nén / tải lên. Vẫn cho gửi: tin hiện ngay với tiến độ và bộ
  /// gửi tin chờ tự gửi khi tải xong (ô tải lỗi thì bị bỏ khi gửi).
  bool get hasUploadingAttachments => pendingAttachments.any(
    (item) => item.status == MessageAttachmentUploadStatus.uploading,
  );
  bool get canSend =>
      draft.trim().isNotEmpty ||
      pendingAttachments.any(
        (item) =>
            item.status == MessageAttachmentUploadStatus.uploaded ||
            item.status == MessageAttachmentUploadStatus.uploading ||
            item.status == MessageAttachmentUploadStatus.queued,
      );

  /// Tin đã ghim còn hiển thị; lấy bản mới nhất trong `messages` (sửa / xoá).
  List<ChatMessage> get pinnedMessages {
    final latest = {for (final message in messages) message.id: message};
    return [
      for (final pin in pins)
        if (!(latest[pin.id] ?? pin).isDeleted)
          (latest[pin.id] ?? pin).copyWith(isPinned: true),
    ];
  }

  ChatRoomState copyWith({
    List<ChatMessage>? messages,
    List<ChatMessage>? pins,
    List<ChatMessage>? searchResults,
    List<ChatMessage>? threadMessages,
    List<MessageAttachmentUploadItem>? pendingAttachments,
    List<MessageOutboxItem>? outboxItems,
    ChatMessage? threadRootMessage,
    Set<String>? typingUserIds,
    String? draft,
    String? threadDraft,
    String? searchQuery,
    String? nextCursor,
    bool? hasMore,
    bool? isLoading,
    bool? isLoadingOlder,
    bool? isSending,
    bool? isSendingThread,
    bool? isSearching,
    bool? isRecordingVoice,
    bool? isStartingCall,
    String? errorMessage,
    String? noticeMessage,
    String? currentUserId,
    String? highlightedMessageId,
    CallSession? activeCall,
    DateTime? voiceRecordingStartedAt,
    ChatMessage? replyToMessage,
    ChatMessage? editingMessage,
    String? unreadAnchorId,
    bool? hasNewer,
    bool? isLoadingNewer,
    String? newerCursor,
    List<UnreadMention>? unreadMentions,
    bool? canMentionAll,
    bool? selectionMode,
    List<String>? selectedMessageIds,
    int? focusRequest,
    int? newerArrivals,
    bool clearNewerCursor = false,
    bool clearError = false,
    bool clearNotice = false,
    bool clearSearch = false,
    bool clearThread = false,
    bool clearHighlight = false,
    bool clearActiveCall = false,
    bool clearVoiceRecording = false,
    bool clearReply = false,
    bool clearEditing = false,
  }) {
    return ChatRoomState(
      scope: scope,
      messages: messages ?? this.messages,
      pins: pins ?? this.pins,
      searchResults: clearSearch
          ? const []
          : searchResults ?? this.searchResults,
      threadMessages: clearThread
          ? const []
          : threadMessages ?? this.threadMessages,
      pendingAttachments: pendingAttachments ?? this.pendingAttachments,
      outboxItems: outboxItems ?? this.outboxItems,
      threadRootMessage: clearThread
          ? null
          : threadRootMessage ?? this.threadRootMessage,
      typingUserIds: typingUserIds ?? this.typingUserIds,
      draft: draft ?? this.draft,
      threadDraft: clearThread ? '' : threadDraft ?? this.threadDraft,
      searchQuery: clearSearch ? '' : searchQuery ?? this.searchQuery,
      nextCursor: nextCursor ?? this.nextCursor,
      hasMore: hasMore ?? this.hasMore,
      isLoading: isLoading ?? this.isLoading,
      isLoadingOlder: isLoadingOlder ?? this.isLoadingOlder,
      isSending: isSending ?? this.isSending,
      isSendingThread: isSendingThread ?? this.isSendingThread,
      isSearching: isSearching ?? this.isSearching,
      isRecordingVoice: isRecordingVoice ?? this.isRecordingVoice,
      isStartingCall: isStartingCall ?? this.isStartingCall,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      noticeMessage: clearNotice ? null : noticeMessage ?? this.noticeMessage,
      currentUserId: currentUserId ?? this.currentUserId,
      highlightedMessageId: clearHighlight
          ? null
          : highlightedMessageId ?? this.highlightedMessageId,
      activeCall: clearActiveCall ? null : activeCall ?? this.activeCall,
      voiceRecordingStartedAt: clearVoiceRecording
          ? null
          : voiceRecordingStartedAt ?? this.voiceRecordingStartedAt,
      replyToMessage: clearReply ? null : replyToMessage ?? this.replyToMessage,
      editingMessage: clearEditing
          ? null
          : editingMessage ?? this.editingMessage,
      unreadAnchorId: unreadAnchorId ?? this.unreadAnchorId,
      hasNewer: hasNewer ?? this.hasNewer,
      isLoadingNewer: isLoadingNewer ?? this.isLoadingNewer,
      newerCursor: clearNewerCursor ? null : newerCursor ?? this.newerCursor,
      unreadMentions: unreadMentions ?? this.unreadMentions,
      canMentionAll: canMentionAll ?? this.canMentionAll,
      selectionMode: selectionMode ?? this.selectionMode,
      selectedMessageIds: selectedMessageIds ?? this.selectedMessageIds,
      focusRequest: focusRequest ?? this.focusRequest,
      newerArrivals: newerArrivals ?? this.newerArrivals,
    );
  }
}

final class ChatRoomController extends StateNotifier<ChatRoomState> {
  ChatRoomController({
    required ChatRoomScope scope,
    required LoadMessagesUseCase loadMessagesUseCase,
    required SendMessageUseCase sendMessageUseCase,
    required EditMessageUseCase editMessageUseCase,
    required DeleteMessageUseCase deleteMessageUseCase,
    required ToggleReactionUseCase toggleReactionUseCase,
    required TogglePinMessageUseCase togglePinMessageUseCase,
    required ForwardMessageUseCase forwardMessageUseCase,
    required LoadThreadUseCase loadThreadUseCase,
    required SearchMessagesUseCase searchMessagesUseCase,
    required PickMessageAttachmentUseCase pickMessageAttachmentUseCase,
    required StartVoiceMessageRecordingUseCase
    startVoiceMessageRecordingUseCase,
    required StopVoiceMessageRecordingUseCase stopVoiceMessageRecordingUseCase,
    required CancelVoiceMessageRecordingUseCase
    cancelVoiceMessageRecordingUseCase,
    required MessageMediaUploader messageMediaUploader,
    required ListMessageAttachmentsUseCase listMessageAttachmentsUseCase,
    MessageAttachmentMemo? attachmentMemo,
    Future<void> Function(List<MessageAttachment> attachments)?
    evictCachedAttachments,
    required LoadMessageOutboxUseCase loadMessageOutboxUseCase,
    required EnqueueMessageOutboxUseCase enqueueMessageOutboxUseCase,
    required MessageOutboxDispatcher outboxDispatcher,
    Stream<String>? workspaceResets,
    required NewClientMessageIdUseCase newClientMessageIdUseCase,
    required NewAttachmentUploadItemUseCase newAttachmentUploadItemUseCase,
    required StartCallUseCase startCallUseCase,
    required EndCallUseCase endCallUseCase,
    required MarkConversationReadUseCase markConversationReadUseCase,
    required SubscribeConversationRealtimeUseCase
    subscribeConversationRealtimeUseCase,
    required SendTypingUseCase sendTypingUseCase,
    required ReadDraftUseCase readDraftUseCase,
    required SaveDraftUseCase saveDraftUseCase,
    required ClearDraftUseCase clearDraftUseCase,
    required LoadProfileUseCase loadProfileUseCase,
    Future<String?> Function()? resolveCurrentUserId,
    ListPinsUseCase? listPinsUseCase,
    GetMessageUseCase? getMessageUseCase,
    LoadReadMarkerUseCase? loadReadMarkerUseCase,
    LoadMessagesAfterUseCase? loadMessagesAfterUseCase,
    LoadUnreadMentionsUseCase? loadUnreadMentionsUseCase,
    HideMessagesUseCase? hideMessagesUseCase,
    ForwardMessagesUseCase? forwardMessagesUseCase,
    bool Function()? canCreateUserContent,
    void Function()? onLegalAcceptanceRequired,
    void Function(ConversationRealtimeEvent event, String? currentUserId)?
    onChannelMembershipEvent,
    ConversationRealtimeReducer reducer = const ConversationRealtimeReducer(),
  }) : _scope = scope,
       _onChannelMembershipEvent = onChannelMembershipEvent,
       _loadMessagesUseCase = loadMessagesUseCase,
       _sendMessageUseCase = sendMessageUseCase,
       _editMessageUseCase = editMessageUseCase,
       _deleteMessageUseCase = deleteMessageUseCase,
       _toggleReactionUseCase = toggleReactionUseCase,
       _togglePinMessageUseCase = togglePinMessageUseCase,
       _forwardMessageUseCase = forwardMessageUseCase,
       _loadThreadUseCase = loadThreadUseCase,
       _searchMessagesUseCase = searchMessagesUseCase,
       _pickMessageAttachmentUseCase = pickMessageAttachmentUseCase,
       _startVoiceMessageRecordingUseCase = startVoiceMessageRecordingUseCase,
       _stopVoiceMessageRecordingUseCase = stopVoiceMessageRecordingUseCase,
       _cancelVoiceMessageRecordingUseCase = cancelVoiceMessageRecordingUseCase,
       _messageMediaUploader = messageMediaUploader,
       _listMessageAttachmentsUseCase = listMessageAttachmentsUseCase,
       _attachmentMemo = attachmentMemo,
       _evictCachedAttachments = evictCachedAttachments,
       _loadMessageOutboxUseCase = loadMessageOutboxUseCase,
       _enqueueMessageOutboxUseCase = enqueueMessageOutboxUseCase,
       _outboxDispatcher = outboxDispatcher,
       _workspaceResets = workspaceResets,
       _newClientMessageIdUseCase = newClientMessageIdUseCase,
       _newAttachmentUploadItemUseCase = newAttachmentUploadItemUseCase,
       _startCallUseCase = startCallUseCase,
       _endCallUseCase = endCallUseCase,
       _markConversationReadUseCase = markConversationReadUseCase,
       _subscribeConversationRealtimeUseCase =
           subscribeConversationRealtimeUseCase,
       _sendTypingUseCase = sendTypingUseCase,
       _readDraftUseCase = readDraftUseCase,
       _saveDraftUseCase = saveDraftUseCase,
       _clearDraftUseCase = clearDraftUseCase,
       _loadProfileUseCase = loadProfileUseCase,
       _resolveCurrentUserId = resolveCurrentUserId,
       _listPinsUseCase = listPinsUseCase,
       _getMessageUseCase = getMessageUseCase,
       _loadReadMarkerUseCase = loadReadMarkerUseCase,
       _loadMessagesAfterUseCase = loadMessagesAfterUseCase,
       _loadUnreadMentionsUseCase = loadUnreadMentionsUseCase,
       _hideMessagesUseCase = hideMessagesUseCase,
       _forwardMessagesUseCase = forwardMessagesUseCase,
       _canCreateUserContent =
           canCreateUserContent ?? _allowUserContentByDefault,
       _onLegalAcceptanceRequired = onLegalAcceptanceRequired ?? _noop,
       _reducer = reducer,
       super(ChatRoomState(scope: scope));

  /// Phòng của bộ điều khiển; dùng được cả sau khi đã rời phòng (nút "Hoàn
  /// tác" bấm sau khi đóng phòng chỉ gọi máy chủ).
  final ChatRoomScope _scope;
  final LoadMessagesUseCase _loadMessagesUseCase;
  final SendMessageUseCase _sendMessageUseCase;
  final EditMessageUseCase _editMessageUseCase;
  final DeleteMessageUseCase _deleteMessageUseCase;
  final ToggleReactionUseCase _toggleReactionUseCase;
  final TogglePinMessageUseCase _togglePinMessageUseCase;
  final ForwardMessageUseCase _forwardMessageUseCase;
  final LoadThreadUseCase _loadThreadUseCase;
  final SearchMessagesUseCase _searchMessagesUseCase;
  final PickMessageAttachmentUseCase _pickMessageAttachmentUseCase;
  final StartVoiceMessageRecordingUseCase _startVoiceMessageRecordingUseCase;
  final StopVoiceMessageRecordingUseCase _stopVoiceMessageRecordingUseCase;
  final CancelVoiceMessageRecordingUseCase _cancelVoiceMessageRecordingUseCase;
  final MessageMediaUploader _messageMediaUploader;
  final ListMessageAttachmentsUseCase _listMessageAttachmentsUseCase;

  /// Tệp đính kèm đã hỏi của từng tin, dùng chung mọi phòng (null = không nhớ).
  final MessageAttachmentMemo? _attachmentMemo;

  /// Xoá tệp đã lưu trên máy của các tệp đính kèm (tin bị thu hồi / xoá /
  /// hết hạn); null = không xoá (kho tự dọn sau 7 ngày như trước).
  final Future<void> Function(List<MessageAttachment> attachments)?
  _evictCachedAttachments;
  final LoadMessageOutboxUseCase _loadMessageOutboxUseCase;
  final EnqueueMessageOutboxUseCase _enqueueMessageOutboxUseCase;
  final MessageOutboxDispatcher _outboxDispatcher;
  final Stream<String>? _workspaceResets;
  final NewClientMessageIdUseCase _newClientMessageIdUseCase;
  final NewAttachmentUploadItemUseCase _newAttachmentUploadItemUseCase;
  final StartCallUseCase _startCallUseCase;
  final EndCallUseCase _endCallUseCase;
  final MarkConversationReadUseCase _markConversationReadUseCase;
  final SubscribeConversationRealtimeUseCase
  _subscribeConversationRealtimeUseCase;
  final SendTypingUseCase _sendTypingUseCase;
  final ReadDraftUseCase _readDraftUseCase;
  final SaveDraftUseCase _saveDraftUseCase;
  final ClearDraftUseCase _clearDraftUseCase;
  final LoadProfileUseCase _loadProfileUseCase;

  /// Mã người dùng hiện tại lấy từ token trên máy (không gọi mạng); `null` thì
  /// tải hồ sơ như trước.
  final Future<String?> Function()? _resolveCurrentUserId;

  /// Tải lại một tin chạy dần khi thiếu đoạn (`null` = không tải lại, chờ bản cuối).
  final GetMessageUseCase? _getMessageUseCase;

  /// Tải danh sách tin ghim (`null` = không tải, thanh ghim không hiện).
  final ListPinsUseCase? _listPinsUseCase;

  /// Các API tin nhắn kiểu Zalo / Telegram (`null` = máy chủ / test không có,
  /// phòng chat hoạt động như cũ).
  final LoadReadMarkerUseCase? _loadReadMarkerUseCase;
  final LoadMessagesAfterUseCase? _loadMessagesAfterUseCase;
  final LoadUnreadMentionsUseCase? _loadUnreadMentionsUseCase;
  final HideMessagesUseCase? _hideMessagesUseCase;
  final ForwardMessagesUseCase? _forwardMessagesUseCase;

  /// Đã tính vạch chưa đọc / nút "@" lần mở phòng này (chỉ làm một lần).
  bool _readMarkerResolved = false;

  /// Tin đã xoá ở phía mình trong lúc mở phòng: bỏ qua sự kiện của chúng; giữ
  /// bản cuối để "Hoàn tác" hiện lại ngay không cần tải.
  final Set<String> _hiddenIds = {};
  final Map<String, ChatMessage> _hiddenCache = {};
  Timer? _flashTimer;
  final bool Function() _canCreateUserContent;
  final void Function() _onLegalAcceptanceRequired;
  final void Function(ConversationRealtimeEvent event, String? currentUserId)?
  _onChannelMembershipEvent;
  final ConversationRealtimeReducer _reducer;

  StreamSubscription<ConversationRealtimeEvent>? _realtimeSubscription;
  StreamSubscription<MessageOutboxDispatchUpdate>? _outboxSubscription;

  /// Nhãn dán / vị trí gửi quá thời gian chờ: giữ mã client để lần gửi lại
  /// giống hệt dùng lại cùng mã (máy chủ chống trùng theo `client_message_id`).
  final Map<String, String> _uncertainRichSends = {};
  StreamSubscription<String>? _workspaceResetSubscription;
  Timer? _typingStopTimer;

  /// Đoạn chữ của tin chạy dần chưa ghép được (đang tải lại tin / chờ đoạn trước).
  final Map<String, List<MessageStreamDelta>> _streamBuffers = {};
  final Set<String> _streamReloads = {};
  final Map<String, int> _streamReloadAttempts = {};
  static const _maxStreamReloads = 3;

  /// Lượt mở phòng đầu tiên đang chạy: lần gọi [load] chồng lên (quay lại
  /// app, nối lại) chờ chung, không tính vạch chưa đọc hai lần.
  Future<void>? _initialLoad;

  Future<void> load() {
    final pending = _initialLoad;
    if (pending != null) return pending;
    if (_readMarkerResolved) return _load();
    final initial = _load();
    _initialLoad = initial;
    return initial.whenComplete(() => _initialLoad = null);
  }

  Future<void> _load() async {
    // Subscribe before fetching history so a message committed while the
    // request is in flight cannot fall into the gap between GET and WebSocket.
    _subscribeRealtime();
    _subscribeOutboxAndResets();
    // Tải lại khi đã có tin (quay lại app, cuộc gọi kết thúc): làm ngầm, không
    // thay danh sách bằng màn "đang tải" và không mất vị trí đang đọc.
    state = state.copyWith(
      isLoading: state.messages.isEmpty,
      clearError: true,
      clearNotice: true,
    );
    final draftFuture = _readDraftUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
    );
    final outboxFuture = _loadMessageOutboxUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
    );
    // Mở phòng, nối lại, đồng bộ đều gọi lại hàm này: đã biết mình là ai thì
    // dùng lại, không tải lại hồ sơ (`/users/me`) mỗi lần.
    final currentUserIdFuture = resolveChatRoomUserId(
      known: state.currentUserId,
      fromToken: _resolveCurrentUserId,
      fromProfile: () async =>
          (await _loadProfileUseCase.execute()).valueOrNull?.id,
    );
    final pinsFuture = _refreshPins();
    // Lần mở đầu: mốc đã đọc + tin nhắc tên chưa đọc phải lấy TRƯỚC khi đánh
    // dấu đã đọc (đánh dấu xong thì máy chủ coi như đã đọc hết).
    final firstOpen = !_readMarkerResolved;
    final markerFuture = firstOpen
        ? _loadReadMarker(currentUserIdFuture)
        : Future<ChannelReadMarker?>.value();
    final mentionsFuture = firstOpen
        ? _loadUnreadMentions()
        : Future<List<UnreadMention>?>.value();
    final result = await _loadMessagesUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
    );
    await pinsFuture;
    final draft = await draftFuture;
    final outboxItems = await outboxFuture;
    final currentUserId = await currentUserIdFuture;
    final pendingMessages = outboxItems
        .map((item) => _optimisticMessage(item, currentUserId))
        .toList(growable: false);
    switch (result) {
      case Success<MessagePage>(value: final page):
        final loaded = _withoutHidden(
          _chronological(page.messages, currentUserId),
        );
        _forgetNewlyDeletedAttachments(loaded, userId: currentUserId);
        // Đang xem một đoạn giữa (về từ nền, gác máy...): KHÔNG chèn trang mới
        // nhất (hở giữa hai đoạn, đánh dấu đọc nhầm), chỉ cập nhật tin chờ gửi;
        // tin mới hơn tải dần khi cuộn xuống như `_catchUpAfterReconnect`.
        var messages = !firstOpen && state.hasNewer
            ? _mergeChronological(state.messages, pendingMessages)
            : _mergeChronological(loaded, [
                ...state.messages,
                ...pendingMessages,
              ]);
        // Đang xem một đoạn giữa (mở tại tin chưa đọc): giữ con trỏ tải tin
        // cũ của đoạn đó, tin mới hơn tải dần khi cuộn xuống.
        var nextCursor = state.hasNewer ? state.nextCursor : page.nextCursor;
        var hasMore = state.hasNewer ? state.hasMore : page.hasMore;
        var hasNewer = state.hasNewer;
        String? newerCursor = state.newerCursor;
        String? anchor;
        var canMentionAll = state.canMentionAll;
        List<UnreadMention>? mentions;
        if (firstOpen) {
          _readMarkerResolved = true;
          final marker = await markerFuture;
          mentions = await mentionsFuture;
          if (!mounted) return;
          canMentionAll = marker?.canMentionAll ?? false;
          final lastRead = marker?.lastReadMessageId;
          final window =
              unreadStartsBeforePage(
                loaded,
                lastReadMessageId: lastRead,
                hasOlder: page.hasMore,
              )
              ? await _loadUnreadWindow(lastRead!, currentUserId)
              : null;
          if (!mounted) return;
          if (window != null) {
            messages = _mergeChronological(window.messages, pendingMessages);
            anchor = window.anchorId;
            nextCursor = window.messages.first.id;
            hasMore = true;
            hasNewer = window.hasNewer;
            newerCursor = window.messages.last.id;
          } else {
            anchor = firstUnreadMessageId(
              loaded,
              lastReadMessageId: lastRead,
              currentUserId: currentUserId,
            );
          }
        }
        state = state.copyWith(
          messages: messages,
          draft: draft,
          outboxItems: outboxItems,
          currentUserId: currentUserId,
          nextCursor: nextCursor,
          hasMore: hasMore,
          hasNewer: hasNewer,
          newerCursor: newerCursor,
          clearNewerCursor: newerCursor == null,
          unreadAnchorId: anchor,
          unreadMentions: mentions,
          canMentionAll: canMentionAll,
          isLoading: false,
          clearError: true,
        );
        unawaited(_hydrateMissingAttachments(messages));
        await _markLatestRead();
        if (_canCreateUserContent()) {
          unawaited(retryOutbox(auto: true));
        }
      case FailureResult<MessagePage>(failure: final failure):
        // Tải lỗi: lần thử lại tính lại vạch chưa đọc (`_readMarkerResolved`
        // vẫn `false`); hai lượt hỏi trên tự bắt lỗi.
        if (firstOpen) unawaited(Future.wait([markerFuture, mentionsFuture]));
        state = state.copyWith(
          messages: _mergeChronological(state.messages, pendingMessages),
          draft: draft,
          outboxItems: outboxItems,
          currentUserId: currentUserId,
          isLoading: false,
          errorMessage: failure.message,
        );
        if (_canCreateUserContent()) {
          unawaited(retryOutbox(auto: true));
        }
    }
  }

  void suspendRealtime() {
    _typingStopTimer?.cancel();
    _typingStopTimer = null;
    unawaited(
      _sendTypingUseCase.execute(
        workspaceId: state.scope.workspaceId,
        channelId: state.scope.channelId,
        isTyping: false,
      ),
    );
    final subscription = _realtimeSubscription;
    _realtimeSubscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    state = state.copyWith(typingUserIds: const {});
  }

  Future<void> loadOlder() async {
    if (!state.hasMore || state.isLoadingOlder || state.nextCursor == null) {
      return;
    }
    state = state.copyWith(isLoadingOlder: true, clearError: true);
    final result = await _loadMessagesUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      beforeId: state.nextCursor,
    );
    switch (result) {
      case Success<MessagePage>(value: final page):
        final olderMessages = _withoutHidden(
          _chronological(page.messages, state.currentUserId),
        );
        _forgetNewlyDeletedAttachments(olderMessages);
        final messages = _mergeChronological(olderMessages, state.messages);
        state = state.copyWith(
          messages: messages,
          nextCursor: page.nextCursor,
          hasMore: page.hasMore,
          isLoadingOlder: false,
        );
        unawaited(_hydrateMissingAttachments(olderMessages));
      case FailureResult<MessagePage>(failure: final failure):
        state = state.copyWith(
          isLoadingOlder: false,
          errorMessage: failure.message,
        );
    }
  }

  void updateDraft(String body) {
    state = state.copyWith(draft: body);
    unawaited(
      _sendTypingUseCase.execute(
        workspaceId: state.scope.workspaceId,
        channelId: state.scope.channelId,
        isTyping: body.trim().isNotEmpty,
      ),
    );
    _typingStopTimer?.cancel();
    if (body.trim().isNotEmpty) {
      _typingStopTimer = Timer(const Duration(seconds: 3), () {
        unawaited(
          _sendTypingUseCase.execute(
            workspaceId: state.scope.workspaceId,
            channelId: state.scope.channelId,
            isTyping: false,
          ),
        );
      });
    }
  }

  Future<void> persistDraft() {
    return _saveDraftUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      body: state.draft,
    );
  }

  void startReply(ChatMessage message) {
    state = state.copyWith(replyToMessage: message, clearEditing: true);
  }

  void startEdit(ChatMessage message) {
    // Nhãn dán / vị trí: máy chủ không cho sửa chữ.
    if (!message.isMine || message.isDeleted || message.hasStickerOrLocation) {
      return;
    }
    state = state.copyWith(
      draft: message.body,
      editingMessage: message,
      clearReply: true,
    );
  }

  void cancelComposerContext() {
    state = state.copyWith(clearReply: true, clearEditing: true);
  }

  /// [mentionedUserIds]: người chọn từ ô gợi ý `@`; [noLinkPreview]: người
  /// dùng đã tắt thanh xem trước liên kết của tin này.
  Future<void> sendCurrentDraft({
    bool silent = false,
    List<String> mentionedUserIds = const [],
    bool noLinkPreview = false,
  }) async {
    final body = state.draft.trim();
    final attachmentsReady = state.pendingAttachments.any(
      (item) =>
          item.status == MessageAttachmentUploadStatus.uploaded ||
          item.status == MessageAttachmentUploadStatus.uploading ||
          item.status == MessageAttachmentUploadStatus.queued,
    );
    if ((body.isEmpty && !attachmentsReady) || state.isSending) {
      return;
    }
    if (!_guardUserContentMutation()) return;
    final attachmentFallback = _attachmentMessageFallback(
      state.pendingAttachments,
    );
    final voice = _uploadedVoiceMetadata(state.pendingAttachments);
    final pendingUploads = pendingOutboxUploads(state.pendingAttachments);
    final clientMessageId = _newClientMessageIdUseCase.execute();
    state = state.copyWith(isSending: true, clearError: true);
    final editing = state.editingMessage;
    if (editing == null) {
      final item = await _enqueueMessageOutboxUseCase.execute(
        workspaceId: state.scope.workspaceId,
        channelId: state.scope.channelId,
        clientMessageId: clientMessageId,
        body: body.isEmpty ? attachmentFallback : body,
        parentId: state.replyToMessage?.id,
        attachments: uploadedOutboxAttachments(state.pendingAttachments),
        pendingUploads: pendingUploads,
        silent: silent,
        metadata: voice == null ? const {} : {'voice': voice.toJson()},
        mentionedUserIds: mentionedUserIds,
        noLinkPreview: noLinkPreview,
      );
      if (mounted) {
        state = state.copyWith(
          messages: _upsertLocal(
            state.messages,
            _optimisticMessage(item, state.currentUserId),
          ),
          outboxItems: [...state.outboxItems, item],
          pendingAttachments: const [],
          draft: '',
          clearReply: true,
          clearEditing: true,
        );
      }
      await _clearDraftUseCase.execute(
        workspaceId: item.workspaceId,
        channelId: item.channelId,
      );
      await _dispatchOutbox(auto: false, focusItemId: item.id);
      if (mounted) {
        state = state.copyWith(isSending: false);
      }
      return;
    }

    final result = await _editMessageUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      messageId: editing.id,
      body: body,
    );
    if (!mounted) {
      return;
    }
    switch (result) {
      case Success<ChatMessage>(value: final message):
        final prepared = message.copyWith(
          isMine: message.senderId == state.currentUserId,
        );
        state = state.copyWith(
          messages: _upsertLocal(state.messages, prepared),
          draft: '',
          isSending: false,
          clearError: true,
          clearReply: true,
          clearEditing: true,
        );
        await _clearDraftUseCase.execute(
          workspaceId: state.scope.workspaceId,
          channelId: state.scope.channelId,
        );
        await _markLatestRead();
      case FailureResult<ChatMessage>(failure: final failure):
        state = state.copyWith(isSending: false, errorMessage: failure.message);
        await persistDraft();
    }
  }

  /// Gửi lại tin chờ của phòng này qua bộ gửi lại chung của app (đúng thứ tự
  /// tạo, không gửi trùng khi màn chính cũng đang gửi lại).
  Future<void> retryOutbox({bool auto = false}) async {
    if (!_guardUserContentMutation(notify: !auto)) return;
    await _dispatchOutbox(auto: auto);
  }

  /// Nút `reply` của thẻ bot: gửi chữ của nút như tin người dùng vào cùng
  /// kênh (qua hàng chờ gửi như tin thường), không đụng bản nháp đang gõ.
  Future<void> sendCardReply(String text) async {
    final body = text.trim();
    if (body.isEmpty) return;
    if (!_guardUserContentMutation()) return;
    final item = await _enqueueMessageOutboxUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      clientMessageId: _newClientMessageIdUseCase.execute(),
      body: body,
    );
    if (!mounted) return;
    state = state.copyWith(
      messages: _upsertLocal(
        state.messages,
        _optimisticMessage(item, state.currentUserId),
      ),
      outboxItems: _upsertOutboxItem(item),
    );
    await _dispatchOutbox(auto: false, focusItemId: item.id);
  }

  /// Gửi một nhãn dán: gửi thẳng (không qua hàng chờ gửi lại), mất mạng thì báo.
  Future<bool> sendSticker(StickerDefinition sticker) {
    return _sendRichMessage(
      body: '[Nhãn dán] ${sticker.viLabel}',
      metadata: stickerSendMetadata(sticker),
    );
  }

  /// Gửi vị trí đã xác nhận: gửi thẳng (không qua hàng chờ gửi lại).
  Future<bool> sendLocation(MessageLocation location) {
    return _sendRichMessage(
      body: location.sendBody,
      metadata: location.toSendMetadata(),
    );
  }

  Future<bool> _sendRichMessage({
    required String body,
    required Map<String, Object?> metadata,
  }) async {
    if (state.isSending) {
      state = state.copyWith(errorMessage: richMessageBusyText());
      return false;
    }
    if (!_guardUserContentMutation()) return false;
    final replyTo = state.replyToMessage;
    // Đang sửa tin: bỏ ngữ cảnh sửa (và chữ của tin đang sửa) trước khi gửi,
    // nhãn dán / vị trí không phải là bản sửa của tin đó.
    final wasEditing = state.editingMessage != null;
    state = state.copyWith(
      isSending: true,
      clearError: true,
      clearEditing: wasEditing,
      draft: wasEditing ? '' : null,
    );
    // Gửi lại sau lời báo "chưa chắc": dùng lại đúng mã để máy chủ chống trùng.
    final retryKey = '${replyTo?.id}|$body|${jsonEncode(metadata)}';
    final clientMessageId =
        _uncertainRichSends[retryKey] ?? _newClientMessageIdUseCase.execute();
    final result = await _sendMessageUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      body: body,
      clientMessageId: clientMessageId,
      parentId: replyTo?.id,
      metadata: metadata,
    );
    if (!mounted) return false;
    switch (result) {
      case Success<ChatMessage>(value: final message):
        _uncertainRichSends.remove(retryKey);
        state = state.copyWith(
          messages: _upsertLocal(
            state.messages,
            message.copyWith(isMine: message.senderId == state.currentUserId),
          ),
          isSending: false,
          clearReply: replyTo != null,
        );
        await _markLatestRead();
        return true;
      case FailureResult<ChatMessage>(failure: final failure):
        if (failure.kind == FailureKind.timeout) {
          _uncertainRichSends[retryKey] = clientMessageId;
        } else {
          _uncertainRichSends.remove(retryKey);
        }
        state = state.copyWith(
          isSending: false,
          errorMessage: richMessageSendFailureText(failure),
        );
        return false;
    }
  }

  Future<void> _dispatchOutbox({
    required bool auto,
    String? focusItemId,
  }) async {
    final result = await _outboxDispatcher.drainChannel(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      retryRejected: !auto,
    );
    if (!mounted || auto) return;
    final failure =
        (focusItemId == null ? null : result.updates[focusItemId]) ??
        result.firstFailure;
    if (failure != null && failure.isFailed && failure.error != null) {
      state = state.copyWith(errorMessage: failure.error);
    }
  }

  void _subscribeOutboxAndResets() {
    _outboxSubscription ??= _outboxDispatcher.updates
        .where(
          (update) =>
              update.item.workspaceId == state.scope.workspaceId &&
              update.item.channelId == state.scope.channelId,
        )
        .listen(_applyOutboxUpdate);
    _workspaceResetSubscription ??= _workspaceResets?.listen((_) {
      // Đồng bộ bù bị đặt lại: tải lại tin mới nhất (giữ bản nháp).
      unawaited(_catchUpAfterReconnect());
    });
  }

  /// Cập nhật trạng thái tin chờ khi bộ gửi lại (của phòng này hay của toàn
  /// app) đổi trạng thái tin.
  void _applyOutboxUpdate(MessageOutboxDispatchUpdate update) {
    if (!mounted) return;
    final item = update.item;
    final message = update.message?.copyWith(
      isMine: update.message?.senderId == state.currentUserId,
    );
    switch (update.phase) {
      case MessageOutboxDispatchPhase.sent:
        state = state.copyWith(
          messages: message == null
              ? state.messages
              : _upsertLocal(state.messages, message),
          outboxItems: _removeOutboxItem(item.id),
          clearError: true,
        );
        unawaited(_markLatestRead());
      case MessageOutboxDispatchPhase.failed when message != null:
        state = state.copyWith(
          messages: _setOptimisticDeliveryStatus(
            _upsertLocal(state.messages, message),
            item.clientMessageId,
            MessageOutboxStatus.failed,
          ),
          outboxItems: _upsertOutboxItem(item),
        );
      case MessageOutboxDispatchPhase.uploading:
        state = state.copyWith(
          messages: _upsertLocal(
            state.messages,
            _optimisticMessage(
              item,
              state.currentUserId,
              uploadProgress: update.progress,
              uploadStage: _uploadStageOf(item),
            ),
          ),
          outboxItems: _upsertOutboxItem(item),
        );
      case MessageOutboxDispatchPhase.sending ||
          MessageOutboxDispatchPhase.queued ||
          MessageOutboxDispatchPhase.failed:
        state = state.copyWith(
          messages: _upsertLocal(
            state.messages,
            _optimisticMessage(item, state.currentUserId),
          ),
          outboxItems: _upsertOutboxItem(item),
        );
    }
  }

  /// 'compressing' nếu có tệp của tin còn đang nén, ngược lại 'uploading'.
  String _uploadStageOf(MessageOutboxItem item) {
    for (final upload in item.pendingUploads) {
      final progress = _messageMediaUploader.progressOf(
        upload.clientAttachmentId,
      );
      if (progress?.stage == MessageMediaUploadStage.compressing) {
        return 'compressing';
      }
    }
    return 'uploading';
  }

  List<MessageOutboxItem> _upsertOutboxItem(MessageOutboxItem item) {
    final exists = state.outboxItems.any((entry) => entry.id == item.id);
    if (!exists) {
      return [...state.outboxItems, item];
    }
    return state.outboxItems
        .map((entry) => entry.id == item.id ? item : entry)
        .toList(growable: false);
  }

  List<MessageOutboxItem> _removeOutboxItem(String itemId) {
    return state.outboxItems
        .where((entry) => entry.id != itemId)
        .toList(growable: false);
  }

  Future<void> deleteMessage(ChatMessage message) async {
    final result = await _deleteMessageUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      messageId: message.id,
    );
    switch (result) {
      case Success<void>():
        final previous = _messageById(message.id)?.attachments;
        state = state.copyWith(
          messages: state.messages
              .map(
                (item) => item.id == message.id
                    ? item.copyWith(
                        body: '',
                        deletedAt: item.deletedAt ?? DateTime.now().toUtc(),
                      )
                    : item,
              )
              .toList(growable: false),
        );
        _forgetMessageAttachments(message.id, [
          ...?previous,
          ...message.attachments,
        ]);
      case FailureResult<void>(failure: final failure):
        state = state.copyWith(errorMessage: failure.message);
    }
  }

  Future<void> toggleReaction(ChatMessage message, String emoji) async {
    if (!_guardUserContentMutation()) return;
    final reacted = message.reactions.any(
      (reaction) => reaction.emoji == emoji && reaction.reactedByMe,
    );
    final result = await _toggleReactionUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      messageId: message.id,
      emoji: emoji,
      reactedByMe: reacted,
    );
    _mergeActionResult(result);
  }

  List<ChatMessage> _withoutPin(String messageId) =>
      state.pins.where((pin) => pin.id != messageId).toList(growable: false);

  List<ChatMessage> _withPin(ChatMessage message) => [
    message.copyWith(isPinned: true),
    ...state.pins.where((pin) => pin.id != message.id),
  ];

  /// Tải lại danh sách ghim; lỗi thì giữ danh sách cũ (không làm hỏng phòng).
  Future<void> _refreshPins() async {
    final useCase = _listPinsUseCase;
    if (useCase == null) return;
    try {
      final result = await useCase.execute(
        workspaceId: state.scope.workspaceId,
        channelId: state.scope.channelId,
      );
      if (!mounted) return;
      if (result case Success<List<ChatMessage>>(value: final pins)) {
        state = state.copyWith(
          pins: pins
              .map((pin) => pin.copyWith(isPinned: true))
              .toList(growable: false),
        );
      }
    } on Object {
      // Chỉ không hiện thanh ghim.
    }
  }

  /// Máy chủ không trả cờ ghim trong danh sách tin: đánh cờ theo `pins` để
  /// menu tin hiện đúng "Ghim" / "Bỏ ghim".
  @override
  set state(ChatRoomState value) {
    if (value.pins.isEmpty && !value.messages.any((m) => m.isPinned)) {
      super.state = value;
      return;
    }
    final ids = {for (final pin in value.pins) pin.id};
    var changed = false;
    final flagged = [
      for (final message in value.messages)
        if (message.isPinned != ids.contains(message.id))
          () {
            changed = true;
            return message.copyWith(isPinned: ids.contains(message.id));
          }()
        else
          message,
    ];
    super.state = changed ? value.copyWith(messages: flagged) : value;
  }

  Future<void> togglePin(ChatMessage message) async {
    if (!_guardUserContentMutation()) return;
    final result = await _togglePinMessageUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      messageId: message.id,
      isPinned: message.isPinned,
    );
    switch (result) {
      case Success<ChatMessage?>(value: final updated):
        if (updated == null) {
          state = state.copyWith(
            pins: _withoutPin(message.id),
            messages: state.messages
                .map(
                  (item) => item.id == message.id
                      ? item.copyWith(isPinned: false)
                      : item,
                )
                .toList(growable: false),
          );
        } else {
          state = state.copyWith(
            pins: _withPin(updated),
            messages: _upsertLocal(
              state.messages,
              updated.copyWith(isPinned: true),
            ),
          );
        }
      case FailureResult<ChatMessage?>(failure: final failure):
        state = state.copyWith(errorMessage: failure.message);
    }
  }

  Future<void> forwardMessage(
    ChatMessage message,
    String targetChannelId,
  ) async {
    if (!_guardUserContentMutation()) return;
    final result = await _forwardMessageUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      messageId: message.id,
      targetChannelId: targetChannelId,
    );
    switch (result) {
      case Success<ChatMessage>():
        state = state.copyWith(
          noticeMessage: tr('Đã chuyển tiếp tin nhắn.', 'Message forwarded.'),
        );
      case FailureResult<ChatMessage>(failure: final failure):
        state = state.copyWith(errorMessage: failure.message);
    }
  }

  Future<void> loadThread(ChatMessage message) async {
    final result = await _loadThreadUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      messageId: message.id,
    );
    switch (result) {
      case Success<MessagePage>(value: final page):
        state = state.copyWith(
          threadRootMessage: message,
          threadMessages: _chronological(page.messages, state.currentUserId),
          threadDraft: '',
        );
      case FailureResult<MessagePage>(failure: final failure):
        state = state.copyWith(errorMessage: failure.message);
    }
  }

  void updateThreadDraft(String body) {
    state = state.copyWith(threadDraft: body);
  }

  Future<void> sendThreadDraft() async {
    final root = state.threadRootMessage;
    final body = state.threadDraft.trim();
    if (root == null || body.isEmpty || state.isSendingThread) {
      return;
    }
    if (!_guardUserContentMutation()) return;
    state = state.copyWith(isSendingThread: true, clearError: true);
    final result = await _sendMessageUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      body: body,
      parentId: root.id,
    );
    switch (result) {
      case Success<ChatMessage>(value: final message):
        final prepared = message.copyWith(
          isMine: message.senderId == state.currentUserId,
        );
        state = state.copyWith(
          messages: _upsertLocal(state.messages, prepared),
          threadMessages: _upsertLocal(state.threadMessages, prepared),
          threadDraft: '',
          isSendingThread: false,
          clearError: true,
        );
        await _markLatestRead();
      case FailureResult<ChatMessage>(failure: final failure):
        state = state.copyWith(
          isSendingThread: false,
          errorMessage: failure.message,
        );
    }
  }

  Future<void> pickAttachment(MessageAttachmentPickSource source) async {
    if (!_guardUserContentMutation()) return;
    final pickedResult = await _pickMessageAttachmentUseCase.execute(source);
    switch (pickedResult) {
      case Success<PickedMessageAttachment?>(value: final picked):
        if (picked == null) {
          return;
        }
        await _queueAttachment(picked);
      case FailureResult<PickedMessageAttachment?>(failure: final failure):
        state = state.copyWith(errorMessage: failure.message);
    }
  }

  Future<void> queuePickedAttachment(PickedMessageAttachment picked) {
    return _queueAttachment(picked);
  }

  Future<void> startVoiceRecording() async {
    if (state.isRecordingVoice || state.isSending) {
      return;
    }
    if (!_guardUserContentMutation()) return;
    state = state.copyWith(clearError: true, clearNotice: true);
    final result = await _startVoiceMessageRecordingUseCase.execute();
    switch (result) {
      case Success<void>():
        state = state.copyWith(
          isRecordingVoice: true,
          voiceRecordingStartedAt: DateTime.now(),
          clearError: true,
        );
      case FailureResult<void>(failure: final failure):
        state = state.copyWith(errorMessage: failure.message);
    }
  }

  Future<void> stopVoiceRecording() async {
    if (!state.isRecordingVoice) {
      return;
    }
    final result = await _stopVoiceMessageRecordingUseCase.execute();
    state = state.copyWith(
      isRecordingVoice: false,
      clearVoiceRecording: true,
      clearError: true,
    );
    switch (result) {
      case Success<PickedMessageAttachment?>(value: final picked):
        if (picked != null && _guardUserContentMutation()) {
          await _queueAttachment(picked);
        }
      case FailureResult<PickedMessageAttachment?>(failure: final failure):
        state = state.copyWith(errorMessage: failure.message);
    }
  }

  Future<void> cancelVoiceRecording() async {
    if (!state.isRecordingVoice) {
      return;
    }
    final result = await _cancelVoiceMessageRecordingUseCase.execute();
    state = state.copyWith(
      isRecordingVoice: false,
      clearVoiceRecording: true,
      clearError: result.isSuccess,
      errorMessage: result.failureOrNull?.message,
    );
  }

  Future<void> _queueAttachment(PickedMessageAttachment picked) async {
    if (!_guardUserContentMutation()) return;
    final item = _newAttachmentUploadItemUseCase.execute(picked);
    state = state.copyWith(
      pendingAttachments: [...state.pendingAttachments, item],
      clearError: true,
    );
    await _uploadAttachment(item.clientAttachmentId);
  }

  Future<void> retryAttachment(String clientAttachmentId) {
    if (!_guardUserContentMutation()) return Future<void>.value();
    return _uploadAttachment(clientAttachmentId);
  }

  void removeAttachment(String clientAttachmentId) {
    state = state.copyWith(
      pendingAttachments: state.pendingAttachments
          .where((item) => item.clientAttachmentId != clientAttachmentId)
          .toList(growable: false),
    );
  }

  Future<void> _uploadAttachment(String clientAttachmentId) async {
    if (!_guardUserContentMutation()) return;
    final item = _attachmentItemById(
      state.pendingAttachments,
      clientAttachmentId,
    );
    final picked = item?.picked;
    if (item == null || picked == null) {
      return;
    }
    state = state.copyWith(
      pendingAttachments: _replaceAttachmentItem(
        state.pendingAttachments,
        item.copyWith(
          status: MessageAttachmentUploadStatus.uploading,
          progress: 0.08,
          clearError: true,
        ),
      ),
    );
    final result = await _messageMediaUploader.upload(
      workspaceId: state.scope.workspaceId,
      clientAttachmentId: clientAttachmentId,
      attachment: picked,
      onProgress: (progress) {
        if (!mounted) return;
        // Ô đã gỡ / đã chuyển vào tin chờ thì bỏ qua tiến độ.
        final current = _attachmentItemById(
          state.pendingAttachments,
          clientAttachmentId,
        );
        if (current == null ||
            current.status != MessageAttachmentUploadStatus.uploading) {
          return;
        }
        state = state.copyWith(
          pendingAttachments: _replaceAttachmentItem(
            state.pendingAttachments,
            current.copyWith(
              progress: progress.progress.clamp(0, 1),
              compressing:
                  progress.stage == MessageMediaUploadStage.compressing,
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    // Ô đã bị gỡ hoặc đã chuyển vào tin chờ (bộ gửi tin chờ lo tiếp).
    if (_attachmentItemById(state.pendingAttachments, clientAttachmentId) ==
        null) {
      return;
    }
    switch (result) {
      case Success<UploadedMessageFile>(value: final file):
        state = state.copyWith(
          pendingAttachments: _replaceAttachmentItem(
            state.pendingAttachments,
            item.copyWith(
              status: MessageAttachmentUploadStatus.uploaded,
              uploadedFile: file,
              progress: 1,
              compressing: false,
              clearError: true,
            ),
          ),
        );
      case FailureResult<UploadedMessageFile>(failure: final failure):
        state = state.copyWith(
          pendingAttachments: _replaceAttachmentItem(
            state.pendingAttachments,
            item.copyWith(
              status: MessageAttachmentUploadStatus.failed,
              progress: 0,
              compressing: false,
              errorMessage: failure.message,
            ),
          ),
          errorMessage: failure.message,
        );
    }
  }

  /// Tải lại thấy tin đã bị xoá (trước đó còn hiện, hoặc còn trong bộ nhớ tệp
  /// đính kèm): xoá tệp đã lưu trên máy của tin đó. Gọi trước khi thay state.
  void _forgetNewlyDeletedAttachments(
    List<ChatMessage> incoming, {
    String? userId,
  }) {
    for (final message in incoming) {
      if (!message.isDeleted) continue;
      final previous = _messageById(message.id);
      if (previous != null &&
          previous.isDeleted &&
          previous.attachments.isEmpty) {
        // Đã xử lý ở lần trước.
        continue;
      }
      _forgetMessageAttachments(message.id, [
        ...?previous?.attachments,
        ...message.attachments,
      ], userId: userId);
    }
  }

  /// Bỏ mục nhớ tệp của tin [messageId] và xoá tệp kho của mọi tệp đã biết
  /// ([known] + bộ nhớ tệp đính kèm). Lỗi xoá chỉ bỏ qua (kho tự dọn sau).
  void _forgetMessageAttachments(
    String messageId,
    List<MessageAttachment> known, {
    String? userId,
  }) {
    final remembered = _attachmentMemo?.remove(
      MessageAttachmentMemo.keyFor(
        userId: userId ?? state.currentUserId,
        workspaceId: state.scope.workspaceId,
        channelId: state.scope.channelId,
        messageId: messageId,
      ),
    );
    final byId = <String, MessageAttachment>{
      for (final attachment in [...known, ...?remembered])
        '${attachment.id}|${attachment.fileId}': attachment,
    };
    final evict = _evictCachedAttachments;
    if (byId.isEmpty || evict == null) return;
    unawaited(
      evict(byId.values.toList(growable: false)).catchError((Object _) {}),
    );
  }

  Future<void> _hydrateMissingAttachments(List<ChatMessage> messages) async {
    // Máy chủ đã gửi kèm tệp trong danh sách tin: nhớ lại để tin bị thu hồi
    // sau này (kể cả khi mở lại phòng) vẫn biết tệp nào cần xoá khỏi máy.
    for (final message in messages) {
      if (message.attachmentsIncluded &&
          message.attachments.isNotEmpty &&
          !message.isDeleted) {
        _attachmentMemo?.write(
          MessageAttachmentMemo.keyFor(
            userId: state.currentUserId,
            workspaceId: message.workspaceId,
            channelId: message.channelId,
            messageId: message.id,
          ),
          message.attachments,
        );
      }
    }
    final targets = messages
        .where(shouldHydrateMessageAttachments)
        .toList(growable: false);
    if (targets.isEmpty) {
      return;
    }

    // Tin đã hỏi trước đó (kể cả ở lần mở phòng trước): gắn lại ngay, không
    // hỏi lại máy chủ; chỉ hỏi các tin chưa biết.
    final hydrator = MessageAttachmentHydrator(
      memo: _attachmentMemo,
      fetch: (message) async {
        final result = await _listMessageAttachmentsUseCase.execute(
          workspaceId: message.workspaceId,
          channelId: message.channelId,
          messageId: message.id,
        );
        return result.valueOrNull;
      },
    );
    await for (final batch in hydrator.hydrate(
      targets,
      userId: state.currentUserId,
      isActive: () => mounted,
    )) {
      if (!mounted) {
        return;
      }
      _applyHydratedAttachments(batch);
    }
  }

  /// Gắn tệp đã biết vào các tin còn thiếu tệp (không đè tệp đang có).
  void _applyHydratedAttachments(
    Map<String, List<MessageAttachment>> attachmentsByMessageId,
  ) {
    state = state.copyWith(
      messages: state.messages
          .map((item) {
            final attachments = attachmentsByMessageId[item.id];
            return attachments != null && item.attachments.isEmpty
                ? item.copyWith(attachments: attachments)
                : item;
          })
          .toList(growable: false),
    );
  }

  Future<void> search(String query) async {
    final normalized = query.trim();
    if (normalized.isEmpty) {
      state = state.copyWith(clearSearch: true);
      return;
    }
    state = state.copyWith(
      searchQuery: normalized,
      isSearching: true,
      clearError: true,
    );
    final result = await _searchMessagesUseCase.execute(
      MessageSearchCommand(
        workspaceId: state.scope.workspaceId,
        channelId: state.scope.channelId,
        query: normalized,
      ),
    );
    switch (result) {
      case Success<MessagePage>(value: final page):
        state = state.copyWith(
          searchResults: _chronological(page.messages, state.currentUserId),
          isSearching: false,
        );
      case FailureResult<MessagePage>(failure: final failure):
        state = state.copyWith(
          isSearching: false,
          errorMessage: failure.message,
        );
    }
  }

  void clearSearch() {
    state = state.copyWith(clearSearch: true, clearHighlight: true);
  }

  void clearThread() {
    state = state.copyWith(clearThread: true);
  }

  void focusMessage(ChatMessage message) {
    state = state.copyWith(
      messages: _upsertLocal(
        state.messages,
        message.copyWith(isMine: message.senderId == state.currentUserId),
      ),
      highlightedMessageId: message.id,
    );
  }

  void highlightMessage(String messageId) {
    final normalized = messageId.trim();
    if (normalized.isEmpty) {
      return;
    }
    state = state.copyWith(highlightedMessageId: normalized);
  }

  Future<CallSession?> startCall({
    required String targetUserId,
    required CallMode mode,
  }) async {
    if (!_guardUserContentMutation()) return null;
    if (state.isStartingCall) {
      return null;
    }
    final normalizedTargetUserId = targetUserId.trim();
    final currentUserId = state.currentUserId?.trim();
    if (normalizedTargetUserId.isEmpty) {
      state = state.copyWith(
        errorMessage: tr('Chưa có người nhận cuộc gọi.', 'No call recipient.'),
        clearNotice: true,
      );
      return null;
    }
    if (currentUserId != null &&
        currentUserId.isNotEmpty &&
        normalizedTargetUserId == currentUserId) {
      state = state.copyWith(
        errorMessage: tr(
          'Không thể tự gọi chính mình.',
          'You can\'t call yourself.',
        ),
        clearNotice: true,
      );
      return null;
    }
    state = state.copyWith(
      isStartingCall: true,
      clearError: true,
      clearNotice: true,
    );
    final result = await _startCallUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      targetUserId: normalizedTargetUserId,
      mode: mode,
    );
    switch (result) {
      case Success<CallSession>(value: final call):
        state = state.copyWith(
          activeCall: call,
          isStartingCall: false,
          noticeMessage: mode == CallMode.video
              ? tr('Đang bắt đầu cuộc gọi video.', 'Starting video call…')
              : tr('Đang bắt đầu cuộc gọi thoại.', 'Starting voice call…'),
          clearError: true,
        );
        return call;
      case FailureResult<CallSession>(failure: final failure):
        // 409 bận: không mở màn gọi, chỉ báo đúng câu.
        state = state.copyWith(
          isStartingCall: false,
          errorMessage: startCallFailureMessage(failure),
        );
        return null;
    }
  }

  Future<void> endActiveCall({
    String? reason,
    CallStatus? currentStatus,
  }) async {
    final call = state.activeCall;
    if (call == null) {
      return;
    }
    final result = await _endCallUseCase.execute(
      workspaceId: state.scope.workspaceId,
      callId: call.id,
      currentStatus: currentStatus ?? call.status,
      reason: reason,
    );
    switch (result) {
      case Success<CallSession>():
        state = state.copyWith(clearActiveCall: true, clearError: true);
      case FailureResult<CallSession>(failure: final failure):
        state = state.copyWith(errorMessage: failure.message);
    }
  }

  bool _guardUserContentMutation({bool notify = true}) {
    if (_canCreateUserContent()) return true;
    if (notify) {
      _onLegalAcceptanceRequired();
      if (mounted) {
        state = state.copyWith(
          errorMessage: tr(
            'Bạn cần đồng ý Điều khoản và Chính sách quyền riêng tư trước khi tạo nội dung.',
            'You need to accept the Terms and Privacy Policy before creating content.',
          ),
        );
      }
    }
    return false;
  }

  void _mergeActionResult(Result<ChatMessage> result) {
    switch (result) {
      case Success<ChatMessage>(value: final message):
        state = state.copyWith(
          messages: _upsertLocal(
            state.messages,
            message.copyWith(isMine: message.senderId == state.currentUserId),
          ),
        );
      case FailureResult<ChatMessage>(failure: final failure):
        state = state.copyWith(errorMessage: failure.message);
    }
  }

  void _subscribeRealtime() {
    _realtimeSubscription ??= _subscribeConversationRealtimeUseCase
        .execute(
          workspaceId: state.scope.workspaceId,
          channelId: state.scope.channelId,
        )
        .where(
          (event) => event.belongsTo(
            workspaceId: state.scope.workspaceId,
            channelId: state.scope.channelId,
          ),
        )
        .listen(_handleRealtimeEvent);
  }

  /// Sau khi nối lại realtime: lấy trang tin mới nhất (tin gửi trong lúc mất
  /// kết nối không được đẩy lại). Giữ bản nháp đang gõ; lỗi mạng thì bỏ qua.
  Future<void> _catchUpAfterReconnect() async {
    unawaited(_refreshOpenThread());
    final result = await _loadMessagesUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
    );
    // Đang xem một đoạn giữa: tin mới hơn tải dần khi cuộn xuống, không chèn
    // trang mới nhất (sẽ tạo khoảng trống giữa hai đoạn).
    if (!mounted || state.hasNewer) return;
    if (result case Success<MessagePage>(value: final page)) {
      final latest = _withoutHidden(
        _chronological(page.messages, state.currentUserId),
      );
      _forgetNewlyDeletedAttachments(latest);
      final knownIds = {for (final message in state.messages) message.id};
      // Mất kết nối lâu (trang mới nhất không nối tiếp tin đang có): bỏ tin cũ
      // để không có khoảng trống giữa hai đoạn, cuộn lên sẽ tải tiếp.
      final hasGap =
          page.hasMore && !latest.any((m) => knownIds.contains(m.id));
      final local = hasGap
          ? state.messages.where((m) => m.isLocalOptimistic).toList()
          : state.messages;
      final messages = _mergeChronological(latest, local);
      state = state.copyWith(
        messages: messages,
        nextCursor: hasGap ? page.nextCursor : state.nextCursor,
        hasMore: hasGap ? page.hasMore : state.hasMore,
      );
      unawaited(_hydrateMissingAttachments(messages));
      unawaited(_markLatestRead());
    }
  }

  List<ChatMessage>? _reduceThread(ConversationRealtimeEvent event) {
    final root = state.threadRootMessage;
    if (root == null) return null;
    return _reducer.reduceThread(
      rootId: root.id,
      messages: state.threadMessages,
      event: event,
      currentUserId: state.currentUserId,
    );
  }

  /// Tải lại trả lời của thread đang mở (giữ bản nháp đang gõ).
  Future<void> _refreshOpenThread() async {
    final root = state.threadRootMessage;
    if (root == null) return;
    final result = await _loadThreadUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      messageId: root.id,
    );
    if (!mounted || state.threadRootMessage?.id != root.id) return;
    if (result case Success<MessagePage>(value: final page)) {
      state = state.copyWith(
        threadMessages: _chronological(page.messages, state.currentUserId),
      );
    }
  }

  void _handleRealtimeEvent(ConversationRealtimeEvent event) {
    if (event.type == ConversationRealtimeEventType.messagesHidden) {
      // Xoá ở phía mình trên thiết bị khác của mình.
      _applyHidden(event.payloadMessageIds);
      return;
    }
    if (event.type == ConversationRealtimeEventType.messagesUnhidden) {
      unawaited(_restoreHidden(event.payloadMessageIds));
      return;
    }
    if (_hiddenIds.isNotEmpty) {
      final id = event.messageId ?? event.message?.id;
      // Tin đã ẩn với mình: bỏ qua cập nhật / reaction / ghim của nó.
      if (id != null && _hiddenIds.contains(id)) return;
    }
    if (event.type == ConversationRealtimeEventType.channelMemberLeft ||
        event.type == ConversationRealtimeEventType.channelArchived) {
      _onChannelMembershipEvent?.call(event, state.currentUserId);
      return;
    }
    if (event.type == ConversationRealtimeEventType.reconnected) {
      unawaited(_catchUpAfterReconnect());
      return;
    }
    if (event.type == ConversationRealtimeEventType.messageDelta) {
      final delta = event.delta;
      if (delta != null) _handleMessageDelta(delta);
      return;
    }
    if (_isStaleStreamingCopy(event)) return;
    if (event.type == ConversationRealtimeEventType.messageUpdated ||
        event.type == ConversationRealtimeEventType.messageDeleted) {
      // Bản cuối (hoặc tin bị xoá) thay toàn bộ: bỏ các đoạn còn chờ.
      final messageId = event.messageId ?? event.message?.id;
      if (messageId != null) _forgetStream(messageId);
    }
    if (event.type == ConversationRealtimeEventType.messageDeleted) {
      // Thu hồi / xoá / hết hạn (`MessageExpired`): lấy tệp của tin trước khi
      // tin bị thay, xoá luôn ảnh / tệp đã lưu trên máy (như Zalo).
      final messageId = event.messageId ?? event.message?.id;
      if (messageId != null && messageId.isNotEmpty) {
        _forgetMessageAttachments(messageId, [
          ...?_messageById(messageId)?.attachments,
          for (final message in state.threadMessages)
            if (message.id == messageId) ...message.attachments,
          ...?event.message?.attachments,
        ]);
      }
    } else if (event.message case final incoming?
        when incoming.isDeleted &&
            event.type == ConversationRealtimeEventType.messageUpdated) {
      // Máy chủ báo tin đã bị xoá qua bản cập nhật.
      _forgetNewlyDeletedAttachments([incoming]);
    }
    if (event.type == ConversationRealtimeEventType.messagePinned) {
      final pinned = event.message;
      if (pinned != null) state = state.copyWith(pins: _withPin(pinned));
      unawaited(_refreshPins());
    } else if (event.type == ConversationRealtimeEventType.messageUnpinned) {
      final id = event.messageId ?? event.message?.id;
      if (id != null) state = state.copyWith(pins: _withoutPin(id));
      unawaited(_refreshPins());
    }
    // Đang xem một đoạn giữa: tin mới của người khác nằm sau phần chưa tải,
    // không nối vào cuối đoạn (sẽ hở) và không đánh dấu đã đọc; chỉ đếm cho
    // nút "↓". Cuộn xuống / bấm "↓" sẽ tải tới tin đó.
    if (state.hasNewer &&
        event.type == ConversationRealtimeEventType.messageCreated) {
      final incoming = event.message;
      if (incoming != null &&
          incoming.senderId != state.currentUserId &&
          _messageById(incoming.id) == null &&
          !(incoming.parentId != null && incoming.parentId!.isNotEmpty)) {
        state = state.copyWith(
          newerArrivals: state.newerArrivals + 1,
          threadMessages: _reduceThread(event),
        );
        return;
      }
    }
    final reduced = _reducer.reduce(
      ConversationRealtimeState(
        messages: state.messages,
        typingUserIds: state.typingUserIds,
      ),
      event,
      currentUserId: state.currentUserId,
    );
    state = state.copyWith(
      messages: reduced.messages,
      typingUserIds: reduced.typingUserIds,
      threadMessages: _reduceThread(event),
    );
    if (event.isCallEvent) {
      _handleRealtimeCallEvent(event);
    }
    if (event.type == ConversationRealtimeEventType.messageCreated ||
        event.type == ConversationRealtimeEventType.messageUpdated) {
      final messageId = event.messageId ?? event.message?.id;
      if (messageId != null && messageId.isNotEmpty) {
        final targets = state.messages
            .where((message) => message.id == messageId)
            .toList(growable: false);
        unawaited(_hydrateMissingAttachments(targets));
      }
      unawaited(_markLatestRead());
    }
    if (event.type == ConversationRealtimeEventType.attachmentCreated) {
      final messageId = event.messageId;
      if (messageId != null && messageId.isNotEmpty) {
        unawaited(_hydrateMessageAttachments(messageId));
      }
    }
  }

  /// `MessageCreated` lặp lại đến sau khi đã ghép thêm đoạn: giữ bản mới hơn.
  bool _isStaleStreamingCopy(ConversationRealtimeEvent event) {
    final incoming = event.message;
    if (event.type != ConversationRealtimeEventType.messageCreated ||
        incoming == null ||
        !incoming.isStreaming) {
      return false;
    }
    final current = _messageById(incoming.id);
    return current != null &&
        current.isStreaming &&
        (current.streamSeq ?? 0) > (incoming.streamSeq ?? 0);
  }

  void _handleMessageDelta(MessageStreamDelta delta) {
    final messageId = delta.messageId;
    final buffered = _streamBuffers[messageId] ?? const [];
    if (_streamReloads.contains(messageId)) {
      _streamBuffers[messageId] = [...buffered, delta];
      return;
    }
    final current = _messageById(messageId);
    if (current == null) {
      // Đoạn đến trước MessageCreated (hoặc tin chưa tải): giữ lại, tải tin.
      _streamBuffers[messageId] = [...buffered, delta];
      unawaited(_reloadStreamingMessage(messageId));
      return;
    }
    _applyStreamMerge(mergeMessageStreamDeltas(current, [...buffered, delta]));
  }

  void _applyStreamMerge(MessageStreamMergeResult outcome) {
    final messageId = outcome.message.id;
    if (outcome.hasGap) {
      _streamBuffers[messageId] = outcome.pending;
    } else {
      _streamBuffers.remove(messageId);
    }
    if (outcome.changed) {
      state = state.copyWith(
        messages: _replaceStreamingMessage(state.messages, outcome.message),
        threadMessages: state.threadMessages.any((m) => m.id == messageId)
            ? _replaceStreamingMessage(state.threadMessages, outcome.message)
            : null,
      );
    }
    if (outcome.hasGap) unawaited(_reloadStreamingMessage(messageId));
  }

  /// Thiếu đoạn: tải lại tin rồi chỉ ghép đoạn có `seq` lớn hơn
  /// `metadata.stream_seq` của bản vừa tải.
  Future<void> _reloadStreamingMessage(String messageId) async {
    final getMessage = _getMessageUseCase;
    final attempts = _streamReloadAttempts[messageId] ?? 0;
    if (getMessage == null ||
        attempts >= _maxStreamReloads ||
        !_streamReloads.add(messageId)) {
      return;
    }
    _streamReloadAttempts[messageId] = attempts + 1;
    final result = await getMessage.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      messageId: messageId,
    );
    _streamReloads.remove(messageId);
    if (!mounted) return;
    final buffered = _streamBuffers.remove(messageId) ?? const [];
    final loaded = result.valueOrNull;
    if (loaded == null) return;
    final current = _messageById(messageId);
    // Bản cuối đã đến qua MessageUpdated trong lúc tải: giữ bản cuối.
    if (current != null && !current.isStreaming) return;
    final prepared = loaded.copyWith(
      isMine: loaded.senderId == state.currentUserId,
    );
    final base =
        current != null &&
            prepared.isStreaming &&
            (current.streamSeq ?? 0) > (prepared.streamSeq ?? 0)
        ? current
        : prepared;
    state = state.copyWith(messages: _upsertLocal(state.messages, base));
    final outcome = mergeMessageStreamDeltas(base, buffered);
    if (outcome.changed || outcome.hasGap) _applyStreamMerge(outcome);
    if (!base.isStreaming) _forgetStream(messageId);
  }

  void _forgetStream(String messageId) {
    _streamBuffers.remove(messageId);
    _streamReloadAttempts.remove(messageId);
  }

  ChatMessage? _messageById(String messageId) {
    for (final message in state.messages) {
      if (message.id == messageId) return message;
    }
    return null;
  }

  void _handleRealtimeCallEvent(ConversationRealtimeEvent event) {
    final call = state.activeCall;
    final eventCallId = event.callId?.trim();
    if (call == null || eventCallId == null || eventCallId != call.id) {
      if (event.callStatus?.isTerminal == true) {
        unawaited(load());
      }
      return;
    }
    final status = event.callStatus;
    if (status == null) {
      return;
    }
    if (status.isTerminal) {
      state = state.copyWith(clearActiveCall: true, clearError: true);
      unawaited(load());
      return;
    }
    state = state.copyWith(
      activeCall: call.copyWith(
        status: status,
        startedAt: status == CallStatus.accepted
            ? call.startedAt ?? event.timestamp ?? DateTime.now().toUtc()
            : call.startedAt,
        updatedAt: event.timestamp ?? DateTime.now().toUtc(),
      ),
    );
  }

  Future<void> _hydrateMessageAttachments(String messageId) async {
    final result = await _listMessageAttachmentsUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      messageId: messageId,
    );
    if (!mounted) {
      return;
    }
    if (result case Success<List<MessageAttachment>>(
      value: final attachments,
    )) {
      if (attachments.isEmpty) {
        return;
      }
      // Máy chủ báo vừa gắn thêm tệp: ghi đè bản đã nhớ của tin này.
      _attachmentMemo?.write(
        MessageAttachmentMemo.keyFor(
          userId: state.currentUserId,
          workspaceId: state.scope.workspaceId,
          channelId: state.scope.channelId,
          messageId: messageId,
        ),
        attachments,
      );
      state = state.copyWith(
        messages: state.messages
            .map(
              (message) => message.id == messageId
                  ? message.copyWith(attachments: attachments)
                  : message,
            )
            .toList(growable: false),
      );
    }
  }

  // -------------------------------------------------------------------------
  // Vạch tin chưa đọc, tải tin mới hơn, nút "↓" và "@"
  // -------------------------------------------------------------------------

  Future<ChannelReadMarker?> _loadReadMarker(
    Future<String?> currentUserIdFuture,
  ) async {
    final useCase = _loadReadMarkerUseCase;
    if (useCase == null) return null;
    try {
      final result = await useCase.execute(
        workspaceId: state.scope.workspaceId,
        channelId: state.scope.channelId,
        currentUserId: await currentUserIdFuture,
      );
      return result.valueOrNull;
    } on Object {
      return null;
    }
  }

  Future<List<UnreadMention>?> _loadUnreadMentions() async {
    final useCase = _loadUnreadMentionsUseCase;
    if (useCase == null) return null;
    try {
      final result = await useCase.execute(
        workspaceId: state.scope.workspaceId,
        channelId: state.scope.channelId,
      );
      return result.valueOrNull;
    } on Object {
      return null;
    }
  }

  /// Tin chưa đọc nằm ngoài trang mới nhất: tải các tin ngay sau mốc đã đọc.
  /// `null` (giữ trang mới nhất) khi lỗi hoặc đoạn đó không có tin của người khác.
  Future<({List<ChatMessage> messages, String anchorId, bool hasNewer})?>
  _loadUnreadWindow(String lastReadMessageId, String? currentUserId) async {
    final useCase = _loadMessagesAfterUseCase;
    if (useCase == null) return null;
    final result = await useCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      afterId: lastReadMessageId,
    );
    final page = result.valueOrNull;
    if (page == null) return null;
    final window = _withoutHidden(_chronological(page.messages, currentUserId));
    if (window.isEmpty) return null;
    final anchor = firstUnreadMessageId(
      window,
      lastReadMessageId: lastReadMessageId,
      currentUserId: currentUserId,
      windowStartsAfterMarker: true,
    );
    if (anchor == null) return null;
    _forgetNewlyDeletedAttachments(window, userId: currentUserId);
    unawaited(_hydrateMissingAttachments(window));
    return (messages: window, anchorId: anchor, hasNewer: page.hasMore);
  }

  /// Cuộn xuống cuối đoạn đang xem: tải tiếp tin mới hơn (`after_id`).
  Future<void> loadNewer() async {
    final cursor = state.newerCursor;
    final useCase = _loadMessagesAfterUseCase;
    if (!state.hasNewer ||
        state.isLoadingNewer ||
        cursor == null ||
        useCase == null) {
      return;
    }
    state = state.copyWith(isLoadingNewer: true, clearError: true);
    final result = await useCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      afterId: cursor,
    );
    if (!mounted) return;
    switch (result) {
      case Success<MessagePage>(value: final page):
        final newer = _withoutHidden(
          _chronological(page.messages, state.currentUserId),
        );
        _forgetNewlyDeletedAttachments(newer);
        state = state.copyWith(
          messages: _mergeChronological(newer, state.messages),
          isLoadingNewer: false,
          hasNewer: page.hasMore && newer.isNotEmpty,
          newerCursor: newer.isEmpty ? cursor : newer.last.id,
          newerArrivals: page.hasMore && newer.isNotEmpty
              ? state.newerArrivals
              : 0,
        );
        unawaited(_hydrateMissingAttachments(newer));
        unawaited(_markLatestRead());
      case FailureResult<MessagePage>(failure: final failure):
        state = state.copyWith(
          isLoadingNewer: false,
          errorMessage: failure.message,
        );
    }
  }

  /// Nút "↓": về tin mới nhất. Đang xem đoạn giữa thì tải lại trang mới nhất
  /// (bỏ đoạn giữa). Trả `true` khi danh sách đã có tin mới nhất.
  Future<bool> jumpToLatest() async {
    if (!state.hasNewer) return true;
    state = state.copyWith(isLoadingNewer: true, clearError: true);
    final result = await _loadMessagesUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
    );
    if (!mounted) return false;
    switch (result) {
      case Success<MessagePage>(value: final page):
        final latest = _withoutHidden(
          _chronological(page.messages, state.currentUserId),
        );
        _forgetNewlyDeletedAttachments(latest);
        state = state.copyWith(
          messages: _mergeChronological(
            latest,
            state.messages.where((m) => m.isLocalOptimistic).toList(),
          ),
          nextCursor: page.nextCursor,
          hasMore: page.hasMore,
          hasNewer: false,
          clearNewerCursor: true,
          isLoadingNewer: false,
          newerArrivals: 0,
        );
        unawaited(_hydrateMissingAttachments(latest));
        unawaited(_markLatestRead());
        return true;
      case FailureResult<MessagePage>(failure: final failure):
        state = state.copyWith(
          isLoadingNewer: false,
          errorMessage: failure.message,
        );
        return false;
    }
  }

  /// Nút "@": nhảy tới tin nhắc mình cũ nhất còn lại (tải thêm tin cũ / mới
  /// hơn nếu tin chưa có trong danh sách), tô sáng ngắn rồi bỏ khỏi danh sách.
  Future<void> jumpToNextMention() async {
    if (state.unreadMentions.isEmpty) return;
    final target = state.unreadMentions.first;
    final outcome = await _ensureMessageLoaded(target.id, target.createdAt);
    if (!mounted) return;
    // Chưa tải tới (đã tải đủ 6 trang / lỗi mạng): giữ tin nhắc, bấm lại sẽ
    // tải tiếp. Tìm thấy, hoặc tin không còn (đã xoá / ẩn) trong khoảng đã
    // tải: bỏ khỏi danh sách.
    if (outcome == _LoadOutcome.notYet) return;
    state = state.copyWith(
      unreadMentions: state.unreadMentions
          .where((mention) => mention.id != target.id)
          .toList(growable: false),
    );
    if (outcome == _LoadOutcome.found) flashMessage(target.id);
  }

  /// Tải dần (tối đa 6 trang) theo đúng chiều cho tới khi tin [messageId]
  /// (tạo lúc [createdAt]) có trong danh sách.
  Future<_LoadOutcome> _ensureMessageLoaded(
    String messageId,
    DateTime createdAt,
  ) async {
    for (var attempt = 0; attempt < 6; attempt++) {
      if (!mounted) return _LoadOutcome.notYet;
      if (_messageById(messageId) != null) return _LoadOutcome.found;
      final loaded = state.messages
          .where((m) => !m.isLocalOptimistic)
          .toList(growable: false);
      if (loaded.isEmpty) return _LoadOutcome.notYet;
      final before = state.messages.length;
      if (createdAt.isBefore(loaded.first.createdAt)) {
        if (!state.hasMore) return _LoadOutcome.gone;
        await loadOlder();
      } else if (createdAt.isAfter(loaded.last.createdAt)) {
        if (!state.hasNewer) return _LoadOutcome.gone;
        await loadNewer();
      } else {
        // Nằm trong khoảng đã tải mà không có: tin đã bị xoá / ẩn.
        return _LoadOutcome.gone;
      }
      if (!mounted || state.messages.length == before) {
        return _LoadOutcome.notYet;
      }
    }
    if (!mounted) return _LoadOutcome.notYet;
    return _messageById(messageId) != null
        ? _LoadOutcome.found
        : _LoadOutcome.notYet;
  }

  /// Cuộn tới tin [messageId] và tô sáng khoảng 1,5 giây.
  void flashMessage(String messageId) {
    _flashTimer?.cancel();
    state = state.copyWith(
      highlightedMessageId: messageId,
      focusRequest: state.focusRequest + 1,
    );
    _flashTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && state.highlightedMessageId == messageId) {
        state = state.copyWith(clearHighlight: true);
      }
    });
  }

  // -------------------------------------------------------------------------
  // Xoá tin ở phía mình (ẩn) + Hoàn tác
  // -------------------------------------------------------------------------

  List<ChatMessage> _withoutHidden(List<ChatMessage> messages) {
    if (_hiddenIds.isEmpty) return messages;
    return messages
        .where((message) => !_hiddenIds.contains(message.id))
        .toList(growable: false);
  }

  /// Xoá các tin ở phía mình (người khác vẫn thấy). Trả mã tin đã ẩn (cho nút
  /// "Hoàn tác"); `null` khi lỗi (đã báo lỗi) hoặc máy chủ không hỗ trợ.
  Future<List<String>?> hideMessages(Iterable<String> messageIds) async {
    final useCase = _hideMessagesUseCase;
    final ids = messageIds.toList(growable: false);
    if (useCase == null || ids.isEmpty) return null;
    final result = await useCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      messageIds: ids,
    );
    if (!mounted) return null;
    switch (result) {
      case Success<List<String>>(value: final hidden):
        final applied = hidden.isEmpty ? ids : hidden;
        _applyHidden(applied);
        return applied;
      case FailureResult<List<String>>(failure: final failure):
        state = state.copyWith(errorMessage: failure.message);
        return null;
    }
  }

  /// "Hoàn tác": hiện lại các tin vừa xoá ở phía mình.
  Future<bool> unhideMessages(Iterable<String> messageIds) async {
    final useCase = _hideMessagesUseCase;
    final ids = messageIds.toList(growable: false);
    if (useCase == null || ids.isEmpty) return false;
    final result = await useCase.execute(
      workspaceId: _scope.workspaceId,
      channelId: _scope.channelId,
      messageIds: ids,
      unhide: true,
    );
    // Đã rời phòng: máy chủ đã hiện lại, lần mở sau tải đúng; không đụng state.
    if (!mounted) return result is Success<List<String>>;
    switch (result) {
      case Success<List<String>>(value: final restored):
        await _restoreHidden(restored.isEmpty ? ids : restored);
        return true;
      case FailureResult<List<String>>(failure: final failure):
        state = state.copyWith(errorMessage: failure.message);
        return false;
    }
  }

  void _applyHidden(Iterable<String> messageIds) {
    final ids = messageIds.where((id) => id.isNotEmpty).toSet();
    if (ids.isEmpty) return;
    for (final message in [...state.messages, ...state.pins]) {
      if (ids.contains(message.id)) _hiddenCache[message.id] = message;
    }
    _hiddenIds.addAll(ids);
    bool keep(ChatMessage message) => !ids.contains(message.id);
    final threadRoot = state.threadRootMessage;
    final selected = state.selectedMessageIds
        .where((id) => !ids.contains(id))
        .toList(growable: false);
    state = state.copyWith(
      messages: state.messages.where(keep).toList(growable: false),
      pins: state.pins.where(keep).toList(growable: false),
      searchResults: state.searchResults.where(keep).toList(growable: false),
      threadMessages: state.threadMessages.where(keep).toList(growable: false),
      unreadMentions: state.unreadMentions
          .where((mention) => !ids.contains(mention.id))
          .toList(growable: false),
      selectedMessageIds: selected,
      selectionMode: state.selectionMode && selected.isNotEmpty,
      clearThread: threadRoot != null && ids.contains(threadRoot.id),
    );
  }

  /// Hiện lại tin đã ẩn: lấy bản đã nhớ, không có thì tải lại từng tin.
  Future<void> _restoreHidden(Iterable<String> messageIds) async {
    final ids = messageIds.where((id) => id.isNotEmpty).toSet();
    if (ids.isEmpty) return;
    _hiddenIds.removeAll(ids);
    final restored = <ChatMessage>[];
    final missing = <String>[];
    for (final id in ids) {
      final cached = _hiddenCache.remove(id);
      if (cached != null) {
        restored.add(cached);
      } else {
        missing.add(id);
      }
    }
    final getMessage = _getMessageUseCase;
    if (getMessage != null) {
      for (final id in missing.take(20)) {
        final result = await getMessage.execute(
          workspaceId: state.scope.workspaceId,
          channelId: state.scope.channelId,
          messageId: id,
        );
        final message = result.valueOrNull;
        if (message != null) {
          restored.add(
            message.copyWith(isMine: message.senderId == state.currentUserId),
          );
        }
      }
    }
    if (!mounted || restored.isEmpty) return;
    // Chỉ chèn lại tin nằm trong khoảng đang hiện (tin cũ hơn đoạn đã tải sẽ
    // về lại khi cuộn lên).
    final loaded = state.messages.where((m) => !m.isLocalOptimistic).toList();
    final oldest = loaded.isEmpty ? null : loaded.first.createdAt;
    final visible = restored
        .where(
          (message) =>
              oldest == null ||
              !state.hasMore ||
              !message.createdAt.isBefore(oldest),
        )
        .toList(growable: false);
    state = state.copyWith(
      messages: _mergeChronological(visible, state.messages),
    );
    unawaited(_refreshPins());
  }

  // -------------------------------------------------------------------------
  // Chọn nhiều tin
  // -------------------------------------------------------------------------

  /// Ấn giữ → "Chọn nhiều": vào chế độ chọn với tin [first] đã được chọn.
  void startSelection(ChatMessage first) {
    if (!isSelectableMessage(first)) return;
    state = state.copyWith(
      selectionMode: true,
      selectedMessageIds: [first.id],
      clearReply: true,
    );
  }

  /// Chọn / bỏ chọn một tin. `false` khi đã đủ [maxSelectedMessages] tin.
  bool toggleSelection(ChatMessage message) {
    if (!state.selectionMode || !isSelectableMessage(message)) return true;
    final current = state.selectedMessageIds;
    if (current.contains(message.id)) {
      final next = current
          .where((id) => id != message.id)
          .toList(growable: false);
      state = state.copyWith(selectedMessageIds: next);
      return true;
    }
    if (current.length >= maxSelectedMessages) return false;
    state = state.copyWith(selectedMessageIds: [...current, message.id]);
    return true;
  }

  void exitSelection() {
    if (!state.selectionMode && state.selectedMessageIds.isEmpty) return;
    state = state.copyWith(selectionMode: false, selectedMessageIds: const []);
  }

  /// Chuyển tiếp các tin đang chọn (giữ thứ tự thời gian) tới [targetChannelIds]
  /// bằng API chuyển nhiều tin. Trả số tin đã chuyển; `null` khi lỗi.
  Future<int?> forwardSelected(List<String> targetChannelIds) async {
    if (!_guardUserContentMutation()) return null;
    final useCase = _forwardMessagesUseCase;
    final selected = state.selectedMessages;
    if (useCase == null || selected.isEmpty) return null;
    final result = await useCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      messageIds: selected.map((message) => message.id),
      targetChannelIds: targetChannelIds,
    );
    if (!mounted) return null;
    switch (result) {
      case Success<List<ForwardedBatch>>():
        exitSelection();
        return selected.length;
      case FailureResult<List<ForwardedBatch>>(failure: final failure):
        state = state.copyWith(errorMessage: failure.message);
        return null;
    }
  }

  /// Xoá ở phía mình các tin đang chọn; trả mã tin cho "Hoàn tác".
  Future<List<String>?> hideSelected() async {
    final ids = state.selectedMessages.map((m) => m.id).toList();
    final hidden = await hideMessages(ids);
    if (hidden != null && mounted) exitSelection();
    return hidden;
  }

  /// Thu hồi các tin đang chọn (chỉ khi tất cả là tin của mình): gọi lần lượt
  /// API thu hồi một tin. Trả số tin thu hồi được.
  Future<int> recallSelected() async {
    final selected = state.selectedMessages;
    if (!canRecallSelection(selected)) return 0;
    var recalled = 0;
    for (final message in selected) {
      if (!mounted) break;
      final before = state.errorMessage;
      await deleteMessage(message);
      if (!mounted) break;
      final current = _messageById(message.id);
      if (current == null || current.isDeleted) {
        recalled++;
      } else if (state.errorMessage != before) {
        break;
      }
    }
    if (mounted) exitSelection();
    return recalled;
  }

  Future<void> _markLatestRead() async {
    ChatMessage? latest;
    for (final message in state.messages.reversed) {
      if (!message.isLocalOptimistic) {
        latest = message;
        break;
      }
    }
    if (latest == null) {
      return;
    }
    await _markConversationReadUseCase.execute(
      workspaceId: state.scope.workspaceId,
      channelId: state.scope.channelId,
      lastReadMessageId: latest.id,
    );
  }

  @override
  void dispose() {
    _typingStopTimer?.cancel();
    _flashTimer?.cancel();
    unawaited(_realtimeSubscription?.cancel());
    _streamBuffers.clear();
    _streamReloads.clear();
    unawaited(_outboxSubscription?.cancel());
    unawaited(_workspaceResetSubscription?.cancel());
    super.dispose();
  }
}

enum _LoadOutcome { found, gone, notYet }

bool _allowUserContentByDefault() => true;

void _noop() {}

List<ChatMessage> _chronological(
  List<ChatMessage> messages,
  String? currentUserId,
) {
  final sorted = messages
      .map(
        (message) => message.copyWith(
          isMine:
              currentUserId != null &&
              currentUserId.trim().isNotEmpty &&
              message.senderId == currentUserId,
        ),
      )
      .toList(growable: false);
  sorted.sort((left, right) => left.createdAt.compareTo(right.createdAt));
  return sorted;
}

List<ChatMessage> _mergeChronological(
  List<ChatMessage> older,
  List<ChatMessage> current,
) {
  final result = <ChatMessage>[];
  for (final message in [...older, ...current]) {
    final index = result.indexWhere((existing) {
      if (existing.id == message.id) {
        return true;
      }
      return (existing.isLocalOptimistic || message.isLocalOptimistic) &&
          message.clientMessageId.isNotEmpty &&
          existing.clientMessageId == message.clientMessageId;
    });
    if (index == -1) {
      result.add(message);
    } else if (result[index].isLocalOptimistic || !message.isLocalOptimistic) {
      result[index] = message;
    }
  }
  result.sort((left, right) => left.createdAt.compareTo(right.createdAt));
  return List.unmodifiable(result);
}

ChatMessage _optimisticMessage(
  MessageOutboxItem item,
  String? currentUserId, {
  double? uploadProgress,
  String? uploadStage,
}) {
  final localMessageId = 'local-${item.clientMessageId}';
  final uploading = item.hasPendingUploads;
  return ChatMessage(
    id: localMessageId,
    workspaceId: item.workspaceId,
    channelId: item.channelId,
    kind: item.attachments.isEmpty && !uploading ? 'text' : 'file',
    body: item.body,
    createdAt: item.createdAt,
    senderId: currentUserId?.trim().isNotEmpty == true
        ? currentUserId
        : 'local-current-user',
    parentId: item.parentId,
    metadata: {
      ...item.metadata,
      'client_message_id': item.clientMessageId,
      'delivery_status': uploading && !item.isFailed
          ? 'uploading'
          : item.status.name,
      if (uploading && !item.isFailed) ...{
        'upload_progress': uploadProgress ?? 0.0,
        'upload_stage': uploadStage ?? 'uploading',
      },
    },
    attachments: _optimisticAttachments(item, messageId: localMessageId),
    isMine: true,
  );
}

List<MessageAttachment> _optimisticAttachments(
  MessageOutboxItem item, {
  required String messageId,
}) {
  if (item.attachments.isEmpty && item.pendingUploads.isEmpty) {
    return const [];
  }
  final attachments = [
    ...item.attachments,
    for (final upload in item.pendingUploads)
      MessageOutboxAttachment(
        fileId: 'local-${upload.clientAttachmentId}',
        name: upload.fileName,
        sortOrder: upload.sortOrder,
        mimeType: upload.mimeType,
        byteSize: upload.byteSize,
        downloadPath: '',
        localPath: upload.localPath,
      ),
  ]..sort((left, right) => left.sortOrder.compareTo(right.sortOrder));
  return attachments
      .map(
        (attachment) => MessageAttachment(
          id: 'local-${item.clientMessageId}-${attachment.fileId}-${attachment.sortOrder}',
          workspaceId: item.workspaceId,
          messageId: messageId,
          fileId: attachment.fileId,
          sortOrder: attachment.sortOrder,
          createdAt: item.createdAt,
          file: UploadedMessageFile(
            id: attachment.fileId,
            name: attachment.name,
            mimeType: attachment.mimeType,
            byteSize: attachment.byteSize,
            downloadPath: attachment.downloadPath,
            createdAt: item.createdAt,
            status: 'local-preview',
            localPath: attachment.localPath,
          ),
        ),
      )
      .toList(growable: false);
}

List<ChatMessage> _setOptimisticDeliveryStatus(
  List<ChatMessage> messages,
  String clientMessageId,
  MessageOutboxStatus status,
) {
  return messages
      .map(
        (message) =>
            message.isLocalOptimistic &&
                message.clientMessageId == clientMessageId
            ? message.copyWith(
                metadata: {...message.metadata, 'delivery_status': status.name},
              )
            : message,
      )
      .toList(growable: false);
}

List<ChatMessage> _upsertLocal(
  List<ChatMessage> current,
  ChatMessage incoming,
) {
  // Kết quả reaction / ghim / sửa không kèm danh sách tệp: giữ tệp đã có.
  var merged = incoming;
  for (final message in current) {
    if (message.id == incoming.id &&
        incoming.attachments.isEmpty &&
        message.attachments.isNotEmpty &&
        !incoming.isDeleted) {
      merged = incoming.copyWith(attachments: message.attachments);
    }
  }
  return _mergeChronological(const [], [
    ...current.where((message) => message.id != incoming.id),
    merged,
  ]);
}

/// Tin này có phải hỏi riêng máy chủ danh sách tệp không (máy chủ cũ không
/// gửi kèm tệp trong danh sách tin).
@visibleForTesting
bool shouldHydrateMessageAttachments(ChatMessage message) {
  // Máy chủ đã gửi kèm danh sách tệp (kể cả rỗng): không hỏi riêng tin này.
  if (message.id.startsWith('local-') ||
      message.isDeleted ||
      message.attachmentsIncluded ||
      message.attachments.isNotEmpty) {
    return false;
  }
  // Tin có cả chữ và tệp: backend gắn metadata.has_attachments khi thêm tệp.
  if (message.kind == 'file' || message.metadata['has_attachments'] == true) {
    return true;
  }

  final normalized = _compactAttachmentBody(message.body);
  if (normalized.isEmpty) {
    return false;
  }
  return normalized == 'đã gửi tệp đính kèm' ||
      _sameAttachmentTextWithoutVietnameseDiacritics(
        normalized,
        'đã gửi tệp đính kèm',
      ) ||
      RegExp(
        r'^đã gửi(?: \d+)? (?:ảnh|file|tin nhắn thoại)$',
      ).hasMatch(normalized) ||
      _matchesGeneratedAttachmentBody(normalized, noun: 'ảnh') ||
      _matchesGeneratedAttachmentBody(normalized, noun: 'file') ||
      _matchesGeneratedAttachmentBody(normalized, noun: 'tin nhắn thoại') ||
      RegExp(r'^đã gửi file .+').hasMatch(normalized) ||
      _matchesGeneratedFileAttachmentBody(normalized);
}

String _compactAttachmentBody(String value) {
  return value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}

bool _matchesGeneratedAttachmentBody(String value, {required String noun}) {
  final normalized = _removeVietnameseDiacritics(value);
  final sent = _removeVietnameseDiacritics('đã gửi');
  final normalizedNoun = _removeVietnameseDiacritics(noun);
  return RegExp(
    '^${RegExp.escape(sent)}(?: \\d+)? ${RegExp.escape(normalizedNoun)}\$',
  ).hasMatch(normalized);
}

bool _matchesGeneratedFileAttachmentBody(String value) {
  final normalized = _removeVietnameseDiacritics(value);
  final prefix = _removeVietnameseDiacritics('đã gửi file ');
  return normalized.startsWith(prefix) && normalized.length > prefix.length;
}

bool _sameAttachmentTextWithoutVietnameseDiacritics(String left, String right) {
  return _removeVietnameseDiacritics(left) ==
      _removeVietnameseDiacritics(right);
}

String _removeVietnameseDiacritics(String value) {
  const groups = {
    'a': 'àáạảãâầấậẩẫăằắặẳẵ',
    'A': 'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴ',
    'e': 'èéẹẻẽêềếệểễ',
    'E': 'ÈÉẸẺẼÊỀẾỆỂỄ',
    'i': 'ìíịỉĩ',
    'I': 'ÌÍỊỈĨ',
    'o': 'òóọỏõôồốộổỗơờớợởỡ',
    'O': 'ÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠ',
    'u': 'ùúụủũưừứựửữ',
    'U': 'ÙÚỤỦŨƯỪỨỰỬỮ',
    'y': 'ỳýỵỷỹ',
    'Y': 'ỲÝỴỶỸ',
    'd': 'đ',
    'D': 'Đ',
  };
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    var replacement = char;
    for (final entry in groups.entries) {
      if (entry.value.contains(char)) {
        replacement = entry.key;
        break;
      }
    }
    buffer.write(replacement);
  }
  return buffer.toString();
}

MessageAttachmentUploadItem? _attachmentItemById(
  List<MessageAttachmentUploadItem> items,
  String clientAttachmentId,
) {
  for (final item in items) {
    if (item.clientAttachmentId == clientAttachmentId) {
      return item;
    }
  }
  return null;
}

List<MessageAttachmentUploadItem> _replaceAttachmentItem(
  List<MessageAttachmentUploadItem> items,
  MessageAttachmentUploadItem replacement,
) {
  return items
      .map(
        (item) => item.clientAttachmentId == replacement.clientAttachmentId
            ? replacement
            : item,
      )
      .toList(growable: false);
}

String _attachmentMessageFallback(
  List<MessageAttachmentUploadItem> attachments,
) {
  final ready = attachments
      .where(
        (item) =>
            item.status == MessageAttachmentUploadStatus.uploaded ||
            item.status == MessageAttachmentUploadStatus.uploading ||
            item.status == MessageAttachmentUploadStatus.queued,
      )
      .toList(growable: false);
  if (ready.isEmpty) return 'Đã gửi tệp đính kèm';
  final kinds = ready
      .map((item) => item.picked?.kind)
      .whereType<MessageAttachmentKind>()
      .toSet();
  if (kinds.length == 1 && kinds.first == MessageAttachmentKind.image) {
    return ready.length == 1 ? 'Đã gửi ảnh' : 'Đã gửi ${ready.length} ảnh';
  }
  if (kinds.length == 1 && kinds.first == MessageAttachmentKind.audio) {
    return ready.length == 1
        ? 'Đã gửi tin nhắn thoại'
        : 'Đã gửi ${ready.length} tin nhắn thoại';
  }
  return ready.length == 1
      ? 'Đã gửi tệp đính kèm'
      : 'Đã gửi ${ready.length} file';
}

/// Thay tin đang chạy dần bằng bản vừa ghép (giữ tệp, ghim của bản cũ).
List<ChatMessage> _replaceStreamingMessage(
  List<ChatMessage> messages,
  ChatMessage merged,
) {
  return messages
      .map(
        (message) => message.id == merged.id
            ? merged.copyWith(
                attachments: merged.attachments.isEmpty
                    ? message.attachments
                    : null,
                isPinned: message.isPinned || merged.isPinned,
              )
            : message,
      )
      .toList(growable: false);
}

/// Thời lượng / sóng âm của bản ghi âm đầu tiên đã tải lên (gửi kèm tin).
MessageVoiceMetadata? _uploadedVoiceMetadata(
  List<MessageAttachmentUploadItem> attachments,
) {
  for (final item in attachments) {
    final voice = item.picked?.voice;
    if (item.status != MessageAttachmentUploadStatus.failed &&
        item.picked?.kind == MessageAttachmentKind.audio &&
        voice != null) {
      return voice;
    }
  }
  return null;
}

/// Mã người dùng hiện tại cho phòng chat: đã biết ([known]) thì dùng lại; chưa
/// thì lấy từ token trên máy ([fromToken], không gọi mạng); chỉ khi không có /
/// lỗi mới tải hồ sơ ([fromProfile], `GET /users/me`). Phòng chat gọi lại hàm
/// này mỗi lần mở, nối lại realtime, đồng bộ nên không được tải hồ sơ mỗi lần.
Future<String?> resolveChatRoomUserId({
  required String? known,
  required Future<String?> Function()? fromToken,
  required Future<String?> Function() fromProfile,
}) async {
  final knownId = known?.trim();
  if (knownId != null && knownId.isNotEmpty) return knownId;
  if (fromToken != null) {
    try {
      final id = (await fromToken())?.trim();
      if (id != null && id.isNotEmpty) return id;
    } on Object {
      // Đọc token lỗi: tải hồ sơ bên dưới.
    }
  }
  return fromProfile();
}
