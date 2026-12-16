import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/conversations/data/repositories/web_socket_conversation_realtime_repository.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_realtime_event.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/conversation_repository.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/peer_presence.dart';
import 'package:webtui_chat/features/profile/domain/entities/user_busy_state.dart';

ConversationRealtimeEvent? _parse(Map<String, dynamic> payload) =>
    ConversationRealtimeEventMapper.fromSocketData(
      jsonEncode({
        'type': 'PresenceChanged',
        'room': 'user:u1',
        'payload': payload,
      }),
      fallbackWorkspaceId: 'ws-1',
      fallbackChannelId: '',
    );

void main() {
  final beat = DateTime.utc(2026, 11, 17, 3, 30);

  group('parse PresenceChanged', () {
    test('đọc đủ trường', () {
      final event = _parse({
        'workspace_id': 'ws-1',
        'user_id': 'u2',
        'status': 'online',
        'last_heartbeat_at': '2026-11-17T03:30:00Z',
      })!;
      expect(event.type, ConversationRealtimeEventType.presenceChanged);
      final summary = presenceFromRealtimeEvent(event)!;
      expect(summary.userId, 'u2');
      expect(summary.status, ConversationPresence.online);
      expect(summary.lastHeartbeatAt, beat);
    });

    test('thiếu trường thì bỏ sự kiện', () {
      expect(_parse({'workspace_id': 'ws-1', 'status': 'online'}), isNull);
      expect(
        _parse({
          'workspace_id': 'ws-1',
          'user_id': 'u2',
          'last_heartbeat_at': '2026-11-17T03:30:00Z',
        }),
        isNull,
      );
    });
  });

  group('provider cập nhật theo sự kiện', () {
    late _Repo repository;
    late ProviderContainer container;

    setUp(() {
      repository = _Repo([
        PresenceSummary(
          userId: 'u2',
          status: ConversationPresence.offline,
          lastHeartbeatAt: beat,
        ),
      ]);
      container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
    });

    ConversationRealtimeEvent event(String workspace, String status) => _parse({
      'workspace_id': workspace,
      'user_id': 'u2',
      'status': status,
      'last_heartbeat_at': '2026-11-17T04:00:00Z',
    })!;

    test('chấm xanh + thanh phòng chat đổi ngay, không gọi API thêm', () async {
      final list = container.listen(
        workspacePresenceProvider('ws-1'),
        (_, _) {},
      );
      final peer = container.listen(
        peerPresenceProvider((workspaceId: 'ws-1', peerUserId: 'u2')),
        (_, _) {},
      );
      addTearDown(list.close);
      addTearDown(peer.close);
      expect(
        (await container.read(workspacePresenceProvider('ws-1').future))['u2'],
        ConversationPresence.offline,
      );
      expect(repository.calls, 1, reason: 'hai provider dùng chung một lượt');

      handlePresenceRealtimeEvent(
        read: container.read,
        event: event('ws-1', 'online'),
        workspaceId: 'ws-1',
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(workspacePresenceProvider('ws-1')).value!['u2'],
        ConversationPresence.online,
      );
      final summary = container
          .read(peerPresenceProvider((workspaceId: 'ws-1', peerUserId: 'u2')))
          .value!;
      expect(summary.status, ConversationPresence.online);
      expect(summary.lastHeartbeatAt, DateTime.utc(2026, 11, 17, 4));
      expect(repository.calls, 1);
    });

    test('sự kiện của workspace khác bị bỏ', () async {
      final sub = container.listen(
        workspacePresenceProvider('ws-1'),
        (_, _) {},
      );
      addTearDown(sub.close);
      await container.read(workspacePresenceProvider('ws-1').future);
      handlePresenceRealtimeEvent(
        read: container.read,
        event: event('ws-2', 'online'),
        workspaceId: 'ws-1',
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(workspacePresenceProvider('ws-1')).value!['u2'],
        ConversationPresence.offline,
      );
    });

    testWidgets(
      'Bận qua sự kiện của người không có trong GET /presence: giữ qua lượt tải '
      'định kỳ, bỏ khi tải lại bắt buộc',
      (tester) async {
        // Người lâu không mở workspace này: máy chủ đã dọn bản ghi hiện diện
        // nên danh sách không có, nhưng đổi Bận vẫn có PresenceChanged.
        final busy = container.listen(workspaceBusyProvider('ws-1'), (_, _) {});
        final peer = container.listen(
          peerPresenceProvider((workspaceId: 'ws-1', peerUserId: 'u3')),
          (_, _) {},
        );
        addTearDown(busy.close);
        addTearDown(peer.close);
        await tester.pump();
        expect(repository.calls, 1);

        void send({required bool isBusy}) {
          handlePresenceRealtimeEvent(
            read: container.read,
            event: _parse({
              'workspace_id': 'ws-1',
              'user_id': 'u3',
              'status': 'offline',
              'last_heartbeat_at': '2026-11-17T04:00:00Z',
              'busy': isBusy,
              if (isBusy) 'status_text': 'Nghỉ phép',
              if (isBusy) 'busy_until': '2099-01-01T00:00:00Z',
            })!,
            workspaceId: 'ws-1',
          );
        }

        const staleMember = UserBusyState(busy: true, note: 'cũ');
        UserBusyState? effective() => activeBusyFor(
          userId: 'u3',
          presenceBusy: container.read(workspaceBusyProvider('ws-1')).value!,
          memberBusy: staleMember,
          now: DateTime.now(),
        );

        send(isBusy: true);
        await tester.pump();
        expect(effective()?.note, 'Nghỉ phép');

        // Lượt tải định kỳ: danh sách vẫn không có u3 → vẫn Bận theo sự kiện,
        // đầu phòng chat vẫn hiện Bận, không hiện "Hoạt động … trước".
        await tester.pump(workspacePresenceRefreshInterval);
        await tester.pump();
        expect(repository.calls, 2);
        expect(effective()?.note, 'Nghỉ phép');
        final label = peerPresenceLabel(
          container
              .read(
                peerPresenceProvider((workspaceId: 'ws-1', peerUserId: 'u3')),
              )
              .value,
          DateTime.now(),
        )!;
        expect(label.busy, isTrue);
        expect(label.online, isFalse);

        // Tắt Bận: qua lượt tải định kỳ vẫn không Bận, không nhảy về số liệu
        // cũ của danh sách thành viên.
        send(isBusy: false);
        await tester.pump();
        await tester.pump(workspacePresenceRefreshInterval);
        await tester.pump();
        expect(repository.calls, 3);
        expect(effective(), isNull);
        expect(
          peerPresenceLabel(
            container
                .read(
                  peerPresenceProvider((workspaceId: 'ws-1', peerUserId: 'u3')),
                )
                .value,
            DateTime.now(),
          ),
          isNull,
        );

        // Nối lại / quay lại từ nền: có thể đã lỡ sự kiện → bỏ, dùng dữ liệu
        // thành viên.
        refreshPresenceNow(container.read);
        await tester.pump();
        await tester.pump();
        expect(repository.calls, 4);
        expect(
          container
              .read(workspaceBusyProvider('ws-1'))
              .value!
              .containsKey('u3'),
          isFalse,
        );
        expect(effective(), staleMember);

        // Huỷ trong thân test để bộ hẹn giờ tải định kỳ dừng trước khi
        // testWidgets kiểm còn hẹn giờ treo.
        container.dispose();
      },
    );

    test('refreshPresenceNow tải lại ngay', () async {
      final sub = container.listen(
        workspacePresenceProvider('ws-1'),
        (_, _) {},
      );
      addTearDown(sub.close);
      await container.read(workspacePresenceProvider('ws-1').future);
      expect(repository.calls, 1);
      refreshPresenceNow(container.read);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(repository.calls, 2);
    });
  });
}

final class _Repo implements ConversationRepository {
  _Repo(this.items);

  final List<PresenceSummary> items;
  int calls = 0;

  @override
  Future<Result<List<PresenceSummary>>> listPresence({
    required String workspaceId,
  }) async {
    calls++;
    return Success(items);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
