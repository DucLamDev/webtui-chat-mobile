import '../../../../core/network/api_response.dart';
import '../../../../core/network/api_transport.dart';
import '../../domain/entities/call_history_item.dart';

/// Gọi API danh sách cuộc gọi (`GET .../calls/history`).
final class CallHistoryRemoteDataSource {
  const CallHistoryRemoteDataSource(this._api);

  final ApiTransport _api;

  Future<CallHistoryPage> load({
    required String workspaceId,
    required CallHistoryFilter filter,
    required int limit,
    String? cursor,
  }) async {
    final response = await _api.get<Object>(
      '/api/v1/workspaces/${Uri.encodeComponent(workspaceId)}/calls/history',
      queryParameters: {
        'filter': filter.apiValue,
        'limit': limit,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return CallHistoryPage.fromJson(jsonMap(envelopeData(response.data)));
  }
}
