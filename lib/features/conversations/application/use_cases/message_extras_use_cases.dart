import 'dart:typed_data';

import '../../../../core/error/failure.dart';
import '../../../../core/result/result.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/link_preview.dart';
import '../../domain/entities/message_extras.dart';
import '../../domain/repositories/message_extras_repository.dart';

/// Giới hạn của máy chủ: ẩn / hiện lại tối đa 100 tin một lần.
const maxHideMessagesPerRequest = 100;

/// Giới hạn chọn nhiều và chuyển tiếp nhiều tin.
const maxSelectedMessages = 50;
const maxForwardTargets = 10;

Future<Result<T>> _invalid<T>(String message, String code) => Future.value(
  FailureResult(
    Failure(kind: FailureKind.validation, message: message, code: code),
  ),
);

List<String> _cleanIds(Iterable<String> ids) {
  final seen = <String>{};
  return [
    for (final id in ids)
      if (id.trim().isNotEmpty && !id.startsWith('local-') && seen.add(id))
        id.trim(),
  ];
}

final class LoadReadMarkerUseCase {
  const LoadReadMarkerUseCase(this._repository);

  final MessageExtrasRepository _repository;

  Future<Result<ChannelReadMarker>> execute({
    required String workspaceId,
    required String channelId,
    String? currentUserId,
  }) => _repository.loadReadMarker(
    workspaceId: workspaceId,
    channelId: channelId,
    currentUserId: currentUserId,
  );
}

final class LoadMessagesAfterUseCase {
  const LoadMessagesAfterUseCase(this._repository);

  final MessageExtrasRepository _repository;

  Future<Result<MessagePage>> execute({
    required String workspaceId,
    required String channelId,
    required String afterId,
    int limit = 50,
  }) {
    if (afterId.trim().isEmpty) {
      return _invalid(
        tr('Thiếu mốc tin nhắn.', 'Missing message cursor.'),
        'AFTER_ID_REQUIRED',
      );
    }
    return _repository.listMessagesAfter(
      workspaceId: workspaceId,
      channelId: channelId,
      afterId: afterId.trim(),
      limit: limit,
    );
  }
}

final class LoadUnreadMentionsUseCase {
  const LoadUnreadMentionsUseCase(this._repository);

  final MessageExtrasRepository _repository;

  Future<Result<List<UnreadMention>>> execute({
    required String workspaceId,
    required String channelId,
  }) => _repository.listUnreadMentions(
    workspaceId: workspaceId,
    channelId: channelId,
  );
}

final class HideMessagesUseCase {
  const HideMessagesUseCase(this._repository);

  final MessageExtrasRepository _repository;

  Future<Result<List<String>>> execute({
    required String workspaceId,
    required String channelId,
    required Iterable<String> messageIds,
    bool unhide = false,
  }) {
    final ids = _cleanIds(messageIds);
    if (ids.isEmpty) {
      return _invalid(
        tr('Chưa chọn tin nhắn nào.', 'No messages selected.'),
        'MESSAGE_IDS_REQUIRED',
      );
    }
    if (ids.length > maxHideMessagesPerRequest) {
      return _invalid(
        tr(
          'Chỉ xoá tối đa $maxHideMessagesPerRequest tin một lần.',
          'You can delete at most $maxHideMessagesPerRequest messages at once.',
        ),
        'TOO_MANY_MESSAGES',
      );
    }
    return unhide
        ? _repository.unhideMessages(
            workspaceId: workspaceId,
            channelId: channelId,
            messageIds: ids,
          )
        : _repository.hideMessages(
            workspaceId: workspaceId,
            channelId: channelId,
            messageIds: ids,
          );
  }
}

final class ForwardMessagesUseCase {
  const ForwardMessagesUseCase(this._repository);

  final MessageExtrasRepository _repository;

  Future<Result<List<ForwardedBatch>>> execute({
    required String workspaceId,
    required String channelId,
    required Iterable<String> messageIds,
    required Iterable<String> targetChannelIds,
  }) {
    final ids = _cleanIds(messageIds);
    final targets = _cleanIds(targetChannelIds);
    if (ids.isEmpty) {
      return _invalid(
        tr('Chưa chọn tin nhắn nào.', 'No messages selected.'),
        'MESSAGE_IDS_REQUIRED',
      );
    }
    if (ids.length > maxSelectedMessages) {
      return _invalid(
        tr(
          'Chỉ chọn tối đa $maxSelectedMessages tin',
          'You can select up to $maxSelectedMessages messages',
        ),
        'TOO_MANY_MESSAGES',
      );
    }
    if (targets.isEmpty || targets.length > maxForwardTargets) {
      return _invalid(
        tr(
          'Chọn từ 1 đến $maxForwardTargets nơi nhận.',
          'Choose 1 to $maxForwardTargets recipients.',
        ),
        'INVALID_TARGETS',
      );
    }
    return _repository.forwardMessages(
      workspaceId: workspaceId,
      channelId: channelId,
      messageIds: ids,
      targetChannelIds: targets,
    );
  }
}

final class FetchLinkPreviewUseCase {
  const FetchLinkPreviewUseCase(this._repository);

  final MessageExtrasRepository _repository;

  Future<Result<LinkPreview?>> execute({
    required String workspaceId,
    required String url,
  }) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return Future.value(const Success(null));
    }
    return _repository.fetchLinkPreview(
      workspaceId: workspaceId,
      url: url.trim(),
    );
  }
}

final class LoadLinkPreviewImageUseCase {
  const LoadLinkPreviewImageUseCase(this._repository);

  final MessageExtrasRepository _repository;

  Future<Uint8List?> execute({
    required String workspaceId,
    required String previewId,
  }) {
    if (previewId.trim().isEmpty) return Future.value();
    return _repository.loadLinkPreviewImage(
      workspaceId: workspaceId,
      previewId: previewId.trim(),
    );
  }
}
