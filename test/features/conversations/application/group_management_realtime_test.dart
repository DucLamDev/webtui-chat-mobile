import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/conversation_realtime_reducer.dart';
import 'package:webtui_chat/features/conversations/data/repositories/web_socket_conversation_realtime_repository.dart';
import 'package:webtui_chat/features/conversations/domain/entities/channel_exit.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_realtime_event.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/channel_exit_repository.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/channel_detail_controller.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/channel_membership_events.dart';
import 'package:webtui_chat/features/conversations/presentation/widgets/channel_exit_actions.dart';

ConversationRealtimeEvent? _parse(Map<String, Object?> envelope) {
  return ConversationRealtimeEventMapper.fromSocketData(
    jsonEncode(envelope),
    fallbackWorkspaceId: 'w1',
    fallbackChannelId: '',
  );
}

void main() {
  const reducer = ConversationRealtimeReducer();

  group('đọc sự kiện mới từ WebSocket', () {
    test('ChannelMemberUpdated: người bị đổi lấy từ payload.user_id', () {
      final event = _parse({
        'type': 'ChannelMemberUpdated',
        'room': 'workspace:w1:channel:c1',
        'user_id': 'actor',
        'payload': {
          'workspace_id': 'w1',
          'channel_id': 'c1',
          'user_id': 'u2',
          'role': 'admin',
          'actor_user_id': 'actor',
        },
      });
      expect(event?.type, ConversationRealtimeEventType.channelMemberUpdated);
      expect(event?.channelId, 'c1');
      expect(event?.userId, 'u2');
      expect(event?.payload['role'], 'admin');
    });

    test('ChannelUpdated mang name và posting_mode', () {
      final event = _parse({
        'type': 'ChannelUpdated',
        'room': 'workspace:w1:channel:c1',
        'payload': {
          'workspace_id': 'w1',
          'channel_id': 'c1',
          'name': 'Tên mới',
          'posting_mode': 'admins',
          'avatar_url': '/files/a.png',
        },
      });
      expect(event?.type, ConversationRealtimeEventType.channelUpdated);
      expect(event?.payload['name'], 'Tên mới');
      expect(event?.payload['posting_mode'], 'admins');
    });

    test('ChannelMemberLeft có reason: removed (và không có reason)', () {
      final removed = _parse({
        'type': 'ChannelMemberLeft',
        'room': 'zone:z:user:u1',
        'payload': {
          'workspace_id': 'w1',
          'channel_id': 'c1',
          'user_id': 'u1',
          'reason': 'removed',
          'actor_user_id': 'u9',
        },
      });
      expect(removed?.reason, 'removed');
      final plain = _parse({
        'type': 'ChannelMemberLeft',
        'room': 'zone:z:user:u1',
        'payload': {'workspace_id': 'w1', 'channel_id': 'c1', 'user_id': 'u1'},
      });
      expect(plain?.reason, isNull);
    });
  });

  group('phân loại', () {
    ConversationRealtimeEvent left({String? reason, String user = 'u1'}) =>
        ConversationRealtimeEvent(
          type: ConversationRealtimeEventType.channelMemberLeft,
          workspaceId: 'w1',
          channelId: 'c1',
          userId: user,
          reason: reason,
        );

    test('mình bị mời ra → removedByAdmin; tự rời → leftByMe', () {
      expect(
        reducer.membershipChange(left(reason: 'removed'), currentUserId: 'u1'),
        ChannelMembershipChange.removedByAdmin,
      );
      expect(
        reducer.membershipChange(left(), currentUserId: 'u1'),
        ChannelMembershipChange.leftByMe,
      );
      expect(
        reducer.membershipChange(
          left(reason: 'removed', user: 'u2'),
          currentUserId: 'u1',
        ),
        ChannelMembershipChange.memberLeft,
      );
    });

    test('sự kiện mới không đổi danh sách tin của phòng', () {
      final message = ChatMessage(
        id: 'm1',
        workspaceId: 'w1',
        channelId: 'c1',
        kind: 'text',
        body: 'Chào',
        createdAt: DateTime.utc(2026, 12, 10),
      );
      final next = reducer.reduce(
        ConversationRealtimeState(messages: [message]),
        const ConversationRealtimeEvent(
          type: ConversationRealtimeEventType.channelMemberUpdated,
          workspaceId: 'w1',
          channelId: 'c1',
          userId: 'u1',
        ),
        currentUserId: 'u1',
      );
      expect(next.messages, [message]);
    });
  });

  group('xử lý', () {
    late ProviderContainer container;
    late _FakeExitRepository repository;

    setUp(() {
      repository = _FakeExitRepository();
      container = ProviderContainer(
        overrides: [
          channelExitRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
    });

    bool handle(ConversationRealtimeEvent event) =>
        handleChannelMembershipEvent(
          read: container.read,
          exists: container.exists,
          event: event,
          currentUserId: 'u1',
        );

    test('bị mời ra: bỏ nhóm, lý do removed, xoá bộ nhớ đệm', () async {
      expect(
        handle(
          const ConversationRealtimeEvent(
            type: ConversationRealtimeEventType.channelMemberLeft,
            workspaceId: 'w1',
            channelId: 'c1',
            userId: 'u1',
            reason: 'removed',
          ),
        ),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);
      final signal = container.read(channelRemovalSignalProvider);
      expect(signal?.reason, ChannelRemovalReason.removed);
      expect(signal?.initiatedHere, isFalse);
      expect(repository.forgotten, ['w1/c1']);
    });

    test('vai trò của người khác đổi: màn nhóm tải lại, không bỏ nhóm', () {
      expect(
        handle(
          const ConversationRealtimeEvent(
            type: ConversationRealtimeEventType.channelMemberUpdated,
            workspaceId: 'w1',
            channelId: 'c1',
            userId: 'u2',
          ),
        ),
        isTrue,
      );
      expect(container.read(channelUpdatedTickProvider('c1')), 1);
      expect(container.read(channelRemovalSignalProvider), isNull);
      expect(repository.forgotten, isEmpty);
    });

    test('vai trò của chính mình đổi cũng tải lại màn nhóm', () {
      handle(
        const ConversationRealtimeEvent(
          type: ConversationRealtimeEventType.channelMemberUpdated,
          workspaceId: 'w1',
          channelId: 'c1',
          userId: 'u1',
        ),
      );
      expect(container.read(channelUpdatedTickProvider('c1')), 1);
    });
  });

  group('lời báo khi bị mời ra', () {
    Future<String> messageFor(
      WidgetTester tester,
      String? title,
      String channel,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => closeForRemovedChannel(
                  context,
                  ChannelRemovalSignal(
                    workspaceId: 'w1',
                    channelId: channel,
                    reason: ChannelRemovalReason.removed,
                    serial: 1,
                    groupTitle: title,
                  ),
                  workspaceId: 'w1',
                  channelId: channel,
                  navigate: false,
                ),
                child: const Text('chạy'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('chạy'));
      await tester.pump();
      return tester
          .widget<Text>(
            find.descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Text),
            ),
          )
          .data!;
    }

    testWidgets('có tên nhóm', (tester) async {
      expect(
        await messageFor(tester, 'Nhóm Kế toán', 'c-a'),
        'Bạn đã được mời ra khỏi nhóm Nhóm Kế toán.',
      );
    });

    testWidgets('không biết tên nhóm', (tester) async {
      expect(
        await messageFor(tester, null, 'c-b'),
        'Bạn đã được mời ra khỏi nhóm.',
      );
    });
  });
}

final class _FakeExitRepository implements ChannelExitRepository {
  final forgotten = <String>[];

  @override
  Future<Result<ChannelLeaveResult>> leave({
    required String workspaceId,
    required String channelId,
  }) => throw UnimplementedError();

  @override
  Future<Result<void>> delete({
    required String workspaceId,
    required String channelId,
  }) => throw UnimplementedError();

  @override
  Future<void> forgetLocally({
    required String workspaceId,
    required String channelId,
  }) async {
    forgotten.add('$workspaceId/$channelId');
  }
}
