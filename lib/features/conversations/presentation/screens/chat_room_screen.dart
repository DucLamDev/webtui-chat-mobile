import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/error/error_mapper.dart';
import '../../../../core/platform/chat_share_intent_service.dart';
import '../../../../core/platform/shared_file_path_guard.dart';
import '../../../../core/result/result.dart';
import '../../../../core/security/active_call_tracker.dart';
import '../../../../design_system/components/webtui_components.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_radii.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../../customer_tickets/application/customer_ticket_channel_route.dart';
import '../../../customer_tickets/presentation/controllers/customer_ticket_access_provider.dart';
import '../../../invoices/presentation/invoice_bot_room.dart';
import '../../../moderation/presentation/controllers/moderation_controller.dart';
import '../../../moderation/presentation/widgets/moderation_actions.dart';
import '../../../my_notes/presentation/widgets/save_message_to_my_note.dart';
import '../../../scheduled_items/presentation/screens/scheduled_items_screen.dart';
import '../../../work_hub/presentation/widgets/work_apps_grid.dart';
import '../../../workspace/presentation/controllers/workspace_controller.dart';
import '../../application/chat_message_extras.dart';
import '../../application/sticker_location_policy.dart';
import '../../application/use_cases/collaboration_task_use_cases.dart';
import '../../application/use_cases/message_extras_use_cases.dart';
import '../../domain/entities/call_busy_policy.dart';
import '../../domain/entities/call_session.dart';
import '../../domain/entities/channel_exit.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/conversation_summary.dart';
import '../../domain/entities/link_preview.dart';
import '../../domain/entities/message_location.dart';
import '../../domain/entities/message_sticker.dart';
import '../../domain/entities/message_voice.dart';
import '../../domain/repositories/collaboration_task_repository.dart';
import '../controllers/channel_membership_events.dart';
import '../controllers/chat_room_controller.dart';
import '../controllers/collaboration_task_controller.dart';
import '../controllers/composer_link_preview_controller.dart';
import '../controllers/conversation_home_controller.dart';
import '../controllers/group_management_controller.dart';
import '../controllers/message_sender_directory.dart';
import '../controllers/notice_bot_identity.dart';
import '../controllers/peer_presence.dart';
import '../controllers/peer_read_controller.dart';
import '../controllers/pending_chat_share_controller.dart';
import '../widgets/channel_exit_actions.dart';
import '../widgets/chat_call_history_card.dart';
import '../widgets/chat_greeting_empty_state.dart';
import '../widgets/chat_room_app_bar.dart';
import '../widgets/collaboration_room_sheet.dart';
import '../widgets/colleague_profile_sheet.dart';
import '../widgets/group_management_widgets.dart';
import '../widgets/location_share_sheet.dart';
import '../widgets/message_action_overlay.dart';
import '../widgets/message_cards/message_card_view.dart';
import '../widgets/message_cards/streaming_message_bubble.dart';
import '../widgets/message_extras_widgets.dart';
import '../widgets/message_file_card.dart';
import '../widgets/message_media_widgets.dart';
import '../widgets/message_parts/location_message_card.dart';
import '../widgets/message_parts/secret_message_widgets.dart';
import '../widgets/message_parts/sticker_message_view.dart';
import '../widgets/message_parts/swipe_to_reply.dart';
import '../widgets/message_receipts_sheet.dart';
import '../widgets/notice_bot_mute_action.dart';
import '../widgets/notice_bot_read_only_bar.dart';
import '../widgets/schedule_send_picker.dart';
import '../widgets/sticker_picker_sheet.dart';
import '../widgets/task_editor_sheet.dart';
import '../widgets/voice_transcript_view.dart';
import 'qr_scanner_screen.dart';
import 'webrtc_call_screen.dart';

final _forwardChannelsProvider = FutureProvider.autoDispose
    .family<List<ConversationSummary>, String>((ref, workspaceId) async {
      final result = await ref
          .watch(conversationRepositoryProvider)
          .listChannels(workspaceId: workspaceId);
      return switch (result) {
        Success<List<ConversationSummary>>(value: final channels) => channels,
        FailureResult<List<ConversationSummary>>(failure: final failure) =>
          throw Exception(failure.message),
      };
    });

String _appendDraftText(String current, String addition) {
  final normalized = addition.trim();
  if (normalized.isEmpty) {
    return current;
  }
  final base = current.trimRight();
  return base.isEmpty ? normalized : '$base\n$normalized';
}

/// Chỉ nhận tệp trong thư mục chia sẻ tạm (xem [SharedFilePathGuard]); tệp
/// bị từ chối trả về null.
Future<PickedMessageAttachment?> _pickedAttachmentFromSharedFile(
  SharedChatFile shared,
  SharedFilePathGuard guard,
) async {
  final check = await guard.check(shared.path);
  if (!check.isAccepted) {
    return null;
  }
  final path = check.path;
  final name = shared.name.trim().isEmpty
      ? _sharedFileNameFromPath(path)
      : shared.name.trim();
  final mimeType = _normalizedSharedMimeType(shared.mimeType, name, path);
  return PickedMessageAttachment(
    path: path,
    fileName: name,
    mimeType: mimeType,
    byteSize: check.byteSize,
    kind: _sharedAttachmentKindForMime(mimeType),
  );
}

String _normalizedSharedMimeType(String declared, String name, String path) {
  final normalized = declared.trim().toLowerCase();
  if (normalized.isNotEmpty &&
      normalized != '*/*' &&
      !normalized.endsWith('/*')) {
    return normalized;
  }
  final byName = _sharedMimeFromPath(name);
  if (byName != 'application/octet-stream') {
    return byName;
  }
  return _sharedMimeFromPath(path);
}

String _sharedFileNameFromPath(String path) {
  final normalized = path.replaceAll('\\', '/');
  final name = normalized.split('/').last.trim();
  return name.isEmpty ? 'shared_file' : name;
}

String _sharedMimeFromPath(String path) {
  final extension = _sharedExtensionFromPath(path);
  return switch (extension) {
    'aac' => 'audio/aac',
    'csv' => 'text/csv',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'gif' => 'image/gif',
    'heic' || 'heif' => 'image/heic',
    'jpg' || 'jpeg' => 'image/jpeg',
    'json' => 'application/json',
    'm4a' => 'audio/mp4',
    'm4v' => 'video/x-m4v',
    'md' || 'markdown' => 'text/markdown',
    'mkv' => 'video/x-matroska',
    'mov' => 'video/quicktime',
    'mp3' => 'audio/mpeg',
    'mp4' => 'video/mp4',
    'ogg' => 'audio/ogg',
    'pdf' => 'application/pdf',
    'png' => 'image/png',
    'ppt' => 'application/vnd.ms-powerpoint',
    'pptx' =>
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'txt' => 'text/plain',
    'wav' => 'audio/wav',
    'webm' => 'video/webm',
    'webp' => 'image/webp',
    'xls' => 'application/vnd.ms-excel',
    'xlsx' =>
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'zip' => 'application/zip',
    _ => 'application/octet-stream',
  };
}

MessageAttachmentKind _sharedAttachmentKindForMime(String mimeType) {
  if (mimeType.startsWith('image/')) return MessageAttachmentKind.image;
  if (mimeType.startsWith('video/')) return MessageAttachmentKind.video;
  if (mimeType.startsWith('audio/')) return MessageAttachmentKind.audio;
  return MessageAttachmentKind.file;
}

String _sharedExtensionFromPath(String path) {
  final normalized = path.replaceAll('\\', '/');
  final name = normalized.split('/').last;
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) {
    return '';
  }
  return name.substring(dot + 1).toLowerCase();
}

enum ChatModerationSafetyStatus { loading, error, ready }

ChatModerationSafetyStatus chatModerationSafetyStatus(
  ModerationState moderationState,
) {
  if (moderationState.isLoadingBlockedUsers) {
    return ChatModerationSafetyStatus.loading;
  }
  if (moderationState.errorMessage != null) {
    return ChatModerationSafetyStatus.error;
  }
  return ChatModerationSafetyStatus.ready;
}

bool shouldOfferMessageReport(ChatMessage message) => !message.isMine;

class ChatRoomScreen extends ConsumerStatefulWidget {
  const ChatRoomScreen({
    required this.channelId,
    required this.title,
    this.workspaceId,
    this.avatarUrl,
    this.avatarGender,
    this.initialMessageId,
    this.conversation,
    this.peerUserId,
    this.participantIds = const [],
    this.embedded = false,
    this.initialTool,
    this.initialTaskId,
    this.initialCallMode,
    super.key,
  });

  final String? workspaceId;
  final String channelId;
  final String title;
  final String? avatarUrl;

  /// Giới tính người đối diện (chat 1-1), thiếu = lấy từ [conversation].
  final String? avatarGender;
  final String? initialMessageId;
  final ConversationSummary? conversation;
  final String? peerUserId;
  final List<String> participantIds;
  final bool embedded;

  /// `tasks`: mở sẵn tab Task của phòng (bấm thông báo "được giao việc").
  final String? initialTool;
  final String? initialTaskId;

  /// `audio` / `video`: bắt đầu cuộc gọi 1-1 ngay khi phòng sẵn sàng (nút
  /// "Gọi lại" của thẻ bot), một lần cho mỗi lần mở.
  final String? initialCallMode;

  @override
  ConsumerState<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends ConsumerState<ChatRoomScreen>
    with WidgetsBindingObserver {
  final _draftController = TextEditingController();
  bool _initialToolHandled = false;
  bool _initialCallHandled = false;
  final _draftFocusNode = FocusNode();
  ChatRoomController? _chatController;
  String? _appliedInitialMessageId;
  bool _ticketRedirected = false;

  /// Kênh "Ticket" mở từ thông báo, liên kết, công cụ workspace...: người xem
  /// được ticket khách chuyển sang hộp thư ticket thay vì phòng chat bot.
  /// Bản nhúng (màn rộng) đã chặn ngay lúc bấm trong danh sách.
  String? _customerTicketRedirect(String workspaceId) {
    if (widget.embedded) return null;
    final conversation =
        widget.conversation ?? _knownTicketConversation(workspaceId);
    // Phòng chat khác: không đọc quyền ticket.
    if (conversation == null || !isCustomerTicketChannel(conversation)) {
      return null;
    }
    return customerTicketLocationForConversation(
      conversation,
      ref.watch(customerTicketAccessProvider),
    );
  }

  /// Mở bằng đường dẫn (không kèm hội thoại): tìm kênh trong hộp thư đã tải.
  ConversationSummary? _knownTicketConversation(String workspaceId) {
    if (widget.title.trim().toLowerCase() != customerTicketChannelSlug) {
      return null;
    }
    final home = conversationHomeControllerProvider(workspaceId);
    if (!ref.exists(home)) return null;
    final state = ref.read(home);
    for (final item in [...state.conversations, ...state.channels]) {
      if (item.channelId == widget.channelId) return item;
    }
    return null;
  }

  /// Kênh chat riêng của bot thông báo: lấy từ hội thoại truyền vào, hoặc tìm
  /// trong hộp thư đã tải khi mở bằng đường dẫn.
  bool _isNoticeBotChannel(String workspaceId) {
    final given = widget.conversation;
    if (given != null) return given.noticeBot;
    final home = conversationHomeControllerProvider(workspaceId);
    if (!ref.exists(home)) return false;
    final state = ref.read(home);
    for (final item in [...state.conversations, ...state.channels]) {
      if (item.channelId == widget.channelId) return item.noticeBot;
    }
    return false;
  }

  /// Phòng riêng của mình với Bot Kế toán: ảnh gửi vào đây là hoá đơn, máy
  /// phải đọc được từng chữ số.
  bool _isInvoiceBotRoom(String workspaceId) {
    final home = conversationHomeControllerProvider(workspaceId);
    return ref.exists(home) &&
        ref
            .read(home)
            .channels
            .any(
              (item) =>
                  item.slug == invoiceBotChannelSlug &&
                  item.sessionChannelId == widget.channelId,
            );
  }

  /// Ảnh nhóm mới nhất trong danh sách hội thoại đã tải (đổi ảnh nhóm /
  /// `ChannelUpdated` làm mới danh sách thì đầu phòng chat cập nhật theo).
  String? _liveChannelAvatarUrl(String workspaceId) {
    final home = conversationHomeControllerProvider(workspaceId);
    if (!ref.exists(home)) return null;
    return ref.watch(
      home.select((state) {
        for (final item in [...state.conversations, ...state.channels]) {
          if (item.channelId == widget.channelId &&
              item.kind == ConversationKind.channel) {
            final url = item.avatarUrl?.trim();
            return url == null || url.isEmpty ? null : url;
          }
        }
        return null;
      }),
    );
  }

  /// Nhóm này trong danh sách hội thoại đã tải (cờ rời / xoá, số thành viên
  /// mới nhất), không có thì dùng hội thoại truyền vào khi mở phòng.
  ConversationSummary? _currentGroup(String workspaceId) {
    final home = conversationHomeControllerProvider(workspaceId);
    if (ref.exists(home)) {
      final state = ref.read(home);
      for (final item in [...state.channels, ...state.conversations]) {
        if (item.channelId == widget.channelId &&
            item.kind == ConversationKind.channel) {
          return item;
        }
      }
    }
    return widget.conversation;
  }

  /// Theo dõi cờ rời / xoá và số thành viên của nhóm trong danh sách đã tải để
  /// menu ≡ và dòng "N thành viên" cập nhật theo (có người rời nhóm...).
  ({bool canLeave, bool canDelete, int memberCount, bool isPublic})?
  _watchGroupFlags(String workspaceId) {
    ({bool canLeave, bool canDelete, int memberCount, bool isPublic}) flags(
      ConversationSummary item,
    ) => (
      canLeave: canLeaveGroup(item),
      canDelete: canDeleteGroup(item),
      memberCount: item.memberCount,
      isPublic: item.channelVisibility == ChannelVisibility.public,
    );
    final home = conversationHomeControllerProvider(workspaceId);
    if (ref.exists(home)) {
      final live = ref.watch(
        home.select((state) {
          for (final item in [...state.channels, ...state.conversations]) {
            if (item.channelId == widget.channelId &&
                item.kind == ConversationKind.channel) {
              return flags(item);
            }
          }
          return null;
        }),
      );
      if (live != null) return live;
    }
    final given = widget.conversation;
    return given == null ? null : flags(given);
  }

  void _redirectToCustomerTickets(String location) {
    if (_ticketRedirected) return;
    _ticketRedirected = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      GoRouter.maybeOf(context)?.replace<void>(location);
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    final controller = _chatController;
    if (controller != null) {
      unawaited(controller.persistDraft());
    }
    WidgetsBinding.instance.removeObserver(this);
    _draftFocusNode.dispose();
    _draftController.dispose();
    super.dispose();
  }

  void _replaceDraftText(String draft) {
    _draftController.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
  }

  Future<void> _openMessageLink(String url) async {
    final opened = await ref.read(externalUrlLauncherProvider).open(url);
    if (!mounted || opened) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr('Không mở được liên kết.', "Couldn't open the link.")),
      ),
    );
  }

  Future<void> _scanQrCode(ChatRoomController controller) async {
    final value = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const QrScannerScreen()));
    if (!mounted || value == null || value.trim().isEmpty) {
      return;
    }
    final next = _appendDraftText(_draftController.text, value.trim());
    controller.updateDraft(next);
    _replaceDraftText(next);
    _draftFocusNode.requestFocus();
  }

  Future<void> _applySharedPayload(
    ChatRoomController controller,
    ChatSharePayload payload,
  ) async {
    var appliedCount = 0;
    var draft = _draftController.text;
    final text = payload.text?.trim();
    if (text != null && text.isNotEmpty) {
      final next = _appendDraftText(draft, text);
      controller.updateDraft(next);
      _replaceDraftText(next);
      draft = next;
      appliedCount++;
    }

    var rejectedCount = 0;
    if (payload.files.isNotEmpty) {
      SharedFilePathGuard? guard;
      try {
        guard = await ref.read(sharedFilePathGuardProvider.future);
      } on Object {
        guard = null;
      }
      for (final file in payload.files) {
        final picked = guard == null
            ? null
            : await _pickedAttachmentFromSharedFile(file, guard);
        if (picked == null) {
          rejectedCount++;
          continue;
        }
        await controller.queuePickedAttachment(picked);
        appliedCount++;
      }
    }

    if (!mounted) {
      return;
    }
    if (appliedCount > 0) {
      _draftFocusNode.requestFocus();
    }
    final message = rejectedCount > 0
        ? tr(
            'Không thêm được $rejectedCount tệp được chia sẻ (tệp không hợp lệ '
                'hoặc không đọc được).',
            'Could not add $rejectedCount shared file(s) (invalid or '
                'unreadable).',
          )
        : appliedCount > 0
        ? tr(
            'Đã thêm ${payload.summary} vào cuộc trò chuyện.',
            'Added ${payload.summary} to the conversation.',
          )
        : null;
    if (message == null) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _chatController;
    if (controller == null) {
      return;
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(controller.load());
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      controller.suspendRealtime();
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspaceId =
        widget.workspaceId ??
        ref.watch(workspaceControllerProvider).activeWorkspace?.id;
    if (workspaceId == null || workspaceId.isEmpty) {
      return Scaffold(
        body: SafeArea(
          child: WebTuiEmptyState(
            title: tr('Chưa chọn workspace', 'No workspace selected'),
            message: tr(
              'Bạn cần chọn workspace trước khi mở hội thoại.',
              'You need to select a workspace before opening a conversation.',
            ),
            icon: Icons.business_rounded,
          ),
        ),
      );
    }

    if (_customerTicketRedirect(workspaceId) case final location?) {
      _redirectToCustomerTickets(location);
      return Scaffold(
        body: SafeArea(
          child: WebTuiLoadingState(
            message: tr('Đang mở hộp thư ticket...', 'Opening ticket inbox...'),
          ),
        ),
      );
    }

    final moderationProvider = moderationControllerProvider(workspaceId);
    final moderationState = ref.watch(moderationProvider);
    switch (chatModerationSafetyStatus(moderationState)) {
      case ChatModerationSafetyStatus.loading:
        return _moderationSafetyGate(
          KeyedSubtree(
            key: Key('chat_moderation_loading_gate'),
            child: WebTuiLoadingState(
              message: tr(
                'Đang áp dụng cài đặt an toàn...',
                'Applying safety settings...',
              ),
            ),
          ),
        );
      case ChatModerationSafetyStatus.error:
        return _moderationSafetyGate(
          KeyedSubtree(
            key: const Key('chat_moderation_error_gate'),
            child: WebTuiErrorState(
              title: tr(
                'Chưa thể mở hội thoại an toàn',
                "Can't open the conversation safely yet",
              ),
              message: moderationState.errorMessage!,
              onRetry: () => unawaited(
                ref.read(moderationProvider.notifier).loadBlockedUsers(),
              ),
            ),
          ),
        );
      case ChatModerationSafetyStatus.ready:
        break;
    }
    _openInitialToolOnce(context, workspaceId);

    final noticeBot = _isNoticeBotChannel(workspaceId);
    final botIdentity = noticeBot ? ref.watch(noticeBotIdentityProvider) : null;
    final roomTitle = botIdentity?.title ?? widget.title;
    // Nhóm đổi tên / đổi chế độ nhắn: đầu phòng và ô soạn theo danh sách mới
    // nhất (không đổi `roomTitle` vì nó nằm trong khoá của bộ điều khiển phòng).
    final groupLive = noticeBot
        ? null
        : ref.watch(
            groupLiveInfoProvider((
              workspaceId: workspaceId,
              channelId: widget.channelId,
            )),
          );
    final headerTitle = groupLive?.title.trim().isNotEmpty == true
        ? groupLive!.title.trim()
        : roomTitle;
    final postingRestricted =
        !noticeBot &&
        (groupLive?.canPost ?? widget.conversation?.canPost ?? true) == false;
    final scope = ChatRoomScope(
      workspaceId: workspaceId,
      channelId: widget.channelId,
      title: roomTitle,
    );
    final provider = chatRoomControllerProvider(scope);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final senderDirectory =
        ref.watch(messageSenderDirectoryProvider(scope)).valueOrNull ??
        const MessageSenderDirectory.empty();
    // Nhóm / kênh: hiện tên người gửi. Chat 1-1 thì tên phòng chính là người kia.
    final conversationKind = widget.conversation?.kind;
    final showSenderNames =
        conversationKind == ConversationKind.channel ||
        (conversationKind == null && senderDirectory.length > 2);
    // "Đã xem" chỉ cho chat 1-1 thật, không cho nhóm / kênh / chat bot.
    final conversation = widget.conversation;
    // Chat với bot tự động / phiên riêng của kênh nghiệp vụ: không vẫy tay chào.
    final automationRoom =
        (conversation?.isAutomation ?? false) ||
        (conversation?.privateSessionMode ?? false);
    final isDirectChat =
        !noticeBot &&
        !(conversation?.isAutomation ?? false) &&
        !(conversation?.privateSessionMode ?? false) &&
        (conversationKind == ConversationKind.direct ||
            (conversationKind == null && senderDirectory.length == 2));
    final seenMessageId = isDirectChat
        ? seenMessageIdFor(
            messages: state.messages,
            peerReadAt: ref
                .watch(peerReadProvider(scope))
                .peerReadAt(state.currentUserId),
          )
        : null;
    final presenceUserId = isDirectChat ? _safetyTargetUserId(state) : null;
    final peerPresence = presenceUserId == null
        ? null
        : peerPresenceLabel(
            ref
                .watch(
                  peerPresenceProvider((
                    workspaceId: workspaceId,
                    peerUserId: presenceUserId,
                  )),
                )
                .valueOrNull,
            DateTime.now(),
          );
    final serverCapabilities = ref.watch(
      activeServerDiscoveryProvider.select((value) => value?.capabilities),
    );
    final callsEnabled = serverCapabilities?.calls ?? false;
    final filesEnabled = serverCapabilities?.files ?? false;
    // Nhãn dán / vị trí: thiếu cờ = ẩn; kênh mã hoá đầu cuối (`e2ee` của kênh)
    // cũng ẩn. Chưa biết kênh (mở bằng liên kết): máy chủ vẫn trả 400 nếu lọt vào.
    final encryptedChannel = widget.conversation?.e2ee ?? false;
    final stickersEnabled = stickerLocationAvailable(
      serverFlag: serverCapabilities?.stickers ?? false,
      encryptedChannel: encryptedChannel,
    );
    final locationsEnabled = stickerLocationAvailable(
      serverFlag: serverCapabilities?.locations ?? false,
      encryptedChannel: encryptedChannel,
    );
    final safetyTargetUserId = _safetyTargetUserId(state);
    final interactionBlocked =
        safetyTargetUserId != null &&
        moderationState.isBlocked(safetyTargetUserId);
    _chatController = controller;
    if (postingRestricted &&
        (state.replyToMessage != null || state.editingMessage != null)) {
      // Bị đổi sang chế độ chỉ trưởng / phó nhóm được nhắn lúc đang trả lời /
      // sửa tin: thoát trạng thái đó, bản nháp chữ vẫn giữ.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) controller.cancelComposerContext();
      });
    }
    _startInitialCallOnce(
      context: context,
      controller: controller,
      state: state,
      canCall: callsEnabled && !interactionBlocked && !postingRestricted,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final payload = ref
          .read(pendingChatShareProvider.notifier)
          .take(workspaceId: workspaceId, channelId: widget.channelId);
      if (payload != null) {
        unawaited(_applySharedPayload(controller, payload));
      }
    });
    final initialMessageId = widget.initialMessageId?.trim();
    if (initialMessageId != null &&
        initialMessageId.isNotEmpty &&
        _appliedInitialMessageId != initialMessageId) {
      _appliedInitialMessageId = initialMessageId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        controller.highlightMessage(initialMessageId);
      });
    }

    // Nhóm bị xoá / mình rời nhóm ở máy khác: đóng phòng, về Tin nhắn.
    ref.listen<ChannelRemovalSignal?>(channelRemovalSignalProvider, (_, next) {
      if (next == null) return;
      closeForRemovedChannel(
        context,
        next,
        workspaceId: workspaceId,
        channelId: widget.channelId,
        navigate: !widget.embedded,
      );
    });
    final groupFlags = noticeBot ? null : _watchGroupFlags(workspaceId);
    final linkPreviewProvider = composerLinkPreviewControllerProvider(scope);
    final linkPreviewState = ref.watch(linkPreviewProvider);
    // Ô gợi ý `@`: thành viên phòng (bỏ chính mình), "Nhắc cả nhóm" khi máy
    // chủ cho phép và không phải chat 1-1.
    final mentionCandidates = noticeBot
        ? const <MentionCandidate>[]
        : [
            for (final entry in senderDirectory.entries)
              MentionCandidate(
                userId: entry.key,
                name: entry.value.name,
                avatarUrl: entry.value.avatarUrl,
                gender: entry.value.gender,
              ),
          ];
    final canMentionAll = state.canMentionAll && !isDirectChat && !noticeBot;
    final mentionMemberCount = (groupFlags?.memberCount ?? 0) > 0
        ? groupFlags!.memberCount
        : (conversation?.memberCount ?? 0) > 0
        ? conversation!.memberCount
        : senderDirectory.length;

    ref.listen<ChatRoomState>(provider, (previous, next) {
      final draftChanged = previous?.draft != next.draft;
      if (draftChanged) {
        // Thanh xem trước liên kết theo nội dung ô soạn (gõ, dán, bản nháp).
        ref.read(linkPreviewProvider.notifier).onDraftChanged(next.draft);
      }
      final editingChanged =
          previous?.editingMessage?.id != next.editingMessage?.id;
      if (!draftChanged || _draftController.text == next.draft) {
        return;
      }

      // Avoid writing over active input; doing so clears IME composing text.
      final canApplyExternalDraft =
          !_draftFocusNode.hasFocus || next.draft.isEmpty || editingChanged;
      if (canApplyExternalDraft) {
        _replaceDraftText(next.draft);
      }
    });

    final roomAvatarUrl = isDirectChat
        ? widget.avatarUrl ?? widget.conversation?.avatarUrl
        : _liveChannelAvatarUrl(workspaceId) ??
              widget.avatarUrl ??
              widget.conversation?.avatarUrl;
    // Chỉ chat 1-1 với người mới vẽ hình người; nhóm / bot giữ nguyên.
    final roomAvatarGender = isDirectChat && !noticeBot
        ? WebTuiAvatarGender.parse(
            widget.avatarGender ?? widget.conversation?.gender,
          )
        : null;
    final body = PopScope(
      // Đang chọn nhiều: nút quay lại chỉ thoát chế độ chọn.
      canPop: !state.selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && state.selectionMode) {
          controller.exitSelection();
          return;
        }
        unawaited(controller.persistDraft());
      },
      child: ChatRoomBody(
        workspaceId: workspaceId,
        state: state,
        senderDirectory: senderDirectory,
        showSenderNames: showSenderNames,
        directChat: isDirectChat,
        seenMessageId: seenMessageId,
        directAvatarUrl: botIdentity != null
            ? botIdentity.logoUrl
            : widget.conversation?.avatarUrl,
        directAvatarGender: roomAvatarGender,
        noticeBot: noticeBot,
        onGreetingWave: noticeBot || interactionBlocked || automationRoom
            ? null
            : () => unawaited(controller.sendCardReply(chatGreetingWaveText)),
        onGreetingSuggestion: noticeBot || interactionBlocked || automationRoom
            ? null
            : (text) => _fillDraft(controller, text),
        greetingAvatarUrl: isDirectChat ? roomAvatarUrl : null,
        greetingGroup: !automationRoom,
        onOpenSenderProfile: showSenderNames && !noticeBot
            ? (senderId) => _openSenderProfile(
                context,
                workspaceId,
                senderId,
                senderDirectory,
                callsEnabled: callsEnabled,
                blocked: moderationState.blockedUserIds.contains(senderId),
              )
            : null,
        draftController: _draftController,
        draftFocusNode: _draftFocusNode,
        onDraftChanged: controller.updateDraft,
        onThreadDraftChanged: controller.updateThreadDraft,
        onPickAttachment: filesEnabled
            ? (source) => controller.pickAttachment(
                _isInvoiceBotRoom(workspaceId) ? source.forDocument : source,
              )
            : (_) => _showCapabilityUnavailable(
                context,
                tr(
                  'Máy chủ này không bật tính năng tệp đính kèm.',
                  "This server doesn't have attachments enabled.",
                ),
              ),
        onScanQrCode: () => unawaited(_scanQrCode(controller)),
        onStartVoiceRecording: () =>
            unawaited(controller.startVoiceRecording()),
        onStopVoiceRecording: () => unawaited(controller.stopVoiceRecording()),
        onCancelVoiceRecording: () =>
            unawaited(controller.cancelVoiceRecording()),
        onRetryAttachment: controller.retryAttachment,
        onRemoveAttachment: controller.removeAttachment,
        onRetry: controller.load,
        onRetryOutbox: interactionBlocked
            ? () => _showBlockedSharedContentGuidance(context)
            : () => unawaited(controller.retryOutbox()),
        onLoadOlder: controller.loadOlder,
        onClearSearch: controller.clearSearch,
        onSend: (silent) async {
          // Đang xem đoạn giữa: về tin mới nhất trước để tin vừa gửi nằm
          // liền sau các tin mới nhất (không nối sau đoạn đang xem).
          if (ref.read(provider).hasNewer) await controller.jumpToLatest();
          final draft = ref.read(provider).draft;
          unawaited(
            controller.sendCurrentDraft(
              silent: silent,
              mentionedUserIds: collectMentionedUserIds(
                draft,
                mentionCandidates,
              ),
              noLinkPreview: ref
                  .read(linkPreviewProvider.notifier)
                  .takeNoLinkPreview(),
            ),
          );
        },
        mentionCandidates: mentionCandidates,
        canMentionAll: canMentionAll,
        mentionMemberCount: mentionMemberCount,
        linkPreview: linkPreviewState,
        onDismissLinkPreview: ref.read(linkPreviewProvider.notifier).dismiss,
        onHideMessage: (message) => unawaited(
          _hideWithUndo(
            controller,
            () => controller.hideMessages([message.id]),
          ),
        ),
        onStartSelection: controller.startSelection,
        onToggleSelection: controller.toggleSelection,
        onForwardSelected: interactionBlocked
            ? () => _showBlockedSharedContentGuidance(context)
            : () =>
                  unawaited(_forwardSelected(context, workspaceId, controller)),
        onCopySelected: () => unawaited(
          _copySelected(
            controller,
            senderDirectory,
            ref.read(provider).selectedMessages,
          ),
        ),
        onHideSelected: () =>
            unawaited(_hideWithUndo(controller, controller.hideSelected)),
        onRecallSelected: () => unawaited(
          _recallSelected(
            context,
            controller,
            ref.read(provider).selectedMessageIds.length,
          ),
        ),
        onLoadNewer: controller.loadNewer,
        onJumpToLatest: controller.jumpToLatest,
        onJumpToMention: controller.jumpToNextMention,
        onSchedule: () => unawaited(
          _scheduleCurrentDraft(context, workspaceId, controller, state),
        ),
        onCreatePoll: () =>
            unawaited(_openPollComposer(context, workspaceId, controller)),
        allowPolls:
            showSenderNames &&
            !noticeBot &&
            !(conversation?.isAutomation ?? false) &&
            !(conversation?.privateSessionMode ?? false),
        onOpenLink: (url) => unawaited(_openMessageLink(url)),
        onSendThread: interactionBlocked
            ? () => _showBlockedSharedContentGuidance(context)
            : controller.sendThreadDraft,
        onReply: controller.startReply,
        onCardReply: interactionBlocked
            ? null
            : (text) => unawaited(controller.sendCardReply(text)),
        onReplyPrivately: (message) => interactionBlocked
            ? _showBlockedSharedContentGuidance(context)
            : unawaited(_replyPrivately(context, workspaceId, message)),
        blockedUserIds: moderationState.blockedUserIds,
        interactionBlocked: interactionBlocked,
        onManageBlockedConversation: safetyTargetUserId == null
            ? null
            : () => showUserSafetyActions(
                context,
                ref,
                workspaceId: workspaceId,
                userId: safetyTargetUserId,
                userLabel: widget.title,
              ),
        onReportMessage: (message) => unawaited(
          reportMessage(
            context,
            ref,
            workspaceId: workspaceId,
            messageId: message.id,
          ),
        ),
        onReportUser: (message) {
          final senderId = message.senderId?.trim();
          if (senderId == null || senderId.isEmpty) return;
          unawaited(
            reportUser(
              context,
              ref,
              workspaceId: workspaceId,
              userId: senderId,
              userLabel: tr('người gửi', 'sender'),
            ),
          );
        },
        onToggleBlockUser: (message) {
          final senderId = message.senderId?.trim();
          if (senderId == null || senderId.isEmpty) return;
          unawaited(
            toggleUserBlock(
              context,
              ref,
              workspaceId: workspaceId,
              userId: senderId,
              userLabel: tr('người gửi', 'sender'),
            ),
          );
        },
        onConvertToTask: (message) => interactionBlocked
            ? _showBlockedSharedContentGuidance(context)
            : unawaited(_convertMessageToTask(context, workspaceId, message)),
        onEdit: interactionBlocked
            ? (_) => _showBlockedSharedContentGuidance(context)
            : controller.startEdit,
        onDelete: controller.deleteMessage,
        onReact: interactionBlocked
            ? (_, _) => _showBlockedSharedContentGuidance(context)
            : controller.toggleReaction,
        onPin: interactionBlocked
            ? (_) => _showBlockedSharedContentGuidance(context)
            : controller.togglePin,
        onThread: controller.loadThread,
        onForward: interactionBlocked
            ? (_, _) => _showBlockedSharedContentGuidance(context)
            : controller.forwardMessage,
        onClearThread: controller.clearThread,
        onFocusMessage: controller.focusMessage,
        onCancelComposerContext: controller.cancelComposerContext,
        allowStickers: stickersEnabled,
        allowLocation: locationsEnabled,
        onSendSticker: (sticker) => unawaited(controller.sendSticker(sticker)),
        onSendLocation: (location) =>
            unawaited(controller.sendLocation(location)),
        postingRestricted: postingRestricted,
        onRetryCall: callsEnabled
            ? interactionBlocked
                  ? (_) => _showCapabilityUnavailable(
                      context,
                      tr(
                        'Hãy bỏ chặn người dùng trước khi gọi.',
                        'Unblock this user before calling.',
                      ),
                    )
                  : (mode) => unawaited(
                      _startCallFromCurrentConversation(
                        context,
                        controller,
                        state,
                        mode,
                      ),
                    )
            : (_) => _showCapabilityUnavailable(
                context,
                tr(
                  'Máy chủ này không bật cuộc gọi.',
                  "This server doesn't have calls enabled.",
                ),
              ),
      ),
    );

    if (widget.embedded) {
      return ColoredBox(
        color: WebTuiColors.chatBackground,
        child: Column(
          children: [
            if (state.selectionMode)
              MessageSelectionAppBar(
                count: state.selectedMessageIds.length,
                onClose: controller.exitSelection,
              )
            else
              _EmbeddedChatHeader(
                title: headerTitle,
                avatarUrl: roomAvatarUrl,
                avatarGender: roomAvatarGender,
                presence: peerPresence,
                onDetails: () => _openDetails(context),
                onViewProfile: isDirectChat && safetyTargetUserId != null
                    ? () => _openPeerProfile(
                        context,
                        workspaceId,
                        safetyTargetUserId,
                        title: roomTitle,
                        avatarUrl: roomAvatarUrl,
                        gender: roomAvatarGender,
                        presence: peerPresence,
                      )
                    : null,
                onSafety: safetyTargetUserId == null
                    ? null
                    : () => showUserSafetyActions(
                        context,
                        ref,
                        workspaceId: workspaceId,
                        userId: safetyTargetUserId,
                        userLabel: widget.title,
                      ),
              ),
            Expanded(child: body),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: WebTuiColors.chatBackground,
      appBar: state.selectionMode
          ? MessageSelectionAppBar(
              count: state.selectedMessageIds.length,
              onClose: controller.exitSelection,
            )
          : ChatRoomAppBar(
              title: headerTitle,
              avatarUrl: noticeBot ? botIdentity?.logoUrl : roomAvatarUrl,
              avatarGender: roomAvatarGender,
              publicAvatar: noticeBot,
              noticeBot: noticeBot,
              directChat: isDirectChat,
              presence: peerPresence,
              memberCount: (groupFlags?.memberCount ?? 0) > 0
                  ? groupFlags!.memberCount
                  : (conversation?.memberCount ?? 0) > 0
                  ? conversation!.memberCount
                  : senderDirectory.length,
              callsEnabled: callsEnabled && !postingRestricted,
              notificationAction: noticeBot
                  ? NoticeBotMuteAction(
                      workspaceId: workspaceId,
                      channelId: widget.channelId,
                    )
                  : null,
              onCall: (mode) {
                if (interactionBlocked) {
                  _showCapabilityUnavailable(
                    context,
                    tr(
                      'Hãy bỏ chặn người dùng trước khi gọi.',
                      'Unblock this user before calling.',
                    ),
                  );
                  return;
                }
                unawaited(
                  _startCallFromCurrentConversation(
                    context,
                    controller,
                    state,
                    mode,
                  ),
                );
              },
              onSearch: () =>
                  _openSearch(context, controller, state.searchQuery),
              onSafety: safetyTargetUserId == null
                  ? null
                  : () => showUserSafetyActions(
                      context,
                      ref,
                      workspaceId: workspaceId,
                      userId: safetyTargetUserId,
                      userLabel: widget.title,
                    ),
              onTools: () {
                if (interactionBlocked) {
                  _showBlockedSharedContentGuidance(context);
                  return;
                }
                showCollaborationRoomSheet(
                  context,
                  workspaceId: workspaceId,
                  channelId: widget.channelId,
                  title: widget.title,
                  conversation: widget.conversation,
                );
              },
              onDetails: () => _openDetails(context),
              onViewProfile: isDirectChat && safetyTargetUserId != null
                  ? () => _openPeerProfile(
                      context,
                      workspaceId,
                      safetyTargetUserId,
                      title: roomTitle,
                      avatarUrl: roomAvatarUrl,
                      gender: roomAvatarGender,
                      presence: peerPresence,
                      onCall: callsEnabled && !interactionBlocked
                          ? (mode) => unawaited(
                              _startCallFromCurrentConversation(
                                context,
                                controller,
                                state,
                                mode,
                              ),
                            )
                          : null,
                    )
                  : null,
              onLeaveGroup: groupFlags?.canLeave == true
                  ? () => _leaveGroup(context, workspaceId)
                  : null,
              onDeleteGroup: groupFlags?.canDelete == true
                  ? () => _deleteGroup(context, workspaceId)
                  : null,
              deleteGroupLabel: groupFlags?.isPublic == true
                  ? tr('Xoá nhóm', 'Delete group')
                  : null,
            ),
      // Không chừa đáy ở đây: thanh cuối thân (ô nhập, thanh chặn, thanh chỉ
      // đọc) tự lo vùng an toàn đáy để nền trắng chạy tới mép màn hình, không
      // còn dải trống dưới ô nhập.
      body: SafeArea(top: false, bottom: false, child: body),
    );
  }

  /// Xoá ở phía mình rồi hiện "Đã xoá ở phía bạn" kèm "Hoàn tác" (5 giây).
  Future<void> _hideWithUndo(
    ChatRoomController controller,
    Future<List<String>?> Function() hide,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final hidden = await hide();
    if (!mounted || messenger == null || hidden == null || hidden.isEmpty) {
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('hidden_undo_snackbar'),
          content: Text(tr('Đã xoá ở phía bạn', 'Deleted for you')),
          duration: const Duration(seconds: 5),
          persist: false,
          action: SnackBarAction(
            label: tr('Hoàn tác', 'Undo'),
            onPressed: () => unawaited(controller.unhideMessages(hidden)),
          ),
        ),
      );
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _forwardSelected(
    BuildContext context,
    String workspaceId,
    ChatRoomController controller,
  ) async {
    final targetChannelId = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: WebTuiColors.surface,
      builder: (context) => _ForwardChannelPicker(
        workspaceId: workspaceId,
        currentChannelId: widget.channelId,
      ),
    );
    final target = targetChannelId?.trim();
    if (!mounted || target == null || target.isEmpty) return;
    final count = await controller.forwardSelected([target]);
    if (count != null) {
      _showSnack(
        tr('Đã chuyển tiếp $count tin nhắn.', 'Forwarded $count messages.'),
      );
    }
  }

  Future<void> _copySelected(
    ChatRoomController controller,
    MessageSenderDirectory directory,
    List<ChatMessage> selected,
  ) async {
    final text = buildSelectionCopyText(
      selected,
      senderName: (message) => directory.nameOf(message.senderId),
    );
    if (text.isEmpty) {
      _showSnack(
        tr(
          'Các tin đã chọn không có chữ để sao chép.',
          'The selected messages have no text to copy.',
        ),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    controller.exitSelection();
    _showSnack(
      tr(
        'Đã sao chép ${selected.length} tin nhắn.',
        'Copied ${selected.length} messages.',
      ),
    );
  }

  Future<void> _recallSelected(
    BuildContext context,
    ChatRoomController controller,
    int count,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Thu hồi $count tin nhắn?', 'Unsend $count messages?')),
        content: Text(
          tr(
            'Tin sẽ bị thu hồi với mọi người trong cuộc trò chuyện.',
            'The messages will be removed for everyone in the conversation.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('Huỷ', 'Cancel')),
          ),
          TextButton(
            key: const Key('confirm_recall_selected'),
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: WebTuiColors.danger),
            child: Text(tr('Thu hồi', 'Unsend')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final recalled = await controller.recallSelected();
    if (recalled > 0) {
      _showSnack(
        tr('Đã thu hồi $recalled tin nhắn.', 'Unsent $recalled messages.'),
      );
    }
  }

  Widget _moderationSafetyGate(Widget child) {
    final body = SafeArea(child: Center(child: child));
    if (widget.embedded) {
      return body;
    }
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: body,
    );
  }

  void _leaveGroup(BuildContext context, String workspaceId) {
    final group = _currentGroup(workspaceId);
    if (group == null) return;
    unawaited(
      confirmAndLeaveGroup(
        context,
        ref,
        workspaceId: workspaceId,
        channel: group,
      ),
    );
  }

  void _deleteGroup(BuildContext context, String workspaceId) {
    final group = _currentGroup(workspaceId);
    if (group == null) return;
    unawaited(
      confirmAndDeleteGroup(
        context,
        ref,
        workspaceId: workspaceId,
        channel: group,
      ),
    );
  }

  /// Hồ sơ người kia trong chat 1-1 (bấm ảnh / tên đầu trang, "Xem hồ sơ").
  void _openPeerProfile(
    BuildContext context,
    String workspaceId,
    String userId, {
    required String title,
    String? avatarUrl,
    WebTuiAvatarGender? gender,
    PeerPresenceLabel? presence,
    ValueChanged<CallMode>? onCall,
  }) {
    unawaited(
      showColleagueProfileSheet(
        context,
        workspaceId: workspaceId,
        userId: userId,
        fallbackName: title,
        avatarUrl: avatarUrl,
        gender: gender,
        presence: presence,
        onCall: onCall,
      ),
    );
  }

  /// Hồ sơ người gửi trong nhóm (bấm ảnh cạnh tin): nhắn tin / gọi mở chat
  /// riêng với người đó (gọi thì gọi ngay khi phòng mở).
  void _openSenderProfile(
    BuildContext context,
    String workspaceId,
    String senderId,
    MessageSenderDirectory directory, {
    required bool callsEnabled,
    required bool blocked,
  }) {
    final sender = directory[senderId];
    unawaited(
      showColleagueProfileSheet(
        context,
        workspaceId: workspaceId,
        userId: senderId,
        fallbackName: directory.nameOf(senderId),
        avatarUrl: sender?.avatarUrl,
        gender: WebTuiAvatarGender.parse(sender?.gender),
        onMessage: blocked
            ? null
            : () => unawaited(_openDirectWith(context, workspaceId, senderId)),
        onCall: callsEnabled && !blocked
            ? (mode) => unawaited(
                _openDirectWith(
                  context,
                  workspaceId,
                  senderId,
                  startCall: mode,
                ),
              )
            : null,
      ),
    );
  }

  /// Mở (tạo nếu chưa có) chat riêng với [userId]; [startCall] thì gọi ngay.
  Future<void> _openDirectWith(
    BuildContext context,
    String workspaceId,
    String userId, {
    CallMode? startCall,
  }) async {
    try {
      final conversation = await ref
          .read(conversationRemoteDataSourceProvider)
          .createDirectConversation(
            workspaceId: workspaceId,
            participantIds: [userId],
            sourceChannelId: widget.channelId,
          );
      if (!context.mounted) return;
      await context.push(
        Uri(
          path: '/conversations/${conversation.channelId}',
          queryParameters: {
            'workspaceId': workspaceId,
            'title': conversation.title,
            'kind': conversation.kind.name,
            if (conversation.peerUserId != null)
              'peerUserId': conversation.peerUserId,
            if (startCall != null) 'startCall': startCall.name,
          },
        ).toString(),
        extra: conversation,
      );
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingErrorMessage(error))));
      }
    }
  }

  /// Câu gợi ý ở màn chào: điền vào ô soạn (chưa gửi) và mở bàn phím.
  void _fillDraft(ChatRoomController controller, String text) {
    _draftController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    controller.updateDraft(text);
    _draftFocusNode.requestFocus();
  }

  void _openDetails(BuildContext context) {
    context.push(
      Uri(
        path: '/channels/${widget.channelId}',
        queryParameters: {'title': widget.title},
      ).toString(),
    );
  }

  void _showBlockedSharedContentGuidance(BuildContext context) {
    _showCapabilityUnavailable(
      context,
      tr(
        'Hãy bỏ chặn người dùng trước khi tạo hoặc thay đổi nội dung dùng chung.',
        'Unblock this user before creating or changing shared content.',
      ),
    );
  }

  String? _safetyTargetUserId(ChatRoomState state) {
    final explicitPeer = widget.peerUserId?.trim();
    if (explicitPeer != null && explicitPeer.isNotEmpty) {
      return explicitPeer;
    }
    final conversation = widget.conversation;
    if (conversation?.kind != ConversationKind.direct) {
      return null;
    }
    return conversation?.directCallTargetUserId(
      currentUserId: state.currentUserId,
    );
  }

  void _showCapabilityUnavailable(BuildContext context, String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _replyPrivately(
    BuildContext context,
    String workspaceId,
    ChatMessage message,
  ) async {
    final senderId = message.senderId?.trim();
    if (message.isMine || senderId == null || senderId.isEmpty) {
      return;
    }
    try {
      final conversation = await ref
          .read(conversationRemoteDataSourceProvider)
          .createDirectConversation(
            workspaceId: workspaceId,
            participantIds: [senderId],
            sourceChannelId: widget.channelId,
          );
      final draft = tr(
        'Trả lời riêng tư:\n> ${_displayMessageBody(message)}\n\n',
        'Private reply:\n> ${_displayMessageBody(message)}\n\n',
      );
      await ref
          .read(saveDraftUseCaseProvider)
          .execute(
            workspaceId: workspaceId,
            channelId: conversation.channelId,
            body: draft,
          );
      if (!context.mounted) return;
      await context.push(
        Uri(
          path: '/conversations/${conversation.channelId}',
          queryParameters: {
            'workspaceId': workspaceId,
            'title': conversation.title,
            if (conversation.peerUserId != null)
              'peerUserId': conversation.peerUserId,
          },
        ).toString(),
        extra: conversation,
      );
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingErrorMessage(error))));
      }
    }
  }

  CollaborationTaskScope _taskScope(String workspaceId) {
    return CollaborationTaskScope(
      workspaceId: workspaceId,
      channelId: widget.channelId,
      canManageRoom:
          widget.conversation?.canManage == true ||
          ref.read(canManageWorkspaceChannelsProvider),
    );
  }

  /// Mở bảng giao việc, điền sẵn tên việc từ tin nhắn (chọn người, hạn rồi mới tạo).
  Future<void> _convertMessageToTask(
    BuildContext context,
    String workspaceId,
    ChatMessage message,
  ) async {
    final body = _displayMessageBody(message).trim();
    final runes = body.runes;
    final title = runes.length > maxTaskTitleLength
        ? String.fromCharCodes(runes.take(maxTaskTitleLength))
        : body;
    final result = await showTaskEditorSheet(
      context,
      scope: _taskScope(workspaceId),
      initialDraft: CollaborationTaskDraft(
        title: title,
        sourceMessageId: message.id,
      ),
    );
    if (result != null && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result)));
    }
  }

  /// Mở từ nút "Gọi lại": đợi biết người dùng hiện tại rồi gọi đúng chế độ.
  void _startInitialCallOnce({
    required BuildContext context,
    required ChatRoomController controller,
    required ChatRoomState state,
    required bool canCall,
  }) {
    final raw = widget.initialCallMode;
    if (_initialCallHandled || raw == null) return;
    final mode = switch (raw) {
      'audio' => CallMode.audio,
      'video' => CallMode.video,
      _ => null,
    };
    if (mode == null || !canCall) {
      // Máy chủ tắt gọi, đang chặn hoặc giá trị lạ: chỉ mở chat.
      _initialCallHandled = true;
      return;
    }
    if (state.isLoading || state.currentUserId == null) return;
    _initialCallHandled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        _startCallFromCurrentConversation(
          this.context,
          controller,
          state,
          mode,
        ),
      );
    });
  }

  void _openInitialToolOnce(BuildContext context, String workspaceId) {
    if (_initialToolHandled || widget.initialTool != 'tasks') return;
    _initialToolHandled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        showCollaborationRoomSheet(
          context,
          workspaceId: workspaceId,
          channelId: widget.channelId,
          title: widget.title,
          conversation: widget.conversation,
          initialTab: collaborationTasksTabIndex,
          focusTaskId: widget.initialTaskId,
        ),
      );
    });
  }

  Future<void> _openSearch(
    BuildContext context,
    ChatRoomController controller,
    String initialQuery,
  ) async {
    final query = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: WebTuiColors.surface,
      builder: (_) => _MessageSearchSheet(
        initialQuery: initialQuery,
        onClear: controller.clearSearch,
      ),
    );
    final normalized = query?.trim();
    if (normalized != null && normalized.isNotEmpty) {
      await controller.search(normalized);
    }
  }

  Future<void> _startCallFromCurrentConversation(
    BuildContext context,
    ChatRoomController controller,
    ChatRoomState state,
    CallMode mode,
  ) async {
    final targetUserId = _callTargetUserId(state);
    if (targetUserId == null) {
      _showCallUnavailable(context);
      return;
    }
    if (ref.read(activeCallTrackerProvider).isNotEmpty) {
      // Màn gọi khác đang mở trên máy này: không tạo cuộc gọi mới.
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(callAlreadyInProgressMessage)));
      return;
    }
    _draftFocusNode.unfocus();
    final call = await controller.startCall(
      targetUserId: targetUserId,
      mode: mode,
    );
    if (!context.mounted || call == null) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => WebRtcCallScreen(
          workspaceId: call.workspaceId,
          channelId: call.channelId,
          callId: call.id,
          title: widget.title,
          mode: mode,
          onLeave: controller.load,
        ),
      ),
    );
  }

  String? _callTargetUserId(ChatRoomState state) {
    final targetFromConversation = widget.conversation?.directCallTargetUserId(
      currentUserId: state.currentUserId,
    );
    if (targetFromConversation != null) {
      return targetFromConversation;
    }
    final current = state.currentUserId?.trim();
    final routePeerUserId = widget.peerUserId?.trim();
    if (routePeerUserId != null &&
        routePeerUserId.isNotEmpty &&
        routePeerUserId != current) {
      return routePeerUserId;
    }
    final candidates = widget.participantIds
        .map((participantId) => participantId.trim())
        .where((participantId) => participantId.isNotEmpty)
        .toSet();
    if (current == null || current.isEmpty) {
      return candidates.length == 1 ? candidates.first : null;
    }
    for (final candidate in candidates) {
      if (candidate != current) {
        return candidate;
      }
    }
    return null;
  }

  void _showCallUnavailable(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Cuộc gọi hiện chỉ hỗ trợ hội thoại riêng 1-1.',
            'Calls are only supported in 1-on-1 conversations.',
          ),
        ),
      ),
    );
  }

  Future<void> _scheduleCurrentDraft(
    BuildContext context,
    String workspaceId,
    ChatRoomController controller,
    ChatRoomState state,
  ) async {
    final body = state.draft.trim();
    if (body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Nhập nội dung trước khi hẹn giờ gửi.',
              'Enter a message before scheduling.',
            ),
          ),
        ),
      );
      return;
    }
    // Giữ bộ điều hướng trước: nút "Xem" của thông báo có thể bấm sau khi rời phòng.
    final router = GoRouter.of(context);
    final when = await pickScheduleSendTime(context);
    if (when == null || !context.mounted) return;
    try {
      await ref
          .read(conversationRemoteDataSourceProvider)
          .scheduleMessage(
            workspaceId: workspaceId,
            channelId: widget.channelId,
            body: body,
            scheduledFor: when,
          );
      controller.updateDraft('');
      await controller.persistDraft();
      if (context.mounted) {
        _replaceDraftText('');
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            messageScheduledSnackBar(
              onView: () => router.push(scheduledItemsLocation(workspaceId)),
            ),
          );
      }
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingErrorMessage(error))));
      }
    }
  }

  Future<void> _openPollComposer(
    BuildContext context,
    String workspaceId,
    ChatRoomController controller,
  ) async {
    final poll = await showDialog<_PollDraft>(
      context: context,
      builder: (_) => const _PollComposerDialog(),
    );
    if (poll == null || !context.mounted) {
      return;
    }

    try {
      await ref
          .read(conversationRemoteDataSourceProvider)
          .createPoll(
            workspaceId: workspaceId,
            channelId: widget.channelId,
            question: poll.question,
            options: poll.options,
            multiple: poll.multiple,
            anonymous: poll.anonymous,
          );
      await controller.load();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Đã tạo bình chọn cho phòng.', 'Poll created for the room.'),
            ),
          ),
        );
      }
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Không tạo được bình chọn: $error',
                "Couldn't create the poll: $error",
              ),
            ),
          ),
        );
      }
    }
  }
}

class _MessageSearchSheet extends StatefulWidget {
  const _MessageSearchSheet({
    required this.initialQuery,
    required this.onClear,
  });

  final String initialQuery;
  final VoidCallback onClear;

  @override
  State<_MessageSearchSheet> createState() => _MessageSearchSheetState();
}

class _MessageSearchSheetState extends State<_MessageSearchSheet> {
  late final TextEditingController _textController;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.initialQuery);
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          WebTuiSpacing.lg,
          WebTuiSpacing.sm,
          WebTuiSpacing.lg,
          MediaQuery.viewInsetsOf(context).bottom + WebTuiSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Tìm trong tin nhắn', 'Search messages'),
              style: WebTuiTypography.titleMedium.copyWith(
                color: WebTuiColors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: WebTuiSpacing.md),
            TextField(
              controller: _textController,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (value) => Navigator.of(context).pop(value),
              decoration: InputDecoration(
                hintText: tr('Nhập từ khóa...', 'Enter a keyword...'),
                prefixIcon: const Icon(CupertinoIcons.search, size: 19),
                filled: true,
                fillColor: WebTuiColors.backgroundMuted,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(WebTuiRadii.lg),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: WebTuiSpacing.md,
                  vertical: WebTuiSpacing.sm,
                ),
              ),
            ),
            const SizedBox(height: WebTuiSpacing.md),
            Row(
              children: [
                TextButton(
                  onPressed: () {
                    widget.onClear();
                    Navigator.of(context).pop();
                  },
                  child: Text(tr('Xóa tìm kiếm', 'Clear search')),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(context).pop(_textController.text),
                  child: Text(tr('Tìm', 'Search')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Thân phòng chat (danh sách tin + ô nhập). Công khai chỉ để test dựng riêng.
@visibleForTesting
class ChatRoomBody extends StatefulWidget {
  const ChatRoomBody({
    required this.workspaceId,
    required this.state,
    required this.senderDirectory,
    required this.showSenderNames,
    required this.directAvatarUrl,
    this.directAvatarGender,
    this.directChat = false,
    required this.draftController,
    required this.draftFocusNode,
    required this.onDraftChanged,
    required this.onThreadDraftChanged,
    required this.onPickAttachment,
    required this.onScanQrCode,
    required this.onStartVoiceRecording,
    required this.onStopVoiceRecording,
    required this.onCancelVoiceRecording,
    required this.onRetryAttachment,
    required this.onRemoveAttachment,
    required this.onRetry,
    required this.onRetryOutbox,
    required this.onLoadOlder,
    required this.onClearSearch,
    required this.onSend,
    required this.onSchedule,
    required this.onCreatePoll,
    this.allowPolls = true,
    required this.onOpenLink,
    required this.onSendThread,
    required this.onReply,
    required this.onCardReply,
    required this.onReplyPrivately,
    required this.blockedUserIds,
    required this.interactionBlocked,
    required this.noticeBot,
    required this.onManageBlockedConversation,
    required this.onReportMessage,
    required this.onReportUser,
    required this.onToggleBlockUser,
    required this.onConvertToTask,
    required this.onEdit,
    required this.onDelete,
    required this.onReact,
    required this.onPin,
    required this.onThread,
    required this.onForward,
    required this.onClearThread,
    required this.onFocusMessage,
    required this.onCancelComposerContext,
    required this.onRetryCall,
    this.postingRestricted = false,
    this.seenMessageId,
    this.onGreetingWave,
    this.onGreetingSuggestion,
    this.greetingAvatarUrl,
    this.greetingGroup = true,
    this.onOpenSenderProfile,
    this.mentionCandidates = const [],
    this.canMentionAll = false,
    this.mentionMemberCount = 0,
    this.linkPreview,
    this.onDismissLinkPreview,
    this.onHideMessage,
    this.onStartSelection,
    this.onToggleSelection,
    this.onForwardSelected,
    this.onCopySelected,
    this.onHideSelected,
    this.onRecallSelected,
    this.onLoadNewer,
    this.onJumpToLatest,
    this.onJumpToMention,
    this.allowStickers = false,
    this.allowLocation = false,
    this.onSendSticker,
    this.onSendLocation,
    super.key,
  });

  /// Nút nhãn dán / mục "Vị trí" ở ô soạn (máy chủ có cờ, kênh không mã hoá).
  final bool allowStickers;
  final bool allowLocation;
  final ValueChanged<StickerDefinition>? onSendSticker;
  final ValueChanged<MessageLocation>? onSendLocation;

  /// Người nhắc tên được trong ô gợi ý `@` (thành viên phòng).
  final List<MentionCandidate> mentionCandidates;

  /// Mục "Nhắc cả nhóm" ở đầu ô gợi ý (máy chủ trả `can_mention_all`).
  final bool canMentionAll;
  final int mentionMemberCount;

  /// Thanh xem trước liên kết trên ô soạn (`null` = không dùng).
  final ComposerLinkPreviewState? linkPreview;
  final VoidCallback? onDismissLinkPreview;

  /// "Xoá ở phía tôi" trong menu tin (`null` = ẩn mục này).
  final ValueChanged<ChatMessage>? onHideMessage;

  /// Chọn nhiều tin (`null` = không có mục "Chọn nhiều").
  final ValueChanged<ChatMessage>? onStartSelection;

  /// Bấm chọn / bỏ chọn; trả `false` khi đã đủ 50 tin.
  final bool Function(ChatMessage message)? onToggleSelection;
  final VoidCallback? onForwardSelected;
  final VoidCallback? onCopySelected;
  final VoidCallback? onHideSelected;
  final VoidCallback? onRecallSelected;

  /// Tải tin mới hơn khi đang xem một đoạn giữa (mở tại tin chưa đọc).
  final Future<void> Function()? onLoadNewer;

  /// Nút "↓": về tin mới nhất (tải lại trang mới nhất nếu cần).
  final Future<bool> Function()? onJumpToLatest;

  /// Nút "@": nhảy tới tin nhắc mình kế tiếp.
  final Future<void> Function()? onJumpToMention;

  /// Tin CUỐI của mình đã được người kia đọc (chỉ chat 1-1): hiện "Đã xem".
  final String? seenMessageId;

  /// Màn chào phòng trống: nút "Vẫy tay chào" (gửi 👋) và câu gợi ý điền vào
  /// ô soạn; `null` thì ẩn (bị chặn, chat bot).
  final VoidCallback? onGreetingWave;
  final ValueChanged<String>? onGreetingSuggestion;

  /// Ảnh người kia ở màn chào chat 1-1 (ảnh phòng, kể cả ảnh truyền qua link).
  final String? greetingAvatarUrl;

  /// Màn chào kiểu nhóm; `false` cho chat bot tự động / phiên riêng (lời mời
  /// trung tính).
  final bool greetingGroup;

  /// Nhóm: bấm ảnh người gửi cạnh tin để xem hồ sơ (`null`: không bấm được).
  final ValueChanged<String>? onOpenSenderProfile;

  final String workspaceId;
  final ChatRoomState state;
  final MessageSenderDirectory senderDirectory;
  final bool showSenderNames;
  final String? directAvatarUrl;
  final WebTuiAvatarGender? directAvatarGender;

  /// Chat 1-1 với người thật: hiện avatar người kia cạnh tin (giống Zalo),
  /// không hiện tên người gửi.
  final bool directChat;
  final TextEditingController draftController;
  final FocusNode draftFocusNode;
  final ValueChanged<String> onDraftChanged;
  final ValueChanged<String> onThreadDraftChanged;
  final ValueChanged<MessageAttachmentPickSource> onPickAttachment;
  final VoidCallback onScanQrCode;
  final VoidCallback onStartVoiceRecording;
  final VoidCallback onStopVoiceRecording;
  final VoidCallback onCancelVoiceRecording;
  final ValueChanged<String> onRetryAttachment;
  final ValueChanged<String> onRemoveAttachment;
  final VoidCallback onRetry;
  final VoidCallback onRetryOutbox;
  final VoidCallback onLoadOlder;
  final VoidCallback onClearSearch;
  final ValueChanged<bool> onSend;
  final VoidCallback onSchedule;
  final VoidCallback onCreatePoll;

  /// Chỉ nhóm / kênh mới có lối tạo bình chọn; chat 1-1 và chat bot thì ẩn.
  final bool allowPolls;
  final ValueChanged<String> onOpenLink;
  final VoidCallback onSendThread;
  final ValueChanged<ChatMessage> onReply;

  /// Nút `reply` của thẻ bot gửi chữ vào kênh; `null` khi khung chat bị chặn.
  final ValueChanged<String>? onCardReply;
  final ValueChanged<ChatMessage> onReplyPrivately;
  final Set<String> blockedUserIds;
  final bool interactionBlocked;

  /// Chat bot thông báo: chỉ đọc, không có ô nhập.
  final bool noticeBot;
  final VoidCallback? onManageBlockedConversation;
  final ValueChanged<ChatMessage> onReportMessage;
  final ValueChanged<ChatMessage> onReportUser;
  final ValueChanged<ChatMessage> onToggleBlockUser;
  final ValueChanged<ChatMessage> onConvertToTask;
  final ValueChanged<ChatMessage> onEdit;
  final ValueChanged<ChatMessage> onDelete;
  final void Function(ChatMessage message, String emoji) onReact;
  final ValueChanged<ChatMessage> onPin;
  final ValueChanged<ChatMessage> onThread;
  final void Function(ChatMessage message, String targetChannelId) onForward;
  final VoidCallback onClearThread;
  final ValueChanged<ChatMessage> onFocusMessage;
  final VoidCallback onCancelComposerContext;
  final ValueChanged<CallMode> onRetryCall;

  /// Nhóm chỉ cho trưởng / phó nhóm nhắn mà mình không phải: thay ô soạn bằng
  /// dải chữ, ẩn Trả lời / Sửa.
  final bool postingRestricted;

  @override
  State<ChatRoomBody> createState() => _ChatRoomBodyState();
}

class _ChatRoomBodyState extends State<ChatRoomBody> {
  /// Ảnh người gửi trong nhóm mở hồ sơ; tin của bot / người không có trong
  /// danh bạ phòng thì không.
  VoidCallback? _senderProfileTap(ChatMessage message) {
    final open = widget.onOpenSenderProfile;
    final senderId = message.senderId?.trim() ?? '';
    if (open == null ||
        message.isMine ||
        message.kind == 'bot' ||
        senderId.isEmpty ||
        widget.senderDirectory[senderId] == null) {
      return null;
    }
    return () => open(senderId);
  }

  /// Tin đang hiện dòng giờ vì người dùng vừa chạm vào.
  String? _timeShownMessageId;

  /// Chỗ ngón tay vừa nhấn giữ tin nhắn: lớp thao tác hiện ngay gần đó.
  Offset? _longPressPosition;

  Offset? _takeLongPressPosition() {
    final position = _longPressPosition;
    _longPressPosition = null;
    return position;
  }

  final _scrollController = ScrollController();
  final _messageKeys = <String, GlobalKey>{};

  /// Đang ở cuối danh sách (do người dùng cuộn hoặc do ta cuộn). Chỉ cập nhật
  /// khi có cuộn thật, không đổi khi khung co lại vì bàn phím.
  bool _pinnedToBottom = true;
  double? _lastViewportExtent;

  /// Đoạn `@...` đang gõ ở ô soạn (hiện ô gợi ý nhắc tên).
  MentionToken? _mentionToken;

  /// Nút "↓": hiện khi không ở cuối danh sách; số tin mới đến trong lúc đó.
  bool _showJumpLatest = false;
  int _newWhileAway = 0;
  bool _jumping = false;

  @override
  void initState() {
    super.initState();
    widget.draftController.addListener(_onDraftEdited);
    final anchor = widget.state.unreadAnchorId;
    if (!widget.state.isLoading && anchor != null) {
      _scheduleScrollToMessage(anchor, alignment: 0.1);
    } else {
      _scheduleScrollToBottom(jump: true);
    }
  }

  @override
  void didUpdateWidget(covariant ChatRoomBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draftController != widget.draftController) {
      oldWidget.draftController.removeListener(_onDraftEdited);
      widget.draftController.addListener(_onDraftEdited);
    }
    final loadedOlder =
        oldWidget.state.isLoadingOlder && !widget.state.isLoadingOlder;
    // Trang tin mới hơn vừa tải (cuộn xuống ở đoạn giữa): không phải tin mới
    // đến, không đếm vào nút "↓", không kéo xuống.
    final loadedNewer =
        oldWidget.state.isLoadingNewer && !widget.state.isLoadingNewer;
    // Đang xem một đoạn giữa (còn tin mới hơn): tin tải thêm phía dưới không
    // kéo danh sách xuống cuối (sẽ tải dồn hết).
    final windowed = widget.state.hasNewer || oldWidget.state.hasNewer;
    if (!loadedOlder &&
        (oldWidget.state.messages.length != widget.state.messages.length ||
            (oldWidget.state.isLoading && !widget.state.isLoading))) {
      final firstLoad = oldWidget.state.isLoading && !widget.state.isLoading;
      final highlightedMessageId = widget.state.highlightedMessageId;
      final anchor = widget.state.unreadAnchorId;
      if (highlightedMessageId != null && firstLoad) {
        _scheduleScrollToMessage(highlightedMessageId);
      } else if (firstLoad && anchor != null) {
        // Mở tại vạch "Tin nhắn chưa đọc" (gần đầu màn hình).
        _scheduleScrollToMessage(anchor, alignment: 0.1);
      } else if (firstLoad ||
          (!windowed && !loadedNewer && _isNearBottom()) ||
          _justSentOwnMessage(oldWidget.state)) {
        // Đang đọc tin cũ thì không kéo xuống khi có tin mới của người khác.
        _scheduleScrollToBottom(jump: firstLoad);
      } else if (!loadedNewer) {
        _countNewWhileAway(oldWidget.state);
      }
    }
    if (!loadedOlder && _latestStreamingTextGrew(oldWidget.state)) {
      // Tin trả lời dần dài thêm: đang ở cuối thì giữ ở cuối.
      if (_isNearBottom()) _scheduleScrollToBottom(jump: true);
    }
    if (oldWidget.state.highlightedMessageId !=
            widget.state.highlightedMessageId ||
        oldWidget.state.focusRequest != widget.state.focusRequest) {
      final messageId = widget.state.highlightedMessageId;
      if (messageId != null) {
        _scheduleScrollToMessage(messageId);
      }
    }
  }

  /// Tin mới của người khác đến khi đang đọc tin cũ: cộng vào số trên nút "↓".
  void _countNewWhileAway(ChatRoomState previous) {
    final before = previous.messages;
    final after = widget.state.messages;
    if (after.isEmpty) return;
    final known = {for (final message in before) message.id};
    final lastKnown = before.isEmpty ? null : before.last.createdAt;
    var added = 0;
    for (final message in after) {
      if (known.contains(message.id) || message.isMine) continue;
      if (lastKnown != null && !message.createdAt.isAfter(lastKnown)) continue;
      added++;
    }
    if (added > 0) {
      setState(() {
        _newWhileAway += added;
        _showJumpLatest = true;
      });
    }
  }

  void _onDraftEdited() {
    final value = widget.draftController.value;
    final cursor = value.selection.isValid
        ? value.selection.baseOffset
        : value.text.length;
    final token = activeMentionToken(value.text, cursor);
    final changed =
        token?.start != _mentionToken?.start ||
        token?.query != _mentionToken?.query;
    if (changed && mounted) setState(() => _mentionToken = token);
  }

  void _insertMention(MentionCandidate candidate) {
    final token = _mentionToken;
    if (token == null) return;
    final text = widget.draftController.text;
    if (token.end > text.length) return;
    final applied = applyMentionCandidate(text, token, candidate);
    widget.draftController.value = TextEditingValue(
      text: applied.text,
      selection: TextSelection.collapsed(offset: applied.cursor),
    );
    widget.onDraftChanged(applied.text);
    setState(() => _mentionToken = null);
    widget.draftFocusNode.requestFocus();
  }

  List<MentionCandidate> _mentionSuggestions() {
    final token = _mentionToken;
    if (token == null ||
        widget.noticeBot ||
        widget.interactionBlocked ||
        widget.postingRestricted ||
        widget.state.selectionMode) {
      return const [];
    }
    return buildMentionSuggestions(
      members: widget.mentionCandidates,
      query: token.query,
      canMentionAll: widget.canMentionAll,
      currentUserId: widget.state.currentUserId,
    );
  }

  Future<void> _jumpToLatest() async {
    if (_jumping) return;
    final jump = widget.onJumpToLatest;
    setState(() => _jumping = true);
    final ready = jump == null ? true : await jump();
    if (!mounted) return;
    setState(() {
      _jumping = false;
      if (ready) {
        _newWhileAway = 0;
        _showJumpLatest = false;
      }
    });
    if (ready) _scheduleScrollToBottom(jump: false);
  }

  Future<void> _jumpToMention() async {
    final jump = widget.onJumpToMention;
    if (jump == null || _jumping) return;
    setState(() => _jumping = true);
    await jump();
    if (mounted) setState(() => _jumping = false);
  }

  void _toggleSelection(ChatMessage message) {
    final toggle = widget.onToggleSelection;
    if (toggle == null) return;
    if (!toggle(message)) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Chỉ chọn tối đa $maxSelectedMessages tin',
                'You can select up to $maxSelectedMessages messages',
              ),
            ),
          ),
        );
    }
  }

  @override
  void dispose() {
    widget.draftController.removeListener(_onDraftEdited);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    final visiblePinnedMessages = widget.state.pinnedMessages
        .where((message) => !_isBlockedMessage(message))
        .toList(growable: false);
    final threadRoot = widget.state.threadRootMessage;
    // Chat 1-1: "Đã gửi" chỉ dưới tin CUỐI của mình (như Zalo), tin cũ hơn chỉ
    // có giờ; nhóm không có dòng trạng thái gửi.
    String? lastOwnMessageId;
    if (widget.directChat) {
      for (final message in widget.state.messages.reversed) {
        if (message.isMine && !message.isDeleted) {
          lastOwnMessageId = message.id;
          break;
        }
      }
    }
    return Column(
      children: [
        if (widget.state.searchQuery.isNotEmpty)
          _MessageSearchPanel(
            state: widget.state,
            blockedUserIds: widget.blockedUserIds,
            onClear: widget.onClearSearch,
            onOpenResult: widget.onFocusMessage,
          ),
        if (visiblePinnedMessages.isNotEmpty)
          _PinnedMessagesBar(
            messages: visiblePinnedMessages,
            onOpen: widget.onFocusMessage,
          ),
        if (threadRoot != null && !_isBlockedMessage(threadRoot))
          _ThreadPanel(
            rootMessage: threadRoot,
            messages: widget.state.threadMessages
                .where((message) => !_isBlockedMessage(message))
                .toList(growable: false),
            draft: widget.state.threadDraft,
            readOnly: widget.postingRestricted,
            sending: widget.state.isSendingThread,
            onDraftChanged: widget.onThreadDraftChanged,
            onSend: widget.onSendThread,
            onClose: widget.onClearThread,
          ),
        if (widget.state.errorMessage != null)
          _InlineError(
            message: widget.state.errorMessage!,
            onRetry: widget.onRetry,
          ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: WebTuiColors.chatBackground,
                  child: widget.state.isLoading
                      ? WebTuiLoadingState(
                          message: tr(
                            'Đang tải tin nhắn...',
                            'Loading messages...',
                          ),
                        )
                      : widget.state.messages.isEmpty
                      ? ChatGreetingEmptyState(
                          directChat: widget.directChat,
                          groupChat: widget.greetingGroup,
                          title: widget.state.scope.title,
                          avatarUrl: widget.directChat
                              ? widget.greetingAvatarUrl ??
                                    widget.directAvatarUrl
                              : null,
                          avatarGender: widget.directAvatarGender,
                          onWave: widget.onGreetingWave,
                          onSuggestion: widget.onGreetingSuggestion,
                        )
                      : _stickToBottomOnResize(
                          ListView.builder(
                            controller: _scrollController,
                            scrollCacheExtent: const ScrollCacheExtent.pixels(
                              900,
                            ),
                            addAutomaticKeepAlives: false,
                            addRepaintBoundaries: true,
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.fromLTRB(
                              WebTuiSpacing.md,
                              WebTuiSpacing.md,
                              WebTuiSpacing.md,
                              WebTuiSpacing.xl,
                            ),
                            itemCount:
                                widget.state.messages.length +
                                (widget.state.hasMore ||
                                        widget.state.isLoadingOlder
                                    ? 1
                                    : 0) +
                                (widget.state.hasNewer ? 1 : 0),
                            itemBuilder: (context, index) {
                              final hasOlderHeader =
                                  widget.state.hasMore ||
                                  widget.state.isLoadingOlder;
                              if (hasOlderHeader && index == 0) {
                                return _LoadOlderTile(
                                  loading: widget.state.isLoadingOlder,
                                  onPressed: widget.onLoadOlder,
                                );
                              }
                              final messageIndex = hasOlderHeader
                                  ? index - 1
                                  : index;
                              if (messageIndex >=
                                  widget.state.messages.length) {
                                // Cuối đoạn đang xem, còn tin mới hơn.
                                return _LoadNewerTile(
                                  loading: widget.state.isLoadingNewer,
                                  onPressed: () =>
                                      unawaited(widget.onLoadNewer?.call()),
                                );
                              }
                              final message =
                                  widget.state.messages[messageIndex];
                              final selectionMode = widget.state.selectionMode;
                              final selectable =
                                  selectionMode && isSelectableMessage(message);
                              final selected =
                                  selectable &&
                                  widget.state.selectedMessageIds.contains(
                                    message.id,
                                  );
                              final previous = messageIndex == 0
                                  ? null
                                  : widget.state.messages[messageIndex - 1];
                              final showDay =
                                  previous == null ||
                                  !_sameDay(
                                    previous.createdAt,
                                    message.createdAt,
                                  );
                              final sameSender = !startsSenderRun(
                                previous,
                                message,
                              );
                              final seen = widget.seenMessageId == message.id;
                              final deliveryPending =
                                  message.isMine &&
                                  const {
                                    'uploading',
                                    'queued',
                                    'sending',
                                    'failed',
                                  }.contains(message.deliveryStatus);
                              final next =
                                  messageIndex + 1 <
                                      widget.state.messages.length
                                  ? widget.state.messages[messageIndex + 1]
                                  : null;
                              final hasMediaTime = message.attachments.any(
                                (attachment) =>
                                    attachment.isImage || attachment.isVideo,
                              );
                              // Như Zalo: dòng giờ dưới tin CUỐI của mỗi cụm (ảnh /
                              // video đã có giờ trên ảnh thì không thêm), và khi tin
                              // vừa được xem, đang gửi / lỗi, hoặc người dùng chạm
                              // vào tin để xem giờ.
                              final endsRun =
                                  endsSenderRun(message, next) && !hasMediaTime;
                              final lastOwn = message.id == lastOwnMessageId;
                              final showStatusLine =
                                  seen ||
                                  deliveryPending ||
                                  endsRun ||
                                  lastOwn ||
                                  _timeShownMessageId == message.id;
                              final senderId = message.senderId?.trim();
                              final senderBlocked =
                                  !message.isMine &&
                                  senderId != null &&
                                  widget.blockedUserIds.contains(senderId);
                              return Container(
                                key: _messageKey(message.id),
                                padding: EdgeInsets.only(
                                  top: sameSender ? 4 : 12,
                                ),
                                child: AnimatedContainer(
                                  duration: disableAnimations
                                      ? Duration.zero
                                      : const Duration(milliseconds: 220),
                                  decoration: BoxDecoration(
                                    color:
                                        widget.state.highlightedMessageId ==
                                            message.id
                                        ? WebTuiColors.accentAmber.withValues(
                                            alpha: 0.16,
                                          )
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(
                                      WebTuiRadii.lg,
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      if (showDay)
                                        _DayDivider(date: message.createdAt),
                                      if (showDay)
                                        const SizedBox(
                                          height: WebTuiSpacing.md,
                                        ),
                                      if (message.id ==
                                          widget.state.unreadAnchorId)
                                        const UnreadMessagesDivider(),
                                      if (message.isSystem)
                                        _isCallHistoryMessage(message)
                                            ? ChatCallHistoryCard(
                                                missed: _isMissedCallMessage(
                                                  message,
                                                ),
                                                video:
                                                    _callMessageMode(message) ==
                                                    CallMode.video,
                                                outgoing: message.isMine,
                                                durationSeconds:
                                                    message.callDurationSeconds,
                                                timeLabel: _timeLabel(
                                                  message.createdAt,
                                                ),
                                                onRetry: () =>
                                                    widget.onRetryCall(
                                                      _callMessageMode(message),
                                                    ),
                                              )
                                            : _SystemMessage(text: message.body)
                                      else if (senderBlocked)
                                        _BlockedMessagePlaceholder(
                                          onManage: () =>
                                              widget.onToggleBlockUser(message),
                                        )
                                      else if (message.isSecret)
                                        SecretMessageBubble(
                                          key: ValueKey(message.id),
                                          message: message,
                                        )
                                      else
                                        GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: selectionMode
                                              ? () => _toggleSelection(message)
                                              : () => setState(
                                                  () => _timeShownMessageId =
                                                      _timeShownMessageId ==
                                                          message.id
                                                      ? null
                                                      : message.id,
                                                ),
                                          onLongPressStart: (details) =>
                                              _longPressPosition =
                                                  details.globalPosition,
                                          onLongPress: selectionMode
                                              ? () => _toggleSelection(message)
                                              : () => _showMessageActions(
                                                  context,
                                                  anchor:
                                                      _takeLongPressPosition(),
                                                  workspaceId:
                                                      widget.workspaceId,
                                                  currentChannelId: widget
                                                      .state
                                                      .scope
                                                      .channelId,
                                                  message: message,
                                                  onReply: widget.onReply,
                                                  onReplyPrivately:
                                                      widget.onReplyPrivately,
                                                  isSenderBlocked:
                                                      senderBlocked,
                                                  sharedContentBlocked:
                                                      widget.interactionBlocked,
                                                  postingRestricted:
                                                      widget.postingRestricted,
                                                  onReportMessage:
                                                      widget.onReportMessage,
                                                  onReportUser:
                                                      widget.onReportUser,
                                                  onToggleBlockUser:
                                                      widget.onToggleBlockUser,
                                                  onConvertToTask:
                                                      widget.onConvertToTask,
                                                  onEdit: widget.onEdit,
                                                  onDelete: widget.onDelete,
                                                  onReact: widget.onReact,
                                                  onPin: widget.onPin,
                                                  onThread: widget.onThread,
                                                  onForward: widget.onForward,
                                                  onHide: widget.onHideMessage,
                                                  onSelect:
                                                      widget.onStartSelection,
                                                ),
                                          child: SwipeToReply(
                                            // Nhóm chỉ quản trị được nhắn: mục
                                            // "Trả lời" đã ẩn, vuốt cũng tắt.
                                            enabled:
                                                !selectionMode &&
                                                !message.isDeleted &&
                                                !widget.interactionBlocked &&
                                                !widget.postingRestricted &&
                                                !widget.noticeBot,
                                            onReply: () =>
                                                widget.onReply(message),
                                            child: _withSelectionCheck(
                                              messageId: message.id,
                                              selectable: selectable,
                                              selected: selected,
                                              onToggle: () =>
                                                  _toggleSelection(message),
                                              child: Semantics(
                                                container: true,
                                                excludeSemantics: true,
                                                label: _messageSemanticLabel(
                                                  message,
                                                  _displayMessageBody(message),
                                                  _messageTimeLabel(message),
                                                ),
                                                child: _MessageRow(
                                                  message: message,
                                                  workspaceId:
                                                      widget.workspaceId,
                                                  mentionNames: {
                                                    for (final id
                                                        in message.mentions)
                                                      if (widget
                                                              .senderDirectory[id] !=
                                                          null)
                                                        id: widget
                                                            .senderDirectory
                                                            .nameOf(id),
                                                  },
                                                  avatarLabel:
                                                      widget.showSenderNames
                                                      ? widget.senderDirectory
                                                            .nameOf(
                                                              message.senderId,
                                                            )
                                                      : widget
                                                            .state
                                                            .scope
                                                            .title,
                                                  avatarUrl:
                                                      widget.showSenderNames
                                                      ? widget
                                                            .senderDirectory[message
                                                                .senderId]
                                                            ?.avatarUrl
                                                      : widget.directAvatarUrl,
                                                  avatarGender:
                                                      widget.showSenderNames
                                                      ? _groupSenderAvatarGender(
                                                          message,
                                                          widget
                                                              .senderDirectory,
                                                        )
                                                      : widget
                                                            .directAvatarGender,
                                                  avatarPublicImage:
                                                      widget.noticeBot,
                                                  senderName: senderNameToShow(
                                                    message: message,
                                                    previous: previous,
                                                    directory:
                                                        widget.senderDirectory,
                                                    isGroupChat:
                                                        widget.showSenderNames,
                                                  ),
                                                  showAvatar:
                                                      !message.isMine &&
                                                      !sameSender,
                                                  onAvatarTap:
                                                      _senderProfileTap(
                                                        message,
                                                      ),
                                                  outgoing: message.isMine,
                                                  text: _displayMessageBody(
                                                    message,
                                                  ),
                                                  timeLabel: _messageTimeLabel(
                                                    message,
                                                  ),
                                                  reactions: _reactionLabels(
                                                    message.reactions,
                                                  ),
                                                  onOpenLink: widget.onOpenLink,
                                                  onReact: (emoji) => widget
                                                      .onReact(message, emoji),
                                                  onRetryCall:
                                                      widget.onRetryCall,
                                                  onCardReply:
                                                      widget.onCardReply,
                                                  hasAvatarColumn:
                                                      widget.showSenderNames ||
                                                      widget.directChat ||
                                                      widget.noticeBot,
                                                  mediaTimeLabel:
                                                      message.attachments.any(
                                                        (attachment) =>
                                                            attachment
                                                                .isImage ||
                                                            attachment.isVideo,
                                                      )
                                                      ? _timeLabel(
                                                          message.createdAt,
                                                        )
                                                      : null,
                                                  statusLine: showStatusLine
                                                      ? _MessageStatusLine(
                                                          timeLabel: _timeLabel(
                                                            message.createdAt,
                                                          ),
                                                          outgoing:
                                                              message.isMine,
                                                          // "Đã gửi" chỉ dưới tin cuối của
                                                          // mình ở chat 1-1; tin khác chỉ có
                                                          // giờ (trừ khi đang gửi / lỗi hoặc
                                                          // người dùng chạm vào tin).
                                                          statusLabel:
                                                              message.isMine
                                                              ? seen
                                                                    ? tr(
                                                                        'Đã xem',
                                                                        'Seen',
                                                                      )
                                                                    : deliveryPending ||
                                                                          lastOwn ||
                                                                          _timeShownMessageId ==
                                                                              message.id
                                                                    ? _deliveryStatusLabel(
                                                                        message,
                                                                      )
                                                                    : null
                                                              : null,
                                                          seen: seen,
                                                          failed:
                                                              message
                                                                  .deliveryStatus ==
                                                              'failed',
                                                        )
                                                      : null,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                ),
              ),
              if (!widget.state.isLoading &&
                  widget.state.messages.isNotEmpty &&
                  !widget.state.selectionMode)
                Positioned(
                  right: WebTuiSpacing.md,
                  bottom: WebTuiSpacing.md,
                  child: ChatJumpButtons(
                    showLatest: _showJumpLatest || widget.state.hasNewer,
                    newCount: _newWhileAway + widget.state.newerArrivals,
                    mentionCount: widget.onJumpToMention == null
                        ? 0
                        : widget.state.unreadMentions.length,
                    busy: _jumping || widget.state.isLoadingNewer,
                    onLatest: () => unawaited(_jumpToLatest()),
                    onMention: () => unawaited(_jumpToMention()),
                  ),
                ),
            ],
          ),
        ),
        if (widget.state.hasTypingUsers) const _TypingIndicator(),
        if (widget.state.outboxItems.any(
          (item) => item.isFailed || !item.hasPendingUploads,
        ))
          _OutboxStatusBar(state: widget.state, onRetry: widget.onRetryOutbox),
        if (widget.state.selectionMode)
          MessageSelectionActionBar(
            count: widget.state.selectedMessageIds.length,
            canForward:
                !widget.interactionBlocked &&
                canForwardSelection(widget.state.selectedMessages),
            canRecall: canRecallSelection(widget.state.selectedMessages),
            onForward: () => widget.onForwardSelected?.call(),
            onCopy: () => widget.onCopySelected?.call(),
            onHide: () => widget.onHideSelected?.call(),
            onRecall: () => widget.onRecallSelected?.call(),
          )
        else ...[
          if (_mentionSuggestions() case final suggestions
              when suggestions.isNotEmpty)
            MentionSuggestionPanel(
              candidates: suggestions,
              memberCount: widget.mentionMemberCount,
              onSelected: _insertMention,
            ),
          if (widget.linkPreview case final link?
              when link.visible &&
                  link.url != null &&
                  widget.state.editingMessage == null &&
                  !widget.noticeBot &&
                  !widget.postingRestricted &&
                  !widget.interactionBlocked)
            ComposerLinkPreviewBar(
              workspaceId: widget.workspaceId,
              url: link.url!,
              preview: link.preview,
              loading: link.loading,
              failed: link.failed,
              onDismiss: () => widget.onDismissLinkPreview?.call(),
            ),
          if (widget.noticeBot)
            const NoticeBotReadOnlyBar()
          else
            // Nhóm đổi chế độ nhắn khi đang mở: ô soạn và thanh báo thay chỗ
            // nhau mờ dần, không giật.
            WebTuiFadeSwap<bool>(
              key: ValueKey('composer-swap-${widget.state.scope.channelId}'),
              value: widget.postingRestricted,
              builder: (context, restricted) =>
                  restricted ? const PostingRestrictedBar() : _buildComposer(),
            ),
        ],
      ],
    );
  }

  Widget _buildComposer() {
    if (widget.interactionBlocked) {
      return _BlockedConversationComposer(
        onManage: widget.onManageBlockedConversation,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.state.canSend)
          SecretMessageComposer(
            key: ValueKey(widget.state.scope.channelId),
            workspaceId: widget.workspaceId,
            channelId: widget.state.scope.channelId,
            onSent: widget.onRetry,
          ),
        _Composer(
          controller: widget.draftController,
          focusNode: widget.draftFocusNode,
          sending: widget.state.isSending,
          canSend: widget.state.canSend,
          isRecordingVoice: widget.state.isRecordingVoice,
          voiceRecordingStartedAt: widget.state.voiceRecordingStartedAt,
          attachments: widget.state.pendingAttachments,
          replyToMessage: widget.state.replyToMessage,
          editingMessage: widget.state.editingMessage,
          onChanged: widget.onDraftChanged,
          onPickAttachment: widget.onPickAttachment,
          onScanQrCode: widget.onScanQrCode,
          onStartVoiceRecording: widget.onStartVoiceRecording,
          onStopVoiceRecording: widget.onStopVoiceRecording,
          onCancelVoiceRecording: widget.onCancelVoiceRecording,
          onRetryAttachment: widget.onRetryAttachment,
          onRemoveAttachment: widget.onRemoveAttachment,
          onSend: widget.onSend,
          onSchedule: widget.onSchedule,
          onCreatePoll: widget.onCreatePoll,
          allowPolls: widget.allowPolls,
          onCancelContext: widget.onCancelComposerContext,
          allowStickers: widget.allowStickers && widget.onSendSticker != null,
          allowLocation: widget.allowLocation && widget.onSendLocation != null,
          onSendSticker: widget.onSendSticker,
          onSendLocation: widget.onSendLocation,
        ),
      ],
    );
  }

  /// Đang chọn nhiều: ô chọn tròn ở đầu dòng tin (tin chọn được).
  Widget _withSelectionCheck({
    required String messageId,
    required bool selectable,
    required bool selected,
    required VoidCallback onToggle,
    required Widget child,
  }) {
    if (!selectable) return child;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        MessageSelectionCheck(
          key: Key('message_select_$messageId'),
          selected: selected,
          onTap: onToggle,
        ),
        Expanded(child: child),
      ],
    );
  }

  /// Bàn phím mở / đóng làm khung danh sách co / giãn. Danh sách xuôi giữ
  /// nguyên vị trí cuộn nên tin cuối bị ô soạn che; đang ở cuối thì kéo lại.
  Widget _stickToBottomOnResize(Widget list) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) {
          final extentAfter = notification.metrics.extentAfter;
          _pinnedToBottom = extentAfter < 150;
          final away = extentAfter > 300;
          if (away != _showJumpLatest || (!away && _newWhileAway > 0)) {
            // Đổi sau khung hình hiện tại (không setState giữa lúc dựng).
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(() {
                _showJumpLatest = away;
                if (!away) _newWhileAway = 0;
              });
            });
          }
          if (extentAfter < 400 &&
              widget.state.hasNewer &&
              !widget.state.isLoadingNewer) {
            unawaited(widget.onLoadNewer?.call());
          }
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final extent = constraints.maxHeight;
          final previous = _lastViewportExtent;
          _lastViewportExtent = extent;
          if (previous != null && previous != extent && _pinnedToBottom) {
            _scheduleScrollToBottom(jump: true);
          }
          return list;
        },
      ),
    );
  }

  bool _isNearBottom() {
    if (!_scrollController.hasClients) return true;
    final position = _scrollController.position;
    return position.maxScrollExtent - position.pixels < 150;
  }

  bool _latestStreamingTextGrew(ChatRoomState previous) {
    final before = previous.messages;
    final after = widget.state.messages;
    if (before.isEmpty || after.isEmpty) return false;
    final last = after.last;
    return before.last.id == last.id &&
        before.last.body.length != last.body.length &&
        (last.isStreaming || before.last.isStreaming);
  }

  /// Tin cuối vừa đổi thành tin của mình (vừa gửi). Ẩn / hoàn tác / tải
  /// thêm làm đổi số tin nhưng không đổi tin cuối thì không kéo xuống.
  bool _justSentOwnMessage(ChatRoomState previous) {
    final messages = widget.state.messages;
    if (messages.isEmpty || !messages.last.isMine) return false;
    final before = previous.messages;
    return before.isEmpty || before.last.id != messages.last.id;
  }

  void _scheduleScrollToBottom({required bool jump}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) {
        return;
      }
      final target = _scrollController.position.maxScrollExtent;
      final disableAnimations = MediaQuery.of(context).disableAnimations;
      if (jump || disableAnimations) {
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  /// Cuộn tới tin [messageId]. Tin ở xa chưa được dựng (danh sách dựng dần):
  /// nhảy tới vị trí ước theo thứ tự tin rồi thử lại vài khung hình.
  void _scheduleScrollToMessage(
    String messageId, {
    double alignment = 0.5,
    int attempt = 0,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final context = _messageKeys[messageId]?.currentContext;
      if (context == null) {
        if (attempt >= 8 || !_scrollController.hasClients) return;
        final messages = widget.state.messages;
        final index = messages.indexWhere((m) => m.id == messageId);
        if (index < 0) return;
        final position = _scrollController.position;
        final ratio = messages.length <= 1
            ? 0.0
            : index / (messages.length - 1);
        _scrollController.jumpTo(
          (position.maxScrollExtent * ratio).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
        );
        _scheduleScrollToMessage(
          messageId,
          alignment: alignment,
          attempt: attempt + 1,
        );
        return;
      }
      final disableAnimations = MediaQuery.of(context).disableAnimations;
      Scrollable.ensureVisible(
        context,
        duration: disableAnimations || attempt > 0
            ? Duration.zero
            : const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: alignment,
      );
    });
  }

  GlobalKey _messageKey(String messageId) {
    return _messageKeys.putIfAbsent(messageId, GlobalKey.new);
  }

  bool _isBlockedMessage(ChatMessage message) {
    final senderId = message.senderId?.trim();
    return !message.isMine &&
        senderId != null &&
        widget.blockedUserIds.contains(senderId);
  }
}

class _MessageSearchPanel extends StatelessWidget {
  const _MessageSearchPanel({
    required this.state,
    required this.blockedUserIds,
    required this.onClear,
    required this.onOpenResult,
  });

  final ChatRoomState state;
  final Set<String> blockedUserIds;
  final VoidCallback onClear;
  final ValueChanged<ChatMessage> onOpenResult;

  @override
  Widget build(BuildContext context) {
    final visibleResults = state.searchResults
        .where((message) {
          final senderId = message.senderId?.trim();
          return message.isMine ||
              senderId == null ||
              !blockedUserIds.contains(senderId);
        })
        .toList(growable: false);
    return ColoredBox(
      color: WebTuiColors.chatBackground,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: WebTuiColors.surface.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(WebTuiRadii.lg),
            border: Border.all(color: WebTuiColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              WebTuiSpacing.sm,
              WebTuiSpacing.xs,
              WebTuiSpacing.xs,
              WebTuiSpacing.xs,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      CupertinoIcons.search,
                      size: 16,
                      color: WebTuiColors.textMuted,
                    ),
                    const SizedBox(width: WebTuiSpacing.sm),
                    Expanded(
                      child: Text(
                        state.isSearching
                            ? tr('Đang tìm...', 'Searching...')
                            : tr(
                                '${visibleResults.length} kết quả cho "${state.searchQuery}"',
                                "${visibleResults.length} ${visibleResults.length == 1 ? 'result' : 'results'} for \"${state.searchQuery}\"",
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WebTuiTypography.labelSmall.copyWith(
                          color: WebTuiColors.textSecondary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Đóng tìm kiếm', 'Close search'),
                      onPressed: onClear,
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
                if (visibleResults.isNotEmpty)
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: visibleResults.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(width: WebTuiSpacing.xs),
                      itemBuilder: (context, index) {
                        final message = visibleResults[index];
                        return ActionChip(
                          avatar: const Icon(Icons.center_focus_strong_rounded),
                          label: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 180),
                            child: Text(
                              _displayMessageBody(message),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          onPressed: () => onOpenResult(message),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PinnedMessagesBar extends StatelessWidget {
  const _PinnedMessagesBar({required this.messages, required this.onOpen});

  final List<ChatMessage> messages;
  final ValueChanged<ChatMessage> onOpen;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: WebTuiColors.chatBackground,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: SizedBox(
          height: 42,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: messages.length,
            separatorBuilder: (_, _) => const SizedBox(width: WebTuiSpacing.xs),
            itemBuilder: (context, index) {
              final message = messages[index];
              return ActionChip(
                avatar: const Icon(Icons.push_pin_rounded),
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 210),
                  child: Text(
                    _displayMessageBody(message),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                onPressed: () => onOpen(message),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _OutboxStatusBar extends StatelessWidget {
  const _OutboxStatusBar({required this.state, required this.onRetry});

  final ChatRoomState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final failed = state.failedOutboxCount;
    final sending = state.sendingOutboxCount;
    final total = state.outboxItems.length;
    final color = failed > 0 ? WebTuiColors.accentAmber : WebTuiColors.primary;
    final text = failed > 0
        ? tr(
            '$failed tin đang chờ gửi lại',
            "$failed ${failed == 1 ? 'message' : 'messages'} waiting to resend",
          )
        : sending > 0
        ? tr(
            '$sending tin đang gửi lại',
            "Resending $sending ${sending == 1 ? 'message' : 'messages'}",
          )
        : tr(
            '$total tin đang nằm trong hàng chờ',
            "$total ${total == 1 ? 'message' : 'messages'} in the queue",
          );
    return Material(
      color: WebTuiColors.surface,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: WebTuiColors.border.withValues(alpha: 0.6)),
          ),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: WebTuiSpacing.md,
          vertical: WebTuiSpacing.xs,
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_upload_outlined, size: 18, color: color),
            const SizedBox(width: WebTuiSpacing.sm),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WebTuiTypography.labelSmall.copyWith(
                  color: WebTuiColors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: sending > 0 ? null : onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: Text(tr('Gửi lại', 'Resend')),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadOlderTile extends StatelessWidget {
  const _LoadOlderTile({required this.loading, required this.onPressed});

  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: WebTuiSpacing.md),
        child: TextButton.icon(
          onPressed: loading ? null : onPressed,
          icon: loading
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.history_rounded),
          label: Text(
            loading
                ? tr('Đang tải...', 'Loading...')
                : tr('Tải tin cũ hơn', 'Load older messages'),
          ),
        ),
      ),
    );
  }
}

/// Cuối đoạn tin đang xem khi còn tin mới hơn (mở tại tin chưa đọc).
class _LoadNewerTile extends StatelessWidget {
  const _LoadNewerTile({required this.loading, required this.onPressed});

  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const Key('chat_load_newer'),
      padding: const EdgeInsets.symmetric(vertical: WebTuiSpacing.md),
      child: Center(
        child: loading
            ? SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: WebTuiColors.primary,
                ),
              )
            : TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                onPressed: onPressed,
                child: Text(tr('Tải tin mới hơn', 'Load newer messages')),
              ),
      ),
    );
  }
}

class _ThreadPanel extends StatelessWidget {
  const _ThreadPanel({
    required this.rootMessage,
    required this.messages,
    required this.draft,
    required this.sending,
    required this.onDraftChanged,
    required this.onSend,
    required this.onClose,
    this.readOnly = false,
  });

  final ChatMessage rootMessage;
  final List<ChatMessage> messages;
  final String draft;

  /// Không được nhắn trong nhóm: vẫn đọc được luồng, không gửi được.
  final bool readOnly;
  final bool sending;
  final ValueChanged<String> onDraftChanged;
  final VoidCallback onSend;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final replies = messages
        .where((message) => message.id != rootMessage.id)
        .toList(growable: false);
    final visible = replies.length > 3
        ? replies.sublist(replies.length - 3)
        : replies;
    final canSend = draft.trim().isNotEmpty && !sending && !readOnly;
    return Material(
      color: WebTuiColors.surface,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: WebTuiColors.border.withValues(alpha: 0.7),
            ),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(
          WebTuiSpacing.lg,
          WebTuiSpacing.sm,
          WebTuiSpacing.sm,
          WebTuiSpacing.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.forum_outlined,
                  size: 18,
                  color: WebTuiColors.primary,
                ),
                const SizedBox(width: WebTuiSpacing.sm),
                Expanded(
                  child: Text(
                    'Thread (${replies.length})',
                    style: WebTuiTypography.labelSmall.copyWith(
                      color: WebTuiColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('Đóng thread', 'Close thread'),
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: WebTuiSpacing.xs),
              child: Row(
                children: [
                  Icon(
                    Icons.subdirectory_arrow_right_rounded,
                    size: 14,
                    color: WebTuiColors.primary,
                  ),
                  const SizedBox(width: WebTuiSpacing.xs),
                  Expanded(
                    child: Text(
                      _displayMessageBody(rootMessage),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WebTuiTypography.bodySmall.copyWith(
                        color: WebTuiColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            for (final message in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: WebTuiSpacing.xs),
                child: Text(
                  message.isDeleted
                      ? tr('Tin nhắn đã được thu hồi', 'Message unsent')
                      : message.previewText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WebTuiTypography.bodySmall.copyWith(
                    color: WebTuiColors.textSecondary,
                  ),
                ),
              ),
            const SizedBox(height: WebTuiSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('${rootMessage.id}:${draft.isEmpty}'),
                    initialValue: draft,
                    enabled: !sending && !readOnly,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.newline,
                    onChanged: onDraftChanged,
                    decoration: InputDecoration(
                      hintText: readOnly
                          ? postingRestrictedMessage
                          : tr('Trả lời trong thread...', 'Reply in thread...'),
                      isDense: true,
                      filled: true,
                      fillColor: WebTuiColors.backgroundMuted,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(WebTuiRadii.lg),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: WebTuiSpacing.md,
                        vertical: WebTuiSpacing.sm,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: WebTuiSpacing.sm),
                SizedBox.square(
                  dimension: 38,
                  child: IconButton.filled(
                    tooltip: tr('Gửi vào thread', 'Send to thread'),
                    onPressed: canSend ? onSend : null,
                    icon: sending
                        ? SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: WebTuiColors.textOnPrimary,
                            ),
                          )
                        : const Icon(CupertinoIcons.paperplane_fill, size: 18),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TypingIndicator extends StatelessWidget {
  const _TypingIndicator();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: WebTuiColors.chatBackground,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          WebTuiSpacing.lg,
          WebTuiSpacing.xs,
          WebTuiSpacing.lg,
          WebTuiSpacing.sm,
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            tr('Có người đang nhập...', 'Someone is typing…'),
            style: WebTuiTypography.labelSmall.copyWith(
              color: WebTuiColors.textMuted,
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
      ),
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.sending,
    required this.canSend,
    required this.isRecordingVoice,
    required this.voiceRecordingStartedAt,
    required this.attachments,
    required this.onChanged,
    required this.onPickAttachment,
    required this.onScanQrCode,
    required this.onStartVoiceRecording,
    required this.onStopVoiceRecording,
    required this.onCancelVoiceRecording,
    required this.onRetryAttachment,
    required this.onRemoveAttachment,
    required this.onSend,
    required this.onSchedule,
    required this.onCreatePoll,
    required this.onCancelContext,
    this.allowPolls = true,
    this.allowStickers = false,
    this.allowLocation = false,
    this.onSendSticker,
    this.onSendLocation,
    this.replyToMessage,
    this.editingMessage,
  });

  /// Nút nhãn dán cạnh nút emoji / mục "Vị trí" trong menu đính kèm.
  final bool allowStickers;
  final bool allowLocation;
  final ValueChanged<StickerDefinition>? onSendSticker;
  final ValueChanged<MessageLocation>? onSendLocation;

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool sending;
  final bool canSend;
  final bool isRecordingVoice;
  final DateTime? voiceRecordingStartedAt;
  final List<MessageAttachmentUploadItem> attachments;
  final ChatMessage? replyToMessage;
  final ChatMessage? editingMessage;
  final ValueChanged<String> onChanged;
  final ValueChanged<MessageAttachmentPickSource> onPickAttachment;
  final VoidCallback onScanQrCode;
  final VoidCallback onStartVoiceRecording;
  final VoidCallback onStopVoiceRecording;
  final VoidCallback onCancelVoiceRecording;
  final ValueChanged<String> onRetryAttachment;
  final ValueChanged<String> onRemoveAttachment;
  final ValueChanged<bool> onSend;
  final VoidCallback onSchedule;
  final VoidCallback onCreatePoll;
  final VoidCallback onCancelContext;

  /// Chỉ nhóm / kênh mới tạo được bình chọn.
  final bool allowPolls;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  bool get _uploadingAttachments => widget.attachments.any(
    (item) => item.status == MessageAttachmentUploadStatus.uploading,
  );

  bool get _composerBusy =>
      widget.sending || widget.isRecordingVoice || _uploadingAttachments;

  bool _showEmojiTray = false;
  bool _silent = false;
  Timer? _voiceTicker;
  Duration _voiceElapsed = Duration.zero;

  @override
  void didUpdateWidget(covariant _Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isRecordingVoice && widget.isRecordingVoice) {
      _startVoiceTicker();
    } else if (oldWidget.isRecordingVoice && !widget.isRecordingVoice) {
      _stopVoiceTicker();
    }
  }

  @override
  void dispose() {
    _voiceTicker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Nền trắng chạy tới mép đáy màn hình; hàng nhập chỉ chừa đáy vừa đủ:
    // iPhone nằm sát ngay trên thanh home, Android đúng vùng thanh điều hướng,
    // bàn phím mở thì sát bàn phím (không cộng thêm khoảng an toàn).
    return SafeArea(
      top: false,
      bottom: false,
      child: DecoratedBox(
        key: const Key('chat_composer_surface'),
        decoration: BoxDecoration(
          color: WebTuiColors.surface,
          border: Border(
            top: BorderSide(color: WebTuiColors.border.withValues(alpha: 0.75)),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            WebTuiSpacing.md,
            WebTuiSpacing.sm,
            WebTuiSpacing.md,
            webTuiBottomInset(context, minimum: WebTuiSpacing.sm),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.replyToMessage != null ||
                  widget.editingMessage != null)
                _ComposerContextBanner(
                  label: widget.editingMessage != null
                      ? tr('Đang sửa tin nhắn', 'Editing message')
                      : tr('Đang trả lời', 'Replying'),
                  preview:
                      (widget.editingMessage ?? widget.replyToMessage)
                          ?.previewText ??
                      '',
                  onCancel: widget.onCancelContext,
                ),
              if (widget.attachments.isNotEmpty)
                _AttachmentQueuePreview(
                  attachments: widget.attachments,
                  onRetry: widget.onRetryAttachment,
                  onRemove: widget.onRemoveAttachment,
                ),
              if (_showEmojiTray) ...[
                _EmojiTray(onSelected: _insertEmoji),
                const SizedBox(height: WebTuiSpacing.sm),
              ],
              if (_silent)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: WebTuiSpacing.xs),
                    child: InputChip(
                      avatar: const Icon(
                        Icons.notifications_off_outlined,
                        size: 16,
                      ),
                      label: Text(tr('Gửi không thông báo', 'Send silently')),
                      onDeleted: () => setState(() => _silent = false),
                    ),
                  ),
                ),
              if (widget.isRecordingVoice) ...[
                _VoiceRecordingBar(
                  elapsed: _voiceElapsed,
                  onCancel: widget.onCancelVoiceRecording,
                  onStop: widget.onStopVoiceRecording,
                ),
                const SizedBox(height: WebTuiSpacing.sm),
              ],
              // Kiểu Zalo: [emoji] [ô nhập] [⋯ thêm] [ảnh] [mic]; có chữ thì
              // ảnh + mic nhường chỗ cho nút gửi.
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _ComposerIconButton(
                    key: const Key('chat_composer_emoji'),
                    tooltip: tr('Thêm biểu tượng cảm xúc', 'Add emoji'),
                    onPressed: widget.sending ? null : _toggleEmojiTray,
                    icon: WebTuiIcons.emoji,
                    color: _showEmojiTray
                        ? WebTuiColors.primary
                        : WebTuiColors.textSecondary,
                  ),
                  if (widget.allowStickers)
                    _ComposerIconButton(
                      key: const Key('chat_composer_sticker'),
                      tooltip: tr('Nhãn dán', 'Stickers'),
                      onPressed: widget.sending ? null : _openStickerPicker,
                      icon: WebTuiIcons.sticker,
                      color: WebTuiColors.textSecondary,
                    ),
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: 44,
                        maxHeight: 120,
                      ),
                      child: TextField(
                        key: const Key('chat_composer_input'),
                        controller: widget.controller,
                        focusNode: widget.focusNode,
                        onChanged: widget.onChanged,
                        onTap: _focusInput,
                        style: WebTuiTypography.bodyMedium.copyWith(
                          fontSize: 16,
                          color: WebTuiColors.textPrimary,
                          fontWeight: FontWeight.w400,
                        ),
                        keyboardType: TextInputType.multiline,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.newline,
                        decoration: InputDecoration(
                          hintText: tr('Nhập tin nhắn...', 'Type a message...'),
                          hintStyle: WebTuiTypography.bodyMedium.copyWith(
                            fontSize: 16,
                            color: WebTuiColors.textMuted,
                            fontWeight: FontWeight.w400,
                          ),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                  ),
                  _ComposerIconButton(
                    key: const Key('chat_composer_attach'),
                    tooltip: tr('Đính kèm', 'Attach'),
                    onPressed: widget.sending ? null : _showAttachmentSheet,
                    icon: WebTuiIcons.more,
                    color: WebTuiColors.textSecondary,
                  ),
                  if (widget.canSend)
                    Padding(
                      padding: const EdgeInsets.only(left: WebTuiSpacing.xs),
                      child: SizedBox.square(
                        dimension: 44,
                        child: IconButton.filled(
                          key: const Key('chat_composer_send'),
                          tooltip: _uploadingAttachments
                              ? tr('Đang tải tệp lên', 'Uploading files')
                              : tr('Gửi', 'Send'),
                          // Còn tệp đang tải lên: khoá nút (không gửi thiếu tệp).
                          onPressed: _composerBusy ? null : _send,
                          icon: widget.sending || _uploadingAttachments
                              ? SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: WebTuiColors.textOnPrimary,
                                  ),
                                )
                              : const Icon(WebTuiIcons.send, size: 22),
                        ),
                      ),
                    )
                  else ...[
                    _ComposerIconButton(
                      key: const Key('chat_composer_image'),
                      tooltip: tr('Gửi ảnh', 'Send photo'),
                      onPressed: widget.sending
                          ? null
                          : () => widget.onPickAttachment(
                              MessageAttachmentPickSource.gallery,
                            ),
                      icon: WebTuiIcons.gallery,
                      color: WebTuiColors.textSecondary,
                    ),
                    _ComposerIconButton(
                      key: const Key('chat_composer_mic'),
                      tooltip: _uploadingAttachments
                          ? tr('Đang tải tệp lên', 'Uploading files')
                          : tr('Ghi âm', 'Voice message'),
                      // Còn tệp đang tải lên: khoá nút ghi âm.
                      onPressed: _composerBusy ? null : _startVoiceRecording,
                      icon: WebTuiIcons.mic,
                      color: WebTuiColors.textSecondary,
                      busy: widget.sending || _uploadingAttachments,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAttachmentSheet() async {
    setState(() => _showEmojiTray = false);
    await showWebTuiSheet<void>(
      context: context,
      builder: (context) {
        final media = MediaQuery.of(context);
        void close(VoidCallback action) {
          Navigator.of(context).pop();
          action();
        }

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: media.size.height * 0.78),
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: WebTuiSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                WebTuiSheetHeader(
                  title: tr('Thêm vào tin nhắn', 'Add to message'),
                ),
                const _PermissionRationaleTile(),
                WebTuiSheetActionTile(
                  icon: WebTuiIcons.camera,
                  title: tr('Chụp ảnh', 'Take photo'),
                  subtitle: tr(
                    'Mở camera và gửi ảnh vào cuộc trò chuyện',
                    'Open the camera and send a photo to the chat',
                  ),
                  onTap: () => close(
                    () => widget.onPickAttachment(
                      MessageAttachmentPickSource.camera,
                    ),
                  ),
                ),
                WebTuiSheetActionTile(
                  icon: WebTuiIcons.documentScan,
                  title: tr('Quét tài liệu', 'Scan document'),
                  subtitle: tr(
                    'Chụp tài liệu bằng camera với chất lượng cao',
                    'Capture a document with the camera in high quality',
                  ),
                  onTap: () => close(
                    () => widget.onPickAttachment(
                      MessageAttachmentPickSource.documentScan,
                    ),
                  ),
                ),
                WebTuiSheetActionTile(
                  icon: WebTuiIcons.qrScan,
                  title: tr('Quét QR', 'Scan QR'),
                  subtitle: tr(
                    'Chèn nội dung mã QR vào tin nhắn',
                    'Insert QR code content into the message',
                  ),
                  onTap: () => close(widget.onScanQrCode),
                ),
                WebTuiSheetActionTile(
                  icon: WebTuiIcons.gallery,
                  title: tr('Thư viện ảnh', 'Photo library'),
                  subtitle: tr(
                    'Chọn ảnh sẵn có trong máy',
                    'Choose an existing photo from your device',
                  ),
                  onTap: () => close(
                    () => widget.onPickAttachment(
                      MessageAttachmentPickSource.gallery,
                    ),
                  ),
                ),
                WebTuiSheetActionTile(
                  icon: WebTuiIcons.video,
                  title: 'Video',
                  subtitle: tr(
                    'Video lớn sẽ được tải tiếp tục theo từng phần',
                    'Large videos upload in resumable parts',
                  ),
                  onTap: () => close(
                    () => widget.onPickAttachment(
                      MessageAttachmentPickSource.video,
                    ),
                  ),
                ),
                WebTuiSheetActionTile(
                  icon: WebTuiIcons.mic,
                  title: tr('Ghi âm voice', 'Record voice message'),
                  subtitle: tr(
                    'Thu âm một đoạn thoại rồi gửi vào cuộc trò chuyện',
                    'Record a voice clip and send it to the chat',
                  ),
                  onTap: () => close(_startVoiceRecording),
                ),
                WebTuiSheetActionTile(
                  icon: WebTuiIcons.emoji,
                  title: tr('Biểu tượng cảm xúc', 'Emoji'),
                  subtitle: tr(
                    'Mở bảng emoji để chèn vào tin nhắn',
                    'Open the emoji picker to add to your message',
                  ),
                  onTap: () => close(_toggleEmojiTray),
                ),
                WebTuiSheetActionTile(
                  icon: WebTuiIcons.attach,
                  title: tr('Tệp', 'Files'),
                  subtitle: tr(
                    'Gửi PDF, Office, ZIP, âm thanh hoặc video',
                    'Send PDF, Office, ZIP, audio or video files',
                  ),
                  onTap: () => close(
                    () => widget.onPickAttachment(
                      MessageAttachmentPickSource.file,
                    ),
                  ),
                ),
                if (widget.allowLocation)
                  WebTuiSheetActionTile(
                    key: const Key('chat_composer_location'),
                    icon: WebTuiIcons.location,
                    title: tr('Vị trí', 'Location'),
                    subtitle: tr(
                      'Gửi vị trí hiện tại của bạn (chỉ khi bạn bấm gửi)',
                      'Send your current location (only when you tap send)',
                    ),
                    onTap: () => close(_openLocationShare),
                  ),
                WebTuiSheetActionTile(
                  icon: WebTuiIcons.bellOff,
                  title: _silent
                      ? tr('Bật lại thông báo', 'Turn notifications back on')
                      : tr('Gửi không thông báo', 'Send silently'),
                  subtitle: tr(
                    'Người nhận không bị báo khi có tin này',
                    "Recipients won't be notified of this message",
                  ),
                  onTap: () => close(() => setState(() => _silent = !_silent)),
                ),
                WebTuiSheetActionTile(
                  icon: WebTuiIcons.scheduleSend,
                  title: tr('Hẹn giờ gửi', 'Schedule send'),
                  subtitle: tr(
                    'Chọn thời điểm gửi tin đang soạn',
                    "Pick when to send the message you're writing",
                  ),
                  onTap: () => close(widget.onSchedule),
                ),
                // Bình chọn chỉ có ở nhóm / kênh, không có ở chat 1-1 (kể cả chat bot).
                if (widget.allowPolls)
                  WebTuiSheetActionTile(
                    key: const Key('chat_composer_create_poll'),
                    icon: WebTuiIcons.poll,
                    title: tr('Tạo bình chọn', 'Create poll'),
                    subtitle: tr(
                      'Lấy ý kiến của các thành viên trong phòng',
                      'Get opinions from room members',
                    ),
                    onTap: () => close(widget.onCreatePoll),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openStickerPicker() async {
    setState(() => _showEmojiTray = false);
    widget.focusNode.unfocus();
    final sticker = await showStickerPickerSheet(context);
    if (sticker != null) widget.onSendSticker?.call(sticker);
  }

  Future<void> _openLocationShare() async {
    setState(() => _showEmojiTray = false);
    widget.focusNode.unfocus();
    final location = await showLocationShareSheet(context);
    if (location != null) widget.onSendLocation?.call(location);
  }

  void _toggleEmojiTray() {
    setState(() => _showEmojiTray = !_showEmojiTray);
    widget.focusNode.requestFocus();
  }

  void _focusInput() {
    if (_showEmojiTray) {
      setState(() => _showEmojiTray = false);
    }
    widget.focusNode.requestFocus();
  }

  void _send() {
    setState(() => _showEmojiTray = false);
    widget.onSend(_silent);
    if (_silent) setState(() => _silent = false);
    widget.focusNode.requestFocus();
  }

  void _startVoiceRecording() {
    setState(() => _showEmojiTray = false);
    widget.focusNode.unfocus();
    widget.onStartVoiceRecording();
  }

  void _startVoiceTicker() {
    _voiceTicker?.cancel();
    _updateVoiceElapsed();
    _voiceTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        _updateVoiceElapsed();
      }
    });
  }

  void _stopVoiceTicker() {
    _voiceTicker?.cancel();
    _voiceTicker = null;
    if (mounted) {
      setState(() => _voiceElapsed = Duration.zero);
    }
  }

  void _updateVoiceElapsed() {
    final startedAt = widget.voiceRecordingStartedAt;
    if (startedAt == null) {
      return;
    }
    setState(() => _voiceElapsed = DateTime.now().difference(startedAt));
  }

  void _insertEmoji(String emoji) {
    final selection = widget.controller.selection;
    final start = selection.isValid
        ? selection.start
        : widget.controller.text.length;
    final end = selection.isValid
        ? selection.end
        : widget.controller.text.length;
    final controller = widget.controller;
    final onChanged = widget.onChanged;
    if (emoji.isNotEmpty) {
      final updated = controller.text.replaceRange(start, end, emoji);
      controller.value = TextEditingValue(
        text: updated,
        selection: TextSelection.collapsed(offset: start + emoji.length),
      );
      onChanged(updated);
      widget.focusNode.requestFocus();
      return;
    }
    final updated = controller.text.replaceRange(start, end, '🙂');
    controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + 2),
    );
    onChanged(updated);
  }
}

/// Nút biểu tượng của ô soạn: vùng bấm 44, có tooltip (đọc to cho trình đọc
/// màn hình).
class _ComposerIconButton extends StatelessWidget {
  const _ComposerIconButton({
    required this.tooltip,
    required this.onPressed,
    required this.icon,
    required this.color,
    this.busy = false,
    super.key,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final IconData icon;
  final Color color;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 44,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        color: color,
        icon: busy
            ? SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: color),
              )
            : Icon(icon, size: 26),
      ),
    );
  }
}

class _PermissionRationaleTile extends StatelessWidget {
  const _PermissionRationaleTile();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        WebTuiSpacing.sm,
        0,
        WebTuiSpacing.sm,
        WebTuiSpacing.sm,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: WebTuiColors.primarySoft,
          borderRadius: BorderRadius.circular(WebTuiRadii.md),
        ),
        child: Padding(
          padding: const EdgeInsets.all(WebTuiSpacing.md),
          child: Row(
            children: [
              Icon(WebTuiIcons.lock, size: 20, color: WebTuiColors.primary),
              const SizedBox(width: WebTuiSpacing.sm),
              Expanded(
                child: Text(
                  tr(
                    'Ứng dụng chỉ dùng camera/ảnh để gửi file vào cuộc trò chuyện. Có thể cấp lại quyền trong Settings nếu đã từ chối.',
                    'The app only uses the camera and photos to send files to the conversation. You can grant permission again in Settings if you declined.',
                  ),
                  style: WebTuiTypography.bodySmall.copyWith(
                    color: WebTuiColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VoiceRecordingBar extends StatelessWidget {
  const _VoiceRecordingBar({
    required this.elapsed,
    required this.onCancel,
    required this.onStop,
  });

  final Duration elapsed;
  final VoidCallback onCancel;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: WebTuiColors.danger.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(WebTuiRadii.lg),
        border: Border.all(color: WebTuiColors.danger.withValues(alpha: 0.22)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: WebTuiSpacing.sm,
          vertical: WebTuiSpacing.xs,
        ),
        child: Row(
          children: [
            Icon(CupertinoIcons.mic_fill, size: 18, color: WebTuiColors.danger),
            const SizedBox(width: WebTuiSpacing.sm),
            Expanded(
              child: Text(
                tr(
                  'Đang ghi âm ${_formatVoiceDuration(elapsed)}',
                  'Recording ${_formatVoiceDuration(elapsed)}',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WebTuiTypography.labelSmall.copyWith(
                  color: WebTuiColors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              tooltip: tr('Hủy ghi âm', 'Cancel recording'),
              onPressed: onCancel,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
            FilledButton.icon(
              onPressed: onStop,
              icon: const Icon(Icons.stop_rounded, size: 18),
              label: Text(tr('Dừng', 'Stop')),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttachmentQueuePreview extends StatelessWidget {
  const _AttachmentQueuePreview({
    required this.attachments,
    required this.onRetry,
    required this.onRemove,
  });

  final List<MessageAttachmentUploadItem> attachments;
  final ValueChanged<String> onRetry;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    final images = attachments.map(_pendingImage).nonNulls.toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: WebTuiSpacing.sm),
      child: SizedBox(
        height: 74,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: attachments.length,
          separatorBuilder: (_, _) => const SizedBox(width: WebTuiSpacing.sm),
          itemBuilder: (context, index) {
            final item = attachments[index];
            final name = item.uploadedFile?.name ?? item.picked?.fileName ?? '';
            final size = item.uploadedFile?.byteSize ?? item.picked?.byteSize;
            final failed = item.status == MessageAttachmentUploadStatus.failed;
            final uploading =
                item.status == MessageAttachmentUploadStatus.uploading;
            final status = [
              if (size != null) messageFileSizeText(size),
              item.compressing
                  ? tr('Đang nén…', 'Compressing…')
                  : _attachmentUploadLabel(item.status),
            ].join(' · ');
            final summary = Row(
              children: [
                _PendingAttachmentPreview(item: item, failed: failed),
                const SizedBox(width: WebTuiSpacing.sm),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty ? 'Attachment' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WebTuiTypography.labelSmall.copyWith(
                          color: WebTuiColors.textPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WebTuiTypography.labelSmall.copyWith(
                          color: failed
                              ? WebTuiColors.danger
                              : WebTuiColors.textMuted,
                        ),
                      ),
                      if (uploading)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: LinearProgressIndicator(
                            value: item.progress <= 0 ? null : item.progress,
                            minHeight: 3,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
            final image = _pendingImage(item);
            return Container(
              width: 220,
              padding: const EdgeInsets.all(WebTuiSpacing.sm),
              decoration: BoxDecoration(
                color: WebTuiColors.backgroundMuted,
                borderRadius: BorderRadius.circular(WebTuiRadii.lg),
                border: Border.all(
                  color: failed
                      ? WebTuiColors.danger.withValues(alpha: 0.45)
                      : WebTuiColors.border,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: image == null
                        ? summary
                        : _PendingImageButton(
                            label:
                                '${tr('Xem ảnh', 'View photo')} $name, $status',
                            onTap: () => openMessageImageGallery(
                              context,
                              attachments: images,
                              initialIndex: images.indexWhere(
                                (other) => other.id == image.id,
                              ),
                              title: tr('Ảnh chờ gửi', 'Photos to send'),
                              canSave: false,
                            ),
                            child: summary,
                          ),
                  ),
                  if (failed)
                    IconButton(
                      tooltip: tr('Thử lại', 'Try again'),
                      onPressed: () => onRetry(item.clientAttachmentId),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                    )
                  else
                    IconButton(
                      tooltip: tr('Gỡ', 'Remove'),
                      onPressed: () => onRemove(item.clientAttachmentId),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Ảnh chờ gửi, dựng thành tệp của tin để màn xem ảnh mở thẳng bản trên máy.
/// Tệp khác, hoặc ảnh không còn đường dẫn trên máy: null.
MessageAttachment? _pendingImage(MessageAttachmentUploadItem item) {
  final picked = item.picked;
  if (picked == null || picked.path.trim().isEmpty) return null;
  final id = 'local-${item.clientAttachmentId}';
  final now = DateTime.now();
  final attachment = MessageAttachment(
    id: id,
    workspaceId: '',
    messageId: '',
    fileId: id,
    createdAt: now,
    file: UploadedMessageFile(
      id: id,
      name: picked.fileName,
      mimeType: picked.mimeType,
      byteSize: picked.byteSize,
      downloadPath: '',
      createdAt: now,
      status: 'local-preview',
      localPath: picked.path,
    ),
  );
  return picked.kind == MessageAttachmentKind.image && attachment.isImage
      ? attachment
      : null;
}

/// Phần ảnh + tên của ô ảnh chờ gửi: chạm để xem lớn. Nút gỡ / thử lại nằm ngoài.
class _PendingImageButton extends StatelessWidget {
  const _PendingImageButton({
    required this.label,
    required this.onTap,
    required this.child,
  });

  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(WebTuiRadii.md),
          onTap: onTap,
          child: child,
        ),
      ),
    );
  }
}

class _PendingAttachmentPreview extends StatelessWidget {
  const _PendingAttachmentPreview({required this.item, required this.failed});

  final MessageAttachmentUploadItem item;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final picked = item.picked;
    if (picked?.kind == MessageAttachmentKind.image &&
        picked!.path.trim().isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(WebTuiRadii.md),
        child: Image.file(
          File(picked.path),
          width: 54,
          height: 54,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallback(),
        ),
      );
    }
    return _fallback();
  }

  Widget _fallback() {
    final file = item.uploadedFile;
    final kind =
        item.picked?.kind ??
        item.attachment?.kind ??
        MessageAttachmentKind.file;
    if (kind == MessageAttachmentKind.file) {
      return FileTypePage(
        name: file?.name ?? item.picked?.fileName ?? '',
        mimeType: file?.mimeType ?? item.picked?.mimeType ?? '',
        width: 36,
      );
    }
    return SizedBox.square(
      dimension: 44,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: failed
              ? WebTuiColors.danger.withValues(alpha: 0.1)
              : WebTuiColors.primarySoft,
          borderRadius: BorderRadius.circular(WebTuiRadii.md),
        ),
        child: Icon(
          _attachmentUploadIcon(item),
          color: failed ? WebTuiColors.danger : WebTuiColors.primary,
        ),
      ),
    );
  }
}

class _EmojiTray extends StatelessWidget {
  const _EmojiTray({required this.onSelected});

  final ValueChanged<String> onSelected;

  static const _emojis = [
    '\u{1F600}',
    '\u{1F602}',
    '\u{1F60D}',
    '\u{1F44D}',
    '\u{2764}\u{FE0F}',
    '\u{1F64F}',
    '\u{1F389}',
    '\u{1F525}',
    '\u{1F44F}',
    '\u{1F914}',
    '\u{1F622}',
    '\u{1F60E}',
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
        itemCount: _emojis.length,
        separatorBuilder: (_, _) => const SizedBox(width: WebTuiSpacing.xs),
        itemBuilder: (context, index) {
          final emoji = _emojis[index];
          return Material(
            color: WebTuiColors.surfaceElevated,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => onSelected(emoji),
              child: SizedBox.square(
                dimension: 38,
                child: Center(
                  child: Text(emoji, style: const TextStyle(fontSize: 20)),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ComposerContextBanner extends StatelessWidget {
  const _ComposerContextBanner({
    required this.label,
    required this.preview,
    required this.onCancel,
  });

  final String label;
  final String preview;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: WebTuiSpacing.sm),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: WebTuiColors.primarySoft,
          borderRadius: BorderRadius.circular(WebTuiRadii.md),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: WebTuiSpacing.md,
            vertical: WebTuiSpacing.sm,
          ),
          child: Row(
            children: [
              Icon(Icons.reply_rounded, size: 18, color: WebTuiColors.primary),
              const SizedBox(width: WebTuiSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: WebTuiTypography.labelSmall.copyWith(
                        color: WebTuiColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WebTuiTypography.bodySmall.copyWith(
                        color: WebTuiColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('Hủy', 'Cancel'),
                onPressed: onCancel,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _createMessageReminder(
  BuildContext context, {
  required String workspaceId,
  required String channelId,
  required ChatMessage message,
}) async {
  try {
    await ProviderScope.containerOf(context)
        .read(conversationRemoteDataSourceProvider)
        .createMessageReminder(
          workspaceId: workspaceId,
          channelId: channelId,
          messageId: message.id,
          remindAt: DateTime.now().add(const Duration(hours: 1)),
          note: _displayMessageBody(message),
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Sẽ nhắc lại tin nhắn sau 1 giờ.',
              "You'll be reminded about this message in 1 hour.",
            ),
          ),
        ),
      );
    }
  } on Object catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingErrorMessage(error))));
    }
  }
}

Future<void> _showMessageActions(
  BuildContext context, {
  required Offset? anchor,
  required String workspaceId,
  required String currentChannelId,
  required ChatMessage message,
  required ValueChanged<ChatMessage> onReply,
  required ValueChanged<ChatMessage> onReplyPrivately,
  required bool isSenderBlocked,
  required bool sharedContentBlocked,
  required ValueChanged<ChatMessage> onReportMessage,
  required ValueChanged<ChatMessage> onReportUser,
  required ValueChanged<ChatMessage> onToggleBlockUser,
  required ValueChanged<ChatMessage> onConvertToTask,
  required ValueChanged<ChatMessage> onEdit,
  required ValueChanged<ChatMessage> onDelete,
  required void Function(ChatMessage message, String emoji) onReact,
  required ValueChanged<ChatMessage> onPin,
  required ValueChanged<ChatMessage> onThread,
  required void Function(ChatMessage message, String targetChannelId) onForward,
  ValueChanged<ChatMessage>? onHide,
  ValueChanged<ChatMessage>? onSelect,
  bool postingRestricted = false,
}) {
  if (message.isSecret) {
    return Future.value();
  }
  if (message.isDeleted) {
    // Tin đã thu hồi: chỉ còn xoá ở phía mình / chọn nhiều.
    final limited = [
      if (onSelect != null && isSelectableMessage(message))
        _selectAction(message, onSelect),
      if (onHide != null) _hideAction(message, onHide),
    ];
    if (limited.isEmpty) return Future.value();
    return showMessageActionOverlay(
      context,
      anchor: anchor,
      isMine: message.isMine,
      previewText: tr('Tin nhắn đã thu hồi', 'Message unsent'),
      actions: limited,
    );
  }
  final actions = _MessageQuickActions(
    hostContext: context,
    workspaceId: workspaceId,
    currentChannelId: currentChannelId,
    message: message,
    onReply: onReply,
    onReplyPrivately: onReplyPrivately,
    isSenderBlocked: isSenderBlocked,
    sharedContentBlocked: sharedContentBlocked,
    postingRestricted: postingRestricted,
    onReportMessage: onReportMessage,
    onReportUser: onReportUser,
    onToggleBlockUser: onToggleBlockUser,
    onConvertToTask: onConvertToTask,
    onEdit: onEdit,
    onDelete: onDelete,
    onReact: onReact,
    onPin: onPin,
    onThread: onThread,
    onForward: onForward,
    onHide: onHide,
    onSelect: onSelect,
  );
  final body = messagePreviewText(_displayMessageBody(message)).trim();
  return showMessageActionOverlay(
    context,
    anchor: anchor,
    isMine: message.isMine,
    previewText: body.isNotEmpty ? body : _messageCopyText(message),
    actions: actions.items(),
    selectedReactions: actions.selectedReactions,
    onReact: sharedContentBlocked ? null : (emoji) => onReact(message, emoji),
    onMoreReactions: sharedContentBlocked
        ? null
        : () => unawaited(actions.showReactionPicker()),
  );
}

/// Các thao tác khi nhấn giữ tin nhắn (lưới kiểu Zalo, xem `showMessageActionOverlay`).
/// Mọi thao tác chạy sau khi lớp thao tác đóng, trên [hostContext] của phòng chat.
class _MessageQuickActions {
  const _MessageQuickActions({
    required this.hostContext,
    required this.workspaceId,
    required this.currentChannelId,
    required this.message,
    required this.onReply,
    required this.onReplyPrivately,
    required this.isSenderBlocked,
    required this.sharedContentBlocked,
    required this.onReportMessage,
    required this.onReportUser,
    required this.onToggleBlockUser,
    required this.onConvertToTask,
    required this.onEdit,
    required this.onDelete,
    required this.onReact,
    required this.onPin,
    required this.onThread,
    required this.onForward,
    this.onHide,
    this.onSelect,
    this.postingRestricted = false,
  });

  /// Không được nhắn trong nhóm: ẩn Trả lời và Sửa.
  final bool postingRestricted;
  final ValueChanged<ChatMessage>? onHide;
  final ValueChanged<ChatMessage>? onSelect;
  final BuildContext hostContext;
  final String workspaceId;
  final String currentChannelId;
  final ChatMessage message;
  final ValueChanged<ChatMessage> onReply;
  final ValueChanged<ChatMessage> onReplyPrivately;
  final bool isSenderBlocked;
  final bool sharedContentBlocked;
  final ValueChanged<ChatMessage> onReportMessage;
  final ValueChanged<ChatMessage> onReportUser;
  final ValueChanged<ChatMessage> onToggleBlockUser;
  final ValueChanged<ChatMessage> onConvertToTask;
  final ValueChanged<ChatMessage> onEdit;
  final ValueChanged<ChatMessage> onDelete;
  final void Function(ChatMessage message, String emoji) onReact;
  final ValueChanged<ChatMessage> onPin;
  final ValueChanged<ChatMessage> onThread;
  final void Function(ChatMessage message, String targetChannelId) onForward;

  Set<String> get selectedReactions => message.reactions
      .where((reaction) => reaction.reactedByMe)
      .map((reaction) => reaction.emoji)
      .toSet();

  /// Thứ tự như Zalo: thao tác hay dùng trước, chặn / báo cáo / thu hồi ở cuối.
  List<MessageActionItem> items() {
    final hasSender = !message.isMine && message.senderId?.isNotEmpty == true;
    final media = message.attachments
        .where(isGallerySaveable)
        .toList(growable: false);
    final hasVideo = media.any((attachment) => attachment.isVideo);
    return [
      if (!postingRestricted)
        MessageActionItem(
          id: 'reply',
          label: tr('Trả lời', 'Reply'),
          icon: WebTuiIcons.reply,
          color: workAppViolet,
          onSelected: () => onReply(message),
        ),
      if (!sharedContentBlocked)
        MessageActionItem(
          id: 'forward',
          label: tr('Chuyển tiếp', 'Forward'),
          icon: WebTuiIcons.forwardMessage,
          color: workAppBlue,
          onSelected: () => unawaited(_showForwardDialog()),
        ),
      // Nhãn dán không có chữ để sao chép.
      if (message.sticker?.definition == null)
        MessageActionItem(
          id: 'copy',
          label: tr('Sao chép', 'Copy'),
          icon: WebTuiIcons.copy,
          color: workAppBlue,
          onSelected: () =>
              unawaited(_copyMessageToClipboard(hostContext, message)),
        ),
      if (!sharedContentBlocked && media.isNotEmpty)
        MessageActionItem(
          id: 'save-media',
          label: hasVideo && media.length == 1
              ? tr('Lưu video', 'Save video')
              : tr('Lưu ảnh', 'Save photo'),
          icon: WebTuiIcons.download,
          color: workAppGreen,
          onSelected: () => unawaited(
            saveMessageAttachmentsToGallery(
              hostContext,
              attachments: media,
              apiBaseUri: WebTuiAvatarNetworkScope.maybeOf(
                hostContext,
              )?.apiBaseUri,
            ),
          ),
        ),
      if (!sharedContentBlocked)
        MessageActionItem(
          id: 'pin',
          label: message.isPinned ? tr('Bỏ ghim', 'Unpin') : tr('Ghim', 'Pin'),
          icon: message.isPinned ? WebTuiIcons.pinFilled : WebTuiIcons.pin,
          color: workAppOrange,
          onSelected: () => onPin(message),
        ),
      MessageActionItem(
        id: 'remind',
        label: tr('Nhắc sau 1 giờ', 'Remind in 1 hour'),
        icon: WebTuiIcons.reminder,
        color: workAppRed,
        onSelected: () => unawaited(
          _createMessageReminder(
            hostContext,
            workspaceId: workspaceId,
            channelId: currentChannelId,
            message: message,
          ),
        ),
      ),
      if (!sharedContentBlocked)
        MessageActionItem(
          id: 'task',
          label: tr('Tạo task', 'Create task'),
          icon: WebTuiIcons.tasks,
          color: workAppGreen,
          onSelected: () => onConvertToTask(message),
        ),
      // My Note: ẩn khi cờ tắt, tin bí mật / đã xoá / chưa gửi xong.
      if (canSaveMessageToMyNoteIn(hostContext, message))
        MessageActionItem(
          id: 'my-note',
          label: tr('Lưu My Note', 'Save to My Note'),
          icon: WebTuiIcons.note,
          color: workAppViolet,
          onSelected: () => unawaited(
            saveMessageToMyNote(
              hostContext,
              workspaceId: workspaceId,
              channelId: currentChannelId,
              message: message,
            ),
          ),
        ),
      if (_canShowReceipts(message))
        MessageActionItem(
          id: 'receipts',
          label: tr('Ai đã xem', 'Seen by'),
          icon: WebTuiIcons.seen,
          color: workAppTeal,
          onSelected: () => unawaited(_openReceipts(hostContext, message)),
        ),
      MessageActionItem(
        id: 'thread',
        label: 'Thread',
        icon: WebTuiIcons.thread,
        color: workAppTeal,
        onSelected: () => onThread(message),
      ),
      if (!sharedContentBlocked && hasSender)
        MessageActionItem(
          id: 'reply-private',
          label: tr('Trả lời riêng', 'Reply privately'),
          icon: WebTuiIcons.lock,
          color: workAppGray,
          onSelected: () => onReplyPrivately(message),
        ),
      if (onSelect != null && isSelectableMessage(message))
        _selectAction(message, onSelect!),
      // Tin nhãn dán / vị trí: máy chủ không cho sửa chữ.
      if (message.isMine && !sharedContentBlocked && !postingRestricted)
        if (!message.hasStickerOrLocation)
          MessageActionItem(
            id: 'edit',
            label: tr('Sửa', 'Edit'),
            icon: WebTuiIcons.edit,
            color: workAppBlue,
            onSelected: () => onEdit(message),
          ),
      if (onHide != null) _hideAction(message, onHide!),
      if (message.isMine)
        MessageActionItem(
          id: 'unsend',
          label: tr('Thu hồi', 'Unsend'),
          icon: WebTuiIcons.delete,
          color: WebTuiColors.danger,
          onSelected: () => onDelete(message),
        ),
      if (shouldOfferMessageReport(message))
        MessageActionItem(
          id: 'report-message',
          label: tr('Báo cáo tin nhắn', 'Report message'),
          icon: WebTuiIcons.report,
          color: WebTuiColors.danger,
          onSelected: () => onReportMessage(message),
        ),
      if (hasSender) ...[
        MessageActionItem(
          id: 'report-user',
          label: tr('Báo cáo người gửi', 'Report sender'),
          icon: WebTuiIcons.reportUser,
          color: WebTuiColors.danger,
          onSelected: () => onReportUser(message),
        ),
        MessageActionItem(
          id: 'block',
          label: isSenderBlocked
              ? tr('Bỏ chặn', 'Unblock')
              : tr('Chặn người dùng', 'Block user'),
          icon: isSenderBlocked ? WebTuiIcons.addFriend : WebTuiIcons.block,
          color: isSenderBlocked ? workAppGray : WebTuiColors.danger,
          onSelected: () => onToggleBlockUser(message),
        ),
      ],
    ];
  }

  Future<void> showReactionPicker() async {
    final context = hostContext;
    if (!context.mounted) return;
    final emoji = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: WebTuiColors.surface,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              WebTuiSpacing.lg,
              WebTuiSpacing.sm,
              WebTuiSpacing.lg,
              WebTuiSpacing.lg,
            ),
            child: _ReactionPicker(
              selectedEmojis: selectedReactions,
              onSelected: (emoji) => Navigator.of(context).pop(emoji),
            ),
          ),
        );
      },
    );
    if (emoji != null && emoji.trim().isNotEmpty) {
      onReact(message, emoji);
    }
  }

  Future<void> _showForwardDialog() async {
    final context = hostContext;
    if (!context.mounted) return;
    final targetChannelId = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: WebTuiColors.surface,
      builder: (context) {
        return _ForwardChannelPicker(
          workspaceId: workspaceId,
          currentChannelId: currentChannelId,
        );
      },
    );
    final normalized = targetChannelId?.trim();
    if (normalized != null && normalized.isNotEmpty) {
      onForward(message, normalized);
    }
  }
}

/// Tin mình gửi đã lên máy chủ (không chờ gửi, không bị thu hồi, không bí mật):
/// xem được ai đã xem / đã nhận. Máy chủ vẫn kiểm lại quyền.
bool _canShowReceipts(ChatMessage message) =>
    message.isMine &&
    !message.isSystem &&
    !message.isDeleted &&
    !message.isSecret &&
    !const {
      'uploading',
      'queued',
      'sending',
      'failed',
    }.contains(message.deliveryStatus);

Future<void> _openReceipts(BuildContext context, ChatMessage message) {
  if (!context.mounted) return Future.value();
  final container = ProviderScope.containerOf(context, listen: false);
  return showMessageReceiptsSheet(
    context,
    repository: container.read(messageReceiptsRepositoryProvider),
    workspaceId: message.workspaceId,
    channelId: message.channelId,
    messageId: message.id,
    sentAt: message.createdAt,
  );
}

MessageActionItem _selectAction(
  ChatMessage message,
  ValueChanged<ChatMessage> onSelect,
) => MessageActionItem(
  id: 'select',
  label: tr('Chọn nhiều', 'Select'),
  icon: WebTuiIcons.selected,
  color: workAppBlue,
  onSelected: () => onSelect(message),
);

MessageActionItem _hideAction(
  ChatMessage message,
  ValueChanged<ChatMessage> onHide,
) => MessageActionItem(
  id: 'hide',
  label: tr('Xoá ở phía tôi', 'Delete for me'),
  icon: WebTuiIcons.hidePreview,
  color: WebTuiColors.danger,
  onSelected: () => onHide(message),
);

Future<void> _copyMessageToClipboard(
  BuildContext context,
  ChatMessage message,
) async {
  final text = _messageCopyText(message);
  if (text.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Tin nhắn này không có nội dung để copy.',
            'This message has no content to copy.',
          ),
        ),
      ),
    );
    return;
  }
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) {
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(tr('Đã copy tin nhắn.', 'Message copied.'))),
  );
}

String _messageCopyText(ChatMessage message) {
  if (message.isDeleted) {
    return '';
  }
  final lines = <String>[];
  final body = _displayMessageBody(message).trim();
  if (body.isNotEmpty) {
    lines.add(body);
  }
  lines.addAll(
    message.attachments
        .map((attachment) => attachment.file.name.trim())
        .where((name) => name.isNotEmpty),
  );
  return lines.join('\n');
}

class _ReactionPicker extends StatelessWidget {
  const _ReactionPicker({
    required this.selectedEmojis,
    required this.onSelected,
  });

  final Set<String> selectedEmojis;
  final ValueChanged<String> onSelected;

  static const _emojis = [
    '\u{1F44D}',
    '\u{2764}\u{FE0F}',
    '\u{1F602}',
    '\u{1F525}',
    '\u{1F389}',
    '\u{1F44F}',
    '\u{1F60D}',
    '\u{1F914}',
    '\u{1F622}',
    '\u{1F64F}',
    '\u{1F4AF}',
    '\u{1F680}',
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Chọn reaction', 'Choose a reaction'),
          style: WebTuiTypography.titleMedium.copyWith(
            color: WebTuiColors.textPrimary,
          ),
        ),
        const SizedBox(height: WebTuiSpacing.md),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 6,
            mainAxisSpacing: WebTuiSpacing.sm,
            crossAxisSpacing: WebTuiSpacing.sm,
          ),
          itemCount: _emojis.length,
          itemBuilder: (context, index) {
            final emoji = _emojis[index];
            final selected = selectedEmojis.contains(emoji);
            return Material(
              color: selected ? WebTuiColors.primarySoft : WebTuiColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(WebTuiRadii.md),
                side: BorderSide(
                  color: selected ? WebTuiColors.primary : WebTuiColors.border,
                ),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(WebTuiRadii.md),
                onTap: () => onSelected(emoji),
                child: Center(
                  child: Text(emoji, style: const TextStyle(fontSize: 24)),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _ForwardChannelPicker extends ConsumerWidget {
  const _ForwardChannelPicker({
    required this.workspaceId,
    required this.currentChannelId,
  });

  final String workspaceId;
  final String currentChannelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncChannels = ref.watch(_forwardChannelsProvider(workspaceId));
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          WebTuiSpacing.lg,
          WebTuiSpacing.sm,
          WebTuiSpacing.lg,
          WebTuiSpacing.lg,
        ),
        child: asyncChannels.when(
          loading: () => SizedBox(
            height: 180,
            child: WebTuiLoadingState(
              message: tr('Đang tải nhóm...', 'Loading groups...'),
            ),
          ),
          error: (_, _) => SizedBox(
            height: 180,
            child: WebTuiErrorState(
              title: tr('Không tải được nhóm', "Couldn't load groups"),
              message: tr(
                'Thử mở lại bảng chuyển tiếp sau vài giây.',
                'Try reopening the forward sheet in a few seconds.',
              ),
              onRetry: () =>
                  ref.invalidate(_forwardChannelsProvider(workspaceId)),
            ),
          ),
          data: (channels) {
            final targets = channels
                .where(
                  (channel) =>
                      channel.channelId != currentChannelId &&
                      channel.isMember &&
                      channel.canPost &&
                      !channel.privateSessionMode,
                )
                .toList(growable: false);
            if (targets.isEmpty) {
              return SizedBox(
                height: 180,
                child: WebTuiEmptyState(
                  title: tr(
                    'Chưa có nhóm để chuyển tiếp',
                    'No groups to forward to',
                  ),
                  message: tr(
                    'Bạn cần là thành viên của nhóm khác trước.',
                    'You need to be a member of another group first.',
                  ),
                  icon: Icons.shortcut_rounded,
                ),
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Chuyển tiếp đến', 'Forward to'),
                  style: WebTuiTypography.titleMedium.copyWith(
                    color: WebTuiColors.textPrimary,
                  ),
                ),
                const SizedBox(height: WebTuiSpacing.md),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: targets.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: WebTuiSpacing.xs),
                    itemBuilder: (context, index) {
                      final channel = targets[index];
                      return ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(WebTuiRadii.md),
                        ),
                        leading: WebTuiAvatar(
                          label: channel.avatarLabel ?? channel.title,
                          imageUrl: channel.avatarUrl,
                          gender: channel.kind == ConversationKind.direct
                              ? WebTuiAvatarGender.parse(channel.gender)
                              : null,
                          size: 34,
                        ),
                        title: Text(
                          channel.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          channel.preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () =>
                            Navigator.of(context).pop(channel.channelId),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.message,
    this.workspaceId,
    this.mentionNames = const {},
    required this.avatarLabel,
    required this.avatarUrl,
    this.avatarGender,
    required this.senderName,
    required this.showAvatar,
    required this.outgoing,
    required this.text,
    required this.timeLabel,
    required this.reactions,
    required this.onOpenLink,
    required this.onReact,
    required this.onRetryCall,
    this.onCardReply,
    this.avatarPublicImage = false,
    this.hasAvatarColumn = true,
    this.statusLine,
    this.mediaTimeLabel,
    this.onAvatarTap,
  });

  final ChatMessage message;

  /// Workspace để tải ảnh xem trước liên kết (`null` = không hiện thẻ).
  final String? workspaceId;

  /// Tên hiển thị của người được nhắc trong tin (mã → tên) để tô "@Tên".
  final Map<String, String> mentionNames;
  final String avatarLabel;
  final String? avatarUrl;

  /// Có giá trị = người gửi là người: chưa có ảnh thì vẽ hình người.
  final WebTuiAvatarGender? avatarGender;

  /// Logo tổ chức của chat bot: ảnh công khai.
  final bool avatarPublicImage;

  /// Tên người gửi in phía trên tin đầu của cụm tin cùng người (nhóm và nhắn riêng).
  final String? senderName;
  final bool showAvatar;
  final bool outgoing;
  final String text;
  final String timeLabel;
  final List<String> reactions;
  final ValueChanged<String> onOpenLink;
  final ValueChanged<String> onReact;
  final ValueChanged<CallMode> onRetryCall;
  final ValueChanged<String>? onCardReply;

  /// Chat 1-1 không có cột ảnh đại diện (tên phòng đã là người kia).
  final bool hasAvatarColumn;

  /// Nhóm: bấm ảnh người gửi để xem hồ sơ (`null`: ảnh chỉ để nhìn).
  final VoidCallback? onAvatarTap;

  /// Dòng "13:42 · Đã xem" dưới tin (null: không hiện).
  final Widget? statusLine;

  /// Giờ hiện trên ảnh / video của tin.
  final String? mediaTimeLabel;

  Widget _tappableAvatar(Widget avatar) {
    final onTap = onAvatarTap;
    if (onTap == null) return avatar;
    // Vùng bấm 44 quanh ảnh 30 (tràn ra ngoài cột, không đẩy bố cục).
    return Semantics(
      button: true,
      label: tr('Xem hồ sơ $avatarLabel', 'View $avatarLabel profile'),
      excludeSemantics: true,
      child: InkResponse(
        key: ValueKey('sender_avatar_${message.id}'),
        onTap: onTap,
        radius: 22,
        child: avatar,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final leading = <Widget>[
      if (hasAvatarColumn) ...[
        SizedBox.square(
          dimension: 30,
          child: showAvatar
              ? _tappableAvatar(
                  WebTuiAvatar(
                    label: avatarLabel,
                    imageUrl: avatarUrl,
                    gender: avatarGender,
                    allowPublicRequest: avatarPublicImage,
                    size: 30,
                  ),
                )
              : const SizedBox.shrink(),
        ),
        const SizedBox(width: WebTuiSpacing.sm),
      ],
    ];
    final showBody = text.trim().isNotEmpty || message.isDeleted;
    final voice = message.voice;
    if (_isCallHistoryMessage(message)) {
      final callCard = ChatCallHistoryCard(
        missed: _isMissedCallMessage(message),
        video: _callMessageMode(message) == CallMode.video,
        outgoing: outgoing,
        durationSeconds: message.callDurationSeconds,
        timeLabel: _timeLabel(message.createdAt),
        onRetry: () => onRetryCall(_callMessageMode(message)),
      );
      if (outgoing) return callCard;
      final incoming = senderName == null
          ? callCard
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SenderName(name: senderName!),
                callCard,
              ],
            );
      if (!hasAvatarColumn) return incoming;
      // Thẻ cuộc gọi đến có avatar như các tin khác của người đó, thẳng cột.
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ...leading,
          Expanded(child: incoming),
        ],
      );
    }
    final poll = _pollDefinition(message);
    if (poll != null) {
      final card = _PollMessageCard(
        message: message,
        poll: poll,
        onVote: (reaction) {
          final selected = message.reactions
              .where((item) => item.reactedByMe)
              .toList(growable: false);
          if (!poll.multiple &&
              !selected.any((item) => item.emoji == reaction)) {
            for (final previous in selected) {
              if (poll.options.any(
                (option) => option.reaction == previous.emoji,
              )) {
                onReact(previous.emoji);
              }
            }
          }
          onReact(reaction);
        },
      );
      if (outgoing) {
        return Align(alignment: Alignment.centerRight, child: card);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ...leading,
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (senderName != null) _SenderName(name: senderName!),
                card,
              ],
            ),
          ),
        ],
      );
    }
    final richCard = message.isDeleted ? null : message.card;
    if (richCard != null) {
      final card = MessageCardView(
        message: message,
        card: richCard,
        timeLabel: timeLabel,
        onReply: onCardReply,
      );
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ...leading,
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (senderName != null) _SenderName(name: senderName!),
                card,
                // Ảnh, tệp đính kèm tin có thẻ đứng dưới thẻ.
                if (message.attachments.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: WebTuiSpacing.xs),
                    child: _MessageAttachmentList(
                      attachments: message.attachments,
                      outgoing: false,
                      timeLabel: mediaTimeLabel,
                    ),
                  ),
                if (reactions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: WebTuiSpacing.xs),
                    child: Text(
                      reactions.join('  '),
                      style: WebTuiTypography.labelSmall.copyWith(
                        color: WebTuiColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }
    // Nhãn dán / vị trí: ảnh hoặc thẻ riêng, không bong bóng chữ. Gói / mã lạ
    // hoặc metadata hỏng thì rơi về bong bóng chữ `body` như tin thường.
    final sticker = message.sticker?.definition;
    final location = sticker == null ? message.location : null;
    final richBody = sticker != null
        ? StickerMessageView(sticker: sticker)
        : location != null
        ? LocationMessageCard(location: location, outgoing: outgoing)
        : null;
    final bubble = richBody != null
        ? Column(
            crossAxisAlignment: outgoing
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              richBody,
              if (reactions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: WebTuiSpacing.xs),
                  child: Text(
                    reactions.join('  '),
                    style: WebTuiTypography.labelSmall.copyWith(
                      color: WebTuiColors.textSecondary,
                    ),
                  ),
                ),
            ],
          )
        : showBody
        ? WebTuiMessageBubble(
            text: text,
            textSpan: message.isDeleted
                ? null
                : _messageTextSpan(
                    message,
                    outgoing,
                    onOpenLink,
                    mentionNames: mentionNames,
                  ),
            timeLabel: timeLabel,
            outgoing: outgoing,
            showFooter: false,
            reactions: reactions,
          )
        : null;
    final attachmentList = message.attachments.isEmpty
        ? null
        : _MessageAttachmentList(
            attachments: message.attachments,
            outgoing: outgoing,
            voice: voice,
            uploadProgress: outgoing ? message.uploadProgress : null,
            uploadStage: outgoing ? message.uploadStage : null,
            timeLabel: mediaTimeLabel,
          );
    final linkPreview = message.linkPreview;
    final previewWorkspaceId = workspaceId;
    // Ảnh / video đứng trên, chú thích là bong bóng chữ riêng ngay dưới; thẻ
    // xem trước liên kết dưới bong bóng chữ.
    final parts = <Widget>[
      ?attachmentList,
      // Tin chỉ có tệp / ảnh: không có bong bóng chữ để mang cảm xúc.
      if (attachmentList != null && bubble == null && reactions.isNotEmpty)
        WebTuiReactionChips(reactions: reactions),
      if (bubble != null)
        Padding(
          padding: EdgeInsets.only(
            top: attachmentList == null ? 0 : WebTuiSpacing.xs,
          ),
          child: bubble,
        ),
      if (bubble != null && linkPreview != null && previewWorkspaceId != null)
        Padding(
          padding: const EdgeInsets.only(top: WebTuiSpacing.xs),
          child: LinkPreviewCard(
            workspaceId: previewWorkspaceId,
            preview: linkPreview,
            outgoing: outgoing,
            onOpen: onOpenLink,
          ),
        ),
      ?statusLine,
    ];
    if (outgoing) {
      return Align(
        alignment: Alignment.centerRight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: parts,
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ...leading,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (senderName != null) _SenderName(name: senderName!),
              if (message.isStreaming && !message.isDeleted)
                StreamingMessageBubble(text: message.body, timeLabel: timeLabel)
              else
                ...parts,
            ],
          ),
        ),
      ],
    );
  }
}

class _SenderName extends StatelessWidget {
  const _SenderName({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        left: WebTuiSpacing.xs,
        bottom: WebTuiSpacing.xxs,
      ),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: WebTuiTypography.labelSmall.copyWith(
          color: WebTuiColors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Dòng nhỏ dưới tin: "13:42 · Đã xem" + biểu tượng hai dấu tích xanh.
class _MessageStatusLine extends StatelessWidget {
  const _MessageStatusLine({
    required this.timeLabel,
    required this.outgoing,
    required this.seen,
    required this.failed,
    this.statusLabel,
  });

  final String timeLabel;
  final bool outgoing;
  final String? statusLabel;
  final bool seen;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final text = statusLabel == null ? timeLabel : '$timeLabel · $statusLabel';
    return Padding(
      key: const Key('chat_message_status_line'),
      padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            style: WebTuiTypography.labelSmall.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: failed ? WebTuiColors.danger : WebTuiColors.textMuted,
            ),
          ),
          if (seen) ...[
            const SizedBox(width: 4),
            Icon(
              WebTuiIcons.seen,
              key: Key('chat_message_seen_icon'),
              size: 16,
              color: WebTuiColors.primary,
            ),
          ],
        ],
      ),
    );
  }
}

String _deliveryStatusLabel(ChatMessage message) {
  return switch (message.deliveryStatus) {
    'uploading' => tr('Đang tải tệp', 'Uploading file'),
    'queued' => tr('Đang chờ gửi', 'Waiting to send'),
    'sending' => tr('Đang gửi', 'Sending'),
    'failed' => tr('Chưa gửi được', "Couldn't send"),
    _ => tr('Đã gửi', 'Sent'),
  };
}

final class _PollDraft {
  const _PollDraft({
    required this.question,
    required this.options,
    required this.multiple,
    required this.anonymous,
  });

  final String question;
  final List<String> options;
  final bool multiple;
  final bool anonymous;
}

class _PollComposerDialog extends StatefulWidget {
  const _PollComposerDialog();

  @override
  State<_PollComposerDialog> createState() => _PollComposerDialogState();
}

class _PollComposerDialogState extends State<_PollComposerDialog> {
  final _questionController = TextEditingController();
  final _optionControllers = [TextEditingController(), TextEditingController()];
  bool _multiple = false;
  bool _anonymous = false;

  @override
  void dispose() {
    _questionController.dispose();
    for (final controller in _optionControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final options = _optionControllers
        .map((controller) => controller.text.trim())
        .where((option) => option.isNotEmpty)
        .toList(growable: false);
    final canSubmit =
        _questionController.text.trim().isNotEmpty && options.length >= 2;

    return WebTuiDialog(
      title: tr('Tạo bình chọn', 'Create poll'),
      message: tr(
        'Lấy ý kiến các thành viên trong nhóm.',
        'Get opinions from group members.',
      ),
      icon: WebTuiIcons.poll,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WebTuiDialogTextField(
            key: const Key('poll_question'),
            controller: _questionController,
            autofocus: true,
            maxLength: 500,
            showCounter: false,
            label: tr('Câu hỏi', 'Question'),
            hint: tr(
              'Ví dụ: Chọn lịch họp tuần này?',
              "Example: Pick this week's meeting time?",
            ),
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: WebTuiSpacing.md),
          for (var index = 0; index < _optionControllers.length; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: WebTuiSpacing.sm),
              child: WebTuiDialogTextField(
                key: Key('poll_option_$index'),
                controller: _optionControllers[index],
                maxLength: 200,
                showCounter: false,
                hint: tr('Lựa chọn ${index + 1}', 'Option ${index + 1}'),
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() {}),
                suffix: _optionControllers.length > 2
                    ? IconButton(
                        tooltip: tr('Xóa lựa chọn', 'Remove option'),
                        onPressed: () {
                          final removed = _optionControllers.removeAt(index);
                          removed.dispose();
                          setState(() {});
                        },
                        icon: const Icon(WebTuiIcons.close, size: 18),
                      )
                    : null,
              ),
            ),
          if (_optionControllers.length < 10)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(
                  () => _optionControllers.add(TextEditingController()),
                ),
                icon: const Icon(WebTuiIcons.add, size: 18),
                label: Text(tr('Thêm lựa chọn', 'Add option')),
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              tr('Cho phép chọn nhiều đáp án', 'Allow multiple answers'),
            ),
            value: _multiple,
            onChanged: (value) => setState(() => _multiple = value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Ẩn danh người bình chọn', 'Anonymous voting')),
            value: _anonymous,
            onChanged: (value) => setState(() => _anonymous = value),
          ),
        ],
      ),
      actions: [
        WebTuiDialogAction(
          label: tr('Hủy', 'Cancel'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        WebTuiDialogAction(
          key: const Key('poll_submit'),
          label: tr('Tạo bình chọn', 'Create poll'),
          primary: true,
          onPressed: canSubmit
              ? () => Navigator.of(context).pop(
                  _PollDraft(
                    question: _questionController.text.trim(),
                    options: options,
                    multiple: _multiple,
                    anonymous: _anonymous,
                  ),
                )
              : null,
        ),
      ],
    );
  }
}

final class _PollDefinition {
  const _PollDefinition({
    required this.question,
    required this.options,
    required this.multiple,
    this.anonymous = false,
    this.closesAt,
  });

  final String question;
  final List<_PollOption> options;
  final bool multiple;
  final bool anonymous;
  final DateTime? closesAt;
}

final class _PollOption {
  const _PollOption({
    required this.id,
    required this.label,
    required this.reaction,
  });

  final String id;
  final String label;
  final String reaction;
}

class _PollMessageCard extends StatelessWidget {
  const _PollMessageCard({
    required this.message,
    required this.poll,
    required this.onVote,
  });

  final ChatMessage message;
  final _PollDefinition poll;
  final ValueChanged<String> onVote;

  @override
  Widget build(BuildContext context) {
    final reactionByEmoji = {
      for (final reaction in message.reactions) reaction.emoji: reaction,
    };
    final totalVotes = poll.options.fold<int>(
      0,
      (total, option) => total + (reactionByEmoji[option.reaction]?.count ?? 0),
    );
    final closed =
        poll.closesAt != null &&
        !poll.closesAt!.isAfter(DateTime.now().toUtc());

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 330, minWidth: 250),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: message.isMine
              ? WebTuiColors.messageOutgoing
              : WebTuiColors.surface,
          borderRadius: BorderRadius.circular(WebTuiRadii.lg),
          border: Border.all(
            color: message.isMine
                ? WebTuiColors.messageOutgoingBorder
                : WebTuiColors.border,
          ),
          boxShadow: [
            BoxShadow(
              color: WebTuiColors.textPrimary.withValues(alpha: 0.06),
              blurRadius: 18,
              offset: const Offset(0, 7),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(WebTuiSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: WebTuiColors.primarySoft,
                      borderRadius: BorderRadius.circular(WebTuiRadii.sm),
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(
                        Icons.poll_outlined,
                        color: WebTuiColors.primary,
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(width: WebTuiSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'BÌNH CHỌN',
                          style: WebTuiTypography.labelSmall.copyWith(
                            color: WebTuiColors.primary,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          poll.question,
                          style: WebTuiTypography.bodyMedium.copyWith(
                            color: WebTuiColors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: WebTuiSpacing.md),
              ...poll.options.map((option) {
                final reaction = reactionByEmoji[option.reaction];
                final count = reaction?.count ?? 0;
                final percentage = totalVotes == 0
                    ? 0
                    : ((count / totalVotes) * 100).round();
                return Padding(
                  padding: const EdgeInsets.only(bottom: WebTuiSpacing.sm),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(WebTuiRadii.md),
                      onTap: closed ? null : () => onVote(option.reaction),
                      child: Ink(
                        decoration: BoxDecoration(
                          color: WebTuiColors.background,
                          borderRadius: BorderRadius.circular(WebTuiRadii.md),
                          border: Border.all(
                            color: reaction?.reactedByMe == true
                                ? WebTuiColors.primary
                                : WebTuiColors.border,
                          ),
                        ),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: percentage / 100,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: WebTuiColors.primarySoft,
                                    borderRadius: BorderRadius.circular(
                                      WebTuiRadii.md,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: WebTuiSpacing.sm,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Text(
                                    option.reaction,
                                    style: const TextStyle(fontSize: 16),
                                  ),
                                  const SizedBox(width: WebTuiSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      option.label,
                                      style: WebTuiTypography.bodySmall
                                          .copyWith(
                                            color: WebTuiColors.textPrimary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                  Text(
                                    '$count · $percentage%',
                                    style: WebTuiTypography.labelSmall.copyWith(
                                      color: WebTuiColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
              Wrap(
                spacing: WebTuiSpacing.sm,
                runSpacing: WebTuiSpacing.xs,
                children: [
                  Text(
                    tr(
                      '$totalVotes lượt chọn',
                      "$totalVotes ${totalVotes == 1 ? 'vote' : 'votes'}",
                    ),
                    style: WebTuiTypography.labelSmall.copyWith(
                      color: WebTuiColors.textSecondary,
                    ),
                  ),
                  Text(
                    poll.multiple
                        ? tr('Chọn nhiều đáp án', 'Multiple answers')
                        : tr('Chọn một đáp án', 'Single answer'),
                    style: WebTuiTypography.labelSmall.copyWith(
                      color: WebTuiColors.textSecondary,
                    ),
                  ),
                  if (poll.anonymous)
                    Text(
                      'Ẩn danh',
                      style: WebTuiTypography.labelSmall.copyWith(
                        color: WebTuiColors.textSecondary,
                      ),
                    ),
                  if (closed)
                    Text(
                      tr('Đã đóng', 'Closed'),
                      style: WebTuiTypography.labelSmall.copyWith(
                        color: WebTuiColors.danger,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

_PollDefinition? _pollDefinition(ChatMessage message) {
  if (!message.isPoll) {
    return null;
  }
  final rawPoll = message.metadata['poll'];
  if (rawPoll is! Map) {
    return null;
  }
  final poll = Map<String, Object?>.from(rawPoll);
  final rawOptions = poll['options'];
  if (rawOptions is! List) {
    return null;
  }
  final options = rawOptions
      .whereType<Map>()
      .map((rawOption) {
        final option = Map<String, Object?>.from(rawOption);
        final id = option['id']?.toString().trim() ?? '';
        final label = option['label']?.toString().trim() ?? '';
        final reaction = option['reaction']?.toString().trim() ?? '';
        if (id.isEmpty || label.isEmpty || reaction.isEmpty) {
          return null;
        }
        return _PollOption(id: id, label: label, reaction: reaction);
      })
      .whereType<_PollOption>()
      .toList(growable: false);
  if (options.length < 2) {
    return null;
  }
  final closesAtValue = poll['closes_at']?.toString();
  return _PollDefinition(
    question: poll['question']?.toString().trim().isNotEmpty == true
        ? poll['question']!.toString().trim()
        : message.body,
    options: options,
    multiple: poll['multiple'] == true,
    anonymous: poll['anonymous'] == true,
    closesAt: closesAtValue == null
        ? null
        : DateTime.tryParse(closesAtValue)?.toUtc(),
  );
}

class _MessageAttachmentList extends StatelessWidget {
  const _MessageAttachmentList({
    required this.attachments,
    required this.outgoing,
    this.voice,
    this.uploadProgress,
    this.uploadStage,
    this.timeLabel,
  });

  final List<MessageAttachment> attachments;
  final bool outgoing;

  /// Giờ gửi hiện trên góc dưới phải của ảnh / video cuối của tin.
  final String? timeLabel;

  /// Tiến độ nén / tải của tin đang gửi (phủ lên video tạm, ghi trên thẻ tệp).
  final double? uploadProgress;
  final String? uploadStage;

  /// `metadata.voice` của tin (áp cho tệp thoại đầu tiên).
  final MessageVoiceMetadata? voice;

  @override
  Widget build(BuildContext context) {
    final displayedAttachments = boundedMessageAttachments(attachments);
    final networkScope = WebTuiAvatarNetworkScope.maybeOf(context);
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final singleImageMaxWidth = (viewportWidth * 0.66).clamp(188, 258);
    final singleImageMaxHeight = (viewportWidth * 0.72).clamp(188, 286);
    final imageGridMaxWidth = (viewportWidth * 0.62).clamp(188, 230);
    final imageTileSize = ((imageGridMaxWidth - 4) / 2).clamp(92, 112);
    final images = boundedEagerImageAttachments(displayedAttachments);
    final overflowImages = displayedAttachments
        .where((attachment) => attachment.isImage)
        .skip(images.length);
    final otherAttachments = <MessageAttachment>[
      ...displayedAttachments.where((attachment) => !attachment.isImage),
      ...overflowImages,
    ];
    final hiddenAttachmentCount =
        attachments.length - displayedAttachments.length;
    final lastVideoId = otherAttachments
        .where((attachment) => !attachment.isImage && attachment.isVideo)
        .lastOrNull
        ?.id;
    // Giờ nằm trên phần ảnh / video cuối cùng của tin (video đứng sau ảnh).
    final timeOnImage = lastVideoId == null;
    final firstAudioId = displayedAttachments
        .where((attachment) => attachment.isAudio)
        .firstOrNull
        ?.id;
    return Padding(
      padding: const EdgeInsets.only(top: WebTuiSpacing.xs),
      child: Column(
        crossAxisAlignment: outgoing
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (images.length == 1)
            Padding(
              padding: const EdgeInsets.only(top: WebTuiSpacing.xs),
              child: MessageImageAttachmentView(
                attachment: images.first,
                apiBaseUri: networkScope?.apiBaseUri,
                adaptive: true,
                timeLabel: timeOnImage ? timeLabel : null,
                maxHeight: singleImageMaxHeight.toDouble(),
                maxWidth: singleImageMaxWidth.toDouble(),
                onPressed: () => openMessageImageGallery(
                  context,
                  attachments: images,
                  initialIndex: 0,
                  apiBaseUri: networkScope?.apiBaseUri,
                ),
              ),
            ),
          if (images.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: WebTuiSpacing.xs),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: imageGridMaxWidth.toDouble(),
                ),
                child: Wrap(
                  spacing: 3,
                  runSpacing: 3,
                  alignment: outgoing ? WrapAlignment.end : WrapAlignment.start,
                  children: [
                    for (var index = 0; index < images.length; index++)
                      MessageImageAttachmentView(
                        attachment: images[index],
                        apiBaseUri: networkScope?.apiBaseUri,
                        timeLabel: timeOnImage && index == images.length - 1
                            ? timeLabel
                            : null,
                        height: imageTileSize.toDouble(),
                        maxHeight: imageTileSize.toDouble(),
                        maxWidth: imageTileSize.toDouble(),
                        onPressed: () => openMessageImageGallery(
                          context,
                          attachments: images,
                          initialIndex: index,
                          apiBaseUri: networkScope?.apiBaseUri,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          for (final attachment in otherAttachments)
            Padding(
              padding: const EdgeInsets.only(top: WebTuiSpacing.xs),
              child: attachment.isImage
                  ? MessageFileAttachmentView(
                      attachment: attachment,
                      apiBaseUri: networkScope?.apiBaseUri,
                      uploadProgress: uploadProgress,
                    )
                  : attachment.isAudio
                  ? VoiceAttachmentWithTranscript(
                      key: ValueKey(
                        'voice-${attachment.messageId}-${attachment.id}',
                      ),
                      attachment: attachment,
                      outgoing: outgoing,
                      apiBaseUri: networkScope?.apiBaseUri,
                      voice: attachment.id == firstAudioId ? voice : null,
                    )
                  : attachment.isVideo
                  ? MessageVideoAttachmentView(
                      attachment: attachment,
                      apiBaseUri: networkScope?.apiBaseUri,
                      uploadProgress: uploadProgress,
                      uploadStage: uploadStage,
                      timeLabel: attachment.id == lastVideoId
                          ? timeLabel
                          : null,
                    )
                  : MessageFileAttachmentView(
                      attachment: attachment,
                      apiBaseUri: networkScope?.apiBaseUri,
                      uploadProgress: uploadProgress,
                    ),
            ),
          if (hiddenAttachmentCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: WebTuiSpacing.xs),
              child: Text(
                tr(
                  'Còn $hiddenAttachmentCount tệp chưa hiển thị',
                  "$hiddenAttachmentCount more ${hiddenAttachmentCount == 1 ? 'file' : 'files'} not shown",
                ),
                style: WebTuiTypography.labelSmall.copyWith(
                  color: WebTuiColors.textMuted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

const int maxRenderedAttachmentsPerMessage = 20;
const int maxEagerImagePreviewsPerMessage = 4;

List<MessageAttachment> boundedMessageAttachments(
  List<MessageAttachment> attachments,
) {
  if (attachments.length <= maxRenderedAttachmentsPerMessage) {
    return attachments;
  }
  return attachments
      .take(maxRenderedAttachmentsPerMessage)
      .toList(growable: false);
}

List<MessageAttachment> boundedEagerImageAttachments(
  List<MessageAttachment> attachments,
) {
  return attachments
      .where((attachment) => attachment.isImage)
      .take(maxEagerImagePreviewsPerMessage)
      .toList(growable: false);
}

class _EmbeddedChatHeader extends StatelessWidget {
  const _EmbeddedChatHeader({
    required this.title,
    required this.onDetails,
    this.onViewProfile,
    this.avatarUrl,
    this.avatarGender,
    this.onSafety,
    this.presence,
  });

  /// Chat 1-1: trạng thái hoạt động của người kia (`null`: ẩn dòng phụ và chấm).
  final PeerPresenceLabel? presence;
  final String title;
  final VoidCallback onDetails;

  /// Chat 1-1: xem hồ sơ người kia thay cho chi tiết nhóm.
  final VoidCallback? onViewProfile;
  final String? avatarUrl;
  final WebTuiAvatarGender? avatarGender;
  final VoidCallback? onSafety;

  @override
  Widget build(BuildContext context) {
    final openInfo = onViewProfile ?? onDetails;
    final infoLabel = onViewProfile != null
        ? tr('Xem hồ sơ', 'View profile')
        : tr('Chi tiết nhóm', 'Group details');
    return Material(
      color: WebTuiColors.surface,
      child: SizedBox(
        height: 58,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: WebTuiSpacing.lg),
          child: Row(
            children: [
              Semantics(
                button: true,
                label: infoLabel,
                excludeSemantics: true,
                child: InkResponse(
                  onTap: openInfo,
                  radius: 24,
                  child: WebTuiAvatar(
                    label: title,
                    imageUrl: avatarUrl,
                    gender: avatarGender,
                    status: presence?.online == true
                        ? WebTuiPresenceStatus.online
                        : null,
                    size: 36,
                  ),
                ),
              ),
              const SizedBox(width: WebTuiSpacing.md),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WebTuiTypography.titleMedium,
                    ),
                    if (presence != null)
                      Text(
                        presence!.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WebTuiTypography.labelSmall.copyWith(
                          color: presence!.online
                              ? WebTuiColors.accentGreen
                              : WebTuiColors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              if (onSafety != null)
                IconButton(
                  tooltip: tr(
                    'Báo cáo hoặc chặn người dùng',
                    'Report or block user',
                  ),
                  onPressed: onSafety,
                  icon: const Icon(Icons.shield_outlined),
                ),
              IconButton(
                tooltip: infoLabel,
                onPressed: openInfo,
                icon: const Icon(CupertinoIcons.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BlockedMessagePlaceholder extends StatelessWidget {
  const _BlockedMessagePlaceholder({required this.onManage});

  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: tr(
        'Tin nhắn từ người dùng đã chặn đang được ẩn',
        'Messages from blocked users are hidden',
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: WebTuiColors.surface,
          borderRadius: BorderRadius.circular(WebTuiRadii.md),
          border: Border.all(color: WebTuiColors.border),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: WebTuiSpacing.md,
            vertical: WebTuiSpacing.sm,
          ),
          child: Row(
            children: [
              Icon(
                Icons.visibility_off_outlined,
                size: 18,
                color: WebTuiColors.textMuted,
              ),
              const SizedBox(width: WebTuiSpacing.sm),
              Expanded(
                child: Text(
                  tr(
                    'Tin nhắn từ người dùng đã chặn đã được ẩn.',
                    'Messages from blocked users are hidden.',
                  ),
                ),
              ),
              TextButton(
                onPressed: onManage,
                child: Text(tr('Quản lý', 'Manage')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BlockedConversationComposer extends StatelessWidget {
  const _BlockedConversationComposer({this.onManage});

  final VoidCallback? onManage;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: WebTuiColors.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            WebTuiSpacing.lg,
            WebTuiSpacing.md,
            WebTuiSpacing.lg,
            WebTuiSpacing.md,
          ),
          child: Row(
            children: [
              Icon(Icons.block_rounded, color: WebTuiColors.textMuted),
              const SizedBox(width: WebTuiSpacing.sm),
              Expanded(
                child: Text(
                  tr(
                    'Bạn đã chặn người dùng này. Bỏ chặn để nhắn tin hoặc gọi.',
                    'You blocked this user. Unblock to message or call.',
                  ),
                ),
              ),
              TextButton(
                onPressed: onManage,
                child: Text(tr('Quản lý', 'Manage')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayDivider extends StatelessWidget {
  const _DayDivider({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: DecoratedBox(
        key: const Key('chat_day_divider'),
        decoration: BoxDecoration(
          // Nền tối: viên nhãn dùng màu chip của theme (trước đây cố định xám sáng).
          color: WebTuiColors.brightness == Brightness.dark
              ? WebTuiColors.chipBackground
              : const Color(0xFFD0D9E5),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          child: Text(
            _dateLabel(date),
            style: WebTuiTypography.bodySmall.copyWith(
              color: WebTuiColors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _SystemMessage extends StatelessWidget {
  const _SystemMessage({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: WebTuiSpacing.xxl),
        child: Text(
          text,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: WebTuiTypography.bodySmall.copyWith(
            color: WebTuiColors.textMuted,
          ),
        ),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: WebTuiColors.danger.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: WebTuiSpacing.lg,
          vertical: WebTuiSpacing.sm,
        ),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: WebTuiColors.danger,
            ),
            const SizedBox(width: WebTuiSpacing.sm),
            Expanded(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: WebTuiTypography.bodySmall.copyWith(
                  color: WebTuiColors.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              child: Text(tr('Thử lại', 'Try again')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ảnh người gửi trong nhóm: người thật chưa có ảnh thì vẽ hình người theo giới
/// tính; tin bot / tích hợp (không có người gửi) giữ chữ viết tắt như cũ.
WebTuiAvatarGender? _groupSenderAvatarGender(
  ChatMessage message,
  MessageSenderDirectory directory,
) {
  final senderId = message.senderId?.trim() ?? '';
  if (message.kind == 'bot' || senderId.isEmpty) return null;
  return WebTuiAvatarGender.parse(directory[senderId]?.gender);
}

String _timeLabel(DateTime value) {
  final local = value.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

String _messageTimeLabel(ChatMessage message) {
  return switch (message.deliveryStatus) {
    'failed' => tr('Chưa gửi', 'Not sent'),
    'uploading' || 'queued' || 'sending' => tr('Đang gửi', 'Sending'),
    _ => _timeLabel(message.createdAt),
  };
}

bool _sameDay(DateTime left, DateTime right) {
  final a = left.toLocal();
  final b = right.toLocal();
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

String _dateLabel(DateTime value) {
  final local = value.toLocal();
  final now = DateTime.now();
  if (_sameDay(local, now)) {
    return tr('Hôm nay', 'Today');
  }
  if (_sameDay(local, now.subtract(const Duration(days: 1)))) {
    return tr('Hôm qua', 'Yesterday');
  }
  return '${local.day.toString().padLeft(2, '0')}/'
      '${local.month.toString().padLeft(2, '0')}/${local.year}';
}

String _displayMessageBody(ChatMessage message) {
  if (message.isSecret) return tr('Tin nhắn bí mật', 'Secret message');
  if (message.isDeleted) {
    return tr('Tin nhắn đã được thu hồi', 'Message unsent');
  }
  if (_isCallHistoryMessage(message)) {
    return '';
  }
  if (_isGeneratedAttachmentBody(message.body, message.attachments)) {
    return '';
  }
  return message.body;
}

bool _isMissedCallMessage(ChatMessage message) {
  if (message.isDeleted || message.attachments.isNotEmpty) {
    return false;
  }
  if (message.isCallEvent) {
    return message.callStatus == 'missed';
  }
  // Thẻ bot (vd "Cuộc gọi nhỡ từ An" của bot thông báo) tự hiện tên người gọi
  // và nút Gọi lại mở chat 1-1 với người đó. Không đoán theo chữ ở đây: nếu
  // không, thẻ thành thẻ cuộc gọi chung, mất tên và "Gọi lại" gọi ngay trong
  // phòng bot (máy chủ báo chỉ gọi được trong chat 1-1).
  if (message.kind == 'bot' || message.card != null) {
    return false;
  }
  final normalized = _removeVietnameseDiacritics(
    _compactMessageText(message.body),
  );
  return normalized == 'cuoc goi nho' ||
      normalized == 'ban bi nho' ||
      normalized == 'missed call' ||
      normalized.contains('ban bi nho') ||
      (normalized.contains('cuoc goi') && normalized.contains('nho'));
}

bool _isCallHistoryMessage(ChatMessage message) {
  if (message.isDeleted || message.attachments.isNotEmpty) {
    return false;
  }
  return message.isCallEvent || _isMissedCallMessage(message);
}

CallMode _callMessageMode(ChatMessage message) {
  return message.callMode == 'video' ? CallMode.video : CallMode.audio;
}

bool _isGeneratedAttachmentBody(
  String body,
  List<MessageAttachment> attachments,
) {
  if (attachments.isEmpty) {
    return false;
  }
  final normalized = _compactMessageText(body);
  if (normalized.isEmpty) {
    return false;
  }
  if (normalized == 'đã gửi tệp đính kèm' ||
      _sameTextWithoutVietnameseDiacritics(normalized, 'đã gửi tệp đính kèm')) {
    return true;
  }

  final hasOnlyImages = attachments.every((attachment) => attachment.isImage);
  final hasOnlyAudio = attachments.every((attachment) => attachment.isAudio);
  if (hasOnlyImages &&
      _matchesGeneratedAttachmentText(normalized, noun: 'ảnh')) {
    return true;
  }
  if (hasOnlyAudio &&
      _matchesGeneratedAttachmentText(normalized, noun: 'tin nhắn thoại')) {
    return true;
  }
  if (attachments.length == 1) {
    final fileName = _compactMessageText(attachments.first.file.name);
    return normalized == 'đã gửi file $fileName' ||
        _sameTextWithoutVietnameseDiacritics(
          normalized,
          'đã gửi file $fileName',
        ) ||
        (hasOnlyImages && normalized == fileName);
  }
  return normalized == 'đã gửi ${attachments.length} file' ||
      _sameTextWithoutVietnameseDiacritics(
        normalized,
        'đã gửi ${attachments.length} file',
      );
}

String _compactMessageText(String value) {
  return value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}

bool _matchesGeneratedAttachmentText(String value, {required String noun}) {
  final normalized = _removeVietnameseDiacritics(value);
  final sent = _removeVietnameseDiacritics('đã gửi');
  final normalizedNoun = _removeVietnameseDiacritics(noun);
  return RegExp(
    '^${RegExp.escape(sent)}(?: \\d+)? ${RegExp.escape(normalizedNoun)}\$',
  ).hasMatch(normalized);
}

bool _sameTextWithoutVietnameseDiacritics(String left, String right) {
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

String _messageSemanticLabel(
  ChatMessage message,
  String text,
  String timeLabel,
) {
  final sender = message.isMine ? tr('Bạn', 'You') : tr('Người gửi', 'Sender');
  final body = text.trim().isEmpty
      ? tr(
          '${message.attachments.length} tệp đính kèm',
          "${message.attachments.length} ${message.attachments.length == 1 ? 'attachment' : 'attachments'}",
        )
      : text.trim();
  return '$sender, $timeLabel, $body';
}

IconData _attachmentUploadIcon(MessageAttachmentUploadItem item) {
  final kind = item.picked?.kind ?? item.attachment?.kind;
  return _messageAttachmentIcon(kind ?? MessageAttachmentKind.file);
}

IconData _messageAttachmentIcon(MessageAttachmentKind kind) {
  return switch (kind) {
    MessageAttachmentKind.image => CupertinoIcons.photo,
    MessageAttachmentKind.video => CupertinoIcons.videocam,
    MessageAttachmentKind.audio => CupertinoIcons.mic,
    MessageAttachmentKind.file => CupertinoIcons.doc,
  };
}

String _attachmentUploadLabel(MessageAttachmentUploadStatus status) {
  return switch (status) {
    MessageAttachmentUploadStatus.queued => tr('Đang chờ', 'Waiting'),
    MessageAttachmentUploadStatus.picking => tr('Đang chọn', 'Selecting'),
    MessageAttachmentUploadStatus.uploading => tr('Đang tải lên', 'Uploading'),
    MessageAttachmentUploadStatus.uploaded => tr(
      'Sẵn sàng gửi',
      'Ready to send',
    ),
    MessageAttachmentUploadStatus.attached => tr('Đã gắn', 'Attached'),
    MessageAttachmentUploadStatus.failed => tr('Lỗi tải lên', 'Upload failed'),
    MessageAttachmentUploadStatus.canceled => tr('Đã hủy', 'Canceled'),
  };
}

String _formatVoiceDuration(Duration value) {
  final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

/// [mentionNames]: tên hiển thị của người được nhắc trong tin (mã → tên, theo
/// `mentions` của tin) để tô "@Tên" có dấu / có khoảng trắng.
InlineSpan _messageTextSpan(
  ChatMessage message,
  bool outgoing,
  ValueChanged<String> onOpenLink, {
  Map<String, String> mentionNames = const {},
}) {
  // Tin của mình nền xanh nhạt (tối: xanh đậm vừa): chữ màu thường; liên kết /
  // nhắc tên dùng xanh đậm (tối: trắng), đậm + gạch chân để vẫn đọc rõ.
  final baseStyle = WebTuiTypography.bodyMedium.copyWith(
    fontSize: 16,
    color: WebTuiColors.textPrimary,
    fontWeight: FontWeight.w400,
    height: 1.35,
  );
  final darkTheme = WebTuiColors.brightness == Brightness.dark;
  final accentColor = outgoing
      ? (darkTheme ? Colors.white : WebTuiColors.primaryPressed)
      : WebTuiColors.primary;
  final codeBackground = outgoing
      ? WebTuiColors.textPrimary.withValues(alpha: 0.08)
      : WebTuiColors.backgroundMuted;
  final pattern = RegExp(
    r'<@([A-Za-z0-9_-]+)>|(@[A-Za-z0-9_.-]+)|\*\*([^*]+)\*\*|`([^`]+)`|(https?:\/\/[^\s<]+)',
  );
  final spans = <InlineSpan>[];
  var cursor = 0;
  final body = message.body;
  final mentionStyle = baseStyle.copyWith(
    color: accentColor,
    fontWeight: FontWeight.w800,
  );
  // "@Tên Có Dấu" của người được nhắc + @All: tô trước, các mẫu khác chồng
  // lên đoạn này thì bỏ.
  final nameRanges = mentionNameRanges(body, mentionNames.values);
  var nextRange = 0;
  void emitNameRangesBefore(int limit) {
    while (nextRange < nameRanges.length &&
        nameRanges[nextRange].start < limit) {
      final range = nameRanges[nextRange++];
      if (range.start < cursor) continue;
      if (range.start > cursor) {
        spans.add(TextSpan(text: body.substring(cursor, range.start)));
      }
      spans.add(
        TextSpan(
          text: body.substring(range.start, range.end),
          style: mentionStyle,
        ),
      );
      cursor = range.end;
    }
  }

  for (final match in pattern.allMatches(message.body)) {
    emitNameRangesBefore(match.end);
    if (match.start < cursor) continue;
    if (match.start > cursor) {
      spans.add(TextSpan(text: message.body.substring(cursor, match.start)));
    }
    final mentionId = match.group(1);
    final bareMention = match.group(2);
    final bold = match.group(3);
    final code = match.group(4);
    final link = match.group(5);
    if (mentionId != null) {
      final name = mentionNames[mentionId]?.trim();
      spans.add(
        TextSpan(
          text: name == null || name.isEmpty
              ? _mentionLabel(mentionId)
              : '@$name',
          style: baseStyle.copyWith(
            color: accentColor,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    } else if (bareMention != null) {
      spans.add(
        TextSpan(
          text: bareMention,
          style: baseStyle.copyWith(
            color: accentColor,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    } else if (bold != null) {
      spans.add(
        TextSpan(
          text: bold,
          style: baseStyle.copyWith(fontWeight: FontWeight.w800),
        ),
      );
    } else if (code != null) {
      spans.add(
        TextSpan(
          text: code,
          style: baseStyle.copyWith(
            fontFamily: 'monospace',
            background: Paint()..color = codeBackground,
          ),
        ),
      );
    } else if (link != null) {
      final (url, trailing) = _splitTrailingLinkPunctuation(link);
      spans.add(
        TextSpan(
          text: url,
          style: baseStyle.copyWith(
            color: accentColor,
            decoration: TextDecoration.underline,
            decorationColor: accentColor,
            fontWeight: FontWeight.w700,
          ),
          recognizer: TapGestureRecognizer()..onTap = () => onOpenLink(url),
        ),
      );
      if (trailing.isNotEmpty) {
        spans.add(TextSpan(text: trailing));
      }
    }
    cursor = match.end;
  }

  emitNameRangesBefore(body.length + 1);
  if (cursor < message.body.length) {
    spans.add(TextSpan(text: message.body.substring(cursor)));
  }
  return TextSpan(style: baseStyle, children: spans);
}

(String, String) _splitTrailingLinkPunctuation(String value) {
  var url = value;
  var trailing = '';
  while (url.isNotEmpty && RegExp(r'[.,!?;:]$').hasMatch(url)) {
    trailing = '${url.substring(url.length - 1)}$trailing';
    url = url.substring(0, url.length - 1);
  }
  return (url, trailing);
}

String _mentionLabel(String value) {
  final normalized = value.trim();
  if (normalized.length <= 12) {
    return '@$normalized';
  }
  return '@${normalized.substring(0, 8)}';
}

List<String> _reactionLabels(List<MessageReactionSummary> reactions) {
  return reactions
      .where((reaction) => reaction.emoji.trim().isNotEmpty)
      .map(
        (reaction) => reaction.count > 1
            ? '${reaction.emoji} ${reaction.count}'
            : reaction.emoji,
      )
      .toList(growable: false);
}
