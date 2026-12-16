import '../../../../core/result/result.dart';
import '../entities/conversation_state.dart';

/// Lưu ghim / ẩn hội thoại ở máy chủ để web và các máy cùng thấy.
abstract interface class ConversationStateRepository {
  /// Chỉ gửi trường được đổi (`null` = giữ nguyên). Trả trạng thái đầy đủ.
  Future<Result<ConversationUserState>> update({
    required String workspaceId,
    required String channelId,
    bool? pinned,
    bool? hidden,
  });
}
