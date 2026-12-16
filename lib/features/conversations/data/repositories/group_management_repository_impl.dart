import '../../../../core/result/result.dart';
import '../../../../core/result/result_guard.dart';
import '../../domain/entities/group_role.dart';
import '../../domain/repositories/group_management_repository.dart';
import '../datasources/group_management_remote_data_source.dart';

final class GroupManagementRepositoryImpl implements GroupManagementRepository {
  const GroupManagementRepositoryImpl(this._remote);

  final GroupManagementRemoteDataSource _remote;

  @override
  Future<Result<String>> rename({
    required String workspaceId,
    required String channelId,
    required String name,
  }) => guardResult(
    () => _remote.rename(
      workspaceId: workspaceId,
      channelId: channelId,
      name: name,
    ),
  );

  @override
  Future<Result<PostingMode>> setPostingMode({
    required String workspaceId,
    required String channelId,
    required PostingMode mode,
  }) => guardResult(
    () => _remote.setPostingMode(
      workspaceId: workspaceId,
      channelId: channelId,
      mode: mode,
    ),
  );

  @override
  Future<Result<void>> setMemberRole({
    required String workspaceId,
    required String channelId,
    required String userId,
    required bool admin,
  }) => guardResult(
    () => _remote.setMemberRole(
      workspaceId: workspaceId,
      channelId: channelId,
      userId: userId,
      admin: admin,
    ),
  );

  @override
  Future<Result<void>> removeMember({
    required String workspaceId,
    required String channelId,
    required String userId,
  }) => guardResult(
    () => _remote.removeMember(
      workspaceId: workspaceId,
      channelId: channelId,
      userId: userId,
    ),
  );
}
