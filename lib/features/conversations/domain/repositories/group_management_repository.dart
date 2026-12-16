import '../../../../core/result/result.dart';
import '../entities/group_role.dart';

/// Quản lý nhóm (đổi tên, chế độ nhắn, phó nhóm, mời ra). Quyền do máy chủ
/// kiểm; lỗi trả về mang câu của máy chủ.
abstract interface class GroupManagementRepository {
  /// Trả tên máy chủ đã lưu.
  Future<Result<String>> rename({
    required String workspaceId,
    required String channelId,
    required String name,
  });

  Future<Result<PostingMode>> setPostingMode({
    required String workspaceId,
    required String channelId,
    required PostingMode mode,
  });

  Future<Result<void>> setMemberRole({
    required String workspaceId,
    required String channelId,
    required String userId,
    required bool admin,
  });

  Future<Result<void>> removeMember({
    required String workspaceId,
    required String channelId,
    required String userId,
  });
}
