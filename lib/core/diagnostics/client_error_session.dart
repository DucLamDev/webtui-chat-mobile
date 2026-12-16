/// Phiên mà một báo cáo lỗi thuộc về: máy chủ (`instanceScopeId`), người dùng
/// và (nếu biết lúc ghi) workspace. Báo cáo chỉ được gửi bằng đúng phiên này,
/// không bao giờ bằng tài khoản / máy chủ khác.
final class ClientErrorSession {
  const ClientErrorSession({
    required this.instanceScopeId,
    required this.userId,
    this.workspaceId,
  });

  final String instanceScopeId;
  final String userId;
  final String? workspaceId;

  bool get isValid =>
      instanceScopeId.trim().isNotEmpty && userId.trim().isNotEmpty;

  /// Cùng máy chủ và cùng người dùng (workspace có thể khác).
  bool sameAccount(ClientErrorSession other) =>
      instanceScopeId == other.instanceScopeId && userId == other.userId;

  Map<String, Object?> toJson() => {
    'instance_scope_id': instanceScopeId,
    'user_id': userId,
    'workspace_id': ?workspaceId,
  };

  /// Thiếu / sai kiểu thì `null`.
  static ClientErrorSession? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final scope = raw['instance_scope_id'];
    final user = raw['user_id'];
    final workspace = raw['workspace_id'];
    if (scope is! String || user is! String) return null;
    final session = ClientErrorSession(
      instanceScopeId: scope.trim(),
      userId: user.trim(),
      workspaceId: workspace is String && workspace.trim().isNotEmpty
          ? workspace.trim()
          : null,
    );
    return session.isValid ? session : null;
  }

  @override
  bool operator ==(Object other) =>
      other is ClientErrorSession &&
      other.instanceScopeId == instanceScopeId &&
      other.userId == userId &&
      other.workspaceId == workspaceId;

  @override
  int get hashCode => Object.hash(instanceScopeId, userId, workspaceId);
}
