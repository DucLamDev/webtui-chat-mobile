import '../../../../core/result/result.dart';
import '../entities/message_receipts.dart';

abstract interface class MessageReceiptsRepository {
  /// Chỉ người gửi tin xem được. Máy chủ cũ chưa có API trả lỗi `notFound`.
  Future<Result<MessageReceipts>> load({
    required String workspaceId,
    required String channelId,
    required String messageId,
  });
}
