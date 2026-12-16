import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/router/notification_locations.dart';
import 'package:webtui_chat/core/notifications/scoped_local_notification_service.dart';
import 'package:webtui_chat/features/announcements/domain/announcement_id.dart';
import 'package:webtui_chat/features/announcements/presentation/announcement_routes.dart';
import 'package:webtui_chat/features/announcements/presentation/controllers/announcement_providers.dart';
import 'package:webtui_chat/features/conversations/data/repositories/web_socket_conversation_realtime_repository.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_realtime_event.dart';
import 'package:webtui_chat/features/notifications/domain/entities/mobile_notification.dart';

void main() {
  group('mở thông báo công ty từ thông báo đẩy', () {
    test('data.type + announcement_id + workspace_id mở đúng bài', () {
      final target = NotificationTarget.fromPayload(
        workspaceId: 'ws-1',
        data: const {
          'type': 'announcement',
          'announcement_id': 'a1b2-c3',
          'workspace_id': 'ws-1',
          'announcement_kind': 'remind',
        },
      );
      expect(target.isAnnouncement, isTrue);
      expect(target.announcementKind, 'remind');
      expect(
        locationForNotificationTarget(target),
        '/announcements/a1b2-c3?workspaceId=ws-1',
      );
    });

    test(
      'chỉ có deep_link webtui://chat/announcements/<id> cũng mở đúng bài',
      () {
        final target = NotificationTarget.fromPayload(
          workspaceId: 'ws-1',
          data: const {
            'deep_link': 'webtui://chat/announcements/abc123?workspaceId=ws-9',
          },
        );
        expect(target.isAnnouncement, isTrue);
        expect(target.workspaceId, 'ws-9');
        expect(
          locationForNotificationTarget(target),
          '/announcements/abc123?workspaceId=ws-9',
        );
      },
    );

    test('mã lạ bị chặn: không mở màn nào', () {
      for (final bad in [
        '../../etc/passwd',
        'a/b',
        'a b',
        'a?x=1',
        'a%2Fb',
        '',
        'x' * 65,
        '<script>',
      ]) {
        final target = NotificationTarget.fromPayload(
          workspaceId: 'ws',
          data: {'type': 'announcement', 'announcement_id': bad},
        );
        expect(target.isAnnouncement, isFalse, reason: bad);
        expect(locationForNotificationTarget(target), isNull, reason: bad);
      }
      final viaLink = NotificationTarget.fromPayload(
        workspaceId: 'ws',
        data: const {
          'deep_link': 'webtui://chat/announcements/..%2Fadmin?workspaceId=ws',
        },
      );
      expect(viaLink.isAnnouncement, isFalse);
      expect(locationForNotificationTarget(viaLink), isNull);
    });

    test('thiếu workspace thì không mở', () {
      final target = NotificationTarget.fromPayload(
        workspaceId: '',
        data: const {'type': 'announcement', 'announcement_id': 'a1'},
      );
      expect(target.isAnnouncement, isFalse);
    });

    test('đường dẫn dựng sẵn chỉ nhận mã hợp lệ', () {
      expect(isValidAnnouncementId('Ab_1-2'), isTrue);
      expect(isValidAnnouncementId('a/b'), isFalse);
      expect(isValidAnnouncementId(null), isFalse);
      expect(
        announcementDetailLocation(workspaceId: 'w', announcementId: 'x y'),
        isNull,
      );
      expect(
        announcementsListLocation('w 1'),
        '/announcements?workspaceId=w+1',
      );
    });
  });

  test('thông báo hiện trên máy (app tắt) giữ đủ thông tin để mở đúng bài', () {
    const data = <String, Object?>{
      'instance_id': '7b0f8f3e-5c1a-4d2b-9e8f-1a2b3c4d5e6f',
      'workspace_id': 'ws-1',
      'notification_id': 'n-1',
      'type': 'announcement',
      'announcement_id': 'a1',
      'announcement_kind': 'publish',
      'deep_link': 'webtui://chat/announcements/a1?workspaceId=ws-1',
      'title': 'Thông báo mới',
      'body': 'Lịch nghỉ lễ',
    };
    final routing = scopedNotificationRoutingData(data);
    expect(routing, containsPair('type', 'announcement'));
    expect(routing, containsPair('announcement_id', 'a1'));
    final local = ScopedLocalNotification.fromData(data);
    final decoded = decodeScopedNotificationRoutingPayload(
      local.encodedRoutingPayload,
    )!;
    final reopened = NotificationTarget.fromPayload(
      workspaceId: 'ws-1',
      data: decoded,
    );
    expect(
      locationForNotificationTarget(reopened),
      '/announcements/a1?workspaceId=ws-1',
    );
  });

  group('sự kiện AnnouncementChanged', () {
    test('đọc từ WebSocket, giữ payload', () {
      final event = ConversationRealtimeEventMapper.fromSocketData(
        jsonEncode({
          'type': 'AnnouncementChanged',
          'room': 'user:u1',
          'payload': {
            'workspace_id': 'w1',
            'announcement_id': 'a1',
            'action': 'withdrawn',
          },
        }),
        fallbackWorkspaceId: 'w1',
        fallbackChannelId: '',
      )!;
      expect(event.type, ConversationRealtimeEventType.announcementChanged);
      expect(event.workspaceId, 'w1');
      expect(event.payload['announcement_id'], 'a1');
      expect(event.payload['action'], 'withdrawn');
    });

    test('báo cho danh sách / huy hiệu / bài đang mở tải lại', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      const other = ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.presenceChanged,
        workspaceId: 'w1',
        channelId: '',
      );
      expect(
        handleAnnouncementRealtimeEvent(read: container.read, event: other),
        isFalse,
      );
      expect(container.read(announcementRefreshTickProvider), 0);
      const changed = ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.announcementChanged,
        workspaceId: 'w1',
        channelId: '',
      );
      expect(
        handleAnnouncementRealtimeEvent(read: container.read, event: changed),
        isTrue,
      );
      expect(container.read(announcementRefreshTickProvider), 1);
    });
  });
}
