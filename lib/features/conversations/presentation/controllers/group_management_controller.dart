import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/result/result.dart';
import '../../application/use_cases/group_management_use_cases.dart';
import '../../domain/entities/conversation_summary.dart';
import '../../domain/entities/group_role.dart';
import 'channel_detail_controller.dart';
import 'conversation_home_controller.dart';

/// Máy chủ có vai trò trong nhóm + chế độ nhắn (`group_management`). Tắt thì
/// app ẩn hết phần quản lý nhóm và chạy như trước.
final groupManagementEnabledProvider = Provider<bool>((ref) {
  return ref.watch(
        activeServerDiscoveryProvider.select(
          (value) => value?.capabilities.groupManagement,
        ),
      ) ??
      false;
});

typedef GroupManagementScope = ({String workspaceId, String channelId});

final class GroupManagementState {
  const GroupManagementState({
    this.savingPostingMode,
    this.isRenaming = false,
    this.busyUserId,
  });

  /// Chế độ nhắn đang gửi lên máy chủ (công tắc hiện giá trị này và bị khoá).
  final PostingMode? savingPostingMode;
  final bool isRenaming;

  /// Người đang bị đổi vai trò / mời ra (dòng đó bị khoá).
  final String? busyUserId;

  bool get isBusy =>
      savingPostingMode != null || isRenaming || busyUserId != null;
}

final groupManagementControllerProvider = StateNotifierProvider.autoDispose
    .family<
      GroupManagementController,
      GroupManagementState,
      GroupManagementScope
    >((ref, scope) {
      return GroupManagementController(
        scope: scope,
        useCases: ref.watch(groupManagementUseCasesProvider),
        onChanged: () => _refreshGroupViews(ref, scope),
      );
    });

/// Sau khi đổi nhóm: màn thông tin nhóm tải lại kênh + thành viên, danh sách
/// hội thoại và đầu phòng chat lấy tên / quyền mới.
void _refreshGroupViews(Ref ref, GroupManagementScope scope) {
  final tick = ref.read(channelUpdatedTickProvider(scope.channelId).notifier);
  tick.state = tick.state + 1;
  final home = conversationHomeControllerProvider(scope.workspaceId);
  if (ref.exists(home)) {
    unawaited(ref.read(home.notifier).syncSilently());
  }
}

/// Kết quả đổi tên nhóm.
sealed class GroupRenameResult {
  const GroupRenameResult();
}

/// Máy chủ đã lưu; [name] là tên máy chủ trả về.
final class GroupRenameSaved extends GroupRenameResult {
  const GroupRenameSaved(this.name);
  final String name;
}

/// Máy chủ từ chối / lỗi mạng: [message] hiện ngay trong hộp.
final class GroupRenameFailed extends GroupRenameResult {
  const GroupRenameFailed(this.message);
  final String message;
}

/// Không gửi (đang bận việc khác) hoặc kết quả bị bỏ (màn đã đóng).
final class GroupRenameSkipped extends GroupRenameResult {
  const GroupRenameSkipped();
}

/// Các thao tác quản lý nhóm. Mỗi hàm trả `null` khi xong, hoặc câu lỗi của
/// máy chủ để màn hiện ngay (hộp đổi tên hiện trong hộp, việc khác hiện báo).
final class GroupManagementController
    extends StateNotifier<GroupManagementState> {
  GroupManagementController({
    required GroupManagementScope scope,
    required GroupManagementUseCases useCases,
    required void Function() onChanged,
  }) : _scope = scope,
       _useCases = useCases,
       _onChanged = onChanged,
       super(const GroupManagementState());

  final GroupManagementScope _scope;
  final GroupManagementUseCases _useCases;
  final void Function() _onChanged;

  /// Đổi tên nhóm. Chỉ [GroupRenameSaved] nghĩa là máy chủ đã lưu;
  /// [GroupRenameSkipped] = không gửi đi (đang có việc khác) hoặc kết quả bị
  /// bỏ vì màn đã đóng, KHÔNG được coi là đã lưu.
  Future<GroupRenameResult> rename(String name) async {
    if (state.isBusy) return const GroupRenameSkipped();
    state = const GroupManagementState(isRenaming: true);
    final result = await _useCases.rename(
      workspaceId: _scope.workspaceId,
      channelId: _scope.channelId,
      name: name,
    );
    if (!mounted) return const GroupRenameSkipped();
    state = const GroupManagementState();
    switch (result) {
      case Success<String>(value: final saved):
        _onChanged();
        return GroupRenameSaved(saved);
      case FailureResult<String>(failure: final failure):
        return GroupRenameFailed(failure.message);
    }
  }

  /// Đổi chế độ nhắn. Lỗi thì công tắc tự về giá trị cũ (đang hiện giá trị
  /// của máy chủ) và trả câu lỗi.
  Future<String?> setPostingMode(PostingMode mode) async {
    if (state.isBusy) return null;
    state = GroupManagementState(savingPostingMode: mode);
    final result = await _useCases.setPostingMode(
      workspaceId: _scope.workspaceId,
      channelId: _scope.channelId,
      mode: mode,
    );
    if (!mounted) return null;
    state = const GroupManagementState();
    switch (result) {
      case Success<PostingMode>():
        _onChanged();
        return null;
      case FailureResult<PostingMode>(failure: final failure):
        return failure.message;
    }
  }

  Future<String?> setAdmin(String userId, {required bool admin}) {
    return _memberAction(
      userId,
      () => _useCases.setAdmin(
        workspaceId: _scope.workspaceId,
        channelId: _scope.channelId,
        userId: userId,
        admin: admin,
      ),
    );
  }

  Future<String?> removeMember(String userId) {
    return _memberAction(
      userId,
      () => _useCases.removeMember(
        workspaceId: _scope.workspaceId,
        channelId: _scope.channelId,
        userId: userId,
      ),
    );
  }

  Future<String?> _memberAction(
    String userId,
    Future<Result<void>> Function() run,
  ) async {
    if (state.isBusy) return null;
    state = GroupManagementState(busyUserId: userId);
    final result = await run();
    if (!mounted) return null;
    state = const GroupManagementState();
    switch (result) {
      case Success<void>():
        _onChanged();
        return null;
      case FailureResult<void>(failure: final failure):
        return failure.message;
    }
  }
}

/// Tên + quyền nhắn mới nhất của một nhóm trong danh sách hội thoại.
/// `null` = danh sách chưa tải xong hoặc không có nhóm này (dùng dữ liệu
/// truyền vào lúc mở phòng).
///
/// Theo dõi thẳng bộ điều khiển danh sách (tạo nếu chưa có) thay vì chỉ đọc
/// khi nó đã tồn tại: phòng chat mở từ thông báo trước khi danh sách được tạo
/// vẫn nhận tên / chế độ nhắn mới khi danh sách tải xong hoặc đổi sau đó.
final class GroupLiveInfo {
  const GroupLiveInfo({required this.title, required this.canPost});

  final String title;
  final bool canPost;

  @override
  bool operator ==(Object other) =>
      other is GroupLiveInfo &&
      other.title == title &&
      other.canPost == canPost;

  @override
  int get hashCode => Object.hash(title, canPost);
}

final groupLiveInfoProvider = Provider.autoDispose
    .family<GroupLiveInfo?, GroupManagementScope>((ref, scope) {
      final home = conversationHomeControllerProvider(scope.workspaceId);
      return ref.watch(
        home.select((state) {
          for (final item in [...state.channels, ...state.conversations]) {
            if (item.channelId == scope.channelId &&
                item.kind == ConversationKind.channel) {
              return GroupLiveInfo(title: item.title, canPost: item.canPost);
            }
          }
          return null;
        }),
      );
    });
