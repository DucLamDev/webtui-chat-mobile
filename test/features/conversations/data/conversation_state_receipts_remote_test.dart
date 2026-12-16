import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/database/app_database.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/network/api_transport.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/core/security/instance_scope.dart';
import 'package:webtui_chat/features/conversations/data/datasources/conversation_cache_data_source.dart';
import 'package:webtui_chat/features/conversations/data/datasources/conversation_remote_data_source.dart';
import 'package:webtui_chat/features/conversations/data/repositories/conversation_state_repository_impl.dart';
import 'package:webtui_chat/features/conversations/data/repositories/message_receipts_repository_impl.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_state.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_receipts.dart';
import 'package:webtui_chat/features/scheduled_items/data/scheduled_items_repository_impl.dart';
import 'package:webtui_chat/features/scheduled_items/domain/entities/scheduled_items.dart';

void main() {
  group('ghim / ẩn qua máy chủ', () {
    test('PUT chỉ gửi trường được đổi và đọc trạng thái trả về', () async {
      final transport = _Transport(
        putData: {
          'success': true,
          'data': {
            'channel_id': 'c 1',
            'pinned_at': '2026-12-01T08:00:00Z',
            'hidden_at': null,
            'cleared_at': null,
          },
        },
      );
      final state = await ConversationRemoteDataSource(transport)
          .updateConversationState(
            workspaceId: 'ws',
            channelId: 'c 1',
            pinned: true,
          );
      expect(
        transport.putPath,
        '/api/v1/workspaces/ws/channels/c%201/conversation-state',
      );
      expect(transport.putBody, {'pinned': true});
      expect(state.pinnedAt, DateTime.utc(2026, 12, 1, 8));
      expect(state.hiddenAt, isNull);

      await ConversationRemoteDataSource(transport).updateConversationState(
        workspaceId: 'ws',
        channelId: 'c 1',
        pinned: false,
        hidden: true,
      );
      expect(transport.putBody, {'pinned': false, 'hidden': true});
    });

    test(
      'danh sách kênh và chat 1-1 đọc pinned_at / hidden_at / cleared_at',
      () async {
        final transport = _Transport(
          getData: {
            'data': {
              'channels': [
                {
                  'id': 'g1',
                  'workspace_id': 'ws',
                  'name': 'Nhóm',
                  'type': 'private',
                  'updated_at': '2026-12-01T08:00:00Z',
                  'pinned_at': '2026-12-02T08:00:00Z',
                  'hidden_at': '2026-12-03T08:00:00Z',
                  'cleared_at': '2026-12-04T08:00:00Z',
                },
                {
                  'id': 'g2',
                  'workspace_id': 'ws',
                  'name': 'Trơn',
                  'type': 'private',
                  'updated_at': '2026-12-01T08:00:00Z',
                },
              ],
            },
          },
        );
        final channels = await ConversationRemoteDataSource(
          transport,
        ).listChannels(workspaceId: 'ws');
        final byId = {for (final c in channels) c.id: c};
        expect(byId['g1']!.pinnedAt, DateTime.utc(2026, 12, 2, 8));
        expect(byId['g1']!.favorite, isTrue);
        expect(byId['g1']!.hiddenAt, DateTime.utc(2026, 12, 3, 8));
        expect(byId['g1']!.clearedAt, DateTime.utc(2026, 12, 4, 8));
        expect(byId['g2']!.pinnedAt, isNull);
        expect(byId['g2']!.favorite, isFalse);
      },
    );

    test(
      'lưu thành công thì ghi vào bộ nhớ đệm (mở lại lúc mất mạng vẫn thấy)',
      () async {
        final database = AppDatabase(createInMemoryDriftConnection());
        addTearDown(database.close);
        final cache = ConversationCacheDataSource(database, _instance);
        final remote = ConversationRemoteDataSource(
          _Transport(
            getData: {
              'data': {
                'channels': [
                  {
                    'id': 'g1',
                    'workspace_id': 'ws',
                    'name': 'Nhóm',
                    'type': 'private',
                    'updated_at': '2026-12-01T08:00:00Z',
                  },
                ],
              },
            },
            putData: {
              'data': {
                'channel_id': 'g1',
                'pinned_at': '2026-12-05T08:00:00Z',
                'hidden_at': null,
                'cleared_at': null,
              },
            },
          ),
        );
        await cache.saveChannels(
          workspaceId: 'ws',
          items: await remote.listChannels(workspaceId: 'ws'),
        );
        final repository = ConversationStateRepositoryImpl(
          remote: remote,
          cache: cache,
        );

        final result = await repository.update(
          workspaceId: 'ws',
          channelId: 'g1',
          pinned: true,
        );
        expect(result, isA<Success<ConversationUserState>>());
        final cached = await cache.readChannels(workspaceId: 'ws');
        expect(cached!.single.pinnedAt, DateTime.utc(2026, 12, 5, 8));
        expect(cached.single.favorite, isTrue);
      },
    );

    test(
      'lỗi 409 giới hạn ghim trả về Failure conflict, không ghi đệm',
      () async {
        final repository = ConversationStateRepositoryImpl(
          remote: ConversationRemoteDataSource(
            _Transport(
              failStatus: 409,
              failCode: 'CONVERSATION_PIN_LIMIT',
              failMessage: 'Chỉ ghim được tối đa 5 hội thoại.',
            ),
          ),
          cache: ConversationCacheDataSource(
            AppDatabase(createInMemoryDriftConnection()),
            _instance,
          ),
        );
        final result = await repository.update(
          workspaceId: 'ws',
          channelId: 'g1',
          pinned: true,
        );
        final failure = result.failureOrNull!;
        expect(failure.kind, FailureKind.conflict);
        expect(failure.hasCode('CONVERSATION_PIN_LIMIT'), isTrue);
      },
    );
  });

  group('ai đã xem / đã nhận', () {
    test('đọc ba nhóm, tên rơi về username khi thiếu tên hiển thị', () async {
      final transport = _Transport(
        getData: {
          'success': true,
          'data': {
            'message_id': 'm1',
            'seen': [
              {'user_id': 'u1', 'username': 'lan', 'display_name': 'Lan'},
            ],
            'delivered': [
              {
                'user_id': 'u2',
                'username': 'minh',
                'display_name': '',
                'avatar_url': '/a.png',
              },
            ],
            'pending': [],
          },
        },
      );
      final result = await MessageReceiptsRepositoryImpl(
        transport,
      ).load(workspaceId: 'ws', channelId: 'c1', messageId: 'm 1');
      expect(
        transport.getPath,
        '/api/v1/workspaces/ws/channels/c1/messages/m%201/receipts',
      );
      final data = (result as Success<MessageReceipts>).value;
      expect(data.seen.single.name, 'Lan');
      expect(data.delivered.single.name, 'minh');
      expect(data.delivered.single.avatarUrl, '/a.png');
      expect(data.pending, isEmpty);
      expect(data.total, 2);
    });

    test('máy chủ cũ trả 404 thì là lỗi notFound', () async {
      final result = await MessageReceiptsRepositoryImpl(
        _Transport(failStatus: 404),
      ).load(workspaceId: 'ws', channelId: 'c1', messageId: 'm1');
      expect(result.failureOrNull!.kind, FailureKind.notFound);
    });
  });

  group('tin hẹn giờ', () {
    const notice = '🔒 Tin nhắn được mã hoá đầu cuối. Cập nhật app để đọc.';
    Map<String, Object?> row(
      String id, {
      required String status,
      String body = 'Chào cả nhóm',
      Object? e2ee,
      String? lastError,
    }) => {
      'id': id,
      'channel_id': 'c1',
      'body': body,
      'scheduled_for': '2026-12-20T08:00:00Z',
      'status': status,
      'e2ee': ?e2ee,
      'last_error': ?lastError,
    };

    test('tin mã hoá không còn chờ gửi vẫn nhận là tin mã hoá', () async {
      final transport = _Transport(
        getData: {
          'success': true,
          'data': {
            'scheduled_messages': [
              row('p', status: 'pending', body: notice, e2ee: {'v': 1}),
              row('f', status: 'failed', body: notice),
              row('x', status: 'cancelled', lastError: 'E2EE_EPOCH_STALE'),
              row('t', status: 'failed'),
            ],
          },
        },
      );
      final result = await ScheduledItemsRepositoryImpl(
        transport,
      ).listScheduled(workspaceId: 'ws');
      final items = (result as Success<List<ScheduledMessageItem>>).value;
      expect(
        {for (final item in items) item.id: item.encrypted},
        {'p': true, 'f': true, 'x': true, 't': false},
      );
    });
  });
}

final _instance = InstanceScope(
  instanceId: '11111111-1111-4111-8111-111111111111',
  serverOrigin: Uri.parse('https://one.example'),
);

final class _Transport implements ApiTransport {
  _Transport({
    this.getData,
    this.putData,
    this.failStatus,
    this.failCode = 'ERROR',
    this.failMessage = 'Lỗi.',
  });

  final Object? getData;
  final Object? putData;
  final int? failStatus;
  final String failCode;
  final String failMessage;
  String? getPath;
  String? putPath;
  Object? putBody;

  Response<T> _respond<T>(String path, Object? payload) {
    final status = failStatus;
    if (status != null) {
      final options = RequestOptions(path: path);
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response<Object?>(
          requestOptions: options,
          statusCode: status,
          data: {
            'success': false,
            'error': {'code': failCode, 'message': failMessage},
          },
        ),
      );
    }
    return Response<T>(
      data: payload as T,
      requestOptions: RequestOptions(path: path),
    );
  }

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    getPath = path;
    return _respond<T>(path, getData);
  }

  @override
  Future<Response<T>> put<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    putPath = path;
    putBody = data;
    return _respond<T>(path, putData);
  }

  @override
  Future<Response<T>> post<T>(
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
