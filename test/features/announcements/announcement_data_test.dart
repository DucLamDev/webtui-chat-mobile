import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/network/api_transport.dart';
import 'package:webtui_chat/features/announcements/data/datasources/announcement_remote_data_source.dart';
import 'package:webtui_chat/features/announcements/domain/entities/announcement.dart';
import 'package:webtui_chat/features/announcements/presentation/widgets/announcement_widgets.dart';

import 'announcement_fakes.dart';

void main() {
  group('đọc JSON', () {
    test('thiếu trường vẫn đọc được, thiếu id thì bỏ bản ghi', () async {
      final transport = _Transport({
        'data': {
          'announcements': [
            {'id': 'a1'},
            {'title': 'không có id'},
            {
              'id': 'a2',
              'title': 'Đủ',
              'body': 'dòng 1\ndòng 2',
              'require_ack': true,
              'audience': 'departments',
              'department_ids': ['d1', 'd2'],
              'author': {'user_id': 'u1', 'display_name': 'Hoa'},
              'created_at': '2026-12-15T03:30:00Z',
              'my_read_at': '2026-12-15T04:00:00Z',
              'is_recipient': true,
              'can_manage': true,
              'recipient_count': 10,
              'read_count': 6,
              'acknowledged_count': 4,
              'truong_la': 1,
            },
          ],
        },
      });
      final page = await AnnouncementRemoteDataSource(
        transport,
      ).list(workspaceId: 'w', filter: AnnouncementFilter.all);
      expect(page.items.map((e) => e.id), ['a1', 'a2']);
      final bare = page.items.first;
      expect(bare.title, '');
      expect(bare.body, '');
      expect(bare.requireAck, isFalse);
      expect(bare.isRecipient, isFalse);
      expect(bare.createdAt, isNull);
      expect(bare.recipientCount, isNull);
      expect(bare.author.displayName, '');
      final full = page.items.last;
      expect(full.body, 'dòng 1\ndòng 2');
      expect(full.departmentIds, ['d1', 'd2']);
      expect(full.recipientCount, 10);
      expect(full.acknowledgedCount, 4);
      expect(full.myReadAt, DateTime.utc(2026, 12, 15, 4));
      expect(page.nextCursor, isNull);
    });

    test('phân trang: tham số, next_cursor có / vắng', () async {
      final transport = _Transport({
        'data': {
          'announcements': [
            {'id': 'a1'},
          ],
          'next_cursor': 'c2',
        },
      });
      final source = AnnouncementRemoteDataSource(transport);
      final page = await source.list(
        workspaceId: 'w 1',
        filter: AnnouncementFilter.pending,
        cursor: 'c1',
      );
      expect(page.nextCursor, 'c2');
      expect(
        transport.calls.single.line,
        'GET /api/v1/workspaces/w%201/announcements',
      );
      expect(transport.calls.single.query, {
        'filter': 'pending',
        'limit': 20,
        'cursor': 'c1',
      });
      await source.list(workspaceId: 'w', filter: AnnouncementFilter.all);
      expect(transport.calls.last.query, {'filter': 'all', 'limit': 20});
    });

    test('summary, thiếu trường thì 0', () async {
      final full = await AnnouncementRemoteDataSource(
        _Transport({
          'data': {
            'unread_count': 3,
            'pending_ack_count': 1,
            'pending_count': 4,
            'can_manage': true,
          },
        }),
      ).summary(workspaceId: 'w');
      expect(full.pendingCount, 4);
      expect(full.unreadCount, 3);
      expect(full.canManage, isTrue);
      final empty = await AnnouncementRemoteDataSource(
        _Transport({'data': {}}),
      ).summary(workspaceId: 'w');
      expect(empty.pendingCount, 0);
      expect(empty.canManage, isFalse);
    });

    test('chi tiết: đọc dạng bọc, thiếu id thì lỗi định dạng', () async {
      final item = await AnnouncementRemoteDataSource(
        _Transport({
          'data': {
            'announcement': {'id': 'a1', 'title': 'T'},
          },
        }),
      ).get(workspaceId: 'w', announcementId: 'a1');
      expect(item.title, 'T');
      expect(
        AnnouncementRemoteDataSource(
          _Transport({
            'data': {'announcement': {}},
          }),
        ).get(workspaceId: 'w', announcementId: 'a1'),
        throwsFormatException,
      );
    });
  });

  group('lời gọi', () {
    test('read, acknowledge, remind, withdraw, recipients', () async {
      final transport = _Transport({
        'data': {
          'my_read_at': '2026-12-16T01:00:00Z',
          'my_acknowledged_at': '2026-12-16T02:00:00Z',
          'reminded_count': 5,
          'reminded_at': '2026-12-16T03:00:00Z',
          'recipients': [
            {
              'user_id': 'u1',
              'display_name': 'An',
              'read_at': '2026-12-16T01:00:00Z',
            },
            {'display_name': 'không có mã'},
          ],
          'next_cursor': 'n',
        },
      });
      final source = AnnouncementRemoteDataSource(transport);
      final read = await source.markRead(workspaceId: 'w', announcementId: 'a');
      expect(read.myReadAt, DateTime.utc(2026, 12, 16, 1));
      final ack = await source.acknowledge(
        workspaceId: 'w',
        announcementId: 'a',
      );
      expect(ack.myAcknowledgedAt, DateTime.utc(2026, 12, 16, 2));
      final remind = await source.remind(workspaceId: 'w', announcementId: 'a');
      expect(remind.remindedCount, 5);
      await source.withdraw(workspaceId: 'w', announcementId: 'a');
      final recipients = await source.recipients(
        workspaceId: 'w',
        announcementId: 'a',
        status: AnnouncementRecipientFilter.unread,
        cursor: 'x',
      );
      expect(recipients.items.map((e) => e.userId), ['u1']);
      expect(recipients.nextCursor, 'n');
      expect(transport.calls.map((c) => c.line), [
        'POST /api/v1/workspaces/w/announcements/a/read',
        'POST /api/v1/workspaces/w/announcements/a/acknowledge',
        'POST /api/v1/workspaces/w/announcements/a/remind',
        'DELETE /api/v1/workspaces/w/announcements/a',
        'GET /api/v1/workspaces/w/announcements/a/recipients',
      ]);
      expect(transport.calls.last.query, {
        'status': 'unread',
        'limit': 30,
        'cursor': 'x',
      });
    });
  });

  group('nhãn trạng thái', () {
    final read = DateTime.utc(2026, 12, 16);

    test('Cần xác nhận / Chưa đọc / Đã thu hồi theo từng trường hợp', () {
      expect(fakeAnnouncement('a').badges, [AnnouncementBadge.unread]);
      expect(fakeAnnouncement('a', requireAck: true).badges, [
        AnnouncementBadge.needsAck,
        AnnouncementBadge.unread,
      ]);
      expect(fakeAnnouncement('a', requireAck: true, myReadAt: read).badges, [
        AnnouncementBadge.needsAck,
      ]);
      expect(
        fakeAnnouncement(
          'a',
          requireAck: true,
          myReadAt: read,
          myAcknowledgedAt: read,
        ).badges,
        isEmpty,
      );
      expect(
        fakeAnnouncement('a', requireAck: true, withdrawnAt: read).badges,
        [AnnouncementBadge.withdrawn],
      );
    });

    test('người có quyền xem bài không gửi cho mình: không nhãn phải làm', () {
      final item = fakeAnnouncement(
        'a',
        requireAck: true,
        isRecipient: false,
        canManage: true,
      );
      expect(item.badges, isEmpty);
      expect(item.isPending, isFalse);
      expect(item.canAcknowledge, isFalse);
    });

    test(
      'nút xác nhận chỉ khi người nhận, cần xác nhận, chưa xác nhận, còn hiệu lực',
      () {
        expect(fakeAnnouncement('a', requireAck: true).canAcknowledge, isTrue);
        expect(fakeAnnouncement('a').canAcknowledge, isFalse);
        expect(
          fakeAnnouncement(
            'a',
            requireAck: true,
            myAcknowledgedAt: read,
          ).canAcknowledge,
          isFalse,
        );
        expect(
          fakeAnnouncement(
            'a',
            requireAck: true,
            withdrawnAt: read,
          ).canAcknowledge,
          isFalse,
        );
      },
    );
  });

  test('liên kết trong nội dung: chỉ http(s), bỏ dấu câu cuối', () {
    final parts = splitAnnouncementLinks(
      'Xem https://a.vn/x?y=1. Hoặc (http://b.vn/p), không phải ftp://c.vn '
      'hay javascript:alert(1)',
    );
    final links = [
      for (final part in parts)
        if (part.link) part.text,
    ];
    expect(links, ['https://a.vn/x?y=1', 'http://b.vn/p']);
    expect(parts.map((p) => p.text).join(), contains('ftp://c.vn'));
    expect(splitAnnouncementLinks('<b>không html</b>').single.link, isFalse);
  });
}

typedef _Call = ({String line, Map<String, dynamic>? query});

final class _Transport implements ApiTransport {
  _Transport(this.body);

  final Object? body;
  final calls = <_Call>[];

  Future<Response<T>> _reply<T>(
    String method,
    String path,
    Map<String, dynamic>? query,
  ) async {
    calls.add((line: '$method $path', query: query));
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      data: body as T,
      statusCode: 200,
    );
  }

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _reply('GET', path, queryParameters);

  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _reply('POST', path, queryParameters);

  @override
  Future<Response<T>> put<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _reply('PUT', path, queryParameters);

  @override
  Future<Response<T>> patch<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _reply('PATCH', path, queryParameters);

  @override
  Future<Response<T>> delete<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _reply('DELETE', path, queryParameters);
}
