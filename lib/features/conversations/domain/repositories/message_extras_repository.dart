import 'dart:typed_data';

import '../../../../core/result/result.dart';
import '../entities/chat_message.dart';
import '../entities/link_preview.dart';
import '../entities/message_extras.dart';

/// Các API tin nhắn kiểu Zalo / Telegram: tải tin sau một mốc, tin nhắc tên
/// chưa đọc, ẩn tin phía mình, chuyển tiếp nhiều tin, xem trước liên kết.
abstract interface class MessageExtrasRepository {
  /// Mốc đã đọc của mình + `can_mention_all` của kênh.
  Future<Result<ChannelReadMarker>> loadReadMarker({
    required String workspaceId,
    required String channelId,
    String? currentUserId,
  });

  /// Tối đa [limit] tin ngay sau [afterId]; `hasMore` = còn tin mới hơn.
  Future<Result<MessagePage>> listMessagesAfter({
    required String workspaceId,
    required String channelId,
    required String afterId,
    int limit = 50,
  });

  Future<Result<List<UnreadMention>>> listUnreadMentions({
    required String workspaceId,
    required String channelId,
  });

  Future<Result<List<String>>> hideMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
  });

  Future<Result<List<String>>> unhideMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
  });

  Future<Result<List<ForwardedBatch>>> forwardMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
    required List<String> targetChannelIds,
  });

  /// `null` khi trang không xem trước được hoặc máy chủ tắt tính năng.
  Future<Result<LinkPreview?>> fetchLinkPreview({
    required String workspaceId,
    required String url,
  });

  /// Byte ảnh nhỏ của bản xem trước; `null` khi không có / lỗi.
  Future<Uint8List?> loadLinkPreviewImage({
    required String workspaceId,
    required String previewId,
  });
}
