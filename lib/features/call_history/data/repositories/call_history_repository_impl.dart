import '../../../../core/result/result.dart';
import '../../../../core/result/result_guard.dart';
import '../../domain/entities/call_history_item.dart';
import '../../domain/repositories/call_history_repository.dart';
import '../datasources/call_history_remote_data_source.dart';

final class CallHistoryRepositoryImpl implements CallHistoryRepository {
  const CallHistoryRepositoryImpl(this._remote);

  final CallHistoryRemoteDataSource _remote;

  @override
  Future<Result<CallHistoryPage>> load({
    required String workspaceId,
    required CallHistoryFilter filter,
    String? cursor,
    int limit = callHistoryPageSize,
  }) {
    return guardResult(
      () => _remote.load(
        workspaceId: workspaceId,
        filter: filter,
        cursor: cursor,
        limit: limit,
      ),
    );
  }
}
