import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/database/app_database.dart';
import 'package:webtui_chat/core/security/instance_scope.dart';
import 'package:webtui_chat/features/conversations/data/datasources/conversation_cache_data_source.dart';
import 'package:webtui_chat/features/conversations/data/datasources/conversation_remote_data_source.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';

import '../../support/scripted_api_transport.dart';

/// Dòng kênh "Bot Kế toán" lấy số chưa đọc của phòng riêng.
void main() {
  Map<String, Object?> channel(String id, Map<String, Object?> extra) => {
    'id': id,
    'workspace_id': 'ws',
    'name': id,
    'private_session_mode': true,
    'membership_status': 'active',
    'unread_count': 3,
    ...extra,
  };

  test('có session_channel_id thì giữ số; kênh bot khác vẫn 0', () async {
    final remote = ConversationRemoteDataSource(
      ScriptedApiTransport(
        (_) async => {
          'success': true,
          'data': {
            'channels': [
              channel('bot', {
                'session_channel_id': 'room',
                'last_message_at': '2026-12-22T03:00:00Z',
                'last_message': {'kind': 'bot', 'body': 'Đã vào sổ'},
              }),
              channel('new', {'session_channel_id': '', 'unread_count': 0}),
              channel('orders', const {}),
            ],
          },
        },
      ),
    );

    final channels = await remote.listChannels(workspaceId: 'ws');

    expect(channels.map((item) => item.sessionChannelId), ['room', '', null]);
    expect(channels.map((item) => item.unreadCount), [3, 0, 0]);
    expect(channels.first.preview, 'Đã vào sổ');
  });

  test('bộ nhớ đệm giữ phòng riêng: null khác rỗng', () async {
    final database = AppDatabase(createInMemoryDriftConnection());
    addTearDown(database.close);
    final cache = ConversationCacheDataSource(
      database,
      InstanceScope(
        instanceId: '11111111-1111-4111-8111-111111111111',
        serverOrigin: Uri.parse('https://chat.example.com'),
      ),
    );
    ConversationSummary row(String id, String? room) => ConversationSummary(
      id: id,
      workspaceId: 'ws',
      channelId: id,
      kind: ConversationKind.channel,
      title: id,
      preview: '',
      updatedAt: DateTime.utc(2026, 12, 22),
      unreadCount: 2,
      privateSessionMode: true,
      sessionChannelId: room,
    );

    await cache.saveChannels(
      workspaceId: 'ws',
      items: [row('bot', 'room'), row('new', ''), row('orders', null)],
    );
    final restored = await cache.readChannels(workspaceId: 'ws');

    expect(restored!.map((item) => item.sessionChannelId), ['room', '', null]);
    expect(restored.map((item) => item.unreadCount), [2, 2, 0]);
  });
}
