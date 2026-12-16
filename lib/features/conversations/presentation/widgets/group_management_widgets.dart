import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/components/webtui_components.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_radii.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/conversation_summary.dart';
import '../../domain/entities/group_management_policy.dart';
import '../../domain/entities/group_role.dart';
import '../controllers/group_management_controller.dart';

/// Nhãn vai trò cạnh tên thành viên; thành viên thường không có nhãn.
String? groupRoleLabel(GroupRole role) => switch (role) {
  GroupRole.owner => tr('Trưởng nhóm', 'Group owner'),
  GroupRole.admin => tr('Phó nhóm', 'Group admin'),
  GroupRole.member || GroupRole.none => null,
};

/// Câu máy chủ và app dùng khi nhóm chỉ cho trưởng / phó nhóm nhắn.
String get postingRestrictedMessage => channelPostingRestrictedMessage;

/// Thay ô soạn tin khi mình không được nhắn trong nhóm.
class PostingRestrictedBar extends StatelessWidget {
  const PostingRestrictedBar({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey('posting-restricted-bar'),
      color: WebTuiColors.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            WebTuiSpacing.lg,
            WebTuiSpacing.md,
            WebTuiSpacing.lg,
            WebTuiSpacing.md,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                WebTuiIcons.channelPrivate,
                size: 18,
                color: WebTuiColors.textMuted,
              ),
              const SizedBox(width: WebTuiSpacing.sm),
              Flexible(
                child: Text(
                  postingRestrictedMessage,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: WebTuiColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mục "Đổi tên nhóm" và công tắc chế độ nhắn ở màn thông tin nhóm. Chỉ hiện
/// khi máy chủ có `group_management` và mình quản lý được nhóm
/// (`can_manage_group`); máy chủ vẫn kiểm quyền ở mỗi lần gọi.
class GroupManagementSettings extends ConsumerWidget {
  const GroupManagementSettings({
    required this.workspaceId,
    required this.channel,
    required this.onApplied,
    super.key,
  });

  final String workspaceId;
  final ConversationSummary? channel;

  /// Máy chủ đã lưu: màn thông tin nhóm áp tên / chế độ mới ngay.
  final void Function({String? title, PostingMode? postingMode}) onApplied;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = channel;
    if (current == null ||
        !ref.watch(groupManagementEnabledProvider) ||
        !current.canManageGroup) {
      return const SizedBox.shrink();
    }
    final scope = (workspaceId: workspaceId, channelId: current.channelId);
    final provider = groupManagementControllerProvider(scope);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final restricted =
        (state.savingPostingMode ?? current.postingMode) == PostingMode.admins;

    Future<void> rename() async {
      final saved = await showRenameGroupDialog(
        context,
        currentName: current.title,
        run: controller.rename,
      );
      if (saved != null) onApplied(title: saved);
    }

    Future<void> togglePosting(bool value) async {
      final mode = value ? PostingMode.admins : PostingMode.everyone;
      final error = await controller.setPostingMode(mode);
      if (!context.mounted) return;
      if (error == null) {
        onApplied(postingMode: mode);
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: WebTuiSpacing.md),
      child: WebTuiListSurface(
        children: [
          WebTuiSettingRow(
            key: const ValueKey('group-rename'),
            title: tr('Đổi tên nhóm', 'Rename group'),
            icon: WebTuiIcons.edit,
            onTap: state.isBusy ? null : rename,
          ),
          WebTuiSettingRow(
            key: const ValueKey('group-posting-mode'),
            title: tr(
              'Chỉ trưởng nhóm, phó nhóm được nhắn',
              'Only the owner and admins can post',
            ),
            icon: WebTuiIcons.channelPrivate,
            showChevron: false,
            titleMaxLines: 2,
            trailing: Semantics(
              label: tr(
                'Chỉ trưởng nhóm, phó nhóm được nhắn',
                'Only the owner and admins can post',
              ),
              child: WebTuiToggle(
                value: restricted,
                onChanged: state.isBusy ? (_) {} : togglePosting,
              ),
            ),
            onTap: state.isBusy ? null : () => togglePosting(!restricted),
          ),
        ],
      ),
    );
  }
}

/// Hộp đổi tên nhóm: cắt khoảng trắng, 1–100 ký tự (quá dài thì báo ngay ở
/// ô, giữ chữ đã gõ), nút Lưu khoá khi rỗng / quá dài / không đổi / đang lưu;
/// lỗi của máy chủ hiện ngay trong hộp. Chỉ đóng khi máy chủ đã lưu và trả
/// tên đã lưu; bị bỏ qua (đang bận) thì giữ hộp để bấm lại.
Future<String?> showRenameGroupDialog(
  BuildContext context, {
  required String currentName,
  required Future<GroupRenameResult> Function(String name) run,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _RenameGroupDialog(currentName: currentName, run: run),
  );
}

class _RenameGroupDialog extends StatefulWidget {
  const _RenameGroupDialog({required this.currentName, required this.run});

  final String currentName;
  final Future<GroupRenameResult> Function(String name) run;

  @override
  State<_RenameGroupDialog> createState() => _RenameGroupDialogState();
}

class _RenameGroupDialogState extends State<_RenameGroupDialog> {
  late final _controller = TextEditingController(text: widget.currentName);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _value => _controller.text.trim();

  String? get _validation {
    if (_value.isEmpty) return null;
    if (normalizedGroupName(_value) == null) {
      return tr(
        'Tên nhóm dài tối đa $groupNameMaxLength ký tự.',
        'Group name can be at most $groupNameMaxLength characters.',
      );
    }
    return null;
  }

  bool get _canSave =>
      !_saving &&
      _value.isNotEmpty &&
      _validation == null &&
      _value != widget.currentName.trim();

  Future<void> _save() async {
    if (!_canSave) return;
    final name = _value;
    setState(() {
      _saving = true;
      _error = null;
    });
    GroupRenameResult result;
    try {
      result = await widget.run(name);
    } on Object {
      result = GroupRenameFailed(
        tr(
          'Chưa đổi được tên. Vui lòng thử lại.',
          'Could not rename. Please try again.',
        ),
      );
    }
    if (!mounted) return;
    switch (result) {
      case GroupRenameSaved(name: final saved):
        Navigator.of(context).pop(saved.trim().isEmpty ? name : saved);
      case GroupRenameFailed(:final message):
        setState(() {
          _saving = false;
          _error = message;
        });
      case GroupRenameSkipped():
        setState(() {
          _saving = false;
          _error = tr(
            'Đang lưu thay đổi khác của nhóm, hãy thử lại sau giây lát.',
            'Another group change is being saved. Try again in a moment.',
          );
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: WebTuiDialog(
        title: tr('Đổi tên nhóm', 'Rename group'),
        icon: WebTuiIcons.edit,
        content: WebTuiDialogTextField(
          key: const Key('webtui_dialog_input'),
          controller: _controller,
          label: tr('Tên nhóm', 'Group name'),
          maxLength: groupNameMaxLength,
          // Không cắt chữ: quá dài thì báo ngay ở ô, người dùng tự sửa.
          maxLengthEnforcement: MaxLengthEnforcement.none,
          errorText: _validation ?? _error,
          errorMaxLines: 3,
          autofocus: true,
          enabled: !_saving,
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _save(),
        ),
        actions: [
          WebTuiDialogAction(
            key: const Key('webtui_dialog_cancel'),
            label: tr('Huỷ', 'Cancel'),
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
          ),
          WebTuiDialogAction(
            key: const Key('webtui_dialog_confirm'),
            label: tr('Lưu', 'Save'),
            primary: true,
            loading: _saving,
            onPressed: _canSave ? _save : null,
          ),
        ],
      ),
    );
  }
}

/// Bấm một thành viên có quyền thao tác: mở bảng dưới với các mục hợp lệ rồi
/// làm theo lựa chọn. Mời ra khỏi nhóm luôn hỏi lại. Báo lỗi của máy chủ bằng
/// thanh thông báo; xong thì [onApplied] để màn tải lại.
Future<void> showGroupMemberActions(
  BuildContext context,
  WidgetRef ref, {
  required String workspaceId,
  required ConversationSummary channel,
  required ChannelMember member,
  required List<GroupMemberAction> actions,
  required VoidCallback onApplied,
}) async {
  if (actions.isEmpty) return;
  final picked = await showWebTuiSheet<GroupMemberAction>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WebTuiSheetHeader(
            title: member.displayName,
            subtitle: groupRoleLabel(member.role),
          ),
          for (final action in actions)
            WebTuiSheetActionTile(
              key: ValueKey('group-member-action-${action.name}'),
              icon: switch (action) {
                GroupMemberAction.makeAdmin => WebTuiIcons.addMember,
                GroupMemberAction.removeAdmin => WebTuiIcons.reportUser,
                GroupMemberAction.remove => WebTuiIcons.leaveGroup,
              },
              title: switch (action) {
                GroupMemberAction.makeAdmin => tr(
                  'Đặt làm phó nhóm',
                  'Make group admin',
                ),
                GroupMemberAction.removeAdmin => tr(
                  'Bỏ vai trò phó nhóm',
                  'Remove admin role',
                ),
                GroupMemberAction.remove => tr(
                  'Mời ra khỏi nhóm',
                  'Remove from group',
                ),
              },
              tone: action == GroupMemberAction.remove
                  ? WebTuiDialogTone.danger
                  : WebTuiDialogTone.normal,
              onTap: () => Navigator.of(sheetContext).pop(action),
            ),
          const SizedBox(height: WebTuiSpacing.sm),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  if (picked == GroupMemberAction.remove) {
    final confirmed = await showWebTuiConfirmDialog(
      context,
      title: tr('Mời ra khỏi nhóm?', 'Remove from group?'),
      message: tr(
        '${member.displayName} sẽ không còn thấy tin của "${channel.title}" '
            'nữa. Người này chỉ vào lại được khi được thêm lại.',
        '${member.displayName} will no longer see messages in '
            '"${channel.title}". They can only rejoin if added again.',
      ),
      confirmLabel: tr('Mời ra', 'Remove'),
      destructive: true,
      icon: WebTuiIcons.leaveGroup,
    );
    if (!confirmed || !context.mounted) return;
  }
  final controller = ref.read(
    groupManagementControllerProvider((
      workspaceId: workspaceId,
      channelId: channel.channelId,
    )).notifier,
  );
  final error = switch (picked) {
    GroupMemberAction.makeAdmin => await controller.setAdmin(
      member.userId,
      admin: true,
    ),
    GroupMemberAction.removeAdmin => await controller.setAdmin(
      member.userId,
      admin: false,
    ),
    GroupMemberAction.remove => await controller.removeMember(member.userId),
  };
  if (!context.mounted) return;
  if (error == null) {
    onApplied();
    return;
  }
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(error)));
}

/// Hàng nhãn vai trò nhỏ dưới tên (dùng khi cần ngoài `badgeLabel`).
class GroupRoleBadge extends StatelessWidget {
  const GroupRoleBadge({required this.role, super.key});

  final GroupRole role;

  @override
  Widget build(BuildContext context) {
    final label = groupRoleLabel(role);
    if (label == null) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: WebTuiColors.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(WebTuiRadii.sm),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          label,
          style: WebTuiTypography.bodySmall.copyWith(
            color: WebTuiColors.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
