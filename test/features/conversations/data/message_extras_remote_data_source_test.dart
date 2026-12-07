import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/network/api_transport.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/conversations/data/datasources/conversation_remote_data_source.dart';
import 'package:webtui_chat/features/conversations/data/datasources/message_extras_remote_data_source.dart';
import 'package:webtui_chat/features/conversations/data/repositories/message_extras_repository_impl.dart';
import 'package:webtui_chat/features/conversations/data/repositories/web_socket_conversation_realtime_repository.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_realtime_event.dart';

const _ws = 'ws-1';
const _ch = 'ch-1';
const _base = '/api/v1/workspaces/ws-1/channels/ch-1';

Map<String, Object?> _message(String id, {String channel = _ch}) => {
  'id': id,
  'workspace_id': _ws,
  'channel_id': channel,
  'kind': 'text',
  'body': 'nội dung $id',
  'created_at': '2026-12-05T02:00:00Z',
  'updated_at': '2026-12-05T02:00:00Z',
  'sender_id': 'u-2',
};

void main() {
  late _RecordingTransport api;
  late MessageExtrasRemoteDataSource remote;

  setUp(() {
    api = _RecordingTransport();
    remote = MessageExtrasRemoteDataSource(
      api,
      ConversationRemoteDataSource(api),
    );
  });

  test('tải tin sau mốc gửi after_id, đọc has_more', () async {
    api.reply = {
      'success': true,
      'data': {
        'messages': [_message('m-3'), _message('m-2')],
      },
      'meta': {'has_more': true},
    };
    final page = await remote.listMessagesAfter(
      workspaceId: _ws,
      channelId: _ch,
      afterId: 'm-1',
    );
    expect(api.calls.single.path, '$_base/messages');
    expect(api.calls.single.query, {'after_id': 'm-1', 'limit': 50});
    expect(page.messages.map((m) => m.id), ['m-3', 'm-2']);
    expect(page.hasMore, isTrue);
  });

  test('tin nhắc tên chưa đọc: cũ nhất trước, bỏ mục thiếu dữ liệu', () async {
    api.reply = {
      'success': true,
      'data': {
        'items': [
          {'id': 'b', 'created_at': '2026-12-05T03:00:00Z'},
          {'id': 'a', 'created_at': '2026-12-05T02:00:00Z'},
          {'id': 'c'},
        ],
      },
    };
    final items = await remote.listUnreadMentions(
      workspaceId: _ws,
      channelId: _ch,
    );
    expect(api.calls.single.path, '$_base/messages/unread-mentions');
    expect(items.map((item) => item.id), ['a', 'b']);
  });

  test('ẩn / hiện lại gửi message_ids, đọc hidden / unhidden', () async {
    api.reply = {
      'success': true,
      'data': {
        'hidden': ['m-1'],
      },
    };
    final hidden = await remote.hideMessages(
      workspaceId: _ws,
      channelId: _ch,
      messageIds: const ['m-1'],
    );
    expect(api.calls.last.method, 'POST');
    expect(api.calls.last.path, '$_base/messages/hide');
    expect(api.calls.last.body, {
      'message_ids': ['m-1'],
    });
    expect(hidden, ['m-1']);

    api.reply = {
      'success': true,
      'data': {
        'unhidden': ['m-1'],
      },
    };
    final restored = await remote.unhideMessages(
      workspaceId: _ws,
      channelId: _ch,
      messageIds: const ['m-1'],
    );
    expect(api.calls.last.path, '$_base/messages/unhide');
    expect(restored, ['m-1']);
  });

  test('chuyển tiếp nhiều tin gọi API mới với đủ tin và nơi nhận', () async {
    api.reply = {
      'success': true,
      'data': {
        'items': [
          {
            'target_channel_id': 'ch-2',
            'messages': [
              _message('n-1', channel: 'ch-2'),
              _message('n-2', channel: 'ch-2'),
            ],
          },
        ],
      },
    };
    final result = await remote.forwardMessages(
      workspaceId: _ws,
      channelId: _ch,
      messageIds: const ['m-1', 'm-2'],
      targetChannelIds: const ['ch-2'],
    );
    expect(api.calls.single.path, '$_base/messages/forward');
    expect(api.calls.single.body, {
      'message_ids': ['m-1', 'm-2'],
      'target_channel_ids': ['ch-2'],
    });
    expect(result.single.targetChannelId, 'ch-2');
    expect(result.single.messages.map((m) => m.id), ['n-1', 'n-2']);
  });

  test('xem trước liên kết: item null thì không có bản xem trước', () async {
    api.reply = {
      'success': true,
      'data': {'item': null},
    };
    expect(
      await remote.fetchLinkPreview(workspaceId: _ws, url: 'https://vidu.vn'),
      isNull,
    );
    expect(api.calls.single.path, '/api/v1/workspaces/ws-1/link-previews');
    expect(api.calls.single.body, {'url': 'https://vidu.vn'});

    api.reply = {
      'success': true,
      'data': {
        'item': {
          'id': 'p-1',
          'url': 'https://vidu.vn',
          'title': 'Ví dụ',
          'description': 'Mô tả',
          'site_name': 'Vidu',
          'has_image': true,
        },
      },
    };
    final preview = await remote.fetchLinkPreview(
      workspaceId: _ws,
      url: 'https://vidu.vn',
    );
    expect(preview?.title, 'Ví dụ');
    expect(preview?.siteName, 'Vidu');
    expect(preview?.hasImage, isTrue);
  });

  test(
    'mốc đã đọc: lấy can_mention_all ở kênh, mốc ở dòng thành viên',
    () async {
      api.replies = [
        {
          'success': true,
          'data': {
            'channel': {'id': _ch, 'can_mention_all': true},
          },
        },
        {
          'success': true,
          'data': {
            'members': [
              {
                'user_id': 'me',
                'channel_id': _ch,
                'last_read_message_id': 'm-7',
                'joined_at': '2026-12-01T00:00:00Z',
              },
            ],
          },
        },
      ];
      final marker = await remote.loadReadMarker(
        workspaceId: _ws,
        channelId: _ch,
        currentUserId: 'me',
      );
      expect(marker.canMentionAll, isTrue);
      expect(marker.lastReadMessageId, 'm-7');
      expect(api.calls.map((c) => c.path), [_base, '$_base/members']);
    },
  );

  test('gửi tin: no_link_preview và người nhắc từ ô gợi ý', () async {
    api.reply = {'success': true, 'data': _message('m-9')};
    await ConversationRemoteDataSource(api).sendMessage(
      workspaceId: _ws,
      channelId: _ch,
      body: 'Xem https://vidu.vn @Lan',
      mentionedUserIds: const ['u-lan'],
      noLinkPreview: true,
    );
    final body = api.calls.single.body! as Map;
    expect(body['no_link_preview'], isTrue);
    expect(body['mentioned_user_ids'], ['u-lan']);

    api.calls.clear();
    await ConversationRemoteDataSource(
      api,
    ).sendMessage(workspaceId: _ws, channelId: _ch, body: 'Xin chào');
    expect(
      (api.calls.single.body! as Map).containsKey('no_link_preview'),
      false,
    );
  });

  test('sự kiện MessagesHidden / MessagesUnhidden đọc message_ids', () {
    ConversationRealtimeEvent? parse(String type) =>
        ConversationRealtimeEventMapper.fromSocketData(
          jsonEncode({
            'type': type,
            'payload': {
              'channel_id': _ch,
              'message_ids': ['m-1', 'm-2'],
            },
          }),
          fallbackWorkspaceId: _ws,
          fallbackChannelId: '',
        );
    final hidden = parse('MessagesHidden')!;
    expect(hidden.type, ConversationRealtimeEventType.messagesHidden);
    expect(hidden.channelId, _ch);
    expect(hidden.workspaceId, _ws);
    expect(hidden.payloadMessageIds, ['m-1', 'm-2']);
    expect(
      parse('MessagesUnhidden')!.type,
      ConversationRealtimeEventType.messagesUnhidden,
    );
  });

  test('ẩn thành công thì bỏ tin khỏi bộ đệm, lỗi thì giữ nguyên', () async {
    final forgotten = <List<String>>[];
    final repo = MessageExtrasRepositoryImpl(
      remote,
      forgetCachedMessages:
          ({
            required String workspaceId,
            required String channelId,
            required List<String> messageIds,
          }) async {
            expect((workspaceId, channelId), (_ws, _ch));
            forgotten.add(messageIds);
          },
    );
    api.reply = {
      'success': true,
      'data': {
        'hidden': ['m-1', 'm-2'],
      },
    };
    final ok = await repo.hideMessages(
      workspaceId: _ws,
      channelId: _ch,
      messageIds: const ['m-1', 'm-2'],
    );
    expect(ok, isA<Success<List<String>>>());
    expect(forgotten, [
      ['m-1', 'm-2'],
    ]);

    api.failPost = true;
    final failed = await repo.hideMessages(
      workspaceId: _ws,
      channelId: _ch,
      messageIds: const ['m-3'],
    );
    expect(failed, isNot(isA<Success<List<String>>>()));
    expect(forgotten, hasLength(1));
  });

  test('đổi tài khoản thì dựng lại kho (bỏ ảnh xem trước đã nhớ)', () async {
    String jwt(String sub) =>
        'h.${base64Url.encode(utf8.encode(jsonEncode({'sub': sub})))}.s';
    final token = StateProvider<String?>((ref) => jwt('u-1'));
    final container = ProviderContainer(
      overrides: [
        activeServerDiscoveryProvider.overrideWith((ref) => null),
        authAccessTokenProvider.overrideWith((ref) => ref.watch(token)),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(messageExtrasRepositoryProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(authAccessTokenProvider.future);
    final first = container.read(messageExtrasRepositoryProvider);

    // Làm mới token cùng tài khoản: giữ kho cũ.
    container.read(token.notifier).state = '${jwt('u-1')}x';
    await container.read(authAccessTokenProvider.future);
    expect(container.read(messageExtrasRepositoryProvider), same(first));

    container.read(token.notifier).state = jwt('u-2');
    await container.read(authAccessTokenProvider.future);
    expect(container.read(messageExtrasRepositoryProvider), isNot(same(first)));
  });
}

final class _Call {
  _Call(this.method, this.path, {this.query, this.body});

  final String method;
  final String path;
  final Map<String, dynamic>? query;
  final Object? body;
}

final class _RecordingTransport implements ApiTransport {
  final calls = <_Call>[];
  Object? reply;
  List<Object?> replies = [];
  bool failPost = false;

  Response<T> _respond<T>(String path) {
    final data = replies.isNotEmpty ? replies.removeAt(0) : reply;
    return Response<T>(
      data: data as T,
      requestOptions: RequestOptions(path: path),
    );
  }

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    calls.add(_Call('GET', path, query: queryParameters));
    return _respond<T>(path);
  }

  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    calls.add(_Call('POST', path, query: queryParameters, body: data));
    if (failPost) {
      throw DioException(requestOptions: RequestOptions(path: path));
    }
    return _respond<T>(path);
  }

  @override
  Future<Response<T>> put<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => throw UnimplementedError();

  @override
  Future<Response<T>> patch<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => throw UnimplementedError();

  @override
  Future<Response<T>> delete<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => throw UnimplementedError();
}
