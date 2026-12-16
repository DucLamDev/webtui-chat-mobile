import 'package:dio/dio.dart';
import 'package:webtui_chat/core/network/api_transport.dart';

/// Một lời gọi đã ghi lại.
final class ScriptedCall {
  const ScriptedCall(this.method, this.path, this.data, this.query);

  final String method;
  final String path;
  final Object? data;
  final Map<String, dynamic>? query;
}

/// Transport giả cho test: ghi lại mọi lời gọi, trả lời theo [handler]
/// (trả dữ liệu, hoặc ném [DioException] bằng [scriptedHttpError]).
final class ScriptedApiTransport implements ApiTransport {
  ScriptedApiTransport(this.handler);

  final Future<Object?> Function(ScriptedCall call) handler;
  final calls = <ScriptedCall>[];

  Future<Response<T>> _send<T>(
    String method,
    String path,
    Object? data,
    Map<String, dynamic>? query,
  ) async {
    final call = ScriptedCall(method, path, data, query);
    calls.add(call);
    final payload = await handler(call);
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
  }) => _send<T>('GET', path, null, queryParameters);

  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _send<T>('POST', path, data, queryParameters);

  @override
  Future<Response<T>> put<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _send<T>('PUT', path, data, queryParameters);

  @override
  Future<Response<T>> patch<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _send<T>('PATCH', path, data, queryParameters);

  @override
  Future<Response<T>> delete<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _send<T>('DELETE', path, data, queryParameters);
}

/// Lỗi HTTP kèm envelope lỗi của máy chủ.
DioException scriptedHttpError(
  int status, {
  required String code,
  required String message,
}) {
  final options = RequestOptions(path: '/x');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(
      requestOptions: options,
      statusCode: status,
      data: {
        'success': false,
        'error': {'code': code, 'message': message},
      },
    ),
  );
}
