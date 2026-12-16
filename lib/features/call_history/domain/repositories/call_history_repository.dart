import '../../../../core/result/result.dart';
import '../entities/call_history_item.dart';

abstract interface class CallHistoryRepository {
  /// `GET /workspaces/{id}/calls/history`; [cursor] rỗng = trang đầu.
  Future<Result<CallHistoryPage>> load({
    required String workspaceId,
    required CallHistoryFilter filter,
    String? cursor,
    int limit = callHistoryPageSize,
  });
}

const callHistoryPageSize = 30;
