import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/platform/biometric_auth_service.dart';
import 'package:webtui_chat/core/platform/external_url_launcher.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/features/announcements/domain/repositories/announcement_repository.dart';
import 'package:webtui_chat/features/announcements/presentation/controllers/announcement_providers.dart';
import 'package:webtui_chat/features/conversations/presentation/screens/workspace_tools_screen.dart';
import 'package:webtui_chat/features/embedded_web/application/embedded_web_access.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_access.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_device_confirmation.dart';
import 'package:webtui_chat/features/invoices/presentation/controllers/invoice_providers.dart';
import 'package:webtui_chat/features/meeting_calendar/application/meeting_calendar_providers.dart';
import 'package:webtui_chat/features/meeting_calendar/presentation/controllers/meeting_calendar_controllers.dart';
import 'package:webtui_chat/features/meeting_calendar/presentation/screens/meeting_detail_screen.dart';
import 'package:webtui_chat/features/my_notes/presentation/controllers/my_notes_access_provider.dart';
import 'package:webtui_chat/features/work_hub/presentation/controllers/work_hub_providers.dart';
import 'package:webtui_chat/features/work_hub/presentation/screens/meetings_screen.dart';
import 'package:webtui_chat/features/work_hub/presentation/screens/my_tasks_screen.dart';
import 'package:webtui_chat/features/work_hub/presentation/screens/shared_files_screen.dart';
import 'package:webtui_chat/features/work_hub/presentation/screens/shortcuts_manage_screen.dart';

import '../../meeting_calendar/meeting_calendar_fakes.dart';
import '../work_hub_fakes.dart';

final class FakeLauncher implements ExternalUrlLauncher {
  final opened = <String>[];

  @override
  Future<bool> open(String url) async {
    opened.add(url);
    return true;
  }
}

/// Dựng một màn bằng router thật nhỏ: `/` là màn kiểm thử, các route con của
/// tab Công việc dùng màn thật, route khác chỉ hiện chữ để biết đã tới đâu.
Widget workHubApp({
  required FakeWorkHubRepository repository,
  required FakeTaskRepository tasks,
  Widget home = const Scaffold(body: WorkspaceToolsScreen(workspaceId: 'ws')),
  bool workHub = true,
  bool announcements = false,
  AnnouncementRepository? announcementRepository,
  bool myNotes = true,
  bool autosocial = false,
  bool ideWeb = false,
  IdeDeviceConfirmer? ideConfirmer,
  IdeDeviceConfirmation? ideConfirmation,
  FakeLauncher? launcher,
  GlobalKey<NavigatorState>? navigatorKey,
  ThemeData? theme,
  FakeMeetingCalendarRepository? calendar,
  DateTime? now,
}) {
  final router = GoRouter(
    navigatorKey: navigatorKey,
    routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      GoRoute(
        path: '/my-tasks',
        builder: (_, state) => MyTasksScreen(
          workspaceId: 'ws',
          startWithSearch: state.uri.queryParameters['search'] == '1',
        ),
      ),
      GoRoute(
        path: '/meetings',
        builder: (_, _) => const MeetingsScreen(workspaceId: 'ws'),
      ),
      GoRoute(
        path: '/meetings/:id',
        builder: (_, state) => MeetingDetailScreen(
          workspaceId: 'ws',
          channelId: state.uri.queryParameters['channelId'] ?? '',
          meetingId: state.pathParameters['id'] ?? '',
          now: now,
        ),
      ),
      GoRoute(
        path: '/files',
        builder: (_, _) => const SharedFilesScreen(workspaceId: 'ws'),
      ),
      GoRoute(
        path: '/shortcuts',
        builder: (_, _) => const ShortcutsManageScreen(workspaceId: 'ws'),
      ),
      GoRoute(
        path: '/my-notes',
        builder: (_, _) => const Scaffold(body: Text('màn My Note')),
      ),
      GoRoute(
        path: autosocialWebRoutePath,
        builder: (_, _) => const Scaffold(body: Text('màn AutoSocial')),
      ),
      GoRoute(
        path: ideWebRoutePath,
        builder: (_, _) => const Scaffold(body: Text('màn IDE')),
      ),
      GoRoute(
        path: '/conversations/:id',
        builder: (_, state) => Scaffold(
          body: Text(
            'kênh ${state.pathParameters['id']} '
            '${state.uri.queryParameters['tool']} '
            '${state.uri.queryParameters['taskId']}',
          ),
        ),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      workHubRepositoryProvider.overrideWithValue(repository),
      collaborationTaskRepositoryProvider.overrideWithValue(tasks),
      activeServerUriProvider.overrideWithValue(
        Uri.parse('https://h.example.com/'),
      ),
      workHubEnabledProvider.overrideWithValue(workHub),
      announcementsEnabledProvider.overrideWithValue(announcements),
      invoicesEnabledProvider.overrideWithValue(false),
      if (announcementRepository != null)
        announcementRepositoryProvider.overrideWithValue(
          announcementRepository,
        ),
      myNotesEnabledProvider.overrideWithValue(myNotes),
      ideWebEnabledProvider.overrideWithValue(ideWeb),
      ideDeviceConfirmationProvider.overrideWithValue(
        ideConfirmation ?? IdeDeviceConfirmation(),
      ),
      ideDeviceConfirmerProvider.overrideWithValue(
        ideConfirmer ?? (_) async => DeviceConfirmResult.ok,
      ),
      autosocialWebEnabledProvider.overrideWithValue(autosocial),
      externalUrlLauncherProvider.overrideWithValue(launcher ?? FakeLauncher()),
      meetingCalendarRepositoryProvider.overrideWithValue(
        calendar ?? FakeMeetingCalendarRepository(),
      ),
      meetingTimezoneProvider.overrideWithValue('Asia/Ho_Chi_Minh'),
    ],
    child: MaterialApp.router(
      theme: theme ?? WebTuiTheme.light(),
      routerConfig: router,
    ),
  );
}
