import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/design_system/components/webtui_components.dart';
import 'package:webtui_chat/features/conversations/data/repositories/web_socket_conversation_realtime_repository.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';
import 'package:webtui_chat/features/conversations/domain/entities/group_role.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/channel_detail_controller.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/peer_presence.dart';
import 'package:webtui_chat/features/conversations/presentation/screens/channel_detail_screen.dart';
import 'package:webtui_chat/features/conversations/presentation/widgets/group_management_widgets.dart';
import 'package:webtui_chat/features/profile/domain/entities/user_busy_state.dart';

import 'chat_room_body_harness.dart';

void main() {
  final now = DateTime(2026, 12, 16, 10, 0);
  final until = DateTime(2026, 12, 16, 15, 30);
  PresenceSummary summary(UserBusyState busy) => PresenceSummary(
    userId: 'peer',
    status: ConversationPresence.online,
    lastHeartbeatAt: now,
    busyState: busy,
  );

  test('nhãn đầu phòng: Bận + ghi chú + tới HH:mm, qua hạn thì tự hết', () {
    final busy = UserBusyState(busy: true, note: 'Họp', until: until);
    final label = peerPresenceLabel(summary(busy), now)!;
    expect(label.busy, isTrue);
    expect(label.text, 'Bận · Họp · tới 15:30');
    final later = peerPresenceLabel(
      summary(busy),
      until.add(const Duration(minutes: 1)),
    )!;
    expect(later.busy, isFalse);
    expect(later.text, 'Đang hoạt động');
  });

  test('PresenceChanged đọc thêm busy / status_text / busy_until', () {
    final event = ConversationRealtimeEventMapper.fromSocketData(
      jsonEncode({
        'type': 'PresenceChanged',
        'room': 'user:u1',
        'payload': {
          'workspace_id': 'ws',
          'user_id': 'u2',
          'status': 'online',
          'last_heartbeat_at': '2026-12-16T03:00:00Z',
          'busy': true,
          'status_text': 'Họp',
          'busy_until': '2099-01-01T00:00:00Z',
        },
      }),
      fallbackWorkspaceId: 'ws',
      fallbackChannelId: '',
    )!;
    final parsed = presenceFromRealtimeEvent(event)!;
    expect(parsed.busyState.busy, isTrue);
    expect(parsed.busyState.note, 'Họp');
    // Máy chủ cũ không gửi trường: không bận.
    final old = ConversationRealtimeEventMapper.fromSocketData(
      jsonEncode({
        'type': 'PresenceChanged',
        'room': 'user:u1',
        'payload': {
          'workspace_id': 'ws',
          'user_id': 'u2',
          'status': 'online',
          'last_heartbeat_at': '2026-12-16T03:00:00Z',
        },
      }),
      fallbackWorkspaceId: 'ws',
      fallbackChannelId: '',
    )!;
    expect(presenceFromRealtimeEvent(old)!.busyState.busy, isFalse);
  });

  test('gộp nhiều thiết bị: bản ghi nào báo bận thì người đó bận', () {
    final merged = presenceSummaryByUser([
      summary(UserBusyState.idle),
      summary(const UserBusyState(busy: true, note: 'x')),
    ]);
    expect(merged['peer']!.busyState.busy, isTrue);
  });

  test('activeBusyFor: hiện diện thắng thành viên, hết hạn thì null', () {
    const member = UserBusyState(busy: true);
    expect(
      activeBusyFor(
        userId: 'a',
        presenceBusy: const {},
        memberBusy: member,
        now: now,
      ),
      member,
    );
    expect(
      activeBusyFor(
        userId: 'a',
        presenceBusy: const {'a': UserBusyState.idle},
        memberBusy: member,
        now: now,
      ),
      isNull,
    );
    expect(
      activeBusyFor(
        userId: 'a',
        presenceBusy: {'a': UserBusyState(busy: true, until: until)},
        now: until,
      ),
      isNull,
    );
  });

  testWidgets('đầu phòng 1-1 hiện huy hiệu Bận đỏ + ghi chú', (tester) async {
    await pumpChatRoom(
      tester,
      withAppBar: true,
      messages: const [],
      presence: peerPresenceLabel(
        summary(UserBusyState(busy: true, note: 'Họp', until: until)),
        now,
      ),
    );
    expect(find.byKey(const Key('chat_room_busy_status')), findsOneWidget);
    expect(find.text('Bận'), findsOneWidget);
    expect(find.text('Họp · tới 15:30'), findsOneWidget);
  });

  testWidgets('danh sách thành viên: chấm đỏ + dòng "Bận · …" như Danh bạ, '
      'nhãn vai trò giữ cạnh tên, hết hạn thì mất', (tester) async {
    var role = GroupRole.member;
    ChannelMember member(UserBusyState busy) => ChannelMember(
      channelId: 'g',
      userId: 'thien',
      email: 'thien@x',
      username: 'thien',
      displayName: 'Bùi Tú Thiên',
      status: 'active',
      joinedAt: DateTime.utc(2026, 11, 1),
      busyState: busy,
      role: role,
    );
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    Future<void> pump(UserBusyState busy) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChannelMembersTab(
                state: ChannelDetailState(
                  scope: const ChannelDetailScope(
                    workspaceId: 'ws',
                    channelId: 'g',
                    initialTitle: 'N',
                  ),
                  members: [member(busy)],
                ),
                inviteController: controller,
                onInvite: () {},
                onApprove: (_) {},
                onReject: (_) {},
                currentUserId: 'lam',
                blockedUserIds: const {},
                presenceByUserId: const {},
                onSafety: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await pump(
      UserBusyState(
        busy: true,
        note: 'Họp',
        until: DateTime.now().add(const Duration(hours: 1)),
      ),
    );
    final item = tester.widget<WebTuiConversationListItem>(
      find.byType(WebTuiConversationListItem),
    );
    expect(item.status, WebTuiPresenceStatus.busy);
    expect(item.preview, startsWith('Bận · Họp · tới '));
    expect(item.badgeLabel, isNull);
    // Trưởng nhóm đang Bận: nhãn vai trò vẫn ở cạnh tên.
    role = GroupRole.owner;
    await pump(
      UserBusyState(
        busy: true,
        until: DateTime.now().add(const Duration(hours: 1)),
      ),
    );
    final owner = tester.widget<WebTuiConversationListItem>(
      find.byType(WebTuiConversationListItem),
    );
    expect(owner.badgeLabel, groupRoleLabel(GroupRole.owner));
    expect(owner.preview, startsWith('Bận · tới '));
    expect(owner.status, WebTuiPresenceStatus.busy);
    await pump(
      UserBusyState(
        busy: true,
        until: DateTime.now().subtract(const Duration(minutes: 1)),
      ),
    );
    final expired = tester.widget<WebTuiConversationListItem>(
      find.byType(WebTuiConversationListItem),
    );
    expect(expired.status, isNull);
    expect(expired.preview, 'thien@x');
    expect(expired.badgeLabel, groupRoleLabel(GroupRole.owner));
  });
}
