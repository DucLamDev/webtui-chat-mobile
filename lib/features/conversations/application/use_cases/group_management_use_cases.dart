import '../../../../core/error/failure.dart';
import '../../../../core/result/result.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/group_management_policy.dart';
import '../../domain/entities/group_role.dart';
import '../../domain/repositories/group_management_repository.dart';

/// Các việc quản lý nhóm. Kiểm đầu vào trước khi gọi máy chủ (tên rỗng / quá
/// dài); quyền thì để máy chủ quyết.
final class GroupManagementUseCases {
  const GroupManagementUseCases(this._repository);

  final GroupManagementRepository _repository;

  Future<Result<String>> rename({
    required String workspaceId,
    required String channelId,
    required String name,
  }) async {
    final normalized = normalizedGroupName(name);
    if (normalized == null) {
      return FailureResult(
        Failure(
          kind: FailureKind.validation,
          message: name.trim().isEmpty
              ? tr(
                  'Tên nhóm không được để trống.',
                  'Group name can\'t be empty.',
                )
              : tr(
                  'Tên nhóm dài tối đa $groupNameMaxLength ký tự.',
                  'Group name can be at most $groupNameMaxLength characters.',
                ),
          code: 'VALIDATION_ERROR',
        ),
      );
    }
    return _repository.rename(
      workspaceId: workspaceId,
      channelId: channelId,
      name: normalized,
    );
  }

  Future<Result<PostingMode>> setPostingMode({
    required String workspaceId,
    required String channelId,
    required PostingMode mode,
  }) => _repository.setPostingMode(
    workspaceId: workspaceId,
    channelId: channelId,
    mode: mode,
  );

  Future<Result<void>> setAdmin({
    required String workspaceId,
    required String channelId,
    required String userId,
    required bool admin,
  }) => _repository.setMemberRole(
    workspaceId: workspaceId,
    channelId: channelId,
    userId: userId,
    admin: admin,
  );

  Future<Result<void>> removeMember({
    required String workspaceId,
    required String channelId,
    required String userId,
  }) => _repository.removeMember(
    workspaceId: workspaceId,
    channelId: channelId,
    userId: userId,
  );
}
