import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';
import 'package:webtui_chat/features/conversations/domain/entities/group_management_policy.dart';
import 'package:webtui_chat/features/conversations/domain/entities/group_role.dart';

ConversationSummary _channel({
  bool manage = false,
  bool assign = false,
  ConversationKind kind = ConversationKind.channel,
}) => ConversationSummary(
  id: 'c1',
  workspaceId: 'ws',
  channelId: 'c1',
  kind: kind,
  title: 'Nhóm',
  preview: '',
  updatedAt: DateTime.utc(2026, 12, 10),
  canManageGroup: manage,
  canAssignAdmins: assign,
);

ChannelMember _member(String id, GroupRole role, {String status = 'active'}) =>
    ChannelMember(
      channelId: 'c1',
      userId: id,
      email: '$id@x.vn',
      username: id,
      displayName: id,
      status: status,
      joinedAt: DateTime.utc(2026, 12, 1),
      role: role,
    );

List<GroupMemberAction> _actions(
  ConversationSummary? channel,
  ChannelMember member, {
  String? me = 'me',
  bool workspaceManage = false,
}) => groupMemberActions(
  channel: channel,
  member: member,
  currentUserId: me,
  hasWorkspaceChannelManage: workspaceManage,
);

void main() {
  group('vai trò nhóm và ghim / ẩn không làm mất nhau', () {
    final pinnedAt = DateTime.utc(2026, 12, 12);
    final group = ConversationSummary(
      id: 'c1',
      workspaceId: 'ws',
      channelId: 'c1',
      kind: ConversationKind.channel,
      title: 'Nhóm',
      preview: '',
      updatedAt: DateTime.utc(2026, 12, 10),
      myRole: GroupRole.admin,
      postingMode: PostingMode.admins,
      canPost: false,
      canManageGroup: true,
      canAssignAdmins: true,
    );

    test('ghim rồi vẫn giữ vai trò, chế độ nhắn và các quyền', () {
      final pinned = group.withConversationState(pinnedAt: pinnedAt);
      expect(pinned.favorite, isTrue);
      expect(pinned.myRole, GroupRole.admin);
      expect(pinned.postingMode, PostingMode.admins);
      expect(pinned.canPost, isFalse);
      expect(pinned.canManageGroup, isTrue);
      expect(pinned.canAssignAdmins, isTrue);
    });

    test('đổi tên, đổi chế độ nhắn vẫn giữ ghim', () {
      final renamed = group
          .withConversationState(pinnedAt: pinnedAt)
          .copyWith(title: 'Nhóm mới', postingMode: PostingMode.everyone);
      expect(renamed.title, 'Nhóm mới');
      expect(renamed.postingMode, PostingMode.everyone);
      expect(renamed.pinnedAt, pinnedAt);
    });
  });

  group('ai thấy mục nào với một thành viên', () {
    test('trưởng nhóm (đủ hai quyền): thành viên thường và phó nhóm', () {
      final owner = _channel(manage: true, assign: true);
      expect(_actions(owner, _member('a', GroupRole.member)), [
        GroupMemberAction.makeAdmin,
        GroupMemberAction.remove,
      ]);
      expect(_actions(owner, _member('b', GroupRole.admin)), [
        GroupMemberAction.removeAdmin,
        GroupMemberAction.remove,
      ]);
    });

    test('phó nhóm (chỉ can_manage_group): mời ra thành viên thường thôi', () {
      final admin = _channel(manage: true);
      expect(_actions(admin, _member('a', GroupRole.member)), [
        GroupMemberAction.remove,
      ]);
      expect(_actions(admin, _member('b', GroupRole.admin)), isEmpty);
    });

    test('trưởng nhóm chỉ mời ra được khi có quyền channel.manage', () {
      final manager = _channel(manage: true, assign: true);
      expect(_actions(manager, _member('o', GroupRole.owner)), isEmpty);
      expect(
        _actions(manager, _member('o', GroupRole.owner), workspaceManage: true),
        [GroupMemberAction.remove],
      );
      // Không ai đặt / bỏ vai trò của trưởng nhóm.
      expect(
        _actions(manager, _member('o', GroupRole.owner), workspaceManage: true),
        isNot(contains(GroupMemberAction.removeAdmin)),
      );
    });

    test('không có mục nào cho chính mình', () {
      final owner = _channel(manage: true, assign: true);
      expect(_actions(owner, _member('me', GroupRole.admin)), isEmpty);
      expect(
        _actions(owner, _member('me', GroupRole.owner), workspaceManage: true),
        isEmpty,
      );
    });

    test('thành viên thường, nhóm không quản lý được, người đã rời: rỗng', () {
      expect(
        _actions(_channel(), _member('a', GroupRole.member)),
        isEmpty,
        reason: 'thành viên thường không có quyền',
      );
      expect(
        _actions(
          _channel(manage: true, assign: true, kind: ConversationKind.direct),
          _member('a', GroupRole.member),
        ),
        isEmpty,
      );
      expect(
        _actions(
          _channel(manage: true, assign: true),
          _member('a', GroupRole.member, status: 'left'),
        ),
        isEmpty,
      );
      expect(_actions(null, _member('a', GroupRole.member)), isEmpty);
    });

    test('chưa biết mình là ai vẫn không lộ mục cho người không rõ', () {
      final owner = _channel(manage: true, assign: true);
      expect(
        _actions(owner, _member('a', GroupRole.member), me: null),
        isNotEmpty,
      );
      expect(_actions(owner, _member('', GroupRole.member), me: null), isEmpty);
    });
  });

  test(
    'duyệt yêu cầu xin vào: can_manage_group, máy chủ cũ lùi về can_manage',
    () {
      ConversationSummary make({bool group = false, bool legacy = false}) =>
          ConversationSummary(
            id: 'c',
            workspaceId: 'ws',
            channelId: 'c',
            kind: ConversationKind.channel,
            title: 'N',
            preview: '',
            updatedAt: DateTime.utc(2026, 12, 10),
            canManageGroup: group,
            canManage: legacy,
          );
      expect(make(group: true).canManageJoinRequests, isTrue);
      expect(make(legacy: true).canManageJoinRequests, isTrue);
      expect(make().canManageJoinRequests, isFalse);
    },
  );

  group('tên nhóm', () {
    test('cắt khoảng trắng, 1–100 ký tự', () {
      expect(normalizedGroupName('  Nhóm A  '), 'Nhóm A');
      expect(normalizedGroupName(''), isNull);
      expect(normalizedGroupName('   '), isNull);
      expect(normalizedGroupName('a' * 100), 'a' * 100);
      expect(normalizedGroupName('a' * 101), isNull);
    });
  });

  test('đọc vai trò từ máy chủ: giá trị lạ dùng giá trị dự phòng', () {
    expect(groupRoleFromApi('owner'), GroupRole.owner);
    expect(groupRoleFromApi(' Admin '), GroupRole.admin);
    expect(groupRoleFromApi('x'), GroupRole.none);
    expect(
      groupRoleFromApi(null, fallback: GroupRole.member),
      GroupRole.member,
    );
    expect(postingModeFromApi('admins'), PostingMode.admins);
    expect(postingModeFromApi('everyone'), PostingMode.everyone);
    expect(postingModeFromApi(null), PostingMode.everyone);
  });
}
