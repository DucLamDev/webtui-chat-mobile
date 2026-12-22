import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../app/router/notification_locations.dart';
import '../../../../core/diagnostics/client_error_session.dart';
import '../../../../core/diagnostics/client_error_sync.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/notifications/call_tone_player.dart';
import '../../../../core/notifications/native_incoming_call_service.dart';
import '../../../../core/notifications/notification_permission_offer.dart';
import '../../../../core/notifications/scoped_local_notification_service.dart';
import '../../../../core/platform/chat_share_intent_service.dart';
import '../../../../core/security/active_call_tracker.dart';
import '../../../../core/security/instance_scope.dart';
import '../../../../core/security/protected_data_gate.dart';
import '../../../../design_system/components/webtui_components.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../../admin_panel/application/admin_panel_access.dart';
import '../../../announcements/presentation/controllers/announcement_providers.dart';
import '../../../approvals/application/approval_notification_actions.dart';
import '../../../approvals/presentation/controllers/approval_list_controller.dart';
import '../../../auth/application/session_termination.dart';
import '../../../auth/presentation/controllers/auth_flow_providers.dart';
import '../../../auth/presentation/controllers/device_approval_controllers.dart';
import '../../../auth/presentation/controllers/legal_acceptance_controller.dart';
import '../../../auth/presentation/screens/device_approval_review_screen.dart';
import '../../../conversations/application/call_connection_policy.dart';
import '../../../conversations/domain/entities/business_channel_catalog.dart';
import '../../../conversations/domain/entities/call_busy_policy.dart';
import '../../../conversations/domain/entities/call_device_routing.dart';
import '../../../conversations/domain/entities/call_session.dart';
import '../../../conversations/domain/entities/conversation_realtime_event.dart';
import '../../../conversations/domain/entities/conversation_summary.dart';
import '../../../conversations/domain/entities/incoming_caller.dart';
import '../../../conversations/presentation/controllers/channel_detail_controller.dart';
import '../../../conversations/presentation/controllers/channel_membership_events.dart';
import '../../../conversations/presentation/controllers/chat_room_controller.dart';
import '../../../conversations/presentation/controllers/conversation_home_controller.dart';
import '../../../conversations/presentation/controllers/messages_tab_unread.dart';
import '../../../conversations/presentation/controllers/peer_presence.dart';
import '../../../conversations/presentation/controllers/pending_chat_share_controller.dart';
import '../../../conversations/presentation/screens/webrtc_call_screen.dart';
import '../../../conversations/presentation/screens/workspace_tools_screen.dart';
import '../../../conversations/presentation/widgets/conversation_home_views.dart';
import '../../../conversations/presentation/widgets/incoming_call_view.dart';
import '../../../embedded_web/application/embedded_web_access.dart';
import '../../../invoices/presentation/controllers/invoice_providers.dart';
import '../../../meeting_calendar/presentation/controllers/meeting_calendar_controllers.dart';
import '../../../meetings/application/group_call_coordinator.dart';
import '../../../meetings/application/meeting_providers.dart';
import '../../../meetings/domain/meeting_models.dart';
import '../../../meetings/presentation/group_call_presenter.dart';
import '../../../notifications/domain/entities/mobile_notification.dart';
import '../../../notifications/presentation/controllers/notification_center_controller.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../../settings/domain/entities/app_settings.dart';
import '../../../settings/presentation/controllers/app_settings_controller.dart';
import '../../../workspace/presentation/controllers/workspace_controller.dart';
import '../widgets/notification_bell.dart';

bool nativeRejectActionIsStaleAfterAcceptance({
  required String reason,
  required CallStatus currentStatus,
}) {
  return (reason == 'timeout' || reason == 'declined') &&
      currentStatus != CallStatus.ringing;
}

/// Hành động gốc (decline / ended / timeout) của máy này với cuộc gọi đã được
/// nhận ở máy khác của chính người dùng: không gửi reject / hangup (sẽ cắt cuộc
/// gọi đang nói ở máy kia), chỉ xác nhận.
bool nativeCallActionIsStaleForOtherDevice({
  required CallSession current,
  required String? localDeviceId,
}) {
  return current.status == CallStatus.accepted &&
      callAnsweredOnAnotherDevice(
        answeredDeviceId: current.answeredDeviceId,
        localDeviceId: localDeviceId,
      );
}

bool nativeCallActionMatchesInstance({
  required NativeIncomingCallAction action,
  required InstanceScope activeInstance,
}) {
  if (!action.target.isBoundToInstance(activeInstance.instanceId)) {
    return false;
  }
  try {
    final actionOrigin = canonicalServerOrigin(
      Uri.parse(action.serverBaseUrl?.trim() ?? ''),
    );
    return actionOrigin == activeInstance.origin;
  } on FormatException {
    return false;
  }
}

class HomeShellScreen extends ConsumerStatefulWidget {
  const HomeShellScreen({this.initialTabIndex = 0, super.key});

  final int initialTabIndex;

  @override
  ConsumerState<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends ConsumerState<HomeShellScreen>
    with WidgetsBindingObserver {
  late int _tabIndex;
  late Set<int> _visitedTabs;
  String? _visitedWorkspaceId;
  int? _visitedWorkspaceGeneration;
  String? _pushRegisteredWorkspaceId;
  String? _presenceWorkspaceId;
  String? _syncWorkspaceId;
  String? _shareIntentWorkspaceId;
  String? _quickReplyWorkspaceId;
  String? _approvalActionWorkspaceId;
  bool _syncInFlight = false;
  bool _loggingOut = false;
  bool _incomingCallPollInFlight = false;

  /// Đã mời bật thông báo trong lượt mở app này (mỗi lượt mời tối đa một lần).
  bool _notificationOfferStarted = false;
  ProviderSubscription<LegalAcceptanceState>? _legalReadySubscription;
  Timer? _pushRegistrationRetryTimer;
  Timer? _presenceTimer;
  Timer? _incomingCallPollTimer;
  StreamSubscription<NotificationTarget>? _notificationOpenSubscription;
  StreamSubscription<NotificationTarget>? _foregroundNotificationSubscription;
  StreamSubscription<NativeIncomingCallAction>? _nativeCallSubscription;
  StreamSubscription<NotificationTarget>? _nativeRingingSubscription;
  StreamSubscription<String>? _outgoingCallSubscription;
  StreamSubscription<ChatSharePayload>? _shareIntentSubscription;
  StreamSubscription<ScopedNotificationQuickReply>? _quickReplySubscription;
  StreamSubscription<ScopedNotificationApprovalAction>?
  _approvalActionSubscription;
  Future<void>? _approvalDrain;
  final Set<String> _nativeCallActionsInFlight = <String>{};
  final Set<String> _openedDeviceApprovals = <String>{};
  StreamSubscription<ConversationRealtimeEvent>?
  _incomingCallRealtimeSubscription;
  bool _notificationEnabled = true;
  bool _compactMode = false;
  bool _networkDegraded = false;
  String? _activeIncomingCallId;
  GroupCallCoordinator? _groupCallCoordinator;
  String? _ringingDialogCallId;
  ValueNotifier<_IncomingCallDialogResult?>? _ringingDialogDismiss;

  /// Cuộc gọi giao diện gốc đã bấm nghe trong lúc luồng trong app đang xử lý
  /// chính cuộc đó (hộp "Cuộc gọi đến" sắp / đang hiện): luồng trong app mở màn
  /// gọi thay cho hộp, đúng một lần.
  final Set<String> _nativeAcceptedCallIds = <String>{};
  ({String scopeId, String deviceId})? _callDeviceId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabIndex = widget.initialTabIndex.clamp(0, _tabCount - 1).toInt();
    _visitedTabs = {_tabIndex};
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _legalReadySubscription?.close();
    _pushRegistrationRetryTimer?.cancel();
    _presenceTimer?.cancel();
    _incomingCallPollTimer?.cancel();
    _notificationOpenSubscription?.cancel();
    _foregroundNotificationSubscription?.cancel();
    _nativeCallSubscription?.cancel();
    _nativeRingingSubscription?.cancel();
    _outgoingCallSubscription?.cancel();
    _shareIntentSubscription?.cancel();
    _quickReplySubscription?.cancel();
    _approvalActionSubscription?.cancel();
    _incomingCallRealtimeSubscription?.cancel();
    final workspaceId = _presenceWorkspaceId;
    if (workspaceId != null) {
      unawaited(_setPresence(workspaceId, ConversationPresence.offline));
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final workspaceId = _presenceWorkspaceId;
    if (workspaceId == null) {
      return;
    }
    if (state == AppLifecycleState.resumed) {
      // iOS treo app ở nền nên kết nối realtime có thể đã chết mà vẫn báo mở:
      // kiểm và nối lại ngay (cuộc gọi đến, tin mới, tín hiệu cuộc gọi).
      _prepareRealtime(workspaceId);
      _activatePresence(workspaceId);
      refreshPresenceNow(ref.read);
      _startIncomingCallPolling(workspaceId);
      unawaited(_groupCalls.restoreRinging(workspaceId));
      unawaited(_runWorkspaceCatchUp(workspaceId));
      unawaited(_drainBackgroundQuickReplies(workspaceId));
      // Nút Duyệt / Từ chối bấm lúc app chạy nền được isolate nền lưu lại;
      // quay lại app thì gửi ngay, không đợi khởi động lại.
      if (_approvalActionSubscription != null) {
        unawaited(_drainBackgroundApprovalActions());
      }
      _drainMessageOutbox(workspaceId);
      return;
    }

    // Push notifications remain the background delivery path. Keeping these
    // timers alive wastes battery and previously changed an away user back to
    // online on the next presence heartbeat.
    _presenceTimer?.cancel();
    _incomingCallPollTimer?.cancel();
    _pauseMessageOutboxRetry();
    final presence = switch (state) {
      AppLifecycleState.detached => ConversationPresence.offline,
      _ => ConversationPresence.away,
    };
    unawaited(_setPresence(workspaceId, presence));
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(workspaceControllerProvider);
    final activeWorkspace = workspaceState.activeWorkspace;
    final organization = ref.watch(activeServerDiscoveryProvider);
    // Cài đặt > Trang quản trị: chỉ khi có quyền vào trang quản trị (admin.view)
    // trong workspace đang mở; quyền chưa tải xong thì chưa hiện.
    final adminPanelTarget = canOpenAdminPanel(workspaceState.permissions)
        ? adminPanelUri(organization)
        : null;
    // Âm lượng / Cỡ chữ ở tab Cài đặt đọc và ghi kho cài đặt thật của app.
    final appSettings = ref.watch(
      appSettingsControllerProvider.select((state) => state.settings),
    );

    if (workspaceState.isLoading && activeWorkspace == null) {
      return Scaffold(
        body: SafeArea(
          child: WebTuiLoadingState(
            message: tr('Đang tải workspace...', 'Loading workspace...'),
          ),
        ),
      );
    }

    if (activeWorkspace == null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(organization?.name ?? tr('Tổ chức', 'Organization')),
        ),
        body: SafeArea(
          child: WebTuiEmptyState(
            title: tr('Chưa có workspace', 'No workspace yet'),
            message: tr(
              'Tài khoản này chưa được gắn workspace. Hãy liên hệ quản trị viên.',
              'This account is not linked to a workspace. Contact an administrator.',
            ),
            icon: Icons.business_rounded,
          ),
        ),
        bottomNavigationBar: Padding(
          padding: const EdgeInsets.all(WebTuiSpacing.lg),
          child: FilledButton.icon(
            onPressed: () =>
                ref.read(workspaceControllerProvider.notifier).load(),
            icon: const Icon(Icons.business_rounded),
            label: Text(tr('Tải lại workspace', 'Reload workspace')),
          ),
        ),
      );
    }

    if (ref.read(legalAcceptanceWorkspaceScopeProvider) != activeWorkspace.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(legalAcceptanceWorkspaceScopeProvider.notifier).state =
              activeWorkspace.id;
        }
      });
    }

    if (_visitedWorkspaceId != activeWorkspace.id ||
        _visitedWorkspaceGeneration != workspaceState.generation) {
      _visitedWorkspaceId = activeWorkspace.id;
      _visitedWorkspaceGeneration = workspaceState.generation;
      _visitedTabs = {_tabIndex};
    }

    if (_pushRegisteredWorkspaceId != activeWorkspace.id) {
      _pushRegistrationRetryTimer?.cancel();
      _pushRegisteredWorkspaceId = activeWorkspace.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        unawaited(_registerPushWorkspace(activeWorkspace.id));
        _listenPushTargets();
        _listenIncomingCalls(activeWorkspace.id);
      });
    }

    if (_presenceWorkspaceId != activeWorkspace.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _activatePresence(activeWorkspace.id);
        }
      });
    }
    if (_syncWorkspaceId != activeWorkspace.id) {
      _syncWorkspaceId = activeWorkspace.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_runWorkspaceCatchUp(activeWorkspace.id));
          // Mở app: gửi lại tin chờ của mọi hội thoại, không đợi mở đúng phòng.
          _drainMessageOutbox(activeWorkspace.id);
          unawaited(_syncClientErrors(activeWorkspace.id));
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _ensureShareIntentListener(activeWorkspace.id);
        _ensureQuickReplyListener(activeWorkspace.id);
        _ensureApprovalActionListener(activeWorkspace.id);
      }
    });
    // Máy chủ có bot thông báo: không còn chuông, thông báo nằm trong chat bot.
    final bellActions = notificationBellActions(
      workspaceId: activeWorkspace.id,
      noticeBot: organization?.capabilities.noticeBot == true,
    );

    // Hồ sơ người dùng cho thẻ đầu tab Cài đặt (cùng provider với màn Hồ sơ).
    final userProfile = ref.watch(
      profileControllerProvider.select((value) => value.profile),
    );

    // Số tin chưa đọc ở góc biểu tượng tab Tin nhắn: đếm cả hộp thư, không
    // theo chip lọc / ô tìm đang chọn của màn Tin nhắn.
    final strings = context.strings;
    final titles = [
      strings.tabMessages,
      strings.tabFriends,
      strings.tabWork,
      strings.tabSettings,
    ];
    final messagesUnread = ref.watch(
      messagesTabUnreadCountProvider(activeWorkspace.id),
    );

    return KeyedSubtree(
      key: ValueKey('workspace-shell-${workspaceState.generation}'),
      child: WebTuiMobileScaffold(
        title: organization == null
            ? titles[_tabIndex]
            : '${organization.name} · ${titles[_tabIndex]}',
        // Các tab chính không có tiêu đề: bỏ cả thanh "Tổ chức · Tab" lẫn tiêu đề
        // lớn để dành chỗ cho nội dung.
        showAppBar: false,
        tabBadges: {if (messagesUnread > 0) 0: messagesUnread},
        selectedTab: _tabIndex,
        onTabSelected: (index) {
          if (index == _tabIndex) return;
          setState(() {
            _tabIndex = index;
            _visitedTabs.add(index);
          });
        },
        leading: IconButton(
          tooltip: context.strings.profileTitle,
          onPressed: () => context.push('/profile'),
          icon: _OrganizationMark(
            imageUrl: organization?.logoUrl,
            name: organization?.name ?? activeWorkspace.name,
          ),
        ),
        actions: bellActions,
        body: Column(
          children: [
            if (_networkDegraded)
              _NetworkQualityBanner(
                onRetry: () => unawaited(
                  _runWorkspaceCatchUp(activeWorkspace.id, force: true),
                ),
              ),
            Expanded(
              // Keep a tab mounted after its first visit. Switching tabs now
              // paints immediately and no longer disposes its controller/cache.
              child: IndexedStack(
                index: _tabIndex,
                children: [
                  if (_visitedTabs.contains(0))
                    MessagesHomeView(
                      workspaceId: activeWorkspace.id,
                      searchActions: bellActions,
                      onCompose: _showComposeOptions,
                    )
                  else
                    const SizedBox.shrink(),
                  if (_visitedTabs.contains(1))
                    ContactsHomeView(workspaceId: activeWorkspace.id)
                  else
                    const SizedBox.shrink(),
                  if (_visitedTabs.contains(2))
                    WorkspaceToolsScreen(workspaceId: activeWorkspace.id)
                  else
                    const SizedBox.shrink(),
                  if (_visitedTabs.contains(3))
                    SettingsTab(
                      workspaceName: activeWorkspace.name,
                      userName: userProfile?.displayName ?? '',
                      userAvatarUrl: userProfile?.avatarUrl,
                      userGender: userProfile?.gender,
                      userEmail: userProfile?.email,
                      notificationEnabled: _notificationEnabled,
                      compactMode: _compactMode,
                      soundLevel: appSettings.soundVolume,
                      textScalePreview: appTextScaleToSlider(
                        appSettings.textScale,
                      ),
                      onProfileTap: () => context.push('/profile'),
                      onAdvancedTap: () => context.push('/settings'),
                      // Luôn mở được danh sách workspace (kể cả khi chỉ có 1:
                      // xem workspace đang dùng, bấm Tải lại khi vừa được mời
                      // thêm); chữ "Chuyển workspace" chỉ khi có từ 2 (2.4).
                      canSwitchWorkspace: workspaceState.canSwitchWorkspace,
                      onWorkspaceTap: () => context.push('/workspaces'),
                      // Máy chủ cũ không trả capability → ẩn (2.2).
                      onQrLoginTap: organization?.capabilities.qrLogin == true
                          ? () => context.push('/qr-login')
                          : null,
                      onAdminPanelTap: adminPanelTarget == null
                          ? null
                          : () => unawaited(_openAdminPanel(adminPanelTarget)),
                      onLogoutTap: _confirmAndLogout,
                      onNotificationChanged: (value) {
                        setState(() => _notificationEnabled = value);
                      },
                      onCompactChanged: (value) =>
                          setState(() => _compactMode = value),
                      // Kéo là áp dụng ngay (cỡ chữ cả app đổi theo) và lưu
                      // lại; thả tay khỏi Âm lượng thì phát thử chuông.
                      onSoundChanged: (value) => _updateAppSettings(
                        (current) => current.copyWith(
                          soundVolume: normalizeAppSoundVolume(value),
                        ),
                      ),
                      onSoundChangeEnd: (value) => unawaited(
                        CallTonePlayer.preview(normalizeAppSoundVolume(value)),
                      ),
                      onTextScaleChanged: (value) => _updateAppSettings(
                        (current) => current.copyWith(
                          textScale: appTextScaleFromSlider(value),
                        ),
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Lưu Âm lượng / Cỡ chữ vào kho cài đặt (app áp dụng ngay). Kéo qua cùng
  /// một nấc thì không ghi lại.
  void _updateAppSettings(AppSettings Function(AppSettings current) change) {
    final current = ref.read(appSettingsControllerProvider).settings;
    final next = change(current);
    if (next.soundVolume == current.soundVolume &&
        next.textScale == current.textScale) {
      return;
    }
    unawaited(ref.read(appSettingsControllerProvider.notifier).update(next));
  }

  void _ensureShareIntentListener(String workspaceId) {
    if (_shareIntentWorkspaceId == workspaceId &&
        _shareIntentSubscription != null) {
      return;
    }
    _shareIntentWorkspaceId = workspaceId;
    unawaited(_shareIntentSubscription?.cancel());
    final service = ref.read(chatShareIntentServiceProvider);
    unawaited(service.start());
    _shareIntentSubscription = service.payloads.listen((payload) {
      if (!mounted || _shareIntentWorkspaceId != workspaceId) {
        return;
      }
      unawaited(_handleChatSharePayload(workspaceId, payload));
    });
  }

  Future<void> _handleChatSharePayload(
    String workspaceId,
    ChatSharePayload payload,
  ) async {
    if (payload.isEmpty) {
      return;
    }
    final result = await ref
        .read(loadConversationHomeUseCaseProvider)
        .execute(workspaceId: workspaceId);
    if (!mounted || _shareIntentWorkspaceId != workspaceId) {
      return;
    }
    final data = result.valueOrNull;
    if (data == null) {
      // Chưa nhận nội dung (`take`): phiên hết hạn thì app về màn đăng nhập, vào
      // lại Home vẫn còn để chọn nơi gửi.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.failureOrNull?.message ??
                tr(
                  'Chưa thể tải danh sách cuộc trò chuyện.',
                  'Could not load the conversation list.',
                ),
          ),
        ),
      );
      return;
    }
    if (!ref.read(chatShareIntentServiceProvider).take(payload)) {
      return;
    }
    final targets = _shareTargets(data);
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Chưa có cuộc trò chuyện để gửi vào.',
              'No conversation to send to yet.',
            ),
          ),
        ),
      );
      return;
    }

    final selected = await showWebTuiSheet<ConversationSummary>(
      context: context,
      builder: (context) =>
          _ShareTargetPickerSheet(payload: payload, targets: targets),
    );
    if (!mounted || selected == null) {
      return;
    }
    ref
        .read(pendingChatShareProvider.notifier)
        .put(
          workspaceId: workspaceId,
          channelId: selected.channelId,
          payload: payload,
        );
    context.push(_conversationLocation(selected), extra: selected);
  }

  List<ConversationSummary> _shareTargets(ConversationHomeData data) {
    final byChannelId = <String, ConversationSummary>{};
    for (final item in data.conversations) {
      final channelId = item.channelId.trim();
      // Nhóm chỉ cho trưởng / phó nhóm nhắn mà mình không được nhắn: bỏ.
      if (channelId.isNotEmpty && item.canPost) {
        byChannelId[channelId] = item;
      }
    }
    for (final item in data.channels) {
      final channelId = item.channelId.trim();
      if (channelId.isNotEmpty && item.isMember && item.canPost) {
        byChannelId[channelId] = item;
      }
    }
    final targets = [
      for (final item in byChannelId.values)
        if (!isHiddenSystemChannel(item)) item,
    ];
    targets.sort((left, right) => right.updatedAt.compareTo(left.updatedAt));
    return targets;
  }

  String _conversationLocation(ConversationSummary conversation) {
    return Uri(
      path: '/conversations/${conversation.channelId}',
      queryParameters: {
        'workspaceId': conversation.workspaceId,
        'title': conversation.title,
        if (conversation.avatarUrl?.trim().isNotEmpty == true)
          'avatarUrl': conversation.avatarUrl!.trim(),
        if (conversation.gender?.trim().isNotEmpty == true)
          'gender': conversation.gender!.trim(),
        if (conversation.peerUserId?.trim().isNotEmpty == true)
          'peerUserId': conversation.peerUserId!.trim(),
        if (conversation.participantIds.isNotEmpty)
          'participantIds': conversation.participantIds.join(','),
      },
    ).toString();
  }

  void _ensureQuickReplyListener(String workspaceId) {
    if (_quickReplyWorkspaceId == workspaceId &&
        _quickReplySubscription != null) {
      return;
    }
    _quickReplyWorkspaceId = workspaceId;
    unawaited(_quickReplySubscription?.cancel());
    _quickReplySubscription = ScopedLocalNotificationService
        .instance
        .quickReplies
        .listen((reply) {
          if (!mounted || _quickReplyWorkspaceId != workspaceId) {
            return;
          }
          unawaited(_sendQuickReply(workspaceId, reply));
        });
    unawaited(_drainBackgroundQuickReplies(workspaceId));
  }

  void _ensureApprovalActionListener(String workspaceId) {
    if (_approvalActionWorkspaceId == workspaceId &&
        _approvalActionSubscription != null) {
      return;
    }
    _approvalActionWorkspaceId = workspaceId;
    unawaited(_approvalActionSubscription?.cancel());
    _approvalActionSubscription = ScopedLocalNotificationService
        .instance
        .approvalActions
        .listen((action) {
          if (!mounted) return;
          unawaited(_decideFromNotification([action]));
        });
    unawaited(_drainBackgroundApprovalActions());
  }

  /// Lấy quyết định isolate nền đã lưu rồi gửi. Lượt đang chạy thì dùng lại,
  /// tránh hai lượt cùng đọc kho và gửi trùng. Bộ gửi tạo trước khi lấy ra
  /// khỏi kho nên màn hình đóng giữa chừng cũng không làm mất quyết định.
  Future<void> _drainBackgroundApprovalActions() {
    if (!mounted) return Future.value();
    final send = _approvalSender();
    return _approvalDrain ??= () async {
      try {
        final actions = await ScopedLocalNotificationService.instance
            .drainBackgroundApprovalActions();
        if (actions.isNotEmpty) await send(actions);
      } finally {
        _approvalDrain = null;
      }
    }();
  }

  Future<void> _decideFromNotification(
    List<ScopedNotificationApprovalAction> actions,
  ) {
    if (!mounted) return Future.value();
    return _approvalSender()(actions);
  }

  /// Bộ gửi quyết định, đọc provider ngay lúc gọi (khi màn còn mở).
  Future<void> Function(List<ScopedNotificationApprovalAction>)
  _approvalSender() {
    final handler = ApprovalNotificationActionHandler(
      decide: ref.read(decideApprovalRequestUseCaseProvider),
      report: ({required approvalId, required title, required body}) {
        return ScopedLocalNotificationService.instance.showApprovalResult(
          approvalId: approvalId,
          title: title,
          body: body,
        );
      },
    );
    final activeInstanceId = ref.read(activeInstanceScopeProvider).instanceId;
    return (actions) async {
      await handler.handleAll([
        for (final action in actions)
          (
            instanceId: action.instanceId,
            decidedAt: action.decidedAt,
            workspaceId: action.workspaceId,
            approvalId: action.approvalId,
            approve: action.approve,
          ),
      ], activeInstanceId: activeInstanceId);
      if (mounted) ref.invalidate(approvalListControllerProvider);
    };
  }

  Future<void> _drainBackgroundQuickReplies(String workspaceId) async {
    final replies = await ScopedLocalNotificationService.instance
        .drainBackgroundQuickReplies();
    if (!mounted || _quickReplyWorkspaceId != workspaceId) {
      return;
    }
    for (final reply in replies) {
      await _sendQuickReply(workspaceId, reply);
    }
  }

  Future<void> _sendQuickReply(
    String activeWorkspaceId,
    ScopedNotificationQuickReply reply,
  ) async {
    if (reply.workspaceId != activeWorkspaceId) {
      return;
    }
    final result = await ref
        .read(sendMessageUseCaseProvider)
        .execute(
          workspaceId: reply.workspaceId,
          channelId: reply.channelId,
          body: reply.body,
        );
    if (!mounted || _quickReplyWorkspaceId != activeWorkspaceId) {
      return;
    }
    if (result.isSuccess) {
      ref.invalidate(conversationHomeControllerProvider(activeWorkspaceId));
      ref.invalidate(notificationCenterControllerProvider(activeWorkspaceId));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.failureOrNull?.message ??
              tr(
                'Chưa gửi được trả lời nhanh.',
                'Could not send the quick reply.',
              ),
        ),
      ),
    );
  }

  Future<void> _registerPushWorkspace(String workspaceId) async {
    try {
      await ref
          .read(pushNotificationServiceProvider)
          .registerForWorkspace(workspaceId);
    } on Object {
      if (!mounted || _pushRegisteredWorkspaceId != workspaceId) return;
      _pushRegistrationRetryTimer?.cancel();
      _pushRegistrationRetryTimer = Timer(const Duration(seconds: 5), () {
        if (!mounted || _pushRegisteredWorkspaceId != workspaceId) return;
        setState(() => _pushRegisteredWorkspaceId = null);
      });
      return;
    }
    if (!mounted || _pushRegisteredWorkspaceId != workspaceId) return;
    _offerNotificationPermissionWhenReady(workspaceId);
  }

  /// Mời bật thông báo sau khi đăng ký thiết bị xong. Chờ qua hộp Điều khoản
  /// (đang hiện thì hộp mời nằm khuất phía sau, người dùng không thấy).
  void _offerNotificationPermissionWhenReady(String workspaceId) {
    if (_notificationOfferStarted) return;
    if (ref.read(legalAcceptanceControllerProvider).canCreateUserContent) {
      unawaited(_offerNotificationPermission(workspaceId));
      return;
    }
    _legalReadySubscription ??= ref.listenManual<LegalAcceptanceState>(
      legalAcceptanceControllerProvider,
      (_, next) {
        if (!next.canCreateUserContent) return;
        _legalReadySubscription?.close();
        _legalReadySubscription = null;
        final current = _pushRegisteredWorkspaceId;
        if (current != null) {
          unawaited(_offerNotificationPermission(current));
        }
      },
    );
  }

  /// Không có quyền thông báo thì máy chủ không đánh thức được app đang tắt
  /// (cuộc gọi đến không đổ chuông), nên mời người dùng bật. Hộp hỏi quyền của
  /// hệ điều hành chỉ hiện khi người dùng bấm "Cho phép".
  Future<void> _offerNotificationPermission(String workspaceId) async {
    if (_notificationOfferStarted || !mounted) return;
    _notificationOfferStarted = true;
    final NotificationOfferOutcome outcome;
    try {
      final push = ref.read(pushNotificationServiceProvider);
      outcome = await runNotificationPermissionOffer(
        readPermissionStatus: push.permissionStatusForOffer,
        readLastAnswer: () => ref.read(notificationOfferStoreProvider).read(),
        saveAnswer: (record) =>
            ref.read(notificationOfferStoreProvider).save(record),
        askUser: () async {
          if (!mounted || _pushRegisteredWorkspaceId != workspaceId) {
            return null;
          }
          return showWebTuiConfirmDialog(
            context,
            title: tr(
              'Nhận cuộc gọi khi tắt app',
              'Receive calls when the app is closed',
            ),
            message: tr(
              'Cho phép thông báo để điện thoại đổ chuông khi có người gọi '
                  'và báo tin nhắn mới, kể cả khi bạn đã thoát app.',
              'Allow notifications so your phone rings for calls and alerts '
                  'you to new messages, even after you leave the app.',
            ),
            confirmLabel: tr('Cho phép', 'Allow'),
            cancelLabel: tr('Để sau', 'Later'),
            icon: WebTuiIcons.phoneIncoming,
          );
        },
        requestPermission: () =>
            push.requestNotificationPermissionForWorkspace(workspaceId),
        now: DateTime.now,
      );
    } on Object {
      // Lời mời chỉ là gợi ý: lỗi đọc / ghi không được làm hỏng màn hình chính.
      return;
    }
    if (outcome == NotificationOfferOutcome.skipped || !mounted) return;
    ref.invalidate(notificationPermissionStatusProvider);
    final message = switch (outcome) {
      NotificationOfferOutcome.granted => tr(
        'Đã bật thông báo.',
        'Notifications turned on.',
      ),
      NotificationOfferOutcome.denied => tr(
        'Thông báo đang bị tắt trong cài đặt điện thoại. Hãy bật lại để nhận '
            'cuộc gọi khi không mở app.',
        'Notifications are turned off in your phone settings. Turn them on to '
            'receive calls when the app is closed.',
      ),
      NotificationOfferOutcome.unknown => tr(
        'Chưa bật được thông báo. Thử lại trong Cài đặt > Thông báo.',
        'Could not turn on notifications. Try again in Settings > Notifications.',
      ),
      NotificationOfferOutcome.skipped ||
      NotificationOfferOutcome.later => null,
    };
    if (message == null) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _activatePresence(String workspaceId) {
    _presenceWorkspaceId = workspaceId;
    _presenceTimer?.cancel();
    unawaited(_setPresence(workspaceId, ConversationPresence.online));
    _presenceTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(_setPresence(workspaceId, ConversationPresence.online));
    });
  }

  Future<void> _setPresence(
    String workspaceId,
    ConversationPresence status,
  ) async {
    try {
      await ref
          .read(updatePresenceUseCaseProvider)
          .execute(workspaceId: workspaceId, status: status);
    } on Object {
      // Presence must never block navigation or messaging.
    }
  }

  /// Nút soạn ở hộp thư gộp: nhắn riêng (chọn người ở tab Bạn bè) hoặc tạo
  /// nhóm mới.
  Future<void> _showComposeOptions() async {
    final choice = await showWebTuiSheet<String>(
      context: context,
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          WebTuiSheetHeader(title: tr('Soạn mới', 'New')),
          WebTuiSheetActionTile(
            icon: WebTuiIcons.newMessage,
            title: tr('Tin nhắn mới', 'New message'),
            subtitle: tr(
              'Chọn một người trong workspace',
              'Choose someone in the workspace',
            ),
            onTap: () => Navigator.of(sheetContext).pop('direct'),
          ),
          WebTuiSheetActionTile(
            icon: WebTuiIcons.newGroup,
            title: tr('Tạo nhóm', 'Create group'),
            subtitle: tr(
              'Trò chuyện cùng nhiều người',
              'Chat with several people',
            ),
            onTap: () => Navigator.of(sheetContext).pop('group'),
          ),
          const SizedBox(height: WebTuiSpacing.md),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'group') {
      unawaited(context.push('/channels/new'));
      return;
    }
    setState(() {
      _tabIndex = 1;
      _visitedTabs.add(1);
    });
  }

  Future<void> _runWorkspaceCatchUp(
    String workspaceId, {
    bool force = false,
  }) async {
    if (_syncInFlight && !force) {
      return;
    }
    _syncInFlight = true;
    try {
      final result = await ref
          .read(catchUpWorkspaceSyncUseCaseProvider)
          .execute(
            workspaceId: workspaceId,
            onResetRequired: (_) => _reloadAfterSyncReset(workspaceId),
          );
      final page = result.valueOrNull;
      if (!mounted) {
        return;
      }
      if (page == null) {
        setState(() => _networkDegraded = true);
        return;
      }
      if (_networkDegraded) {
        setState(() => _networkDegraded = false);
        // Có mạng lại: gửi tin còn nằm trong hàng chờ.
        _drainMessageOutbox(workspaceId);
      }
      if (page.events.isEmpty) {
        return;
      }
      ref.invalidate(notificationCenterControllerProvider(workspaceId));
      ref.invalidate(conversationHomeControllerProvider(workspaceId));
    } on Object {
      if (mounted) {
        setState(() => _networkDegraded = true);
      }
      return;
    } finally {
      _syncInFlight = false;
    }
  }

  /// Máy chủ báo con trỏ đồng bộ đã bị dọn (`reset_required`): tải lại danh
  /// sách hội thoại, báo phòng đang mở tải lại tin mới nhất. Tải lại lỗi thì
  /// ném lỗi để use case giữ con trỏ cũ (lần sau đặt lại tiếp).
  Future<void> _reloadAfterSyncReset(String workspaceId) async {
    if (!mounted) {
      throw StateError(
        tr(
          'Màn hình đã đóng trước khi tải lại.',
          'The screen was closed before reloading.',
        ),
      );
    }
    final reloaded = await ref
        .read(conversationHomeControllerProvider(workspaceId).notifier)
        .syncSilently();
    if (!mounted) {
      throw StateError(
        tr(
          'Màn hình đã đóng trước khi tải lại.',
          'The screen was closed before reloading.',
        ),
      );
    }
    ref.invalidate(notificationCenterControllerProvider(workspaceId));
    ref.read(workspaceRefreshSignalProvider).notifyReset(workspaceId);
    if (!reloaded) {
      throw StateError(
        tr(
          'Không tải lại được danh sách hội thoại.',
          'Could not reload the conversation list.',
        ),
      );
    }
  }

  void _drainMessageOutbox(String workspaceId) {
    try {
      unawaited(
        ref.read(messageOutboxDispatcherProvider).drainWorkspace(workspaceId),
      );
    } on Object {
      // Hàng chờ vẫn được gửi lại ở lần kích hoạt sau.
    }
  }

  void _pauseMessageOutboxRetry() {
    try {
      ref.read(messageOutboxDispatcherProvider).pauseAutoRetry();
    } on Object {
      // Provider có thể đã bị huỷ khi đổi máy chủ.
    }
  }

  /// Mã máy đã đăng ký push (theo instance đang dùng), nhớ tạm trong màn.
  Future<String?> _localCallDeviceId() async {
    final String scopeId;
    try {
      scopeId = ref.read(activeInstanceScopeProvider).storageId;
    } on Object {
      return null;
    }
    final cached = _callDeviceId;
    if (cached != null && cached.scopeId == scopeId) return cached.deviceId;
    final resolved = await ref
        .read(resolveCallDeviceIdUseCaseProvider)
        .execute();
    if (resolved != null) {
      _callDeviceId = (scopeId: scopeId, deviceId: resolved);
    }
    return resolved;
  }

  void _listenPushTargets() {
    final service = ref.read(pushNotificationServiceProvider);
    // Biết thêm một cuộc gọi đi của máy này (vd. kết quả tạo cuộc gọi về sau
    // `CallInvited`): nếu hộp "Cuộc gọi đến" đang hiện cho nó thì đóng ngay.
    _outgoingCallSubscription ??= ref
        .read(outgoingCallRegistryProvider)
        .registered
        .listen((callId) {
          _notRingingCallIds.add(callId);
          if (_ringingDialogCallId == callId) {
            unawaited(_dismissRingingCall(callId));
          }
        });
    _nativeCallSubscription ??= NativeIncomingCallService.actions.listen((
      action,
    ) {
      if (!mounted) {
        return;
      }
      unawaited(_handleNativeIncomingCallAction(action));
    });
    // Như Signal / WhatsApp: chuẩn bị trong lúc chuông reo. Giao diện gốc vừa
    // đổ chuông (máy khoá / app nền) thì kiểm và nối lại realtime ngay, để
    // lúc người dùng bấm Nghe kết nối đã sẵn, không phải chờ.
    _nativeRingingSubscription ??= NativeIncomingCallService.ringing.listen((
      target,
    ) {
      if (!mounted) return;
      _prepareRealtime(target.workspaceId);
    });
    _notificationOpenSubscription ??= service.openedTargets.listen((target) {
      if (!mounted) {
        return;
      }
      if (target.isDeviceApprovalRequest) {
        _openDeviceApprovalReview(target.sessionId);
      } else if (_handleGroupCallTarget(target)) {
        // Gọi nhóm: chuông / tắt chuông do bộ điều phối xử lý; mở từ thông
        // báo thì hỏi lại máy chủ các cuộc còn đổ chuông.
        unawaited(_groupCalls.restoreRinging(target.workspaceId));
      } else if (target.isIncomingCall) {
        unawaited(_showIncomingCall(target));
      } else {
        _openNotificationTarget(target);
      }
    });
    _foregroundNotificationSubscription ??= service.foregroundTargets.listen((
      target,
    ) {
      if (!mounted) {
        return;
      }
      ref.invalidate(notificationCenterControllerProvider(target.workspaceId));
      if (target.isApprovalUpdate) {
        // Trạng thái yêu cầu của mình đã đổi: tải lại danh sách, không làm phiền.
        ref.invalidate(approvalListControllerProvider);
        return;
      }
      if (target.isDeviceApprovalRequest) {
        _openDeviceApprovalReview(target.sessionId);
        return;
      }
      if (_handleGroupCallTarget(target)) return;
      if (target.isIncomingCall) {
        unawaited(_showIncomingCall(target));
        return;
      }
      if (target.isMeeting) bumpMeetingCalendar(ref.read);
      if (target.isAnnouncement) bumpAnnouncements(ref.read);
      final location = locationForNotificationTarget(target);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Có thông báo mới', 'New notification')),
          action: location == null
              ? null
              : SnackBarAction(
                  label: tr('Mở', 'Open'),
                  onPressed: () => context.push(location),
                ),
        ),
      );
    });
  }

  /// Đã đăng nhập và có workspace: gửi báo lỗi app sập từ các lần chạy trước
  /// (chỉ khi máy chủ có cờ). Lỗi ở đây không được ảnh hưởng gì khác.
  Future<void> _syncClientErrors(String workspaceId) async {
    try {
      final discovery = ref.read(activeServerDiscoveryProvider);
      if (discovery == null) return;
      final userId = await ref
          .read(resolveCurrentUserIdUseCaseProvider)
          .execute();
      if (!mounted || userId == null) return;
      // Gắn báo lỗi với đúng tài khoản / máy chủ / workspace này: báo cáo chỉ
      // được gửi bằng chính phiên đã ghi ra nó.
      await syncClientErrors(
        reporter: ref.read(clientErrorReporterProvider),
        api: ref.read(apiTransportProvider),
        capabilities: discovery.capabilities,
        session: ClientErrorSession(
          instanceScopeId: discovery.instanceScope.storageId,
          userId: userId,
          workspaceId: workspaceId,
        ),
      );
    } on Object {
      // Lần mở app sau gửi lại.
    }
  }

  void _openNotificationTarget(NotificationTarget target) {
    final location = locationForNotificationTarget(target);
    if (location != null) {
      context.push(location);
    }
  }

  /// Cuộc gọi không dành cho người dùng này (gọi đi từ máy khác): bỏ qua các
  /// lần báo sau (polling 8 giây một lần).
  final Set<String> _notRingingCallIds = <String>{};

  Future<void> _showIncomingCall(NotificationTarget target) async {
    final callId = target.callId?.trim();
    if (!mounted || callId == null || callId.isEmpty) {
      return;
    }
    if (_activeIncomingCallId == callId ||
        _notRingingCallIds.contains(callId) ||
        _incomingCallDecision(callId) == IncomingCallDecision.alreadyHandled) {
      // Đã nghe cuộc này (màn gọi đang mở / giao diện gốc đã bấm nghe): không
      // hiện lại hộp "Cuộc gọi đến" từ realtime, thông báo đẩy hoặc polling.
      return;
    }
    final ringGate = ref.read(incomingCallRingGateProvider);
    if (ringGate.isOwnOutgoingCall(callId)) {
      // Cuộc gọi đi của chính máy này: không bao giờ hiện "Cuộc gọi đến".
      _notRingingCallIds.add(callId);
      return;
    }
    _activeIncomingCallId = callId;
    // Cuộc gọi tìm thấy qua thông báo / hỏi định kỳ (realtime có thể đang
    // chết): nối lại ngay trong lúc hộp "Cuộc gọi đến" đổ chuông.
    _prepareRealtime(target.workspaceId);
    var keepNativeAccepted = false;
    try {
      // Lỗi mạng tạm thời KHÔNG phải "cuộc gọi đã kết thúc": giữ chuông gốc
      // và thử lại vài lần; vẫn lỗi thì để nguyên (thông báo / hỏi định kỳ
      // sau sẽ mở lại hộp), không tắt CallKit.
      var initialResult = await ref
          .read(getCallUseCaseProvider)
          .execute(workspaceId: target.workspaceId, callId: callId);
      for (
        var attempt = 0;
        attempt < 2 &&
            mounted &&
            classifyCallLookup(initialResult) ==
                CallLookupOutcome.transientError;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!mounted) break;
        initialResult = await ref
            .read(getCallUseCaseProvider)
            .execute(workspaceId: target.workspaceId, callId: callId);
      }
      if (!mounted) {
        await NativeIncomingCallService.endCall(callId, remoteEnded: true);
        return;
      }
      final lookup = classifyCallLookup(initialResult);
      if (lookup == CallLookupOutcome.transientError) {
        // Người dùng đã bấm Nghe trên CallKit trong lúc đang thử lại: không
        // được bỏ rơi cuộc gọi (CallKit treo không tiếng).
        final channelId = target.channelId?.trim() ?? '';
        final retriesUsed = _nativeAcceptLookupRetries[callId] ?? 0;
        switch (incomingLookupFailureAction(
          nativeAccepted: _nativeAcceptedCallIds.contains(callId),
          hasCallContext: channelId.isNotEmpty,
          retriesUsed: retriesUsed,
        )) {
          case IncomingLookupFailureAction.keepRinging:
            return;
          case IncomingLookupFailureAction.openCallScreen:
            // Màn gọi tự nhận máy và chịu được lỗi tạm thời (máy chủ trả
            // 409 / 404 nếu cuộc gọi không còn thì màn tự báo rồi đóng).
            _nativeAcceptedCallIds.remove(callId);
            _nativeAcceptLookupRetries.remove(callId);
            await _pushIncomingCallScreen(
              workspaceId: target.workspaceId,
              channelId: channelId,
              callId: callId,
              title: target.callerName ?? tr('Cuộc gọi đến', 'Incoming call'),
              mode: target.callMode?.trim().toLowerCase() == CallMode.video.name
                  ? CallMode.video
                  : CallMode.audio,
            );
            return;
          case IncomingLookupFailureAction.retryLater:
            _nativeAcceptLookupRetries[callId] = retriesUsed + 1;
            keepNativeAccepted = true;
            Timer(const Duration(seconds: 2), () {
              if (mounted) unawaited(_showIncomingCall(target));
            });
            return;
          case IncomingLookupFailureAction.giveUp:
            _nativeAcceptLookupRetries.remove(callId);
            await NativeIncomingCallService.endCall(callId, remoteEnded: true);
            return;
        }
      }
      _nativeAcceptLookupRetries.remove(callId);
      final initialCall = initialResult.valueOrNull;
      if (lookup != CallLookupOutcome.ringing || initialCall == null) {
        await NativeIncomingCallService.endCall(callId, remoteEnded: true);
        return;
      }
      // Cuộc gọi đi của chính mình (máy này hoặc máy khác cùng tài khoản):
      // không đổ chuông, không báo gì lên máy chủ. Id người dùng lấy từ phiên
      // lưu trên máy, không phụ thuộc lần tải hồ sơ qua mạng.
      final shouldRing = await ringGate.shouldRing(initialCall);
      if (!mounted) return;
      if (!shouldRing || ringGate.isOwnOutgoingCall(callId)) {
        _notRingingCallIds.add(callId);
        await NativeIncomingCallService.endCallIfActive(
          callId,
          remoteEnded: true,
          incomingOnly: true,
        );
        return;
      }
      if (_notRingingCallIds.contains(callId)) return;
      switch (_incomingCallDecision(callId)) {
        case IncomingCallDecision.alreadyHandled:
          return;
        case IncomingCallDecision.rejectBusy:
          // Đang trong cuộc gọi khác: tự từ chối "busy", không hiện hộp, không
          // đổ chuông.
          await _rejectBusyIncomingCall(target.workspaceId, callId);
          return;
        case IncomingCallDecision.show:
          break;
      }
      if (!mounted) return;
      // Người gọi: tìm ngay trên máy (danh bạ, trò chuyện 1-1); chưa có thì
      // hiện màn trước rồi hỏi máy chủ thành viên cuộc trò chuyện để điền tên.
      final localCaller = _localIncomingCaller(initialCall);
      final caller = ValueNotifier<IncomingCaller?>(
        localCaller ?? _pushIncomingCaller(target, initialCall),
      );
      if (localCaller == null) {
        unawaited(_loadIncomingCaller(initialCall, caller));
      }
      final dismiss = ValueNotifier<_IncomingCallDialogResult?>(
        _nativeAcceptedCallIds.remove(callId)
            ? _IncomingCallDialogResult.accepted
            : null,
      );
      _ringingDialogCallId = callId;
      _ringingDialogDismiss = dismiss;
      final _IncomingCallDialogResult? choice;
      try {
        // Giao diện gốc đã bấm nghe trong lúc đang chuẩn bị: mở màn gọi luôn.
        choice = dismiss.value == _IncomingCallDialogResult.accepted
            ? _IncomingCallDialogResult.accepted
            : await showDialog<_IncomingCallDialogResult>(
                context: context,
                useRootNavigator: true,
                barrierDismissible: false,
                // Toàn màn hình, tràn mép (màn tự chừa vùng an toàn bên trong).
                useSafeArea: false,
                builder: (dialogContext) => _IncomingCallDialog(
                  caller: caller,
                  mode: initialCall.mode,
                  canMessage: initialCall.channelId.trim().isNotEmpty,
                  dismissSignal: dismiss,
                  checkStatus: () async {
                    final result = await ref
                        .read(getCallUseCaseProvider)
                        .execute(
                          workspaceId: target.workspaceId,
                          callId: callId,
                        );
                    // Lỗi mạng: chưa biết (giữ chuông); không còn cuộc gọi
                    // (404): coi như đã huỷ để đóng hộp.
                    return switch (classifyCallLookup(result)) {
                      CallLookupOutcome.transientError => null,
                      CallLookupOutcome.gone =>
                        result.valueOrNull?.status ?? CallStatus.cancelled,
                      _ => result.valueOrNull?.status,
                    };
                  },
                ),
              );
      } finally {
        // Không dispose `dismiss`: hộp thoại còn gỡ listener khi hiệu ứng đóng
        // chạy xong (sau khi future trả về).
        if (identical(_ringingDialogDismiss, dismiss)) {
          _ringingDialogCallId = null;
          _ringingDialogDismiss = null;
        }
      }
      switch (choice) {
        case _IncomingCallDialogResult.accepted:
          break;
        case _IncomingCallDialogResult.declined:
          await NativeIncomingCallService.endCall(callId);
          await ref
              .read(rejectCallUseCaseProvider)
              .execute(
                workspaceId: target.workspaceId,
                callId: callId,
                reason: 'declined',
              );
          return;
        case _IncomingCallDialogResult.message:
          // Từ chối như bình thường rồi mở trò chuyện với người gọi.
          await NativeIncomingCallService.endCall(callId);
          await ref
              .read(rejectCallUseCaseProvider)
              .execute(
                workspaceId: target.workspaceId,
                callId: callId,
                reason: 'declined',
              );
          if (mounted) _openCallerChat(initialCall, caller.value);
          return;
        case _IncomingCallDialogResult.timedOut:
          // Hết giờ đổ chuông trong app: tắt cả chuông gốc, báo máy chủ "nhỡ
          // máy" nếu cuộc gọi vẫn đang đổ chuông (như hết giờ ở CallKit).
          await NativeIncomingCallService.endCall(callId, remoteEnded: true);
          if (!mounted) return;
          final current =
              (await ref
                      .read(getCallUseCaseProvider)
                      .execute(workspaceId: target.workspaceId, callId: callId))
                  .valueOrNull;
          if (mounted && current?.status == CallStatus.ringing) {
            await ref
                .read(rejectCallUseCaseProvider)
                .execute(
                  workspaceId: target.workspaceId,
                  callId: callId,
                  reason: 'timeout',
                );
          }
          return;
        case _IncomingCallDialogResult.closedRemotely:
        case null:
          // Đã nhận ở máy khác / người gọi huỷ / máy chủ đổi trạng thái: hộp
          // thoại tự đóng thì vẫn tắt chuông gốc, không gửi gì thêm.
          await NativeIncomingCallService.endCall(callId, remoteEnded: true);
          return;
      }
      await _pushIncomingCallScreen(
        workspaceId: initialCall.workspaceId,
        channelId: initialCall.channelId,
        callId: initialCall.id,
        title:
            caller.value?.name ??
            target.callerName ??
            tr('Cuộc gọi đến', 'Incoming call'),
        mode: initialCall.mode,
      );
    } finally {
      // Đang hẹn thử lại sau khi đã bấm nghe native: giữ dấu "đã nghe" để
      // lượt sau mở thẳng màn gọi.
      if (!keepNativeAccepted) _nativeAcceptedCallIds.remove(callId);
      if (_activeIncomingCallId == callId) {
        _activeIncomingCallId = null;
      }
    }
  }

  /// Số lượt đã thử lại đọc cuộc gọi sau khi bấm nghe native mà lỗi tạm thời.
  final Map<String, int> _nativeAcceptLookupRetries = <String, int>{};

  /// Mở màn gọi cho cuộc gọi đến (màn gọi tự nhận máy trên máy chủ).
  Future<void> _pushIncomingCallScreen({
    required String workspaceId,
    required String channelId,
    required String callId,
    required String title,
    required CallMode mode,
  }) async {
    if (!mounted) return;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => WebRtcCallScreen(
          workspaceId: workspaceId,
          channelId: channelId,
          callId: callId,
          title: title,
          mode: mode,
          incoming: true,
          onConnected: () => NativeIncomingCallService.markConnected(callId),
          onLeave: () async {
            await NativeIncomingCallService.endCall(callId);
            ref.invalidate(chatRoomControllerProvider);
            ref.invalidate(conversationHomeControllerProvider(workspaceId));
            ref.invalidate(notificationCenterControllerProvider(workspaceId));
          },
        ),
      ),
    );
  }

  IncomingCallDecision _incomingCallDecision(String callId) {
    return decideIncomingCall(
      callId: callId,
      activeCallIds: ref.read(activeCallTrackerProvider),
      nativeAcceptPending:
          NativeIncomingCallService.hasPendingAccept(callId) &&
          !_nativeAcceptedCallIds.contains(callId),
    );
  }

  /// Máy này đang trong cuộc gọi khác: tắt giao diện gốc của cuộc mới (nếu có)
  /// và từ chối với lý do "busy" (người gọi thấy "Người nhận đang bận").
  Future<void> _rejectBusyIncomingCall(
    String workspaceId,
    String callId,
  ) async {
    _notRingingCallIds.add(callId);
    await NativeIncomingCallService.endCallIfActive(
      callId,
      remoteEnded: true,
      incomingOnly: true,
    );
    await ref
        .read(rejectCallUseCaseProvider)
        .execute(
          workspaceId: workspaceId,
          callId: callId,
          reason: callBusyRejectReason,
        );
  }

  /// Người gọi tìm được trên máy: danh bạ / thành viên đã tải, trò chuyện 1-1.
  IncomingCaller? _localIncomingCaller(CallSession call) {
    final home = ref.read(conversationHomeControllerProvider(call.workspaceId));
    return findIncomingCaller(
      initiatorUserId: call.initiatorUserId,
      channelId: call.channelId,
      people: [...home.contacts, ...home.workspaceMembers],
      conversations: home.conversations,
    );
  }

  /// Tên người gọi có sẵn trong push (`caller_name`), dùng tạm khi chưa tra
  /// được trên máy.
  IncomingCaller? _pushIncomingCaller(
    NotificationTarget target,
    CallSession call,
  ) {
    final name = target.callerName?.trim() ?? '';
    if (name.isEmpty) return null;
    return IncomingCaller(name: name, userId: call.initiatorUserId);
  }

  /// Hỏi máy chủ thành viên của cuộc trò chuyện để lấy tên + ảnh người gọi
  /// (sự kiện cuộc gọi đến chỉ có mã người gọi). Lỗi / chậm thì giữ nguyên.
  Future<void> _loadIncomingCaller(
    CallSession call,
    ValueNotifier<IncomingCaller?> caller,
  ) async {
    if (call.channelId.trim().isEmpty) return;
    try {
      final result = await ref
          .read(listChannelMembersUseCaseProvider)
          .execute(workspaceId: call.workspaceId, channelId: call.channelId)
          .timeout(const Duration(seconds: 8));
      final found = findIncomingCaller(
        initiatorUserId: call.initiatorUserId,
        channelId: call.channelId,
        members: result.valueOrNull ?? const [],
      );
      if (found != null) caller.value = found.mergedWith(caller.value);
    } on Object {
      // Giữ tên đang có (push) hoặc chữ "Cuộc gọi đến".
    }
  }

  /// Nút "Nhắn tin" trên màn cuộc gọi đến: mở trò chuyện 1-1 với người gọi.
  void _openCallerChat(CallSession call, IncomingCaller? caller) {
    final avatarUrl = caller?.avatarUrl?.trim() ?? '';
    final gender = caller?.gender?.trim() ?? '';
    unawaited(
      context.push(
        Uri(
          path: '/conversations/${call.channelId}',
          queryParameters: {
            'workspaceId': call.workspaceId,
            'title': caller?.name ?? tr('Trò chuyện', 'Chat'),
            'kind': ConversationKind.direct.name,
            'peerUserId': call.initiatorUserId,
            if (avatarUrl.isNotEmpty) 'avatarUrl': avatarUrl,
            if (gender.isNotEmpty) 'gender': gender,
          },
        ).toString(),
      ),
    );
  }

  Future<void> _handleNativeIncomingCallAction(
    NativeIncomingCallAction action,
  ) async {
    if (!_nativeCallActionsInFlight.add(action.actionId)) return;
    try {
      // iPhone còn khoá (bấm Nghe / Từ chối trên màn khoá): mọi lệnh gọi máy
      // chủ cần mã đăng nhập trong keychain đang khoá. Chờ mở khoá rồi mới xử
      // lý, không đốt hết các lượt thử lại (khoảng 75 giây) rồi bỏ lần Nghe.
      await const ProtectedDataGate().waitUntilAvailable();
      if (!mounted) return;
      final activeInstance = ref
          .read(activeServerDiscoveryProvider)
          ?.instanceScope;
      if (activeInstance == null ||
          !nativeCallActionMatchesInstance(
            action: action,
            activeInstance: activeInstance,
          )) {
        final callId = action.target.callId?.trim();
        if (callId != null && callId.isNotEmpty) {
          await NativeIncomingCallService.endCall(callId);
        }
        await NativeIncomingCallService.acknowledge(action);
        return;
      }
      if (action.target.isGroupCall) {
        if (await _handleNativeGroupCallAction(action)) {
          await NativeIncomingCallService.acknowledge(action);
        } else {
          NativeIncomingCallService.retryLater(action);
        }
        return;
      }
      final handled = switch (action.type) {
        NativeIncomingCallActionType.accept => _acceptNativeIncomingCall(
          action.target,
        ),
        NativeIncomingCallActionType.decline => _rejectNativeIncomingCall(
          action.target,
          reason: 'declined',
        ),
        NativeIncomingCallActionType.timeout => _rejectNativeIncomingCall(
          action.target,
          reason: 'timeout',
        ),
        NativeIncomingCallActionType.ended => _endNativeIncomingCall(
          action.target,
        ),
      };
      if (await handled) {
        await NativeIncomingCallService.acknowledge(action);
      } else {
        NativeIncomingCallService.retryLater(action);
      }
    } on Object {
      // Keep the native action durable. It will replay after connectivity,
      // authentication, or the selected workspace becomes ready again.
      NativeIncomingCallService.retryLater(action);
    } finally {
      _nativeCallActionsInFlight.remove(action.actionId);
    }
  }

  Future<bool> _acceptNativeIncomingCall(NotificationTarget target) async {
    final callId = target.callId?.trim();
    if (!mounted || callId == null || callId.isEmpty) {
      return false;
    }
    switch (decideNativeAccept(
      callId: callId,
      activeCallIds: ref.read(activeCallTrackerProvider),
      inAppFlowCallId: _activeIncomingCallId,
    )) {
      case NativeAcceptRoute.alreadyOpen:
        return true;
      case NativeAcceptRoute.handOverToInAppFlow:
        // Hộp "Cuộc gọi đến" trong app đang (sắp) hiện cho đúng cuộc này: đóng
        // hộp với kết quả "đã nghe", luồng đó mở màn gọi đúng một lần.
        _nativeAcceptedCallIds.add(callId);
        if (_ringingDialogCallId == callId) {
          _ringingDialogDismiss?.value = _IncomingCallDialogResult.accepted;
        }
        return true;
      case NativeAcceptRoute.rejectBusy:
        return _rejectBusyNativeAccept(target, callId);
      case NativeAcceptRoute.openCallScreen:
        break;
    }
    _activeIncomingCallId = callId;
    try {
      final currentResult = await ref
          .read(getCallUseCaseProvider)
          .execute(workspaceId: target.workspaceId, callId: callId);
      final currentCall = currentResult.valueOrNull;
      if (currentCall == null) {
        if (currentResult.failureOrNull?.kind == FailureKind.notFound) {
          await NativeIncomingCallService.endCall(callId);
          return true;
        }
        return false;
      }
      if (currentCall.isTerminal) {
        await NativeIncomingCallService.endCall(callId);
        return true;
      }
      if (nativeCallActionIsStaleForOtherDevice(
        current: currentCall,
        localDeviceId: await _localCallDeviceId(),
      )) {
        // Đã nhận ở máy khác: chỉ tắt giao diện gốc, không mở màn gọi.
        await NativeIncomingCallService.endCall(callId, remoteEnded: true);
        return true;
      }

      if (!mounted) {
        return false;
      }
      await Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => WebRtcCallScreen(
            workspaceId: currentCall.workspaceId,
            channelId: currentCall.channelId,
            callId: currentCall.id,
            title: target.callerName ?? tr('Cuộc gọi đến', 'Incoming call'),
            mode: currentCall.mode,
            incoming: true,
            onConnected: () =>
                NativeIncomingCallService.markConnected(currentCall.id),
            onLeave: () async {
              await NativeIncomingCallService.endCall(currentCall.id);
              ref.invalidate(chatRoomControllerProvider);
              ref.invalidate(
                conversationHomeControllerProvider(currentCall.workspaceId),
              );
              ref.invalidate(
                notificationCenterControllerProvider(currentCall.workspaceId),
              );
            },
          ),
        ),
      );
      return true;
    } finally {
      if (_activeIncomingCallId == callId) {
        _activeIncomingCallId = null;
      }
    }
  }

  /// Bấm nghe ở giao diện gốc khi màn gọi của cuộc khác đang mở: tắt giao diện
  /// gốc của cuộc mới, từ chối "busy" nếu nó vẫn đổ chuông.
  Future<bool> _rejectBusyNativeAccept(
    NotificationTarget target,
    String callId,
  ) async {
    _notRingingCallIds.add(callId);
    await NativeIncomingCallService.endCall(callId, remoteEnded: true);
    final currentResult = await ref
        .read(getCallUseCaseProvider)
        .execute(workspaceId: target.workspaceId, callId: callId);
    final current = currentResult.valueOrNull;
    if (current == null) {
      return currentResult.failureOrNull?.kind == FailureKind.notFound;
    }
    if (current.status != CallStatus.ringing) return true;
    final result = await ref
        .read(rejectCallUseCaseProvider)
        .execute(
          workspaceId: target.workspaceId,
          callId: callId,
          reason: callBusyRejectReason,
        );
    if (result.isSuccess) return true;
    return _isCallConfirmedTerminal(target.workspaceId, callId);
  }

  Future<bool> _rejectNativeIncomingCall(
    NotificationTarget target, {
    required String reason,
  }) async {
    final callId = target.callId?.trim();
    if (callId == null || callId.isEmpty) {
      return false;
    }
    await NativeIncomingCallService.endCall(callId);
    final currentResult = await ref
        .read(getCallUseCaseProvider)
        .execute(workspaceId: target.workspaceId, callId: callId);
    final current = currentResult.valueOrNull;
    if (current == null) {
      return currentResult.failureOrNull?.kind == FailureKind.notFound;
    }
    if (current.isTerminal) return true;
    if (nativeCallActionIsStaleForOtherDevice(
      current: current,
      localDeviceId: await _localCallDeviceId(),
    )) {
      return true;
    }
    if (nativeRejectActionIsStaleAfterAcceptance(
      reason: reason,
      currentStatus: current.status,
    )) {
      return true;
    }
    final result = current.status == CallStatus.ringing
        ? await ref
              .read(rejectCallUseCaseProvider)
              .execute(
                workspaceId: target.workspaceId,
                callId: callId,
                reason: reason,
              )
        : await ref
              .read(endCallUseCaseProvider)
              .execute(
                workspaceId: target.workspaceId,
                callId: callId,
                currentStatus: current.status,
                reason: reason,
              );
    if (result.isSuccess) return true;
    return _isCallConfirmedTerminal(target.workspaceId, callId);
  }

  /// Mở màn duyệt thiết bị (từ WS `DeviceApprovalRequested` hoặc push
  /// `device_approval_requested`). Màn tự tải dữ liệu từ máy chủ, không tin
  /// payload; mỗi phiên chỉ mở một lần.
  void _openDeviceApprovalReview(String? sessionId) {
    final id = sessionId?.trim() ?? '';
    if (!mounted ||
        !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id) ||
        !_openedDeviceApprovals.add(id)) {
      return;
    }
    ref.invalidate(pendingDeviceApprovalsProvider);
    unawaited(context.push(deviceApprovalReviewLocation(id)));
  }

  /// Cài đặt > Trang quản trị: mở trang quản trị (web, đăng nhập riêng một lần,
  /// app nhớ phiên) ngay trong app; nút "Về giao diện chat" của trang gửi
  /// `webtui://chat` (nhờ `from=app`) và màn tự đóng. Nền tảng không có WebView
  /// hoặc địa chỉ không phải https thì mở bằng trình duyệt như trước.
  Future<void> _openAdminPanel(Uri uri) async {
    if (ref.read(adminWebPageProvider) != null) {
      unawaited(context.push<void>(adminWebRoutePath));
      return;
    }
    final opened = await ref
        .read(externalUrlLauncherProvider)
        .open(uri.toString());
    if (opened || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Không mở được trang quản trị.',
            'Could not open the admin dashboard.',
          ),
        ),
      ),
    );
  }

  /// Hỏi xác nhận rồi đăng xuất; chạm nhiều lần chỉ chạy một lần.
  Future<void> _confirmAndLogout() async {
    if (_loggingOut) return;
    _loggingOut = true;
    try {
      final confirmed = await showWebTuiConfirmDialog(
        context,
        title: tr('Đăng xuất?', 'Log out?'),
        message: tr(
          'Bạn sẽ cần đăng nhập lại để tiếp tục dùng ứng dụng.',
          'You will need to sign in again to keep using the app.',
        ),
        confirmLabel: tr('Đăng xuất', 'Log out'),
        cancelLabel: tr('Huỷ', 'Cancel'),
        destructive: true,
      );
      if (!confirmed || !mounted) return;
      await ref.read(sessionTerminationCoordinatorProvider).runVoluntaryLogout(
        () async {
          try {
            await ref.read(pushNotificationServiceProvider).unregister();
          } on Object {
            // Logout must still clear the local session when push cleanup fails.
          }
          await ref.read(logoutUseCaseProvider).execute();
        },
      );
      // Tự đăng xuất không phải phiên hết hạn: không để lại băng cảnh báo.
      ref.read(loginNoticeProvider.notifier).state = null;
      ref.invalidate(authAccessTokenProvider);
      if (mounted) context.go('/login');
    } finally {
      _loggingOut = false;
    }
  }

  void _listenIncomingCalls(String workspaceId) {
    unawaited(_incomingCallRealtimeSubscription?.cancel());
    _incomingCallRealtimeSubscription = ref
        .read(incomingCallRealtimeRepositoryProvider)
        .subscribeToUser(workspaceId: workspaceId)
        .listen((event) {
          if (!mounted) {
            return;
          }
          if (event.type == ConversationRealtimeEventType.sessionRevoked) {
            // Máy chủ chỉ gửi tới kết nối của đúng phiên bị thu hồi: xoá dữ
            // liệu cục bộ rồi về đăng nhập (app lắng nghe bộ điều phối phiên).
            unawaited(
              ref
                  .read(sessionTerminationCoordinatorProvider)
                  .endSession(
                    SessionEndedNotice.revokedByServer(
                      event.payload['reason']?.toString(),
                    ),
                    revokedSessionId: event.payload['session_id']?.toString(),
                  ),
            );
            return;
          }
          if (event.type ==
              ConversationRealtimeEventType.deviceApprovalRequested) {
            _openDeviceApprovalReview(event.payload['session_id']?.toString());
            return;
          }
          if (event.workspaceId != workspaceId) {
            return;
          }
          if (handlePresenceRealtimeEvent(
            read: ref.read,
            event: event,
            workspaceId: workspaceId,
          )) {
            return;
          }
          if (event.type == ConversationRealtimeEventType.reconnected) {
            // Mỗi phòng đang mở cũng nhận sự kiện này; danh sách chỉ tải 1 lần.
            if (event.channelId.isNotEmpty) return;
            // Sự kiện hiện diện, thông báo công ty trong lúc mất kết nối không
            // được đẩy lại.
            refreshPresenceNow(ref.read);
            bumpAnnouncements(ref.read);
            bumpInvoices(ref.read);
            final home = conversationHomeControllerProvider(workspaceId);
            unawaited(ref.read(home.notifier).syncSilently());
            // WebSocket nối lại = có mạng lại: gửi tin chờ của mọi hội thoại.
            try {
              ref
                  .read(messageOutboxDispatcherProvider)
                  .handleRealtimeEvent(event);
            } on Object {
              // Hàng chờ vẫn được gửi lại ở lần kích hoạt sau.
            }
            return;
          }
          if (event.type == ConversationRealtimeEventType.resyncRequired) {
            if (event.channelId.isNotEmpty) return;
            // Máy chủ sắp ngắt vì máy này nhận chậm: đồng bộ bù ngay; kho
            // realtime tự nối lại và các phòng tải lại khi nhận `reconnected`.
            unawaited(_runWorkspaceCatchUp(workspaceId, force: true));
            return;
          }
          if (event.isContactEvent) {
            ref.invalidate(conversationHomeControllerProvider(workspaceId));
            ref.invalidate(notificationCenterControllerProvider(workspaceId));
            return;
          }
          // Thông tin kênh đổi (ảnh nhóm): tải lại danh sách hội thoại và màn
          // thông tin kênh đang mở để ảnh mới hiện ngay.
          if (event.type == ConversationRealtimeEventType.channelUpdated) {
            final home = conversationHomeControllerProvider(workspaceId);
            if (ref.exists(home)) {
              unawaited(ref.read(home.notifier).syncSilently());
            }
            if (event.channelId.isNotEmpty) {
              final tick = ref.read(
                channelUpdatedTickProvider(event.channelId).notifier,
              );
              tick.state = tick.state + 1;
            }
            return;
          }
          // Lịch họp đổi: danh sách / chi tiết họp đang mở tự tải lại.
          if (handleMeetingRealtimeEvent(read: ref.read, event: event)) {
            return;
          }
          // Thông báo công ty đổi: danh sách / số chờ xử lý / bài đang mở tải lại.
          if (handleAnnouncementRealtimeEvent(read: ref.read, event: event)) {
            return;
          }
          // Nhóm bị xoá / mình rời nhóm ở máy khác: bỏ nhóm khỏi danh sách,
          // phòng chat / màn thông tin đang mở nhóm đó tự đóng.
          if (handleChannelMembershipEvent(
            read: ref.read,
            exists: ref.exists,
            event: event,
            currentUserId: ref.read(profileControllerProvider).profile?.id,
          )) {
            return;
          }
          // Chat bot thông báo vừa được tạo, hoặc vừa được thêm vào nhóm: tải
          // lại danh sách để hội thoại hiện ngay.
          if (event.type ==
                  ConversationRealtimeEventType.noticeChannelCreated ||
              event.type == ConversationRealtimeEventType.channelMemberAdded) {
            ref.invalidate(conversationHomeControllerProvider(workspaceId));
            return;
          }
          if (_handleGroupCallEvent(event)) {
            return;
          }
          if (_handleRemoteCallChange(event)) {
            return;
          }
          if (event.type != ConversationRealtimeEventType.callInvited ||
              event.callId?.trim().isNotEmpty != true) {
            return;
          }
          final target = NotificationTarget.fromPayload(
            workspaceId: event.workspaceId,
            channelId: event.channelId,
            data: {
              'workspace_id': event.workspaceId,
              'channel_id': event.channelId,
              'call_id': event.callId,
              'mode': event.callMode?.name ?? 'audio',
              'status': 'ringing',
              'target_type': 'call',
              'event_type': 'call_invite',
            },
          );
          unawaited(_showIncomingCall(target));
        });
    _startIncomingCallPolling(workspaceId);
    unawaited(_groupCalls.restoreRinging(workspaceId));
  }

  GroupCallCoordinator get _groupCalls {
    return _groupCallCoordinator ??= GroupCallCoordinator(
      api: ref.read(meetingApiProvider),
      localDeviceId: _localCallDeviceId,
      presenter: ShellGroupCallPresenter(
        context: () => mounted ? context : null,
        api: ref.read(meetingApiProvider),
        launcher: ref.read(externalUrlLauncherProvider),
        endNativeRinging: (id) => NativeIncomingCallService.endCallIfActive(
          id,
          remoteEnded: true,
          incomingOnly: true,
        ),
        endNativeCall: NativeIncomingCallService.endCall,
      ),
    );
  }

  GroupCall _groupCallFromTarget(NotificationTarget target) {
    return GroupCall(
      id: target.groupCallId?.trim() ?? '',
      workspaceId: target.workspaceId,
      channelId: target.channelId?.trim() ?? '',
      meetingId: target.meetingId?.trim() ?? '',
      kind: target.callMode?.trim().toLowerCase() == 'video'
          ? 'video'
          : 'audio',
      status: GroupCallStatus.ringing,
      startedByName: target.callerName?.trim() ?? '',
      channelName: target.channelName?.trim() ?? '',
    );
  }

  /// Push `group_call_invite` / `group_call_cancel`. Trả `true` khi là gọi nhóm.
  bool _handleGroupCallTarget(NotificationTarget target) {
    if (target.isGroupCallInvite) {
      unawaited(_groupCalls.handleStarted(_groupCallFromTarget(target)));
      return true;
    }
    if (target.isGroupCallCancel) {
      unawaited(_groupCalls.handleStopped(target.groupCallId!));
      return true;
    }
    return false;
  }

  /// WS `GroupCallStarted` / `GroupCallRingStopped` / `GroupCallEnded`.
  bool _handleGroupCallEvent(ConversationRealtimeEvent event) {
    switch (event.type) {
      case ConversationRealtimeEventType.groupCallStarted:
        unawaited(_groupCalls.handleStarted(GroupCall.fromMap(event.payload)));
        return true;
      case ConversationRealtimeEventType.groupCallRingStopped:
        unawaited(
          _groupCalls.handleStopped(
            event.payload['group_call_id']?.toString() ?? '',
          ),
        );
        return true;
      case ConversationRealtimeEventType.groupCallEnded:
        unawaited(
          _groupCalls.handleStopped(GroupCall.fromMap(event.payload).id),
        );
        return true;
      default:
        return false;
    }
  }

  /// Hành động từ chuông gốc (CallKit / thông báo Android) của gọi nhóm. Trả
  /// `true` khi đã xử lý xong để xác nhận hành động; `false` để thử lại.
  Future<bool> _handleNativeGroupCallAction(
    NativeIncomingCallAction action,
  ) async {
    final target = action.target;
    if (!mounted || !target.isGroupCallInvite) return true;
    final call = _groupCallFromTarget(target);
    return switch (action.type) {
      NativeIncomingCallActionType.accept => _groupCalls.accept(call),
      NativeIncomingCallActionType.decline => _groupCalls.decline(call),
      // Hết giờ / kết thúc giao diện gốc: máy chủ tự dừng chuông, không báo gì.
      NativeIncomingCallActionType.timeout ||
      NativeIncomingCallActionType.ended => Future.value(true),
    };
  }

  /// Cuộc gọi đang đổ chuông trên máy này kết thúc vì lý do phía máy chủ:
  /// đã nhận ở máy khác (CallAccepted / CallAnsweredElsewhere mang mã máy khác
  /// máy này) hoặc người gọi huỷ / cuộc gọi kết thúc.
  bool _handleRemoteCallChange(ConversationRealtimeEvent event) {
    final callId = event.callId?.trim();
    if (callId == null || callId.isEmpty) return false;
    switch (event.type) {
      case ConversationRealtimeEventType.callAccepted ||
          ConversationRealtimeEventType.callAnsweredElsewhere:
        unawaited(_dismissIfAnsweredElsewhere(callId, event.answeredDeviceId));
        return true;
      case ConversationRealtimeEventType.callCancelled ||
          ConversationRealtimeEventType.callRejected ||
          ConversationRealtimeEventType.callEnded ||
          ConversationRealtimeEventType.callMissed:
        unawaited(_dismissRingingCall(callId));
        return true;
      default:
        return false;
    }
  }

  Future<void> _dismissIfAnsweredElsewhere(
    String callId,
    String? answeredDeviceId,
  ) async {
    final localDeviceId = await _localCallDeviceId();
    if (!mounted ||
        !callAnsweredOnAnotherDevice(
          answeredDeviceId: answeredDeviceId,
          localDeviceId: localDeviceId,
        )) {
      return;
    }
    await _dismissRingingCall(callId);
  }

  /// Tắt chuông (hộp thoại trong app + giao diện gốc) của [callId] mà không gửi
  /// reject / hangup. Chỉ đụng tới cuộc gọi đang thật sự đổ chuông trên máy.
  Future<void> _dismissRingingCall(String callId) async {
    if (_ringingDialogCallId == callId) {
      _ringingDialogDismiss?.value ??= _IncomingCallDialogResult.closedRemotely;
    }
    await NativeIncomingCallService.endCallIfActive(
      callId,
      remoteEnded: true,
      incomingOnly: true,
    );
  }

  /// Kiểm kết nối realtime còn sống không, chết thì nối lại ngay (không chờ).
  /// Workspace không phải workspace đang nối thì kho tự bỏ qua.
  void _prepareRealtime(String workspaceId) {
    final normalized = workspaceId.trim();
    if (normalized.isEmpty) return;
    unawaited(
      ref
          .read(incomingCallRealtimeRepositoryProvider)
          .ensureConnected(workspaceId: normalized)
          .catchError((Object _) => false),
    );
  }

  void _startIncomingCallPolling(String workspaceId) {
    _incomingCallPollTimer?.cancel();
    _incomingCallPollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      unawaited(_pollIncomingCall(workspaceId));
    });
    unawaited(_pollIncomingCall(workspaceId));
  }

  Future<void> _pollIncomingCall(String workspaceId) async {
    if (!mounted ||
        _incomingCallPollInFlight ||
        _presenceWorkspaceId != workspaceId) {
      return;
    }
    _incomingCallPollInFlight = true;
    try {
      final result = await ref
          .read(findIncomingCallUseCaseProvider)
          .execute(workspaceId: workspaceId);
      final call = result.valueOrNull;
      if (!mounted || call == null || call.status != CallStatus.ringing) {
        return;
      }
      final home = ref.read(conversationHomeControllerProvider(workspaceId));
      final caller = [
        ...home.contacts,
        ...home.workspaceMembers,
      ].where((item) => item.userId == call.initiatorUserId).firstOrNull;
      final target = NotificationTarget.fromPayload(
        workspaceId: call.workspaceId,
        channelId: call.channelId,
        data: {
          'workspace_id': call.workspaceId,
          'channel_id': call.channelId,
          'call_id': call.id,
          'mode': call.mode.name,
          'status': 'ringing',
          'target_type': 'call',
          'event_type': 'call_invite',
          if (caller != null) 'caller_name': caller.displayName,
        },
      );
      await _showIncomingCall(target);
    } on Object {
      // Push and WebSocket are still the primary paths. Polling keeps incoming
      // calls usable on emulators and devices without a working push runtime.
    } finally {
      _incomingCallPollInFlight = false;
    }
  }

  Future<bool> _endNativeIncomingCall(NotificationTarget target) async {
    final callId = target.callId?.trim();
    if (callId == null || callId.isEmpty) {
      return false;
    }
    await NativeIncomingCallService.endCall(callId);
    final currentResult = await ref
        .read(getCallUseCaseProvider)
        .execute(workspaceId: target.workspaceId, callId: callId);
    final current = currentResult.valueOrNull;
    if (current == null) {
      return currentResult.failureOrNull?.kind == FailureKind.notFound;
    }
    if (current.isTerminal) {
      return true;
    }
    // Đã nhận ở máy khác của chính người dùng: không gác máy hộ máy kia.
    if (nativeCallActionIsStaleForOtherDevice(
      current: current,
      localDeviceId: await _localCallDeviceId(),
    )) {
      return true;
    }
    if (current.status == CallStatus.ringing) {
      final result = await ref
          .read(rejectCallUseCaseProvider)
          .execute(
            workspaceId: target.workspaceId,
            callId: callId,
            reason: 'ended',
          );
      if (result.isSuccess) return true;
      return _isCallConfirmedTerminal(target.workspaceId, callId);
    }
    final result = await ref
        .read(endCallUseCaseProvider)
        .execute(
          workspaceId: target.workspaceId,
          callId: callId,
          currentStatus: current.status,
          reason: 'ended',
        );
    if (result.isSuccess) return true;
    return _isCallConfirmedTerminal(target.workspaceId, callId);
  }

  Future<bool> _isCallConfirmedTerminal(
    String workspaceId,
    String callId,
  ) async {
    final result = await ref
        .read(getCallUseCaseProvider)
        .execute(workspaceId: workspaceId, callId: callId);
    final call = result.valueOrNull;
    if (call != null) return call.isTerminal;
    return result.failureOrNull?.kind == FailureKind.notFound;
  }

  static const _tabCount = 4;
}

class _ShareTargetPickerSheet extends StatefulWidget {
  const _ShareTargetPickerSheet({required this.payload, required this.targets});

  final ChatSharePayload payload;
  final List<ConversationSummary> targets;

  @override
  State<_ShareTargetPickerSheet> createState() =>
      _ShareTargetPickerSheetState();
}

class _ShareTargetPickerSheetState extends State<_ShareTargetPickerSheet> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final targets = _filteredTargets;
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.86,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            WebTuiSpacing.lg,
            WebTuiSpacing.xs,
            WebTuiSpacing.lg,
            WebTuiSpacing.lg + media.viewInsets.bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Gửi vào chat', 'Send to chat'),
                style: WebTuiTypography.titleMedium.copyWith(
                  color: WebTuiColors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: WebTuiSpacing.xs),
              Text(
                widget.payload.summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: WebTuiTypography.bodySmall.copyWith(
                  color: WebTuiColors.textSecondary,
                ),
              ),
              const SizedBox(height: WebTuiSpacing.md),
              WebTuiDialogTextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                hint: tr(
                  'Tìm cuộc trò chuyện hoặc nhóm',
                  'Search conversations or groups',
                ),
                prefixIcon: WebTuiIcons.search,
              ),
              const SizedBox(height: WebTuiSpacing.md),
              Expanded(
                child: targets.isEmpty
                    ? WebTuiEmptyState(
                        title: tr('Không tìm thấy', 'Nothing found'),
                        message: tr(
                          'Thử tìm bằng tên khác.',
                          'Try a different name.',
                        ),
                        icon: CupertinoIcons.chat_bubble_2,
                      )
                    : ListView.separated(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: targets.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, indent: 56),
                        itemBuilder: (context, index) {
                          final target = targets[index];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: WebTuiAvatar(
                              label: target.avatarLabel ?? target.title,
                              imageUrl: target.avatarUrl,
                              icon: target.kind == ConversationKind.channel
                                  ? CupertinoIcons.number
                                  : CupertinoIcons.person,
                            ),
                            title: Text(
                              target.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: WebTuiTypography.bodyMedium.copyWith(
                                color: WebTuiColors.textPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            subtitle: Text(
                              target.kind == ConversationKind.channel
                                  ? tr('Nhóm', 'Group')
                                  : tr('Tin nhắn', 'Direct message'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => Navigator.of(context).pop(target),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<ConversationSummary> get _filteredTargets {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) {
      return widget.targets;
    }
    return widget.targets
        .where(
          (target) =>
              '${target.title} ${target.preview}'.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }
}

class _OrganizationMark extends StatelessWidget {
  const _OrganizationMark({required this.name, this.imageUrl});

  static const double size = 30;

  final String name;
  final String? imageUrl;

  double get _radius => size * 8 / 30;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim();
    if (url != null && url.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(_radius),
        child: WebTuiBoundedNetworkImage(
          imageUrl: url,
          width: size,
          height: size,
          fit: BoxFit.contain,
          maxBytes: webTuiMaxBrandImageBytes,
          allowPublicRequest: true,
          semanticLabel: name,
          fallback: _fallback(),
        ),
      );
    }
    return _fallback();
  }

  Widget _fallback() {
    final normalized = name.trim();
    final initial = normalized.isEmpty ? 'O' : normalized.characters.first;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: WebTuiColors.primary,
        borderRadius: BorderRadius.circular(_radius),
      ),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: Text(
            initial.toUpperCase(),
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: size * 0.47,
            ),
          ),
        ),
      ),
    );
  }
}

/// Lý do màn cuộc gọi đến đóng.
enum _IncomingCallDialogResult {
  accepted,
  declined,

  /// Từ chối rồi mở cuộc trò chuyện với người gọi để nhắn tin.
  message,

  /// Hết 30 giây đổ chuông trong app.
  timedOut,

  /// Máy chủ đổi trạng thái (đã nhận ở máy khác, người gọi huỷ...).
  closedRemotely,
}

/// Màn cuộc gọi đến toàn màn hình (gọi 1-1): chuông, rung, 30 giây chờ, kiểm
/// trạng thái với máy chủ; giao diện ở [IncomingCallView].
class _IncomingCallDialog extends StatefulWidget {
  const _IncomingCallDialog({
    required this.caller,
    required this.mode,
    required this.checkStatus,
    required this.dismissSignal,
    required this.canMessage,
  });

  /// Người gọi: có ngay nếu tìm được trên máy, cập nhật khi tải xong từ máy chủ.
  final ValueListenable<IncomingCaller?> caller;
  final CallMode mode;
  final Future<CallStatus?> Function() checkStatus;

  /// Có giá trị khi hộp phải tự đóng: [_IncomingCallDialogResult.closedRemotely]
  /// (máy chủ báo đã nhận ở máy khác / đã huỷ) hoặc
  /// [_IncomingCallDialogResult.accepted] (đã bấm nghe ở giao diện gốc).
  final ValueListenable<_IncomingCallDialogResult?> dismissSignal;
  final bool canMessage;

  @override
  State<_IncomingCallDialog> createState() => _IncomingCallDialogState();
}

class _IncomingCallDialogState extends State<_IncomingCallDialog> {
  // Nhạc chuông lặp (kêu cả khi gạt im lặng) thay cho âm báo hệ thống nhỏ.
  final CallTonePlayer _ringtone = CallTonePlayer.ringtone();
  Timer? _timer;
  int _remainingSeconds = 30;

  /// Số nhịp 1 giây đã chạy, để thưa lượt hỏi máy chủ.
  int _ticks = 0;
  bool _checking = false;
  bool _silenced = false;

  bool _closed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_ringtone.start());
    unawaited(HapticFeedback.vibrate());
    widget.dismissSignal.addListener(_onDismissSignal);
    if (widget.dismissSignal.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onDismissSignal());
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _closed) {
        return;
      }
      _ticks += 1;
      setState(() => _remainingSeconds -= 1);
      if (!_silenced && _remainingSeconds % 2 == 0 && _remainingSeconds > 0) {
        unawaited(HapticFeedback.vibrate());
      }
      // Đếm ngược / rung mỗi giây; hỏi máy chủ thưa hơn (huỷ, đã nghe ở máy
      // khác vẫn đến ngay qua realtime → [dismissSignal]).
      if (CallStatePolling.incomingDialogShouldCheck(_ticks)) {
        unawaited(_checkCall());
      }
      if (_remainingSeconds <= 0) {
        _close(_IncomingCallDialogResult.timedOut);
      }
    });
  }

  @override
  void dispose() {
    widget.dismissSignal.removeListener(_onDismissSignal);
    _timer?.cancel();
    // Dừng chuông trước khi màn gọi bật micro / WebRTC.
    unawaited(_ringtone.stop());
    super.dispose();
  }

  void _onDismissSignal() {
    final result = widget.dismissSignal.value;
    if (result != null) _close(result);
  }

  /// Tắt chuông + rung, cuộc gọi vẫn chờ tới khi trả lời / từ chối / hết giờ.
  void _silence() {
    if (_silenced) return;
    unawaited(_ringtone.stop());
    setState(() => _silenced = true);
  }

  void _close(_IncomingCallDialogResult result) {
    if (!mounted || _closed) return;
    _closed = true;
    _timer?.cancel();
    unawaited(_ringtone.stop());
    Navigator.of(context).pop(result);
  }

  Future<void> _checkCall() async {
    if (_checking) {
      return;
    }
    _checking = true;
    try {
      final status = await widget.checkStatus();
      if (mounted && status != null && status != CallStatus.ringing) {
        _close(_IncomingCallDialogResult.closedRemotely);
      }
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: ValueListenableBuilder<IncomingCaller?>(
        valueListenable: widget.caller,
        builder: (context, caller, _) => IncomingCallView(
          name: caller?.name ?? '',
          avatarUrl: caller?.avatarUrl,
          gender: caller?.gender,
          isVideo: widget.mode == CallMode.video,
          silenced: _silenced,
          onSilence: _silence,
          onMessage: widget.canMessage
              ? () => _close(_IncomingCallDialogResult.message)
              : null,
          onDecline: () => _close(_IncomingCallDialogResult.declined),
          onAccept: () => _close(_IncomingCallDialogResult.accepted),
        ),
      ),
    );
  }
}

class _NetworkQualityBanner extends StatelessWidget {
  const _NetworkQualityBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: WebTuiColors.accentAmber.withValues(alpha: 0.12),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: WebTuiColors.accentAmber.withValues(alpha: 0.35),
            ),
          ),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: WebTuiSpacing.md,
          vertical: WebTuiSpacing.xs,
        ),
        child: Row(
          children: [
            Icon(
              Icons.wifi_off_rounded,
              size: 18,
              color: WebTuiColors.accentAmber,
            ),
            const SizedBox(width: WebTuiSpacing.sm),
            Expanded(
              child: Text(
                tr(
                  'Mạng yếu, đang dùng dữ liệu gần nhất',
                  'Weak connection, showing the latest data',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WebTuiTypography.labelSmall.copyWith(
                  color: WebTuiColors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: Text(tr('Thử lại', 'Retry')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tab Cài đặt. Công khai để test dựng riêng, không cần cả màn chính.
@visibleForTesting
class SettingsTab extends StatelessWidget {
  const SettingsTab({
    required this.workspaceName,
    required this.userName,
    required this.onWorkspaceTap,
    required this.notificationEnabled,
    required this.compactMode,
    required this.soundLevel,
    required this.textScalePreview,
    required this.onProfileTap,
    required this.onAdvancedTap,
    required this.onLogoutTap,
    required this.onNotificationChanged,
    required this.onCompactChanged,
    required this.onSoundChanged,
    required this.onTextScaleChanged,
    this.onSoundChangeEnd,
    this.canSwitchWorkspace = false,
    this.userAvatarUrl,
    this.userGender,
    this.userEmail,
    this.onQrLoginTap,
    this.onAdminPanelTap,
    super.key,
  });

  /// Mở danh sách workspace.
  final VoidCallback onWorkspaceTap;

  /// Mở trang quản trị bằng trình duyệt; null khi tài khoản không có quyền vào
  /// trang quản trị (`admin.view`) thì dòng không hiện.
  final VoidCallback? onAdminPanelTap;

  /// Tài khoản có từ 2 workspace: dòng ghi "Chuyển workspace".
  final bool canSwitchWorkspace;

  /// null khi máy chủ không bật đăng nhập QR.
  final VoidCallback? onQrLoginTap;
  final String workspaceName;

  /// Tên hiển thị của người dùng ở đầu hồ sơ (trống: chữ thay thế).
  final String userName;

  /// Ảnh đại diện của người dùng; trống thì vẽ hình người theo [userGender].
  final String? userAvatarUrl;

  /// Giới tính theo API (`male`, `female`, `unspecified`, thiếu = trung tính).
  final String? userGender;

  /// Email dưới tên; trống thì ghi "Hồ sơ cá nhân".
  final String? userEmail;
  final bool notificationEnabled;
  final bool compactMode;

  /// Âm lượng chuông trong app, 0..1.
  final double soundLevel;

  /// Vị trí thanh Cỡ chữ (0..1), xem [appTextScaleToSlider].
  final double textScalePreview;
  final VoidCallback onProfileTap;
  final VoidCallback onAdvancedTap;
  final VoidCallback onLogoutTap;
  final ValueChanged<bool> onNotificationChanged;
  final ValueChanged<bool> onCompactChanged;
  final ValueChanged<double> onSoundChanged;
  final ValueChanged<double> onTextScaleChanged;

  /// Thả tay khỏi thanh Âm lượng (phát thử chuông ở mức vừa chọn).
  final ValueChanged<double>? onSoundChangeEnd;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final displayName = userName.trim().isEmpty
        ? strings.accountFallbackName
        : userName.trim();
    final email = userEmail?.trim() ?? '';
    // Kẻ trong nhóm: phần thụt bên trái vẫn nền trắng (nền ngoài là xám).
    final divider = ColoredBox(
      color: WebTuiColors.page,
      child: const WebTuiHairline(indent: webTuiSettingDividerIndent),
    );
    // Nền ngoài xám như dải ngăn nhóm: dưới Đăng xuất là vùng xám tới đáy.
    return ColoredBox(
      color: WebTuiColors.groupBackground,
      child: ListView(
        // Đệm đáy gồm chỗ của thanh tab nổi: mục cuối không bị che.
        padding: EdgeInsets.only(
          bottom: WebTuiFloatingTabBar.contentBottomPadding(context),
        ),
        children: [
          // Không có tiêu đề: thẻ hồ sơ ngay dưới thanh trạng thái.
          ColoredBox(
            color: WebTuiColors.page,
            child: const SizedBox(height: WebTuiSpacing.sm),
          ),
          _SettingsProfileHeader(
            name: displayName,
            subtitle: email.isEmpty ? strings.profileTitle : email,
            avatarUrl: userAvatarUrl,
            gender: userGender,
            onTap: onProfileTap,
          ),
          const WebTuiGroupGap(),
          WebTuiSettingRow(
            key: const Key('settings_workspace_row'),
            title: canSwitchWorkspace
                ? strings.switchWorkspace
                : strings.workspace,
            icon: WebTuiIcons.workspace,
            onTap: onWorkspaceTap,
            // Giá trị sát mũi tên (ô `value` của dòng chia đôi chỗ với tiêu
            // đề nên để hở bên phải mũi tên).
            value: workspaceName,
          ),
          if (onAdminPanelTap != null) ...[
            divider,
            WebTuiSettingRow(
              key: const Key('settings_admin_panel_row'),
              title: tr('Trang quản trị', 'Admin dashboard'),
              icon: WebTuiIcons.adminPanel,
              onTap: onAdminPanelTap,
              // Mở trình duyệt (rời app): biểu tượng liên kết ngoài thay mũi tên.
              trailing: Icon(
                WebTuiIcons.externalLink,
                size: 18,
                color: WebTuiColors.textMuted,
                semanticLabel: tr('mở trong trình duyệt', 'opens in browser'),
              ),
            ),
          ],
          if (onQrLoginTap != null) ...[
            divider,
            WebTuiSettingRow(
              key: const Key('settings_qr_login_row'),
              title: strings.qrLoginTitle,
              icon: WebTuiIcons.qrScan,
              onTap: onQrLoginTap,
            ),
          ],
          divider,
          WebTuiSettingRow(
            key: const Key('settings_advanced_row'),
            title: strings.advancedTitle,
            icon: WebTuiIcons.advancedSettings,
            onTap: onAdvancedTap,
          ),
          const WebTuiGroupGap(),
          WebTuiSettingRow(
            key: const Key('settings_notification_row'),
            title: strings.notificationsTitle,
            icon: WebTuiIcons.bell,
            // Cả dòng bấm được để đổi, không chỉ công tắc.
            onTap: () => onNotificationChanged(!notificationEnabled),
            trailing: WebTuiToggle(
              key: const Key('settings_notification_toggle'),
              value: notificationEnabled,
              onChanged: onNotificationChanged,
            ),
          ),
          divider,
          WebTuiSettingRow(
            key: const Key('settings_compact_row'),
            title: strings.compactListTitle,
            icon: WebTuiIcons.compactList,
            onTap: () => onCompactChanged(!compactMode),
            trailing: WebTuiToggle(
              key: const Key('settings_compact_toggle'),
              value: compactMode,
              onChanged: onCompactChanged,
            ),
          ),
          divider,
          WebTuiSliderRow(
            key: const Key('settings_sound_slider'),
            icon: WebTuiIcons.volume,
            label: strings.isEnglish ? 'Volume' : 'Âm lượng',
            value: soundLevel,
            divisions: appSoundVolumeDivisions,
            onChanged: onSoundChanged,
            onChangeEnd: onSoundChangeEnd,
          ),
          divider,
          WebTuiSliderRow(
            key: const Key('settings_text_scale_slider'),
            icon: WebTuiIcons.textSize,
            label: strings.isEnglish ? 'Text size' : 'Cỡ chữ',
            value: textScalePreview,
            divisions: appTextScaleDivisions,
            // Đọc cỡ chữ thật (85%–130%), không phải vị trí thanh.
            semanticValue: (value) =>
                '${(appTextScaleFromSlider(value) * 100).round()}%',
            onChanged: onTextScaleChanged,
          ),
          const WebTuiGroupGap(),
          WebTuiSettingRow(
            key: const Key('settings_logout_row'),
            title: strings.logout,
            icon: WebTuiIcons.logout,
            destructive: true,
            showChevron: false,
            onTap: onLogoutTap,
          ),
        ],
      ),
    );
  }
}

/// Đầu hồ sơ kiểu Telegram: ảnh 92 ở giữa, tên đậm, dòng phụ xám; cả khối bấm
/// được để mở hồ sơ.
class _SettingsProfileHeader extends StatelessWidget {
  const _SettingsProfileHeader({
    required this.name,
    required this.subtitle,
    required this.avatarUrl,
    required this.gender,
    required this.onTap,
  });

  final String name;
  final String subtitle;
  final String? avatarUrl;
  final String? gender;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: WebTuiColors.page,
      child: InkWell(
        key: const Key('settings_profile_card'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            WebTuiSpacing.lg,
            WebTuiSpacing.sm,
            WebTuiSpacing.lg,
            20,
          ),
          child: Column(
            children: [
              WebTuiAvatar(
                label: name,
                imageUrl: avatarUrl,
                gender: WebTuiAvatarGender.parse(gender),
                size: 92,
                status: WebTuiPresenceStatus.online,
              ),
              const SizedBox(height: 12),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: WebTuiTypography.titleLarge.copyWith(
                  fontSize: 23,
                  height: 1.25,
                  letterSpacing: -0.3,
                  fontWeight: FontWeight.w700,
                  color: WebTuiColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: WebTuiTypography.bodyMedium.copyWith(
                  fontSize: 15,
                  color: WebTuiColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Giá trị xám + mũi tên ở cuối dòng (vd tên workspace); tên dài thì cắt.
