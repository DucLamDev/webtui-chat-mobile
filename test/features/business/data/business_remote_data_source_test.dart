import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/network/api_transport.dart';
import 'package:webtui_chat/features/business/data/datasources/business_remote_data_source.dart';

void main() {
  test(
    'dải số Nghiệp vụ: Members đọc active_members máy chủ gửi, không còn luôn 0',
    () async {
      // Đúng dạng máy chủ trả cho /admin/stats: không có khoá `members`.
      final remote = BusinessRemoteDataSource(
        _FakeApiTransport({
          'data': {
            'workspace_id': 'workspace-1',
            'active_members': 10,
            'members_total': 12,
            'channels': 22,
            'channels_total': 22,
            'messages': 159,
            'messages_total': 159,
            'files': 3,
            'bots': 2,
          },
        }),
      );

      final stats = await remote.loadAdminStats(workspaceId: 'workspace-1');

      expect(stats.members, 10);
      expect(stats.channels, 22);
      expect(stats.messages, 159);
      expect(stats.files, 3);
      expect(stats.bots, 2);
    },
  );

  test('máy chủ thiếu active_members thì lấy members_total', () async {
    final remote = BusinessRemoteDataSource(
      _FakeApiTransport({
        'data': {'members_total': 7, 'channels': 4, 'messages': 30},
      }),
    );

    final stats = await remote.loadAdminStats(workspaceId: 'workspace-1');

    expect(stats.members, 7);
    expect(stats.channels, 4);
    expect(stats.messages, 30);
  });
}

final class _FakeApiTransport implements ApiTransport {
  const _FakeApiTransport(this.payload);

  final Object payload;

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return Response<T>(
      data: payload as T,
      requestOptions: RequestOptions(path: path),
    );
  }

  @override
  Future<Response<T>> delete<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Response<T>> patch<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Response<T>> put<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    throw UnimplementedError();
  }
}
