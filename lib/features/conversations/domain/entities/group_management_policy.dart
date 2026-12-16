import 'chat_message.dart';
import 'conversation_summary.dart';
import 'group_role.dart';

/// Việc có thể làm với một thành viên khác trong nhóm.
enum GroupMemberAction { makeAdmin, removeAdmin, remove }

/// Ai được làm gì với [member] (bảng quyền do máy chủ kiểm lại ở mọi lần gọi;
/// đây chỉ quyết định mục nào hiện ra).
///
/// - Mời ra thành viên thường: cần `can_manage_group`.
/// - Mời ra phó nhóm, đặt / bỏ phó nhóm: cần `can_assign_admins`.
/// - Trưởng nhóm: chỉ người có quyền `channel.manage` của workspace
///   ([hasWorkspaceChannelManage]) mời ra được; không ai đổi vai trò trưởng nhóm.
/// - Không có mục nào cho chính mình hoặc người đã không còn trong nhóm.
List<GroupMemberAction> groupMemberActions({
  required ConversationSummary? channel,
  required ChannelMember member,
  required String? currentUserId,
  required bool hasWorkspaceChannelManage,
}) {
  if (channel == null || channel.kind != ConversationKind.channel) {
    return const [];
  }
  if (!channel.canManageGroup && !channel.canAssignAdmins) return const [];
  if (member.userId.isEmpty || member.userId == currentUserId) return const [];
  if (member.status != 'active' && member.status != 'muted') return const [];
  switch (member.role) {
    case GroupRole.owner:
      return hasWorkspaceChannelManage
          ? const [GroupMemberAction.remove]
          : const [];
    case GroupRole.admin:
      return [
        if (channel.canAssignAdmins) GroupMemberAction.removeAdmin,
        if (channel.canAssignAdmins) GroupMemberAction.remove,
      ];
    case GroupRole.member:
    case GroupRole.none:
      return [
        if (channel.canAssignAdmins) GroupMemberAction.makeAdmin,
        if (channel.canManageGroup) GroupMemberAction.remove,
      ];
  }
}

/// Tên nhóm hợp lệ để gửi: cắt khoảng trắng, 1–100 ký tự. `null` = không hợp lệ.
String? normalizedGroupName(String raw) {
  final name = raw.trim();
  if (name.isEmpty || name.runes.length > groupNameMaxLength) return null;
  return name;
}

const groupNameMaxLength = 100;
