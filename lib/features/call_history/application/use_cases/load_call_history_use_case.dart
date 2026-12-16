import '../../../../core/result/result.dart';
import '../../domain/entities/call_history_item.dart';
import '../../domain/repositories/call_history_repository.dart';

/// Tải một trang danh sách cuộc gọi.
final class LoadCallHistoryUseCase {
  const LoadCallHistoryUseCase(this._repository);

  final CallHistoryRepository _repository;

  Future<Result<CallHistoryPage>> execute({
    required String workspaceId,
    required CallHistoryFilter filter,
    String? cursor,
  }) {
    return _repository.load(
      workspaceId: workspaceId,
      filter: filter,
      cursor: cursor,
    );
  }
}
