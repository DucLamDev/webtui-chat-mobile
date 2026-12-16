import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/network/self_hosted_server_discovery.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/peer_presence.dart';
import 'package:webtui_chat/features/profile/application/use_cases/profile_use_cases.dart';
import 'package:webtui_chat/features/profile/data/datasources/user_status_remote_data_source.dart';
import 'package:webtui_chat/features/profile/domain/entities/user_busy_state.dart';
import 'package:webtui_chat/features/profile/domain/entities/user_profile.dart';
import 'package:webtui_chat/features/profile/domain/repositories/avatar_repository.dart';
import 'package:webtui_chat/features/profile/domain/repositories/profile_repository.dart';
import 'package:webtui_chat/features/profile/presentation/controllers/profile_controller.dart';
import 'package:webtui_chat/features/profile/presentation/controllers/user_status_controller.dart';
import 'package:webtui_chat/features/profile/presentation/screens/profile_screen.dart';
import 'package:webtui_chat/features/workspace/domain/repositories/workspace_session_repository.dart';

import '../data/user_status_remote_data_source_test.dart' show RecordingApi;

SelfHostedServerDiscovery _discovery({required bool userStatus}) =>
    SelfHostedServerDiscovery(
      instanceId: '11111111-1111-4111-8111-111111111111',
      discoveryVersion: '1',
      domain: 'localhost',
      name: 'Company Chat',
      apiBaseUri: Uri.parse('http://localhost:8080'),
      wsBaseUri: Uri.parse('ws://localhost:8080/ws'),
      registrationMode: 'open',
      appVersion: 'test',
      apiContractVersion: 1,
      serverVersion: 'test',
      minimumSupportedMobileVersion: '1.0.0',
      capabilities: SelfHostedCapabilities(
        moderation: true,
        reporting: true,
        blocking: true,
        accountDeletion: true,
        legalAcceptance: true,
        userStatus: userStatus,
      ),
    );

void main() {
  const row = Key('profile_busy_status_row');

  Future<(RecordingApi, ProviderContainer)> pump(
    WidgetTester tester, {
    required SelfHostedServerDiscovery? discovery,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = RecordingApi()
      ..response = {
        'data': {'busy': false, 'note': ''},
      };
    final repo = _Repo();
    final container = ProviderContainer(
      overrides: [
        activeServerDiscoveryProvider.overrideWithValue(discovery),
        userStatusRemoteDataSourceProvider.overrideWithValue(
          UserStatusRemoteDataSource(api),
        ),
        profileControllerProvider.overrideWith(
          (ref) => ProfileController(
            loadProfileUseCase: LoadProfileUseCase(repo),
            updateProfileUseCase: UpdateProfileUseCase(repo),
            changeAvatarUseCase: ChangeAvatarUseCase(
              pickerRepository: _Unused(),
              uploadRepository: _Unused(),
              profileRepository: repo,
              workspaceSessionRepository: _Unused(),
            ),
          )..load(),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: WebTuiTheme.light(),
          home: const ProfileScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (api, container);
  }

  testWidgets('thiếu cờ user_status: không có dòng Trạng thái, không gọi GET', (
    tester,
  ) async {
    final (api, _) = await pump(
      tester,
      discovery: _discovery(userStatus: false),
    );
    expect(find.byKey(row), findsNothing);
    expect(api.calls, isEmpty);
  });

  testWidgets('không biết máy chủ (null): ẩn dòng Trạng thái', (tester) async {
    final (api, _) = await pump(tester, discovery: null);
    expect(find.byKey(row), findsNothing);
    expect(api.calls, isEmpty);
  });

  testWidgets('có cờ: hiện dòng và GET một lần lúc mở', (tester) async {
    final (api, _) = await pump(
      tester,
      discovery: _discovery(userStatus: true),
    );
    expect(find.byKey(row), findsOneWidget);
    expect(api.calls, ['GET /api/v1/users/me/status']);
  });

  testWidgets(
    'PresenceChanged của chính mình thì tải lại; của người khác thì không',
    (tester) async {
      final (api, container) = await pump(
        tester,
        discovery: _discovery(userStatus: true),
      );
      PresenceChange change(String userId, int seq) => PresenceChange(
        seq: seq,
        workspaceId: 'ws-1',
        summary: PresenceSummary(
          userId: userId,
          status: ConversationPresence.online,
          lastHeartbeatAt: DateTime.utc(2026, 12, 16),
        ),
      );
      container.read(presenceChangeProvider.notifier).state = change(
        'u-khac',
        1,
      );
      await tester.pumpAndSettle();
      expect(api.calls, hasLength(1));
      container.read(presenceChangeProvider.notifier).state = change('u-me', 2);
      await tester.pumpAndSettle();
      expect(api.calls, hasLength(2));
    },
  );

  testWidgets('app quay lại từ nền thì tải lại trạng thái', (tester) async {
    final (api, _) = await pump(
      tester,
      discovery: _discovery(userStatus: true),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(api.calls, hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(api.calls, hasLength(2));
  });

  group('UserStatusController', () {
    test(
      'lưu lỗi (400): giữ trạng thái cũ, có lời báo, không kẹt đang lưu',
      () async {
        final api = RecordingApi()
          ..response = {
            'data': {'busy': false, 'note': ''},
          };
        final controller = UserStatusController(
          UserStatusRemoteDataSource(api),
        );
        await controller.load();
        expect(controller.state.status?.busy, isFalse);

        api.failWrites = true;
        final ok = await controller.setBusy(
          duration: BusyDuration.oneHour,
          note: 'Họp',
          now: DateTime(2026, 12, 16, 10),
        );
        expect(ok, isFalse);
        expect(controller.state.status?.busy, isFalse);
        expect(controller.state.errorMessage, isNotNull);
        expect(controller.state.isSaving, isFalse);

        expect(await controller.clear(), isFalse);
        expect(controller.state.errorMessage, isNotNull);

        api
          ..failWrites = false
          ..response = {
            'data': {'busy': true, 'status': 'busy', 'note': 'Họp'},
          };
        expect(
          await controller.setBusy(duration: BusyDuration.untilTurnedOff),
          isTrue,
        );
        expect(controller.state.errorMessage, isNull);
        expect(controller.state.status?.busy, isTrue);
      },
    );
  });
}

final class _Repo implements ProfileRepository {
  UserProfile get _profile => const UserProfile(
    id: 'u-me',
    email: 'me@example.com',
    username: 'me',
    displayName: 'Tôi',
    status: 'active',
    locale: 'vi',
    timezone: 'Asia/Ho_Chi_Minh',
  );

  @override
  Future<Result<UserProfile>> me() async => Success(_profile);

  @override
  Future<Result<UserProfile>> updateMe(UpdateProfileCommand command) async =>
      Success(_profile);
}

final class _Unused
    implements
        AvatarPickerRepository,
        AvatarUploadRepository,
        WorkspaceSessionRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
