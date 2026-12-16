import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../../l10n/app_strings.dart';

final class ChatSharePayload {
  const ChatSharePayload({
    this.text,
    this.files = const [],
    this.shareIds = const [],
  });

  final String? text;
  final List<SharedChatFile> files;

  /// Các lần chia sẻ phía iPhone tạo nên nội dung này; xem
  /// [ChatShareIntentService.take].
  final List<String> shareIds;

  bool get isEmpty => (text?.trim().isNotEmpty != true) && files.isEmpty;

  String get summary {
    final textPart = text?.trim();
    if (files.isEmpty) {
      return textPart?.isNotEmpty == true
          ? tr('1 nội dung văn bản', '1 text item')
          : '';
    }
    final fileLabel = files.length == 1
        ? files.first.name
        : tr('${files.length} tệp', '${files.length} files');
    if (textPart?.isNotEmpty == true) {
      return tr('$fileLabel kèm văn bản', '$fileLabel with text');
    }
    return fileLabel;
  }
}

final class SharedChatFile {
  const SharedChatFile({
    required this.path,
    required this.name,
    required this.mimeType,
  });

  final String path;
  final String name;
  final String mimeType;
}

/// Nhận nội dung app khác chia sẻ vào và giữ lại tới khi có màn hình nhận.
///
/// Service sống suốt đời app còn màn hình nhận (Home) thì không: lúc ở màn đăng
/// nhập không có ai nghe. Vì vậy nội dung nằm trong [_pending] cho tới khi màn
/// hình gọi [take]; chỉ lúc đó phía native mới được xoá bản của mình.
final class ChatShareIntentService {
  ChatShareIntentService({@visibleForTesting bool? isSupported})
    : _isSupported = isSupported ?? (Platform.isAndroid || Platform.isIOS);

  final bool _isSupported;
  final List<ChatSharePayload> _pending = [];
  final StreamController<ChatSharePayload> _controller =
      StreamController<ChatSharePayload>.broadcast();
  StreamSubscription<List<SharedMediaFile>>? _subscription;
  bool _started = false;

  /// Nội dung được chia sẻ. Người nghe mới nhận lại ngay phần chưa ai [take],
  /// gộp làm một để không mở chồng nhiều bảng chọn nơi gửi.
  Stream<ChatSharePayload> get payloads => Stream.multi((listener) {
    final waiting = _mergePending();
    if (waiting != null) {
      listener.add(waiting);
    }
    final subscription = _controller.stream.listen(
      listener.add,
      onDone: listener.close,
    );
    listener.onCancel = subscription.cancel;
  }, isBroadcast: true);

  /// Màn hình nhận hẳn [payload], gọi ngay trước khi cho người dùng thấy.
  /// Trả `false` nếu nội dung đã được nhận ở chỗ khác: khi đó phải bỏ qua, nhờ
  /// vậy mỗi nội dung chỉ được dùng một lần.
  bool take(ChatSharePayload payload) {
    final index = _pending.indexWhere((item) => identical(item, payload));
    if (index < 0) {
      return false;
    }
    _pending.removeAt(index);
    unawaited(_confirm(payload.shareIds));
    return true;
  }

  Future<void> start() async {
    if (_started || !_isSupported) {
      return;
    }
    _started = true;
    _subscription = ReceiveSharingIntent.instance.getMediaStream().listen(
      _emit,
      onError: (_) {},
    );
    try {
      _emit(await ReceiveSharingIntent.instance.getInitialMedia());
    } on Object {
      // Share intents are opportunistic; the normal chat flow must continue.
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    await _controller.close();
  }

  void _emit(List<SharedMediaFile> media) {
    final payload = _payloadFromMedia(media);
    if (payload.isEmpty) {
      return;
    }
    _pending.add(payload);
    _controller.add(payload);
  }

  ChatSharePayload? _mergePending() {
    if (_pending.length > 1) {
      final texts = [for (final item in _pending) ?item.text];
      final merged = ChatSharePayload(
        text: texts.isEmpty ? null : texts.join('\n'),
        files: [for (final item in _pending) ...item.files],
        shareIds: [for (final item in _pending) ...item.shareIds],
      );
      _pending
        ..clear()
        ..add(merged);
    }
    return _pending.firstOrNull;
  }

  Future<void> _confirm(List<String> shareIds) async {
    try {
      await ReceiveSharingIntent.instance.reset(shareIds: shareIds);
    } on Object {
      // Native chưa xoá được bản của mình: không cản việc gửi, tự xoá khi quá hạn.
    }
  }
}

ChatSharePayload _payloadFromMedia(List<SharedMediaFile> media) {
  final textParts = <String>[];
  final files = <SharedChatFile>[];
  for (final item in media) {
    final path = item.path.trim();
    final message = item.message?.trim();
    switch (item.type) {
      case SharedMediaType.text:
      case SharedMediaType.url:
        if (path.isNotEmpty) {
          textParts.add(path);
        }
        if (message != null && message.isNotEmpty && message != path) {
          textParts.add(message);
        }
        break;
      case SharedMediaType.image:
      case SharedMediaType.video:
      case SharedMediaType.file:
        if (path.isEmpty) {
          continue;
        }
        files.add(
          SharedChatFile(
            path: path,
            name: _fileNameFromPath(path),
            mimeType: _mimeTypeForSharedFile(item),
          ),
        );
        if (message != null && message.isNotEmpty) {
          textParts.add(message);
        }
        break;
    }
  }
  return ChatSharePayload(
    text: textParts.isEmpty ? null : textParts.join('\n').trim(),
    files: files,
    shareIds: {for (final item in media) ?item.shareId}.toList(),
  );
}

String _mimeTypeForSharedFile(SharedMediaFile item) {
  final declared = item.mimeType?.trim().toLowerCase();
  if (declared != null && declared.isNotEmpty) {
    return declared;
  }
  final inferred = _mimeFromPath(item.path);
  if (inferred != 'application/octet-stream') {
    return inferred;
  }
  return switch (item.type) {
    SharedMediaType.image => 'image/jpeg',
    SharedMediaType.video => 'video/mp4',
    SharedMediaType.text => 'text/plain',
    SharedMediaType.url => 'text/plain',
    SharedMediaType.file => _mimeFromPath(item.path),
  };
}

String _fileNameFromPath(String path) {
  final normalized = path.replaceAll('\\', '/');
  final name = normalized.split('/').last.trim();
  return name.isEmpty ? 'shared_file' : name;
}

String _mimeFromPath(String path) {
  final extension = _extensionFromPath(path);
  return switch (extension) {
    'aac' => 'audio/aac',
    'csv' => 'text/csv',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'gif' => 'image/gif',
    'heic' || 'heif' => 'image/heic',
    'jpg' || 'jpeg' => 'image/jpeg',
    'json' => 'application/json',
    'm4a' => 'audio/mp4',
    'm4v' => 'video/x-m4v',
    'md' || 'markdown' => 'text/markdown',
    'mkv' => 'video/x-matroska',
    'mov' => 'video/quicktime',
    'mp3' => 'audio/mpeg',
    'mp4' => 'video/mp4',
    'ogg' => 'audio/ogg',
    'pdf' => 'application/pdf',
    'png' => 'image/png',
    'ppt' => 'application/vnd.ms-powerpoint',
    'pptx' =>
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'txt' => 'text/plain',
    'wav' => 'audio/wav',
    'webm' => 'video/webm',
    'webp' => 'image/webp',
    'xls' => 'application/vnd.ms-excel',
    'xlsx' =>
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'zip' => 'application/zip',
    _ => 'application/octet-stream',
  };
}

String _extensionFromPath(String path) {
  final normalized = path.replaceAll('\\', '/');
  final name = normalized.split('/').last;
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) {
    return '';
  }
  return name.substring(dot + 1).toLowerCase();
}
