import 'package:dio/dio.dart';
import 'package:webtui_chat/core/network/api_transport.dart';

typedef ClientErrorCall = ({String path, int size, List<Object?> ids});

/// `statuses`: mã trả về cho từng lần gọi (null = lỗi mạng); hết danh sách
/// thì 202.
final class FakeClientErrorApi implements ApiTransport {
  FakeClientErrorApi({this.statuses = const []});

  final List<int?> statuses;
  final calls = <ClientErrorCall>[];

  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    final reports = ((data as Map)['reports'] as List).cast<Map>();
    calls.add((
      path: path,
      size: reports.length,
      ids: [for (final report in reports) report['id']],
    ));
    final index = calls.length - 1;
    final request = RequestOptions(path: path);
    if (index < statuses.length) {
      final status = statuses[index];
      throw DioException(
        requestOptions: request,
        type: status == null
            ? DioExceptionType.connectionError
            : DioExceptionType.badResponse,
        response: status == null
            ? null
            : Response<Object>(requestOptions: request, statusCode: status),
      );
    }
    return Response<T>(
      requestOptions: request,
      statusCode: 202,
      data:
          {
                'data': {'accepted': reports.length},
              }
              as T,
    );
  }

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => throw UnimplementedError();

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
