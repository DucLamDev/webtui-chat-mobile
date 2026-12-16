import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/database/app_database.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/core/security/instance_scope.dart';
import 'package:webtui_chat/features/conversations/data/datasources/conversation_cache_data_source.dart';
import 'package:webtui_chat/features/conversations/data/datasources/conversation_remote_data_source.dart';
import 'package:webtui_chat/features/conversations/data/datasources/group_management_remote_data_source.dart';
import 'package:webtui_chat/features/conversations/data/repositories/group_management_repository_impl.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';
import 'package:webtui_chat/features/conversations/domain/entities/group_role.dart';

import '../../../support/scripted_api_transport.dart';

void main() {
  group('đọc kênh / thành viên có vai trò', () {
    test(
      'kênh: có trường mới, thiếu trường (máy chủ cũ), giá trị lạ',
      () async {
        final transport = ScriptedApiTransport(
          (_) async => {
            'data': {
              'channels': [
                {
                  'id': 'moi',
                  'workspace_id': 'ws',
                  'name': 'Nhóm mới',
                  'type': 'private',
                  'updated_at': '2026-12-10T08:00:00Z',
                  'my_role': 'admin',
                  'posting_mode': 'admins',
                  'can_post': false,
                  'can_manage_group': true,
                  'can_assign_admins': false,
                  'can_manage': false,
                },
                {
                  'id': 'cu',
                  'workspace_id': 'ws',
                  'name': 'Nhóm cũ',
                  'type': 'private',
                  'updated_at': '2026-12-10T08:00:00Z',
                },
                {
                  'id': 'la',
                  'workspace_id': 'ws',
                  'name': 'Lạ',
                  'type': 'private',
                  'updated_at': '2026-12-10T08:00:00Z',
                  'my_role': 'moderator',
                  'posting_mode': 'zzz',
                  'can_post': null,
                },
              ],
            },
          },
        );
        final channels = await ConversationRemoteDataSource(
          transport,
        ).listChannels(workspaceId: 'ws');
        final byId = {for (final c in channels) c.id: c};

        final fresh = byId['moi']!;
        expect(fresh.myRole, GroupRole.admin);
        expect(fresh.postingMode, PostingMode.admins);
        expect(fresh.canPost, isFalse);
        expect(fresh.canManageGroup, isTrue);
        expect(fresh.canAssignAdmins, isFalse);
        // `canManage` giữ nghĩa cũ, không bị trộn với quyền quản lý nhóm.
        expect(fresh.canManage, isFalse);

        final old = byId['cu']!;
        expect(old.myRole, GroupRole.none);
        expect(old.postingMode, PostingMode.everyone);
        expect(old.canPost, isTrue, reason: 'thiếu = được nhắn');
        expect(old.canManageGroup, isFalse);
        expect(old.canAssignAdmins, isFalse);

        final odd = byId['la']!;
        expect(odd.myRole, GroupRole.none);
        expect(odd.postingMode, PostingMode.everyone);
        expect(odd.canPost, isTrue);
      },
    );

    test('thành viên: role, thiếu role = thành viên', () async {
      final transport = ScriptedApiTransport(
        (_) async => {
          'data': {
            'members': [
              {'user_id': 'u1', 'display_name': 'A', 'role': 'owner'},
              {'user_id': 'u2', 'display_name': 'B', 'role': 'admin'},
              {'user_id': 'u3', 'display_name': 'C'},
              {'user_id': 'u4', 'display_name': 'D', 'role': 'khác'},
            ],
          },
        },
      );
      final members = await ConversationRemoteDataSource(
        transport,
      ).listMembers(workspaceId: 'ws', channelId: 'c1');
      expect(members.map((m) => m.role), [
        GroupRole.owner,
        GroupRole.admin,
        GroupRole.member,
        GroupRole.member,
      ]);
    });
  });

  group('bộ nhớ đệm hội thoại', () {
    final instance = InstanceScope(
      instanceId: '11111111-1111-4111-8111-111111111111',
      serverOrigin: Uri.parse('https://one.example'),
    );

    test('ghi rồi đọc lại giữ vai trò, chế độ nhắn và quyền', () async {
      final database = AppDatabase(createInMemoryDriftConnection());
      addTearDown(database.close);
      final cache = ConversationCacheDataSource(database, instance);
      await cache.saveChannels(
        workspaceId: 'ws',
        items: [
          ConversationSummary(
            id: 'c1',
            workspaceId: 'ws',
            channelId: 'c1',
            kind: ConversationKind.channel,
            title: 'Nhóm',
            preview: '',
            updatedAt: DateTime.utc(2026, 12, 10),
            myRole: GroupRole.owner,
            postingMode: PostingMode.admins,
            canPost: false,
            canManageGroup: true,
            canAssignAdmins: true,
          ),
        ],
      );
      final restored = (await cache.readChannels(workspaceId: 'ws'))!.single;
      expect(restored.myRole, GroupRole.owner);
      expect(restored.postingMode, PostingMode.admins);
      expect(restored.canPost, isFalse);
      expect(restored.canManageGroup, isTrue);
      expect(restored.canAssignAdmins, isTrue);
    });

    test('bản lưu cũ không có trường mới vẫn đọc được, được nhắn', () async {
      final database = AppDatabase(createInMemoryDriftConnection());
      addTearDown(database.close);
      await database.putKeyValue(
        scope: instance.localScope('conversation_cache:ws'),
        key: 'channels',
        value: jsonEncode({
          'items': [
            {
              'id': 'c1',
              'workspaceId': 'ws',
              'channelId': 'c1',
              'kind': 'channel',
              'title': 'Nhóm cũ',
              'preview': '',
              'updatedAt': '2026-12-01T00:00:00.000Z',
              'canManage': true,
            },
          ],
        }),
      );
      final cache = ConversationCacheDataSource(database, instance);
      final restored = (await cache.readChannels(workspaceId: 'ws'))!.single;
      expect(restored.title, 'Nhóm cũ');
      expect(restored.canManage, isTrue);
      expect(restored.myRole, GroupRole.none);
      expect(restored.postingMode, PostingMode.everyone);
      expect(restored.canPost, isTrue);
      expect(restored.canManageGroup, isFalse);
      expect(restored.canAssignAdmins, isFalse);
    });
  });

  group('gọi API quản lý nhóm', () {
    late ScriptedApiTransport transport;
    late GroupManagementRepositoryImpl repository;

    setUp(() {
      transport = ScriptedApiTransport((call) async {
        if (call.method == 'PATCH' &&
            call.data is Map &&
            (call.data! as Map).containsKey('name')) {
          return {
            'data': {'id': 'c1', 'name': 'Tên đã lưu'},
          };
        }
        return {'data': <String, Object?>{}};
      });
      repository = GroupManagementRepositoryImpl(
        GroupManagementRemoteDataSource(transport),
      );
    });

    test('đổi tên: PATCH {name}, trả tên máy chủ đã lưu', () async {
      final result = await repository.rename(
        workspaceId: 'w s',
        channelId: 'c1',
        name: 'Tên mới',
      );
      expect((result as Success<String>).value, 'Tên đã lưu');
      final call = transport.calls.single;
      expect(call.method, 'PATCH');
      expect(call.path, '/api/v1/workspaces/w%20s/channels/c1');
      expect(call.data, {'name': 'Tên mới'});
    });

    test('chế độ nhắn: PATCH {posting_mode}', () async {
      final result = await repository.setPostingMode(
        workspaceId: 'ws',
        channelId: 'c1',
        mode: PostingMode.admins,
      );
      expect((result as Success<PostingMode>).value, PostingMode.admins);
      expect(transport.calls.single.method, 'PATCH');
      expect(transport.calls.single.data, {'posting_mode': 'admins'});
    });

    test('đặt / bỏ phó nhóm: PUT .../members/{id}/role', () async {
      await repository.setMemberRole(
        workspaceId: 'ws',
        channelId: 'c1',
        userId: 'u 2',
        admin: true,
      );
      await repository.setMemberRole(
        workspaceId: 'ws',
        channelId: 'c1',
        userId: 'u2',
        admin: false,
      );
      expect(transport.calls.map((c) => c.method), ['PUT', 'PUT']);
      expect(
        transport.calls.first.path,
        '/api/v1/workspaces/ws/channels/c1/members/u%202/role',
      );
      expect(transport.calls.first.data, {'role': 'admin'});
      expect(transport.calls.last.data, {'role': 'member'});
    });

    test('mời ra: PATCH .../members/{id} {status: removed}', () async {
      await repository.removeMember(
        workspaceId: 'ws',
        channelId: 'c1',
        userId: 'u2',
      );
      final call = transport.calls.single;
      expect(call.method, 'PATCH');
      expect(call.path, '/api/v1/workspaces/ws/channels/c1/members/u2');
      expect(call.data, {'status': 'removed'});
    });

    test('lỗi máy chủ: giữ câu của máy chủ', () async {
      final failing = GroupManagementRepositoryImpl(
        GroupManagementRemoteDataSource(
          ScriptedApiTransport(
            (_) async => throw scriptedHttpError(
              403,
              code: 'FORBIDDEN',
              message: 'Chỉ trưởng nhóm mới đặt hoặc bỏ phó nhóm.',
            ),
          ),
        ),
      );
      final result = await failing.setMemberRole(
        workspaceId: 'ws',
        channelId: 'c1',
        userId: 'u2',
        admin: true,
      );
      expect(
        (result as FailureResult<void>).failure.message,
        'Chỉ trưởng nhóm mới đặt hoặc bỏ phó nhóm.',
      );
    });
  });
}
