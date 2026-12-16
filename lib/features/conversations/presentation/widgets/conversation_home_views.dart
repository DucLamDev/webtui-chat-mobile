import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../design_system/components/webtui_components.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_channel_colors.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_density.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../../approvals/presentation/widgets/approval_inbox_entry.dart';
import '../../../business/presentation/widgets/business_inbox_entry.dart';
import '../../../call_history/domain/entities/call_history_item.dart';
import '../../../call_history/presentation/controllers/call_history_controller.dart';
import '../../../call_history/presentation/models/call_history_navigation.dart';
import '../../../call_history/presentation/widgets/call_history_sliver.dart';
import '../../../customer_tickets/application/customer_ticket_channel_route.dart';
import '../../../customer_tickets/presentation/controllers/customer_ticket_access_provider.dart';
import '../../../customer_tickets/presentation/widgets/customer_ticket_inbox_entry.dart';
import '../../../inbox/presentation/widgets/inbox_entry.dart';
import '../../../moderation/presentation/controllers/moderation_controller.dart';
import '../../../moderation/presentation/widgets/moderation_actions.dart';
import '../../../profile/domain/entities/user_busy_state.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../domain/contact_alphabet.dart';
import '../../domain/entities/conversation_summary.dart';
import '../controllers/conversation_home_controller.dart';
import '../controllers/notice_bot_identity.dart';
import '../controllers/peer_presence.dart';
import '../models/conversation_privacy_projection.dart';
import '../screens/chat_room_screen.dart';
import 'business_channel_grid.dart';
import 'contact_directory.dart';
import 'conversation_quick_actions.dart';

class MessagesHomeView extends ConsumerWidget {
  const MessagesHomeView({
    required this.workspaceId,
    this.searchActions = const [],
    this.onCompose,
    super.key,
  });

  final String workspaceId;

  /// Nút đặt cuối dòng tiêu đề lớn, sau nút soạn tin (chuông thông báo).
  final List<Widget> searchActions;

  /// Bấm nút soạn tin (biểu tượng trơn trên dòng tiêu đề lớn); `null` thì
  /// không hiện nút.
  final VoidCallback? onCompose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = conversationHomeControllerProvider(workspaceId);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    _listenPresence(ref, workspaceId);
    final moderationProvider = moderationControllerProvider(workspaceId);
    final moderationState = ref.watch(moderationProvider);

    if (moderationState.isLoadingBlockedUsers) {
      return WebTuiLoadingState(
        message: tr(
          'Đang áp dụng cài đặt an toàn...',
          'Applying safety settings...',
        ),
      );
    }
    if (moderationState.errorMessage != null) {
      return WebTuiErrorState(
        title: tr(
          'Chưa thể áp dụng cài đặt an toàn',
          'Couldn\'t apply safety settings',
        ),
        message: moderationState.errorMessage!,
        onRetry: () => ref.read(moderationProvider.notifier).loadBlockedUsers(),
      );
    }
    final blockedUserIds = moderationState.blockedUserIds;
    // Hộp thư gộp: tin nhắn riêng + nhóm / kênh trong một danh sách.
    final conversations = privacySafeConversationResults(
      state.inbox,
      blockedUserIds,
      searchQuery: state.searchQuery,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        controller.reportSplitView(wide);
        final selected = _safeSelectedConversation(
          state.selectedConversation,
          conversations,
          blockedUserIds,
        );
        final list = _MessagesList(
          state: state,
          conversations: conversations,
          blockedUserIds: blockedUserIds,
          selectedId: wide ? selected?.id : null,
          searchActions: searchActions,
          onCompose: onCompose,
          onRetry: () {
            // Kéo làm mới cũng lấy lại số ticket khách chưa trả lời.
            ref.invalidate(customerTicketUnansweredCountProvider(workspaceId));
            controller.load();
          },
          onSearch: controller.setSearchQuery,
          onFilterChanged: (index) {
            controller.setMessageFilter(state.inboxFilters[index]);
          },
          onTap: (conversation) async {
            final isGroup = conversation.kind == ConversationKind.channel;
            // Phiên hỗ trợ riêng / kênh chưa tham gia: đi luồng kênh như cũ.
            if (isGroup &&
                (conversation.privateSessionMode || !conversation.isMember)) {
              await _handleChannelTap(context, controller, conversation);
              return;
            }
            final blockedPeerUserId = blockedDirectPeerUserId(
              conversation,
              blockedUserIds,
            );
            if (blockedPeerUserId != null) {
              await showUserSafetyActions(
                context,
                ref,
                workspaceId: workspaceId,
                userId: blockedPeerUserId,
                userLabel: conversation.title,
              );
              return;
            }
            if (wide) {
              if (_openCustomerTicketInbox(
                context,
                conversation,
                onReturn: controller.syncSilently,
              )) {
                return;
              }
              controller.selectConversation(conversation);
            } else {
              controller.markConversationOpened(conversation);
              _openChat(
                context,
                conversation,
                onReturn: controller.syncSilently,
              );
            }
          },
        );

        if (!wide) {
          return list;
        }

        return Row(
          children: [
            SizedBox(width: 360, child: list),
            const VerticalDivider(width: 1),
            Expanded(
              child: selected == null
                  ? Center(
                      child: WebTuiEmptyState(
                        title: tr(
                          'Chưa chọn hội thoại',
                          'No conversation selected',
                        ),
                        message: tr(
                          'Chọn một hội thoại ở bên trái để xem chi tiết.',
                          'Select a conversation on the left to see details.',
                        ),
                        icon: Icons.chat_bubble_outline_rounded,
                      ),
                    )
                  : ChatRoomScreen(
                      workspaceId: workspaceId,
                      channelId: selected.channelId,
                      title: selected.title,
                      conversation: selected,
                      embedded: true,
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Danh bạ: hai tab "Đồng nghiệp" (thành viên workspace, bấm để nhắn riêng)
/// và "Kênh" (kênh đã tham gia, bấm để vào chat; kênh công khai có thể tham
/// gia ở dưới).
class ContactsHomeView extends ConsumerStatefulWidget {
  const ContactsHomeView({
    required this.workspaceId,
    this.initialTab = ContactsHomeView.colleaguesTab,
    super.key,
  });

  static const colleaguesTab = 0;
  static const channelsTab = 1;
  static const callsTab = 2;

  final String workspaceId;
  final int initialTab;

  @override
  ConsumerState<ContactsHomeView> createState() => _ContactsHomeViewState();
}

class _ContactsHomeViewState extends ConsumerState<ContactsHomeView> {
  late int _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    final workspaceId = widget.workspaceId;
    final provider = conversationHomeControllerProvider(workspaceId);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    _listenPresence(ref, workspaceId);
    // Tab Cuộc gọi chỉ có khi máy chủ có `call_history`.
    final callsEnabled = ref.watch(callHistoryEnabledProvider);
    if (!callsEnabled && _tab == ContactsHomeView.callsTab) {
      // Cờ tắt (đổi sang máy chủ cũ) lúc đang ở tab Cuộc gọi: về Đồng nghiệp,
      // không để thanh tab không có tab nào được chọn.
      _tab = ContactsHomeView.colleaguesTab;
    }
    final callsTab = callsEnabled && _tab == ContactsHomeView.callsTab;
    final channelsTab = _tab == ContactsHomeView.channelsTab;
    final currentUserId = ref.watch(
      profileControllerProvider.select((state) => state.profile?.id),
    );
    // Danh bạ là thành viên workspace (gồm cả chính mình): ẩn chính mình.
    final contacts = state.filteredContacts
        .where((contact) => contact.userId != currentUserId)
        .toList(growable: false);
    final channelCount =
        state.joinedChannels.length + state.joinableChannels.length;

    final scroll = CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        // Không tiêu đề lớn: ô tìm ngay dưới thanh trạng thái, tab gạch chân
        // kiểu Zalo dính trên cùng.
        SliverPersistentHeader(
          pinned: true,
          delegate: ContactsPinnedHeader(
            search: WebTuiSearchBar(
              hintText: callsTab
                  ? tr('Tìm cuộc gọi theo tên...', 'Search calls by name...')
                  : channelsTab
                  ? tr('Tìm nhóm theo tên...', 'Search groups by name...')
                  : tr('Tìm đồng nghiệp...', 'Search colleagues...'),
              onChanged: controller.setSearchQuery,
            ),
            tabs: ContactsUnderlineTabs(
              key: const ValueKey('contacts-tabs'),
              semanticLabel: tr('Lọc danh bạ', 'Filter contacts'),
              tabs: [
                ContactsUnderlineTab(
                  key: const ValueKey('contacts-tab-colleagues'),
                  label: tr('Đồng nghiệp', 'Colleagues'),
                  count: contacts.length,
                ),
                ContactsUnderlineTab(
                  key: const ValueKey('contacts-tab-channels'),
                  label: tr('Nhóm', 'Groups'),
                  count: channelCount,
                ),
                if (callsEnabled)
                  ContactsUnderlineTab(
                    key: const ValueKey('contacts-tab-calls'),
                    label: tr('Cuộc gọi', 'Calls'),
                  ),
              ],
              selectedIndex: _tab,
              onSelected: (index) => setState(() => _tab = index),
            ),
          ),
        ),
        if (callsTab)
          CallHistorySliver(
            workspaceId: workspaceId,
            query: state.searchQuery,
            onOpenChat: (item) => _openCall(context, state, controller, item),
            onCallBack: (item, mode) => _openCall(
              context,
              state,
              controller,
              item,
              startCall: mode.name,
            ),
          )
        else if (channelsTab)
          ..._channelSlivers(context, state, controller)
        else
          ..._colleagueSlivers(context, state, controller, contacts),
        // Đệm đáy: mục cuối cuộn lên được trên thanh tab nổi.
        SliverToBoxAdapter(
          child: SizedBox(
            height:
                WebTuiSpacing.lg +
                WebTuiFloatingTabBar.contentBottomPadding(context),
          ),
        ),
      ],
    );
    return ColoredBox(
      color: WebTuiColors.page,
      child: callsTab
          ? RefreshIndicator(
              onRefresh: () =>
                  CallHistorySliver.refreshCallHistory(ref, workspaceId),
              child: scroll,
            )
          : scroll,
    );
  }

  /// Bấm dòng cuộc gọi: mở đoạn chat; [startCall] thì gọi lại bằng luồng gọi
  /// sẵn có của phòng chat (kiểm mic, đang có cuộc gọi khác, bị chặn).
  void _openCall(
    BuildContext context,
    ConversationHomeState state,
    ConversationHomeController controller,
    CallHistoryItem item, {
    String? startCall,
  }) {
    ConversationSummary? known;
    for (final candidate in [...state.conversations, ...state.channels]) {
      if (candidate.channelId == item.channelId) {
        known = candidate;
        break;
      }
    }
    _openChat(
      context,
      conversationForCall(
        item: item,
        workspaceId: widget.workspaceId,
        known: known,
      ),
      onReturn: controller.syncSilently,
      startCall: startCall,
    );
  }

  List<Widget> _colleagueSlivers(
    BuildContext context,
    ConversationHomeState state,
    ConversationHomeController controller,
    List<ContactSummary> contacts,
  ) {
    final workspaceId = widget.workspaceId;
    final moderationState = ref.watch(
      moderationControllerProvider(workspaceId),
    );
    if (state.errorMessage != null) {
      return [
        SliverToBoxAdapter(
          child: WebTuiErrorState(
            title: tr('Không tải được dữ liệu', 'Couldn\'t load data'),
            message: state.errorMessage!,
            onRetry: controller.load,
          ),
        ),
      ];
    }
    if (contacts.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: WebTuiEmptyState(
            title: tr('Chưa có đồng nghiệp', 'No colleagues yet'),
            message: tr(
              'Thành viên workspace hiện ở đây, bấm để nhắn ngay.',
              'Workspace members show up here. Tap to message them.',
            ),
            icon: Icons.contacts_outlined,
          ),
        ),
      ];
    }
    final groups = groupContactsAlphabetically(contacts);
    final duplicateNames = duplicateContactNames(contacts);
    // Bận của đồng nghiệp (nguồn hiện diện; trường Bận của danh bạ dự phòng).
    final busyByUserId =
        ref.watch(workspaceBusyProvider(workspaceId)).valueOrNull ?? const {};
    final now = DateTime.now();

    Future<void> open(ContactSummary contact, {String? startCall}) async {
      if (!contact.canOpenDirectConversation) return;
      if (moderationState.isBlocked(contact.userId)) {
        await showUserSafetyActions(
          context,
          ref,
          workspaceId: workspaceId,
          userId: contact.userId,
          userLabel: contact.displayName,
        );
        return;
      }
      final conversation = await controller.openDirect(contact);
      if (conversation != null && context.mounted) {
        _openChat(
          context,
          conversation,
          onReturn: controller.syncSilently,
          startCall: startCall,
        );
      }
    }

    return [
      for (final group in groups)
        SliverMainAxisGroup(
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: ContactLetterHeader(group.letter),
            ),
            WebTuiSliverListSurface(
              itemCount: group.contacts.length,
              itemBuilder: (context, index) {
                final contact = group.contacts[index];
                return _ContactTile(
                  key: ValueKey('contact-${contact.userId}'),
                  contact: contact,
                  presence: state.presenceByUserId[contact.userId],
                  busy: activeBusyFor(
                    userId: contact.userId,
                    presenceBusy: busyByUserId,
                    memberBusy: contact.busyState,
                    now: now,
                  ),
                  blocked: moderationState.blockedUserIds.contains(
                    contact.userId,
                  ),
                  // Zalo chỉ hiện tên; email chỉ hiện khi trùng tên để phân biệt.
                  showEmail: duplicateNames.contains(
                    foldVietnamese(contact.displayName.trim()),
                  ),
                  onTap: () => open(contact),
                  onCall: (mode) => open(contact, startCall: mode),
                  onSafety: () => showUserSafetyActions(
                    context,
                    ref,
                    workspaceId: workspaceId,
                    userId: contact.userId,
                    userLabel: contact.displayName,
                  ),
                );
              },
            ),
          ],
        ),
    ];
  }

  List<Widget> _channelSlivers(
    BuildContext context,
    ConversationHomeState state,
    ConversationHomeController controller,
  ) {
    final joined = state.joinedChannels;
    final joinable = state.joinableChannels;
    if (state.isLoading && state.channels.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: WebTuiLoadingState(
            message: tr('Đang tải nhóm...', 'Loading groups...'),
          ),
        ),
      ];
    }
    if (state.errorMessage != null) {
      return [
        SliverToBoxAdapter(
          child: WebTuiErrorState(
            title: tr('Không tải được danh sách nhóm', 'Couldn\'t load groups'),
            message: state.errorMessage!,
            onRetry: controller.load,
          ),
        ),
      ];
    }
    if (joined.isEmpty && joinable.isEmpty) {
      final searching = state.searchQuery.trim().isNotEmpty;
      return [
        SliverToBoxAdapter(
          child: WebTuiEmptyState(
            title: searching
                ? tr('Không tìm thấy nhóm', 'No groups found')
                : tr('Chưa có nhóm nào', 'No groups yet'),
            message: searching
                ? tr('Thử tìm bằng tên khác.', 'Try a different name.')
                : tr(
                    'Nhóm bạn tham gia trong workspace sẽ hiện ở đây.',
                    'Groups you join in the workspace will show up here.',
                  ),
            icon: Icons.tag_outlined,
          ),
        ),
      ];
    }
    return [
      if (joined.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: WebTuiSectionLabel(tr('Nhóm đã tham gia', 'Joined groups')),
        ),
        WebTuiSliverListSurface(
          itemCount: joined.length,
          itemBuilder: (context, index) {
            final channel = joined[index];
            return _ChannelRow(
              key: ValueKey('contacts-channel-${channel.channelId}'),
              channel: channel,
              trailing: channel.unreadCount > 0
                  ? WebTuiUnreadBadge(
                      count: channel.unreadCount,
                      muted: channel.muted,
                    )
                  : null,
              onTap: () => _openDirectoryChannel(context, controller, channel),
            );
          },
        ),
      ],
      if (joinable.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: WebTuiSectionLabel(
            tr('Nhóm có thể tham gia', 'Groups you can join'),
          ),
        ),
        WebTuiSliverListSurface(
          itemCount: joinable.length,
          itemBuilder: (context, index) {
            final channel = joinable[index];
            return _ChannelRow(
              channel: channel,
              trailing: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: WebTuiStatusPill(label: _channelTrailing(channel)),
              ),
              onTap: () => _handleChannelTap(context, controller, channel),
            );
          },
        ),
      ],
    ];
  }
}

/// Bấm một kênh ở Danh bạ > Kênh: kênh đã tham gia vào thẳng màn chat; phiên
/// hỗ trợ riêng / kênh chưa tham gia đi luồng kênh như ở Tin nhắn.
Future<void> _openDirectoryChannel(
  BuildContext context,
  ConversationHomeController controller,
  ConversationSummary channel,
) async {
  if (channel.privateSessionMode || !channel.isMember) {
    await _handleChannelTap(context, controller, channel);
    return;
  }
  controller.markConversationOpened(channel);
  _openChat(context, channel, onReturn: controller.syncSilently);
}

class _MessagesList extends StatelessWidget {
  const _MessagesList({
    required this.state,
    required this.conversations,
    required this.blockedUserIds,
    required this.onRetry,
    required this.onSearch,
    required this.onFilterChanged,
    required this.onTap,
    this.selectedId,
    this.searchActions = const [],
    this.onCompose,
  });

  final ConversationHomeState state;
  final List<ConversationSummary> conversations;
  final Set<String> blockedUserIds;
  final VoidCallback onRetry;
  final ValueChanged<String> onSearch;
  final ValueChanged<int> onFilterChanged;
  final ValueChanged<ConversationSummary> onTap;
  final String? selectedId;
  final List<Widget> searchActions;
  final VoidCallback? onCompose;

  @override
  Widget build(BuildContext context) {
    final filterIndex = state.inboxFilters.indexOf(state.messageFilter);
    final workTab = state.inboxFilters.indexOf(ConversationListFilter.bot);
    final showWorkEntries = state.messageFilter == ConversationListFilter.bot;
    // Máy chủ bật phê duyệt nhưng tắt automation thì không có tab Nghiệp vụ:
    // dòng Phê duyệt (tự ẩn khi không có quyền) hiện ở Tất cả.
    final showApprovalOnAll =
        workTab < 0 &&
        state.messageFilter == ConversationListFilter.all &&
        state.searchQuery.trim().isEmpty;
    final scroll = RefreshIndicator(
      onRefresh: () async => onRetry(),
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // Không có tiêu đề: hàng [nút soạn][ô tìm] + thanh lọc dính trên cùng.
          SliverPersistentHeader(
            pinned: true,
            delegate: _PinnedSearchHeader(
              leading: [
                if (onCompose != null)
                  WebTuiHeaderIconButton(
                    key: const Key('compose_button'),
                    icon: WebTuiIcons.compose,
                    tooltip: tr(
                      'Tin nhắn mới hoặc tạo nhóm',
                      'New message or create group',
                    ),
                    onPressed: onCompose,
                  ),
              ],
              trailing: searchActions,
              search: WebTuiSearchBar(
                hintText: tr(
                  'Tìm tin nhắn, nhóm...',
                  'Search messages, groups...',
                ),
                onChanged: onSearch,
              ),
              filters: WebTuiFilterChipBar(
                key: const ValueKey('inbox-filter-chips'),
                semanticLabel: tr('Lọc hội thoại', 'Filter conversations'),
                chips: _inboxFilterChips(state),
                selectedIndex: filterIndex < 0 ? 0 : filterIndex,
                onSelected: onFilterChanged,
              ),
            ),
          ),
          if (showWorkEntries)
            SliverToBoxAdapter(
              child: Column(
                children: [
                  BusinessInboxEntry(workspaceId: state.workspaceId),
                  ApprovalInboxEntry(workspaceId: state.workspaceId),
                  InboxEntry(workspaceId: state.workspaceId),
                  CustomerTicketInboxEntry(workspaceId: state.workspaceId),
                ],
              ),
            )
          else if (showApprovalOnAll)
            SliverToBoxAdapter(
              child: Column(
                children: [
                  ApprovalInboxEntry(workspaceId: state.workspaceId),
                  InboxEntry(workspaceId: state.workspaceId),
                ],
              ),
            ),
          if (state.isLoading)
            SliverToBoxAdapter(
              child: WebTuiLoadingState(
                message: tr(
                  'Đang tải hội thoại...',
                  'Loading conversations...',
                ),
              ),
            )
          else if (state.errorMessage != null)
            SliverToBoxAdapter(
              child: WebTuiErrorState(
                title: tr(
                  'Không tải được hội thoại',
                  'Couldn\'t load conversations',
                ),
                message: state.errorMessage!,
                onRetry: onRetry,
              ),
            )
          else if (conversations.isEmpty)
            SliverToBoxAdapter(
              child: WebTuiEmptyState(
                title: tr('Chưa có hội thoại', 'No conversations yet'),
                message: tr(
                  'Hội thoại và nhóm bạn tham gia sẽ xuất hiện tại đây.',
                  'Conversations and groups you join will appear here.',
                ),
                icon: Icons.chat_bubble_outline_rounded,
              ),
            )
          else
            WebTuiSliverListSurface(
              itemCount: conversations.length,
              dividerIndent: WebTuiListDensity.conversationDividerIndent,
              itemBuilder: (context, index) {
                final conversation = conversations[index];
                return _ConversationTile(
                  conversation: conversation,
                  workspaceId: state.workspaceId,
                  hiddenOnDevice: state.isHiddenOnDevice(conversation),
                  blockedUserIds: blockedUserIds,
                  presence: state.presenceForConversation(conversation),
                  selected: selectedId == conversation.id,
                  onTap: () => onTap(conversation),
                );
              },
            ),
          // Đệm đáy: hội thoại cuối cuộn lên được trên thanh tab nổi.
          SliverToBoxAdapter(
            child: SizedBox(
              height:
                  WebTuiSpacing.lg +
                  WebTuiFloatingTabBar.contentBottomPadding(context),
            ),
          ),
        ],
      ),
    );
    return ColoredBox(color: WebTuiColors.page, child: scroll);
  }
}

/// Chip lọc hộp thư (Tất cả, Nhóm, Cá nhân, Nghiệp vụ, Chưa đọc) theo đúng thứ
/// tự [ConversationHomeState.inboxFilters]. Nhãn từ controller có kèm số chưa
/// đọc ("Chưa đọc 3"): tách số ra; theo thiết kế chỉ chip Chưa đọc hiện số.
List<WebTuiFilterChipData> _inboxFilterChips(ConversationHomeState state) {
  final filters = state.inboxFilters;
  final labels = state.inboxFilterLabels;
  final countSuffix = RegExp(r'^(.*\S)\s+(\d+)$');
  return [
    for (var index = 0; index < filters.length; index++)
      () {
        final filter = filters[index];
        final raw = index < labels.length ? labels[index] : filter.name;
        final match = countSuffix.firstMatch(raw);
        return WebTuiFilterChipData(
          key: ValueKey('inbox-filter-${filter.name}'),
          label: match?.group(1) ?? raw,
          count: filter == ConversationListFilter.unread && match != null
              ? int.tryParse(match.group(2)!)
              : null,
        );
      }(),
  ];
}

/// Hàng [nút soạn][ô tìm][nút phụ] (cao 44) + thanh lọc, dính trên cùng khi
/// cuộn; có kẻ mảnh ở đáy khi danh sách trượt dưới nó.
class _PinnedSearchHeader extends SliverPersistentHeaderDelegate {
  _PinnedSearchHeader({
    required this.search,
    required this.filters,
    this.leading = const [],
    this.trailing = const [],
  });

  static const double _searchHeight = 40;
  static const double _rowHeight = 44;
  static const double _filtersHeight = 44;
  static const double extent = 4 + _rowHeight + 4 + _filtersHeight + 4;

  final List<Widget> leading;
  final List<Widget> trailing;
  final Widget search;
  final Widget filters;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ColoredBox(
      color: WebTuiColors.page,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              leading.isEmpty ? WebTuiSpacing.lg : 6,
              4,
              trailing.isEmpty ? WebTuiSpacing.lg : 6,
              4,
            ),
            child: SizedBox(
              height: _rowHeight,
              child: Row(
                children: [
                  ...leading,
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: leading.isEmpty ? 0 : 4,
                        right: trailing.isEmpty ? 0 : 4,
                      ),
                      child: SizedBox(height: _searchHeight, child: search),
                    ),
                  ),
                  ...trailing,
                ],
              ),
            ),
          ),
          SizedBox(height: _filtersHeight, child: filters),
          const Spacer(),
          if (shrinkOffset > 0 || overlapsContent) const WebTuiHairline(),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _PinnedSearchHeader oldDelegate) =>
      oldDelegate.search != search || oldDelegate.filters != filters;
}

class _ConversationTile extends ConsumerWidget {
  const _ConversationTile({
    required this.conversation,
    required this.workspaceId,
    required this.blockedUserIds,
    required this.onTap,
    this.hiddenOnDevice = false,
    this.presence,
    this.selected = false,
  });

  final ConversationSummary conversation;
  final String workspaceId;

  /// Đang ẩn trên máy (chỉ thấy khi tìm): menu ấn giữ đổi thành "Bỏ ẩn".
  final bool hiddenOnDevice;
  final Set<String> blockedUserIds;
  final VoidCallback onTap;
  final ConversationPresence? presence;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final privacy = ConversationPrivacyProjection.from(
      conversation,
      blockedUserIds,
    );
    final bot = conversation.noticeBot
        ? ref.watch(noticeBotIdentityProvider)
        : null;
    return ValueListenableBuilder<String?>(
      valueListenable: conversationMenuTarget,
      builder: (context, menuTarget, _) => WebTuiConversationListItem(
        title: bot?.title ?? conversation.title,
        preview: privacy.preview,
        timeLabel: _timeLabel(conversation.updatedAt),
        avatarLabel:
            bot?.avatarLabel ?? conversation.avatarLabel ?? conversation.title,
        avatarUrl: bot != null ? bot.logoUrl : conversation.avatarUrl,
        personAvatar:
            bot == null && conversation.kind == ConversationKind.direct,
        avatarGender: conversation.gender,
        avatarPublicImage: bot != null,
        // Kênh: ô vuông bo góc + biểu tượng theo loại; người: ảnh tròn. Chat bot
        // thông báo giữ logo tổ chức nhưng cũng là ô vuông.
        avatarIcon: bot != null || conversation.kind != ConversationKind.channel
            ? null
            : conversationChannelIcon(conversation),
        squareAvatar: bot != null,
        pinned: conversation.favorite,
        badgeLabel: bot != null ? 'BOT' : null,
        unreadCount: privacy.isBlocked ? 0 : conversation.unreadCount,
        // Chat 1-1 và bot thông báo: 1–5 rồi "5+"; nhóm / kênh: 1–99 rồi "99+".
        unreadMax: conversation.kind == ConversationKind.channel
            ? webTuiUnreadMaxGroup
            : webTuiUnreadMaxDirect,
        muted: conversation.muted,
        status:
            conversation.kind == ConversationKind.direct &&
                !privacy.isBlocked &&
                !conversation.noticeBot
            ? (presence == ConversationPresence.online
                  ? WebTuiPresenceStatus.online
                  : null)
            : null,
        selected: selected || menuTarget == conversation.channelId,
        onTap: onTap,
        // Ấn giữ: menu thao tác nổi ngay tại dòng (kiểu Zalo); chat với người
        // đã chặn thì mở bảng quản lý chặn như cũ.
        onLongPress: privacy.isBlocked
            ? onTap
            : () {
                final box = context.findRenderObject();
                if (box is! RenderBox || !box.hasSize) return;
                showConversationQuickActions(
                  context,
                  ref,
                  workspaceId: workspaceId,
                  conversation: conversation,
                  hidden: hiddenOnDevice,
                  anchor: box.localToGlobal(Offset.zero) & box.size,
                );
              },
        trailing: privacy.isBlocked
            ? Tooltip(
                message: tr(
                  'Quản lý người dùng đã chặn',
                  'Manage blocked users',
                ),
                child: Icon(Icons.block_rounded, color: WebTuiColors.danger),
              )
            : null,
      ),
    );
  }
}

ConversationSummary? _safeSelectedConversation(
  ConversationSummary? selected,
  List<ConversationSummary> conversations,
  Set<String> blockedUserIds,
) {
  if (selected != null &&
      blockedDirectPeerUserId(selected, blockedUserIds) == null) {
    return selected;
  }
  for (final conversation in conversations) {
    if (conversation.privateSessionMode) continue;
    if (blockedDirectPeerUserId(conversation, blockedUserIds) == null) {
      return conversation;
    }
  }
  return null;
}

/// Dòng đồng nghiệp: ảnh 48, cao 64, tên (email nhỏ khi trùng tên), hai nút
/// gọi thoại / video bên phải. Báo cáo / chặn nằm ở thao
/// tác nhấn giữ (có gợi ý và hành động riêng cho trình đọc màn hình), không
/// còn nút khiên cuối dòng.
class _ContactTile extends StatelessWidget {
  const _ContactTile({
    required this.contact,
    required this.onTap,
    required this.blocked,
    required this.onSafety,
    this.onCall,
    this.showEmail = false,
    this.presence,
    this.busy,
    super.key,
  });

  final ContactSummary contact;

  /// Đang Bận (đã loại hết hạn): chấm đỏ + "Bận · ghi chú · tới HH:mm".
  final UserBusyState? busy;
  final VoidCallback onTap;

  /// Bấm nút gọi: `audio` hoặc `video`.
  final void Function(String mode)? onCall;

  /// Hiện email làm dòng phụ (khi trùng tên).
  final bool showEmail;
  final bool blocked;
  final VoidCallback onSafety;
  final ConversationPresence? presence;

  @override
  Widget build(BuildContext context) {
    final relationshipLabel = _contactRelationshipLabel(contact);
    final canOpenChat = contact.canOpenDirectConversation && !blocked;
    final safetyLabel = tr(
      'Báo cáo hoặc chặn ${contact.displayName}',
      'Report or block ${contact.displayName}',
    );
    return _DirectoryRow(
      title: contact.displayName,
      subtitle: blocked
          ? tr('Đã chặn · Nhấn để quản lý', 'Blocked · Tap to manage')
          : busy != null
          ? _busySubtitle(busy!)
          : relationshipLabel ?? (showEmail ? contact.email : ''),
      avatar: WebTuiAvatar(
        label: contact.displayName,
        imageUrl: contact.avatarUrl,
        gender: WebTuiAvatarGender.parse(contact.gender),
        status: canOpenChat
            ? (busy != null
                  ? WebTuiPresenceStatus.busy
                  : _contactPresenceStatus(presence))
            : null,
      ),
      // Đã chặn: bấm mở luôn bảng quản lý (như chữ "Nhấn để quản lý").
      onTap: blocked ? onSafety : (canOpenChat ? onTap : null),
      onLongPress: onSafety,
      longPressLabel: safetyLabel,
      trailing: blocked
          ? Icon(WebTuiIcons.block, size: 20, color: WebTuiColors.danger)
          : (canOpenChat && onCall != null
                ? ContactCallButtons(
                    onAudio: () => onCall!('audio'),
                    onVideo: () => onCall!('video'),
                  )
                : null),
    );
  }
}

/// Dòng kênh ở Bạn bè > Kênh: cùng kiểu dòng đồng nghiệp (ảnh 48, cao 64),
/// ảnh tròn dải màu theo loại kênh.
class _ChannelRow extends StatelessWidget {
  const _ChannelRow({
    required this.channel,
    required this.onTap,
    this.trailing,
    super.key,
  });

  final ConversationSummary channel;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final icon = conversationChannelIcon(channel);
    return _DirectoryRow(
      title: channel.title,
      subtitle: channel.preview,
      avatar: WebTuiAvatar(
        label: channel.avatarLabel ?? channel.title,
        imageUrl: channel.avatarUrl,
        icon: icon,
        gradientBase: webTuiChannelTone(icon)?.icon,
      ),
      muted: channel.muted,
      trailing: trailing,
      onTap: onTap,
    );
  }
}

/// Dòng danh bạ liền mạch: nền trang, cao 64, ảnh 48 cách chữ 12; tên 16 đậm
/// vừa, dòng phụ 13,5 màu chữ mờ. Kẻ mảnh giữa dòng do danh sách vẽ.
class _DirectoryRow extends StatelessWidget {
  const _DirectoryRow({
    required this.title,
    required this.subtitle,
    required this.avatar,
    this.onTap,
    this.onLongPress,
    this.longPressLabel,
    this.muted = false,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget avatar;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Tên thao tác nhấn giữ cho trình đọc màn hình.
  final String? longPressLabel;
  final bool muted;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final row = Material(
      color: WebTuiColors.page,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: WebTuiListDensity.rowPadding,
            ),
            child: Row(
              children: [
                avatar,
                const SizedBox(width: WebTuiListDensity.avatarGap),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: WebTuiTypography.titleMedium.copyWith(
                                fontSize: 16,
                                letterSpacing: -0.1,
                                fontWeight: FontWeight.w500,
                                color: WebTuiColors.textPrimary,
                              ),
                            ),
                          ),
                          if (muted) ...[
                            const SizedBox(width: 4),
                            Icon(
                              WebTuiIcons.bellOffFilled,
                              size: 15,
                              color: WebTuiColors.textMuted,
                            ),
                          ],
                        ],
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WebTuiTypography.bodySmall.copyWith(
                            fontSize: 13.5,
                            height: 1.3,
                            color: WebTuiColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: WebTuiSpacing.sm),
                  trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (onLongPress == null || longPressLabel == null) return row;
    return Semantics(
      onLongPressHint: longPressLabel,
      customSemanticsActions: {
        CustomSemanticsAction(label: longPressLabel!): onLongPress!,
      },
      child: row,
    );
  }
}

String? _contactRelationshipLabel(ContactSummary contact) {
  final status = contact.contactStatus?.trim();
  if (status == null || status.isEmpty || status == 'accepted') {
    return null;
  }
  if (status == 'pending') {
    return contact.isOutgoingContactRequest
        ? tr('Đã gửi lời mời', 'Invitation sent')
        : tr('Lời mời đang chờ', 'Invitation pending');
  }
  if (status == 'rejected') {
    return tr('Lời mời đã bị từ chối', 'Invitation declined');
  }
  if (status == 'cancelled') {
    return tr('Lời mời đã hủy', 'Invitation canceled');
  }
  return status;
}

/// Kênh "Ticket" (kênh bot gốc hoặc phiên riêng của nó): người xem được ticket
/// khách vào thẳng hộp thư trả lời ticket như mục Ticket trên web, không mở
/// phòng chat bot. Trả `true` khi đã mở hộp thư ticket.
bool _openCustomerTicketInbox(
  BuildContext context,
  ConversationSummary conversation, {
  Future<void> Function()? onReturn,
}) {
  final location = customerTicketLocationForConversation(
    conversation,
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(customerTicketAccessProvider),
  );
  if (location == null) return false;
  context.push<void>(location).then((_) => onReturn?.call());
  return true;
}

/// [onReturn] chạy khi người dùng rời phòng chat để danh sách có tin mới nhất,
/// số chưa đọc đúng (hộp thư chưa nhận sự kiện realtime của từng phòng).
void _openChat(
  BuildContext context,
  ConversationSummary conversation, {
  Future<void> Function()? onReturn,
  String? startCall,
}) {
  if (_openCustomerTicketInbox(context, conversation, onReturn: onReturn)) {
    return;
  }
  final queryParameters = {
    'workspaceId': conversation.workspaceId,
    'title': conversation.title,
    'kind': conversation.kind.name,
  };
  final avatarUrl = conversation.avatarUrl?.trim();
  if (avatarUrl != null && avatarUrl.isNotEmpty) {
    queryParameters['avatarUrl'] = avatarUrl;
  }
  final gender = conversation.gender?.trim();
  if (gender != null && gender.isNotEmpty) {
    queryParameters['gender'] = gender;
  }
  final peerUserId = conversation.peerUserId?.trim();
  if (peerUserId != null && peerUserId.isNotEmpty) {
    queryParameters['peerUserId'] = peerUserId;
  }
  if (startCall == 'audio' || startCall == 'video') {
    queryParameters['startCall'] = startCall!;
  }
  final participantIds = conversation.participantIds
      .map((id) => id.trim())
      .where((id) => id.isNotEmpty)
      .join(',');
  if (participantIds.isNotEmpty) {
    queryParameters['participantIds'] = participantIds;
  }
  context
      .push<void>(
        Uri(
          path: '/conversations/${conversation.channelId}',
          queryParameters: queryParameters,
        ).toString(),
        extra: conversation,
      )
      .then((_) => onReturn?.call());
}

void _openChannelDetail(BuildContext context, ConversationSummary channel) {
  context.push(
    Uri(
      path: '/channels/${channel.channelId}',
      queryParameters: {'title': channel.title},
    ).toString(),
  );
}

Future<void> _handleChannelTap(
  BuildContext context,
  ConversationHomeController controller,
  ConversationSummary channel,
) async {
  // Kênh Ticket: không mở phiên bot riêng, vào thẳng hộp thư ticket khách.
  if (_openCustomerTicketInbox(
    context,
    channel,
    onReturn: controller.syncSilently,
  )) {
    return;
  }
  final destination = await controller.openChannel(channel);
  if (destination == null || !context.mounted) {
    return;
  }
  if (channel.privateSessionMode) {
    _openChat(context, destination, onReturn: controller.syncSilently);
  } else {
    _openChannelDetail(context, destination);
  }
}

/// Chấm trạng thái trên ảnh đồng nghiệp: chỉ trực tuyến / vắng mặt (ngoại
/// tuyến không chấm, như dòng chat).
String _busySubtitle(UserBusyState busy) {
  final detail = busy.detailText(DateTime.now());
  return detail.isEmpty
      ? tr('Bận', 'Busy')
      : tr('Bận · $detail', 'Busy · $detail');
}

WebTuiPresenceStatus? _contactPresenceStatus(ConversationPresence? presence) {
  return switch (presence) {
    ConversationPresence.online => WebTuiPresenceStatus.online,
    ConversationPresence.away => WebTuiPresenceStatus.away,
    ConversationPresence.offline || null => null,
  };
}

String _timeLabel(DateTime value) {
  final now = DateTime.now();
  final local = value.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  if (day == today) {
    return '${_two(local.hour)}:${_two(local.minute)}';
  }
  if (day == today.subtract(const Duration(days: 1))) {
    return tr('Hôm qua', 'Yesterday');
  }
  final difference = today.difference(day).inDays;
  if (difference < 7) {
    return tr(
      '$difference ngày',
      difference == 1 ? '1 day ago' : '$difference days ago',
    );
  }
  return '${_two(local.day)}/${_two(local.month)}';
}

String _two(int value) => value.toString().padLeft(2, '0');

String _channelTrailing(ConversationSummary channel) {
  if (channel.isMember) {
    return channel.memberCount > 0
        ? tr('${channel.memberCount} tham gia', '${channel.memberCount} joined')
        : tr('Đã tham gia', 'Joined');
  }
  if (channel.membershipStatus == MembershipStatus.invited) {
    return tr('Chờ duyệt', 'Pending approval');
  }
  return channel.channelVisibility == ChannelVisibility.private
      ? tr('Yêu cầu', 'Request')
      : tr('Mở nhóm', 'Open group');
}

/// Giữ chấm trực tuyến của danh sách luôn mới (cùng nguồn với danh sách thành
/// viên nhóm): nghe `workspacePresenceProvider` và đẩy vào controller.
void _listenPresence(WidgetRef ref, String workspaceId) {
  ref.listen<AsyncValue<Map<String, ConversationPresence>>>(
    workspacePresenceProvider(workspaceId),
    (_, next) {
      final presence = next.valueOrNull;
      if (presence != null) {
        ref
            .read(conversationHomeControllerProvider(workspaceId).notifier)
            .applyPresence(presence);
      }
    },
  );
}
