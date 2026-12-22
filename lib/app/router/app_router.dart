import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/diagnostics/client_error_reporter.dart';
import '../../features/announcements/presentation/announcement_routes.dart';
import '../../features/announcements/presentation/screens/announcement_detail_screen.dart';
import '../../features/announcements/presentation/screens/announcements_screen.dart';
import '../../features/approvals/presentation/screens/approval_detail_screen.dart';
import '../../features/approvals/presentation/screens/approval_list_screen.dart';
import '../../features/auth/domain/entities/email_verification.dart';
import '../../features/auth/presentation/screens/device_approval_pending_screen.dart';
import '../../features/auth/presentation/screens/device_approval_review_screen.dart';
import '../../features/auth/presentation/screens/email_verification_screen.dart';
import '../../features/auth/presentation/screens/login_mfa_screen.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/qr_login_screen.dart';
import '../../features/business/presentation/screens/business_route_screen.dart';
import '../../features/conversations/domain/entities/conversation_summary.dart';
import '../../features/conversations/presentation/screens/channel_create_screen.dart';
import '../../features/conversations/presentation/screens/channel_detail_screen.dart';
import '../../features/conversations/presentation/screens/chat_room_screen.dart';
import '../../features/customer_tickets/presentation/screens/customer_ticket_detail_screen.dart';
import '../../features/customer_tickets/presentation/screens/customer_ticket_list_screen.dart';
import '../../features/embedded_web/application/embedded_web_access.dart';
import '../../features/embedded_web/presentation/screens/embedded_web_screen.dart';
import '../../features/home/presentation/screens/home_shell_screen.dart';
import '../../features/ide_web/application/ide_web_access.dart';
import '../../features/ide_web/presentation/screens/ide_web_screen.dart';
import '../../features/inbox/presentation/screens/inbox_conversation_screen.dart';
import '../../features/inbox/presentation/screens/inbox_list_screen.dart';
import '../../features/invoices/presentation/invoice_routes.dart';
import '../../features/invoices/presentation/screens/invoice_companies_screen.dart';
import '../../features/invoices/presentation/screens/invoice_detail_screen.dart';
import '../../features/invoices/presentation/screens/invoice_sites_screen.dart';
import '../../features/invoices/presentation/screens/invoices_screen.dart';
import '../../features/meeting_calendar/presentation/screens/meeting_detail_screen.dart';
import '../../features/my_notes/presentation/screens/my_note_editor_screen.dart';
import '../../features/my_notes/presentation/screens/my_notes_screen.dart';
import '../../features/notifications/presentation/screens/notifications_route_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/scheduled_items/presentation/screens/scheduled_items_screen.dart';
import '../../features/settings/presentation/screens/app_settings_screen.dart';
import '../../features/settings/presentation/screens/feedback_screen.dart';
import '../../features/settings/presentation/screens/privacy_sessions_screen.dart';
import '../../features/work_hub/presentation/screens/meetings_screen.dart';
import '../../features/work_hub/presentation/screens/my_tasks_screen.dart';
import '../../features/work_hub/presentation/screens/shared_files_screen.dart';
import '../../features/work_hub/presentation/screens/shortcuts_manage_screen.dart';
import '../../features/workspace/presentation/screens/invite_screen.dart';
import '../../features/workspace/presentation/screens/workspace_selector_screen.dart';
import '../../l10n/app_strings.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/login',
    routes: [
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) {
          return LoginScreen(
            onLoginSuccess: () => context.go(workspacePickerAfterLoginPath),
            onDeviceApprovalRequired: () =>
                context.go(deviceApprovalPendingPath),
            onEmailVerificationRequired: (ticket) =>
                context.push(emailVerificationLocation(ticket)),
            onMfaRequired: () => context.push(loginMfaPath),
          );
        },
      ),
      GoRoute(
        path: loginMfaPath,
        name: 'login-mfa',
        builder: (context, state) => const LoginMfaScreen(),
      ),
      GoRoute(
        path: '/workspaces',
        name: 'workspaces',
        builder: (context, state) {
          return WorkspaceSelectorScreen(
            firstLogin: state.uri.queryParameters['first'] == '1',
            onWorkspaceSelected: () => context.go('/'),
          );
        },
      ),
      GoRoute(
        path: '/qr-login',
        name: 'qr-login',
        builder: (context, state) => const QrLoginScreen(),
      ),
      GoRoute(
        path: deviceApprovalPendingPath,
        name: 'device-approval-pending',
        builder: (context, state) => const DeviceApprovalPendingScreen(),
      ),
      GoRoute(
        path: '/device-approvals/:session_id',
        name: 'device-approval-review',
        builder: (context, state) => DeviceApprovalReviewScreen(
          sessionId: state.pathParameters['session_id'] ?? '',
        ),
      ),
      GoRoute(
        path: emailVerificationPath,
        name: 'verify-email',
        builder: (context, state) => EmailVerificationScreen(
          ticket: EmailVerificationTicket.fromQuery(state.uri.queryParameters),
        ),
      ),
      GoRoute(
        path: '/invite/:token',
        name: 'invite',
        builder: (context, state) =>
            InviteScreen(token: state.pathParameters['token'] ?? ''),
      ),
      GoRoute(
        path: '/',
        name: 'home',
        builder: (context, state) {
          return HomeShellScreen(
            initialTabIndex: _homeInitialTabIndex(
              state.uri.queryParameters['tab'],
            ),
          );
        },
      ),
      GoRoute(
        path: '/conversations/:channel_id',
        name: 'conversation',
        builder: (context, state) {
          final participantIds = state.uri.queryParameters['participantIds']
              ?.split(',')
              .map((id) => id.trim())
              .where((id) => id.isNotEmpty)
              .toList(growable: false);
          return ChatRoomScreen(
            channelId: state.pathParameters['channel_id'] ?? '',
            workspaceId: state.uri.queryParameters['workspaceId'],
            avatarUrl: state.uri.queryParameters['avatarUrl'],
            avatarGender: state.uri.queryParameters['gender'],
            title:
                state.uri.queryParameters['title'] ??
                tr('Hội thoại', 'Conversation'),
            initialMessageId: state.uri.queryParameters['messageId'],
            conversation: state.extra is ConversationSummary
                ? state.extra! as ConversationSummary
                : null,
            peerUserId: state.uri.queryParameters['peerUserId'],
            participantIds: participantIds ?? const [],
            initialTool: state.uri.queryParameters['tool'],
            initialTaskId: state.uri.queryParameters['taskId'],
            initialCallMode: state.uri.queryParameters['startCall'],
          );
        },
      ),
      GoRoute(
        path: '/notifications',
        name: 'notifications',
        builder: (context, state) {
          return NotificationsRouteScreen(
            workspaceId: state.uri.queryParameters['workspaceId'],
          );
        },
      ),
      GoRoute(
        path: '/channels/new',
        name: 'channel-create',
        builder: (context, state) => const ChannelCreateScreen(),
      ),
      GoRoute(
        path: '/channels/:channel_id',
        name: 'channel-detail',
        builder: (context, state) {
          return ChannelDetailScreen(
            channelId: state.pathParameters['channel_id'] ?? '',
            initialTitle:
                state.uri.queryParameters['title'] ?? tr('Nhóm', 'Group'),
          );
        },
      ),
      GoRoute(
        path: '/profile',
        name: 'profile',
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: '/settings',
        name: 'settings',
        builder: (context, state) => const AppSettingsScreen(),
      ),
      GoRoute(
        path: '/privacy',
        name: 'privacy',
        builder: (context, state) => const PrivacySessionsScreen(),
      ),
      GoRoute(
        path: '/feedback',
        name: 'feedback',
        builder: (context, state) => const FeedbackScreen(),
      ),
      // Nghiệp vụ: chỉ khi máy chủ bật automation (discovery).
      GoRoute(
        path: '/business',
        name: 'business',
        builder: (context, state) => BusinessRouteScreen(
          workspaceId: state.uri.queryParameters['workspaceId'],
        ),
      ),
      // Phê duyệt: màn tự kiểm capabilities.approvals + quyền approval.view.
      GoRoute(
        path: '/approvals',
        name: 'approvals',
        builder: (context, state) => ApprovalListScreen(
          workspaceId: state.uri.queryParameters['workspaceId'],
        ),
      ),
      GoRoute(
        path: '/approvals/:approval_id',
        name: 'approval',
        builder: (context, state) => ApprovalDetailScreen(
          approvalId: state.pathParameters['approval_id'] ?? '',
          workspaceId: state.uri.queryParameters['workspaceId'],
        ),
      ),
      // Hộp thư khách đa kênh: màn tự kiểm discovery + quyền inbox.view.
      GoRoute(
        path: '/inbox',
        name: 'inbox',
        builder: (context, state) => InboxListScreen(
          workspaceId: state.uri.queryParameters['workspaceId'],
        ),
      ),
      GoRoute(
        path: '/inbox/:conversation_id',
        name: 'inbox-conversation',
        builder: (context, state) => InboxConversationScreen(
          conversationId: state.pathParameters['conversation_id'] ?? '',
          workspaceId: state.uri.queryParameters['workspaceId'],
        ),
      ),
      // Ticket khách (máy chủ nội bộ): màn tự kiểm discovery + quyền.
      GoRoute(
        path: '/customer-tickets',
        name: 'customer-tickets',
        builder: (context, state) => CustomerTicketListScreen(
          workspaceId: state.uri.queryParameters['workspaceId'],
        ),
      ),
      GoRoute(
        path: '/customer-tickets/:ticket_id',
        name: 'customer-ticket',
        builder: (context, state) => CustomerTicketDetailScreen(
          ticketId: state.pathParameters['ticket_id'] ?? '',
          workspaceId: state.uri.queryParameters['workspaceId'],
        ),
      ),
      // My Note: màn tự kiểm capabilities.my_notes; `new` = ghi chú mới.
      GoRoute(
        path: '/my-notes',
        name: 'my-notes',
        builder: (context, state) => MyNotesScreen(
          workspaceId: state.uri.queryParameters['workspaceId'],
        ),
      ),
      GoRoute(
        path: '/my-notes/:note_id',
        name: 'my-note',
        builder: (context, state) => MyNoteEditorScreen(
          noteId: state.pathParameters['note_id'] ?? 'new',
          workspaceId: state.uri.queryParameters['workspaceId'],
          initialFolderId: state.uri.queryParameters['folderId'],
        ),
      ),
      // VPSTTT IDE nhúng: màn tự kiểm quyền lại; callback không qua location.
      GoRoute(
        path: ideWebRoutePath,
        name: 'ide-web',
        builder: (context, state) => const IdeWebScreen(),
      ),
      // Trang web nhúng (WebView): trang quản trị từ Cài đặt, AutoSocial từ tab
      // Công việc. Màn tự đọc lại trang từ provider (null = tắt / không quyền).
      GoRoute(
        path: adminWebRoutePath,
        name: 'admin-web',
        builder: (context, state) =>
            EmbeddedWebScreen(pageProvider: adminWebPageProvider),
      ),
      GoRoute(
        path: autosocialWebRoutePath,
        name: 'autosocial-web',
        builder: (context, state) =>
            EmbeddedWebScreen(pageProvider: autosocialWebPageProvider),
      ),
      // Tab Công việc: màn con (việc của tôi, lịch họp, tệp, lối tắt).
      GoRoute(
        path: '/my-tasks',
        name: 'my-tasks',
        builder: (context, state) => _workspaceScoped(
          state,
          (workspaceId) => MyTasksScreen(
            workspaceId: workspaceId,
            startWithSearch: state.uri.queryParameters['search'] == '1',
          ),
        ),
      ),
      GoRoute(
        path: '/meetings',
        name: 'meetings',
        builder: (context, state) => _workspaceScoped(
          state,
          (workspaceId) => MeetingsScreen(workspaceId: workspaceId),
        ),
      ),
      GoRoute(
        path: '/meetings/:meeting_id',
        name: 'meeting-detail',
        builder: (context, state) => _workspaceScoped(
          state,
          (workspaceId) => MeetingDetailScreen(
            workspaceId: workspaceId,
            channelId: state.uri.queryParameters['channelId'] ?? '',
            meetingId: state.pathParameters['meeting_id'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: '/files',
        name: 'shared-files',
        builder: (context, state) => _workspaceScoped(
          state,
          (workspaceId) => SharedFilesScreen(workspaceId: workspaceId),
        ),
      ),
      GoRoute(
        path: '/scheduled',
        name: 'scheduled-items',
        builder: (context, state) => _workspaceScoped(
          state,
          (workspaceId) => ScheduledItemsScreen(workspaceId: workspaceId),
        ),
      ),
      GoRoute(
        path: '/shortcuts',
        name: 'shortcuts',
        builder: (context, state) => _workspaceScoped(
          state,
          (workspaceId) => ShortcutsManageScreen(workspaceId: workspaceId),
        ),
      ),
      // Sổ hoá đơn: quyền do máy chủ kiểm; màn chi tiết tự báo 403 / bot tắt.
      GoRoute(
        path: invoicesPath,
        name: 'invoices',
        builder: (context, state) => _workspaceScoped(
          state,
          (workspaceId) => InvoicesScreen(workspaceId: workspaceId),
        ),
      ),
      GoRoute(
        path: '$invoicesPath/:invoice_id',
        name: 'invoice-detail',
        builder: (context, state) {
          final id = state.pathParameters['invoice_id'] ?? '';
          return _workspaceScoped(
            state,
            (workspaceId) => InvoiceDetailScreen(
              key: ValueKey('invoice_$workspaceId/$id'),
              workspaceId: workspaceId,
              invoiceId: id,
            ),
          );
        },
      ),
      GoRoute(
        path: invoiceCompaniesPath,
        name: 'invoice-companies',
        builder: (context, state) => _workspaceScoped(
          state,
          (workspaceId) => InvoiceCompaniesScreen(workspaceId: workspaceId),
        ),
      ),
      GoRoute(
        path: invoiceSitesPath,
        name: 'invoice-sites',
        builder: (context, state) => _workspaceScoped(
          state,
          (workspaceId) => InvoiceSitesScreen(workspaceId: workspaceId),
        ),
      ),
      // Thông báo công ty: màn tự kiểm capabilities.announcements.
      GoRoute(
        path: announcementsPath,
        name: 'announcements',
        builder: (context, state) => _workspaceScoped(
          state,
          (workspaceId) => AnnouncementsScreen(workspaceId: workspaceId),
        ),
      ),
      GoRoute(
        path: '$announcementsPath/:announcement_id',
        name: 'announcement-detail',
        builder: (context, state) => _workspaceScoped(state, (workspaceId) {
          final id = state.pathParameters['announcement_id'] ?? '';
          return AnnouncementDetailScreen(
            // Chuyển thẳng từ bài này sang bài khác là màn mới: mốc đã đọc /
            // đã xác nhận của bài trước không dính sang.
            key: ValueKey('announcement_$workspaceId/$id'),
            workspaceId: workspaceId,
            announcementId: id,
          );
        }),
      ),
    ],
  );
  // Báo lỗi gắn tên màn đang mở (mẫu đường dẫn, không có mã định danh).
  void trackScreen() {
    final matches = router.routerDelegate.currentConfiguration.matches;
    final route = matches.isEmpty ? null : matches.last.route;
    ClientErrorReporter.shared.screen = route is GoRoute ? route.path : null;
  }

  router.routerDelegate.addListener(trackScreen);
  ref.onDispose(() => router.routerDelegate.removeListener(trackScreen));
  return router;
});

/// Màn con lấy workspace từ `?workspaceId=`, thiếu thì dùng workspace đang chọn.
Widget _workspaceScoped(
  GoRouterState state,
  Widget Function(String workspaceId) build,
) {
  return Consumer(
    builder: (context, ref, _) => build(
      resolveMyNotesWorkspaceId(ref, state.uri.queryParameters['workspaceId']),
    ),
  );
}

int _homeInitialTabIndex(String? value) {
  switch (value?.trim().toLowerCase()) {
    case 'contacts':
      return 1;
    // Kênh đã gộp vào hộp thư Tin nhắn.
    case 'channels':
      return 0;
    case 'tools':
      return 2;
    case 'settings':
      return 3;
    default:
      return 0;
  }
}
