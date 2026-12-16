import '../../../../core/network/api_response.dart';
import '../../../../core/network/api_transport.dart';
import '../../domain/entities/group_role.dart';

/// Gọi API quản lý nhóm: đổi tên, chế độ nhắn, vai trò và mời ra khỏi nhóm.
final class GroupManagementRemoteDataSource {
  const GroupManagementRemoteDataSource(this._api);

  final ApiTransport _api;

  String _channelPath(String workspaceId, String channelId) =>
      '/api/v1/workspaces/${Uri.encodeComponent(workspaceId)}'
      '/channels/${Uri.encodeComponent(channelId)}';

  /// `PATCH .../channels/{id}` `{name}`; trả tên máy chủ đã lưu.
  Future<String> rename({
    required String workspaceId,
    required String channelId,
    required String name,
  }) async {
    final response = await _api.patch<Object>(
      _channelPath(workspaceId, channelId),
      data: {'name': name},
    );
    final map = jsonMap(envelopeData(response.data));
    return stringField(map, const ['name'], fallback: name);
  }

  /// `PATCH .../channels/{id}` `{posting_mode}`; trả chế độ máy chủ đã lưu.
  Future<PostingMode> setPostingMode({
    required String workspaceId,
    required String channelId,
    required PostingMode mode,
  }) async {
    final response = await _api.patch<Object>(
      _channelPath(workspaceId, channelId),
      data: {'posting_mode': mode.name},
    );
    final map = jsonMap(envelopeData(response.data));
    return map.containsKey('posting_mode')
        ? postingModeFromApi(map['posting_mode'])
        : mode;
  }

  /// `PUT .../channels/{id}/members/{user}/role` `{role: admin | member}`.
  Future<void> setMemberRole({
    required String workspaceId,
    required String channelId,
    required String userId,
    required bool admin,
  }) async {
    await _api.put<Object>(
      '${_channelPath(workspaceId, channelId)}/members/'
      '${Uri.encodeComponent(userId)}/role',
      data: {'role': admin ? 'admin' : 'member'},
    );
  }

  /// `PATCH .../channels/{id}/members/{user}` `{status: removed}`: mời ra khỏi
  /// nhóm (khác `left` là tự rời).
  Future<void> removeMember({
    required String workspaceId,
    required String channelId,
    required String userId,
  }) async {
    await _api.patch<Object>(
      '${_channelPath(workspaceId, channelId)}/members/'
      '${Uri.encodeComponent(userId)}',
      data: {'status': 'removed'},
    );
  }
}
