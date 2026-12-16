import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/network/api_transport.dart';
import 'package:webtui_chat/features/conversations/data/datasources/conversation_remote_data_source.dart';
import 'package:webtui_chat/features/profile/data/datasources/user_status_remote_data_source.dart';

final class RecordingApi implements ApiTransport {
  final calls = <String>[];
  Object? lastData;
  Options? lastOptions;
  Object response = {
    'data': {'busy': true, 'status': 'busy', 'note': 'Họp'},
  };

  /// `true`: PUT / DELETE trả 400 (mô phỏng VALIDATION_ERROR).
  bool failWrites = false;

  Response<T> _r<T>(String path, {bool write = false}) {
    if (write && failWrites) {
      final request = RequestOptions(path: path);
      throw DioException(
        requestOptions: request,
        type: DioExceptionType.badResponse,
        response: Response<Object?>(
          requestOptions: request,
          statusCode: 400,
          data: {
            'error': {'code': 'VALIDATION_ERROR', 'message': 'Ghi chú quá dài'},
          },
        ),
      );
    }
    return _r0<T>(path);
  }

  Response<T> _r0<T>(String path) => Response<T>(
    data: response as T,
    requestOptions: RequestOptions(path: path),
  );

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    calls.add('GET $path');
    return _r(path);
  }

  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    calls.add('POST $path');
    lastData = data;
    lastOptions = options;
    return _r(path);
  }

  @override
  Future<Response<T>> put<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    calls.add('PUT $path');
    lastData = data;
    return _r(path, write: true);
  }

  @override
  Future<Response<T>> patch<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    calls.add('PATCH $path');
    return _r(path);
  }

  @override
  Future<Response<T>> delete<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    calls.add('DELETE $path');
    return _r(path, write: true);
  }
}

void main() {
  test(
    'GET / PUT / DELETE /users/me/status đúng đường dẫn và nội dung',
    () async {
      final api = RecordingApi();
      final remote = UserStatusRemoteDataSource(api);
      expect((await remote.load()).note, 'Họp');
      final expires = DateTime.utc(2026, 12, 16, 3, 30);
      await remote.setBusy(note: ' Đang họp ', expiresAt: expires);
      expect(api.lastData, {
        'status': 'busy',
        'note': 'Đang họp',
        'expires_at': '2026-12-16T03:30:00.000Z',
      });
      await remote.setBusy();
      expect(api.lastData, {'status': 'busy'});
      api.response = {
        'data': {'busy': false, 'note': ''},
      };
      expect((await remote.clear()).busy, isFalse);
      expect(api.calls, [
        'GET /api/v1/users/me/status',
        'PUT /api/v1/users/me/status',
        'PUT /api/v1/users/me/status',
        'DELETE /api/v1/users/me/status',
      ]);
    },
  );

  test(
    'gửi nhãn dán / vị trí: kind text + metadata, kèm Idempotency-Key',
    () async {
      final api = RecordingApi()
        ..response = {
          'data': {
            'id': 'm1',
            'kind': 'text',
            'body': '[Nhãn dán] Xin chào',
            'metadata': {
              'sticker': {
                'pack': 'meo-cam',
                'id': 'xin-chao',
                'label': 'Xin chào',
              },
            },
            'created_at': '2026-12-16T03:00:00Z',
          },
        };
      final remote = ConversationRemoteDataSource(api);
      final message = await remote.sendMessage(
        workspaceId: 'ws',
        channelId: 'ch',
        body: '[Nhãn dán] Xin chào',
        clientMessageId: 'c1',
        metadata: const {
          'sticker': {'pack': 'meo-cam', 'id': 'xin-chao'},
        },
      );
      final data = api.lastData! as Map;
      expect(data['kind'], 'text');
      expect(data['metadata'], {
        'sticker': {'pack': 'meo-cam', 'id': 'xin-chao'},
      });
      expect(api.lastOptions?.headers?['Idempotency-Key'], 'c1');
      expect(message.sticker?.label, 'Xin chào');
    },
  );
}
