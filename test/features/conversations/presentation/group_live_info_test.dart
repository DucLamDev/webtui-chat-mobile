import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/channel_use_cases.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/load_conversation_home_use_case.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/open_direct_conversation_use_case.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/conversation_repository.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/conversation_home_controller.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/group_management_controller.dart';
import 'package:webtui_chat/features/workspace/domain/repositories/workspace_session_repository.dart';

ConversationSummary _group({required String title, required bool canPost}) =>
    ConversationSummary(
      id: 'g1',
      workspaceId: 'ws',
      channelId: 'g1',
      kind: ConversationKind.channel,
      title: title,
      preview: '',
      updatedAt: DateTime.utc(2026, 12, 16),
      channelVisibility: ChannelVisibility.private,
      membershipStatus: MembershipStatus.active,
      canPost: canPost,
    );

void main() {
  test('phòng chat theo dõi trước khi danh sách hội thoại được tạo / tải xong: '
      'vẫn nhận tên và quyền nhắn mới', () async {
    final repo = _Repository();
    final container = ProviderContainer(
      overrides: [
        conversationHomeControllerProvider.overrideWith(
          (ref, id) => ConversationHomeController(
            workspaceId: id,
            loadConversationHomeUseCase: LoadConversationHomeUseCase(
              conversationRepository: repo,
              workspaceSessionRepository: _Session(),
            ),
            openDirectConversationUseCase: OpenDirectConversationUseCase(repo),
            openPrivateChannelSessionUseCase: OpenPrivateChannelSessionUseCase(
              repo,
            ),
          )..load(),
        ),
      ],
    );
    addTearDown(container.dispose);
    const scope = (workspaceId: 'ws', channelId: 'g1');

    // Phòng chat (mở từ thông báo) theo dõi trước: danh sách chưa có.
    final seen = <GroupLiveInfo?>[];
    container.listen<GroupLiveInfo?>(
      groupLiveInfoProvider(scope),
      (_, next) => seen.add(next),
      fireImmediately: true,
    );
    expect(seen.single, isNull);

    // Danh sách tải xong sau đó: nhóm đã chuyển sang chỉ trưởng / phó nhóm
    // được nhắn và đổi tên.
    repo.channels.complete([_group(title: 'Tên mới', canPost: false)]);
    await pumpEventQueue();

    expect(
      container.read(groupLiveInfoProvider(scope)),
      const GroupLiveInfo(title: 'Tên mới', canPost: false),
    );
    expect(seen.last, const GroupLiveInfo(title: 'Tên mới', canPost: false));
    expect(container.exists(conversationHomeControllerProvider('ws')), isTrue);
  });
}

final class _Repository implements ConversationRepository {
  final channels = Completer<List<ConversationSummary>>();

  @override
  Future<Result<List<ConversationSummary>>> listDirectConversations({
    required String workspaceId,
  }) async => const Success([]);

  @override
  Future<Result<List<ConversationSummary>>> listChannels({
    required String workspaceId,
  }) async => Success(await channels.future);

  @override
  Future<Result<List<ContactSummary>>> listContacts() async =>
      const Success([]);

  @override
  Future<Result<List<ContactSummary>>> listContactRequests({
    String status = 'all',
  }) async => const Success([]);

  @override
  Future<Result<List<ContactSummary>>> listWorkspaceMembers({
    required String workspaceId,
  }) async => const Success([]);

  @override
  Future<Result<List<PresenceSummary>>> listPresence({
    required String workspaceId,
  }) async => const Success([]);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _Session implements WorkspaceSessionRepository {
  @override
  Future<String?> readActiveWorkspaceId() async => 'ws';

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
