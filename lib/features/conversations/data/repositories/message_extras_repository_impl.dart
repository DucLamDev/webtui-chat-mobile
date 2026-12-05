import 'dart:typed_data';

import '../../../../core/result/result.dart';
import '../../../../core/result/result_guard.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/link_preview.dart';
import '../../domain/entities/message_extras.dart';
import '../../domain/repositories/message_extras_repository.dart';
import '../datasources/message_extras_remote_data_source.dart';

/// Bỏ các tin khỏi trang tin đã lưu trên máy.
typedef ForgetCachedMessages =
    Future<void> Function({
      required String workspaceId,
      required String channelId,
      required List<String> messageIds,
    });

final class MessageExtrasRepositoryImpl implements MessageExtrasRepository {
  MessageExtrasRepositoryImpl(
    this._remote, {
    this.imageCacheEntries = 40,
    ForgetCachedMessages? forgetCachedMessages,
  }) : _forgetCachedMessages = forgetCachedMessages;

  final MessageExtrasRemoteDataSource _remote;

  /// Bỏ tin đã ẩn khỏi bộ đệm tin trên máy (`null` = không có bộ đệm).
  final ForgetCachedMessages? _forgetCachedMessages;

  /// Số ảnh xem trước giữ trong bộ nhớ (cuộn lên xuống không tải lại).
  final int imageCacheEntries;
  final _images = <String, Uint8List>{};
  final _imageLoads = <String, Future<Uint8List?>>{};

  @override
  Future<Result<ChannelReadMarker>> loadReadMarker({
    required String workspaceId,
    required String channelId,
    String? currentUserId,
  }) => guardResult(
    () => _remote.loadReadMarker(
      workspaceId: workspaceId,
      channelId: channelId,
      currentUserId: currentUserId,
    ),
  );

  @override
  Future<Result<MessagePage>> listMessagesAfter({
    required String workspaceId,
    required String channelId,
    required String afterId,
    int limit = 50,
  }) => guardResult(
    () => _remote.listMessagesAfter(
      workspaceId: workspaceId,
      channelId: channelId,
      afterId: afterId,
      limit: limit,
    ),
  );

  @override
  Future<Result<List<UnreadMention>>> listUnreadMentions({
    required String workspaceId,
    required String channelId,
  }) => guardResult(
    () => _remote.listUnreadMentions(
      workspaceId: workspaceId,
      channelId: channelId,
    ),
  );

  @override
  Future<Result<List<String>>> hideMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
  }) async {
    final result = await guardResult(
      () => _remote.hideMessages(
        workspaceId: workspaceId,
        channelId: channelId,
        messageIds: messageIds,
      ),
    );
    final forget = _forgetCachedMessages;
    if (result case Success<List<String>>(:final value)) {
      try {
        await forget?.call(
          workspaceId: workspaceId,
          channelId: channelId,
          messageIds: value.isEmpty ? messageIds : value,
        );
      } on Object {
        // Bộ đệm lỗi không làm hỏng thao tác ẩn (lần tải sau sẽ đúng).
      }
    }
    return result;
  }

  @override
  Future<Result<List<String>>> unhideMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
  }) => guardResult(
    () => _remote.unhideMessages(
      workspaceId: workspaceId,
      channelId: channelId,
      messageIds: messageIds,
    ),
  );

  @override
  Future<Result<List<ForwardedBatch>>> forwardMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
    required List<String> targetChannelIds,
  }) => guardResult(
    () => _remote.forwardMessages(
      workspaceId: workspaceId,
      channelId: channelId,
      messageIds: messageIds,
      targetChannelIds: targetChannelIds,
    ),
  );

  @override
  Future<Result<LinkPreview?>> fetchLinkPreview({
    required String workspaceId,
    required String url,
  }) => guardResult(
    () => _remote.fetchLinkPreview(workspaceId: workspaceId, url: url),
  );

  @override
  Future<Uint8List?> loadLinkPreviewImage({
    required String workspaceId,
    required String previewId,
  }) {
    final key = '$workspaceId/$previewId';
    final cached = _images.remove(key);
    if (cached != null) {
      _images[key] = cached;
      return Future.value(cached);
    }
    return _imageLoads[key] ??= () async {
      try {
        final bytes = await _remote.loadLinkPreviewImage(
          workspaceId: workspaceId,
          previewId: previewId,
        );
        if (bytes != null) {
          _images[key] = bytes;
          while (_images.length > imageCacheEntries) {
            _images.remove(_images.keys.first);
          }
        }
        return bytes;
      } on Object {
        return null;
      } finally {
        // Lần lỗi không được nhớ: lần vẽ sau thử lại.
        final _ = _imageLoads.remove(key);
      }
    }();
  }
}
