// Mã lỗi khi nhóm đang ở chế độ chỉ trưởng / phó nhóm được nhắn (khai báo ở
// tầng lỗi chung để mọi màn báo cùng một câu).
export '../../../../core/error/failure.dart'
    show channelPostingRestrictedCode, channelPostingRestrictedMessage;

/// Vai trò trong nhóm (máy chủ có `group_management`). `none` = không ở trong
/// nhóm hoặc máy chủ chưa trả vai trò.
enum GroupRole { owner, admin, member, none }

/// Ai được nhắn trong nhóm: mọi thành viên, hay chỉ trưởng / phó nhóm.
enum PostingMode { everyone, admins }

GroupRole groupRoleFromApi(Object? raw, {GroupRole fallback = GroupRole.none}) {
  return switch (raw is String ? raw.trim().toLowerCase() : '') {
    'owner' => GroupRole.owner,
    'admin' => GroupRole.admin,
    'member' => GroupRole.member,
    'none' => GroupRole.none,
    _ => fallback,
  };
}

PostingMode postingModeFromApi(Object? raw) {
  return raw is String && raw.trim().toLowerCase() == 'admins'
      ? PostingMode.admins
      : PostingMode.everyone;
}
