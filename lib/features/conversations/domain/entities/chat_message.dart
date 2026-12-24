import '../../../profile/domain/entities/user_busy_state.dart';
import 'group_role.dart';
import 'message_card.dart';
import 'message_location.dart';
import 'message_sticker.dart';
import 'message_voice.dart';

final class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.workspaceId,
    required this.channelId,
    required this.kind,
    required this.body,
    required this.createdAt,
    this.senderId,
    this.parentId,
    this.threadRootId,
    this.editedAt,
    this.deletedAt,
    this.updatedAt,
    this.mentions = const [],
    this.reactions = const [],
    this.attachments = const [],
    this.attachmentsIncluded = false,
    this.metadata = const {},
    this.isSecret = false,
    this.expiresAt,
    this.isPinned = false,
    this.isMine = false,
  });

  final String id;
  final String workspaceId;
  final String channelId;
  final String kind;
  final String body;
  final DateTime createdAt;
  final String? senderId;
  final String? parentId;
  final String? threadRootId;
  final DateTime? editedAt;
  final DateTime? deletedAt;
  final DateTime? updatedAt;
  final List<String> mentions;
  final List<MessageReactionSummary> reactions;
  final List<MessageAttachment> attachments;

  /// Máy chủ đã gửi kèm danh sách tệp ([attachments], có thể rỗng) cùng tin:
  /// đã biết đủ tệp, không phải hỏi riêng `.../messages/{id}/attachments`.
  /// `false` với máy chủ cũ (danh sách tin không kèm tệp).
  final bool attachmentsIncluded;
  final Map<String, Object?> metadata;
  final bool isSecret;
  final DateTime? expiresAt;
  final bool isPinned;
  final bool isMine;

  bool get isDeleted => deletedAt != null;
  // Bot and integration content is intentionally senderless but still visible
  // UGC that users must be able to open and report. Only an explicit system
  // kind uses the non-interactive system renderer.
  bool get isSystem => kind == 'system';
  String get clientMessageId =>
      (metadata['client_message_id'] ?? metadata['clientMessageId'] ?? '')
          .toString()
          .trim();
  String get deliveryStatus =>
      (metadata['delivery_status'] ?? '').toString().trim();

  /// Tiến độ nén / tải tệp của tin đang gửi (0..1); null khi không tải.
  double? get uploadProgress {
    if (deliveryStatus != 'uploading') return null;
    final value = metadata['upload_progress'];
    return value is num ? value.toDouble().clamp(0.0, 1.0) : 0.0;
  }

  /// `compressing` hoặc `uploading`.
  String get uploadStage =>
      (metadata['upload_stage'] ?? 'uploading').toString().trim();
  bool get isLocalOptimistic =>
      id.startsWith('local-') && clientMessageId.isNotEmpty;
  bool get hasThread => threadRootId != null || parentId != null;
  bool get isPoll =>
      kind == 'event' &&
      metadata['message_type']?.toString().trim().toLowerCase() == 'poll' &&
      metadata['poll'] is Map;
  bool get isCallEvent =>
      kind == 'event' &&
      metadata['message_type']?.toString().trim().toLowerCase() == 'call';
  String get callStatus =>
      (metadata['call_status'] ?? metadata['callStatus'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
  String get callMode => (metadata['call_mode'] ?? metadata['callMode'] ?? '')
      .toString()
      .trim()
      .toLowerCase();
  int get callDurationSeconds {
    final raw = metadata['duration_seconds'] ?? metadata['durationSeconds'];
    final value = raw is num
        ? raw.round()
        : int.tryParse(raw?.toString().trim() ?? '') ?? 0;
    return value < 0 ? 0 : value;
  }

  /// Thẻ có cấu trúc (`metadata.card` bản 1 / 2); chỉ tin bot / sự kiện mới
  /// được vẽ thành thẻ, tin người dùng giữ hiển thị như cũ.
  MessageCard? get card => kind == 'bot' || kind == 'event'
      ? messageCardFromMetadata(metadata)
      : null;

  /// Tin đang chạy dần (AI / bot gửi từng đoạn qua `MessageDelta`).
  bool get isStreaming => metadata['streaming'] == true;

  /// Seq cuối đã ghép vào `body` (`metadata.stream_seq`).
  int? get streamSeq {
    final raw = metadata['stream_seq'];
    return raw is num && raw.isFinite ? raw.toInt() : null;
  }

  /// Tin chạy dần bị gián đoạn (`metadata.stream_error`).
  bool get hasStreamError => metadata['stream_error'] == true;

  /// `metadata.voice` của tin thoại (thời lượng, sóng âm).
  MessageVoiceMetadata? get voice =>
      MessageVoiceMetadata.fromMetadata(metadata);

  /// `metadata.sticker` (nhãn dán); tin đã xoá / hỏng metadata → `null`.
  MessageSticker? get sticker =>
      isDeleted ? null : MessageSticker.fromMetadata(metadata);

  /// `metadata.location` (vị trí); tin đã xoá / hỏng metadata → `null`.
  MessageLocation? get location =>
      isDeleted ? null : MessageLocation.fromMetadata(metadata);

  /// Chữ một dòng (đang trả lời, thread, tin ghim, danh sách hội thoại): tin
  /// vị trí thành "Vị trí" thay cho liên kết bản đồ dài; tin khác giữ `body`.
  String get previewText =>
      isDeleted ? body : messagePreviewText(body, metadata: metadata);

  /// Tin nhãn dán / vị trí: máy chủ không cho sửa chữ (PATCH trả 400).
  bool get hasStickerOrLocation =>
      metadata['sticker'] is Map || metadata['location'] is Map;

  ChatMessage copyWith({
    String? body,
    DateTime? editedAt,
    DateTime? deletedAt,
    DateTime? updatedAt,
    List<String>? mentions,
    List<MessageReactionSummary>? reactions,
    List<MessageAttachment>? attachments,
    bool? attachmentsIncluded,
    Map<String, Object?>? metadata,
    bool? isPinned,
    bool? isMine,
  }) {
    return ChatMessage(
      id: id,
      workspaceId: workspaceId,
      channelId: channelId,
      kind: kind,
      body: body ?? this.body,
      createdAt: createdAt,
      senderId: senderId,
      parentId: parentId,
      threadRootId: threadRootId,
      editedAt: editedAt ?? this.editedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      mentions: mentions ?? this.mentions,
      reactions: reactions ?? this.reactions,
      attachments: attachments ?? this.attachments,
      attachmentsIncluded: attachmentsIncluded ?? this.attachmentsIncluded,
      metadata: metadata ?? this.metadata,
      isSecret: isSecret,
      expiresAt: expiresAt,
      isPinned: isPinned ?? this.isPinned,
      isMine: isMine ?? this.isMine,
    );
  }
}

enum MessageAttachmentKind { image, video, audio, file }

enum MessageAttachmentPickSource {
  camera,
  gallery,
  video,
  file,
  documentScan,
  documentGallery;

  /// Cùng nguồn, nhưng ảnh là giấy tờ cần đọc chữ nên gửi nét hơn ảnh thường.
  MessageAttachmentPickSource get forDocument => switch (this) {
    camera => documentScan,
    gallery => documentGallery,
    _ => this,
  };
}

enum MessageAttachmentUploadStatus {
  queued,
  picking,
  uploading,
  uploaded,
  attached,
  failed,
  canceled,
}

final class PickedMessageAttachment {
  const PickedMessageAttachment({
    required this.path,
    required this.fileName,
    required this.mimeType,
    required this.byteSize,
    required this.kind,
    this.voice,
    this.compressVideo = false,
  });

  final String path;
  final String fileName;
  final String mimeType;
  final int byteSize;
  final MessageAttachmentKind kind;

  /// Bản ghi âm vừa thu trong app: thời lượng / sóng âm gửi kèm tin.
  final MessageVoiceMetadata? voice;

  /// Video chọn từ mục Video: nén về 720p trước khi gửi (gửi qua mục Tệp thì
  /// giữ bản gốc).
  final bool compressVideo;
}

final class UploadedMessageFile {
  const UploadedMessageFile({
    required this.id,
    required this.name,
    required this.mimeType,
    required this.byteSize,
    required this.downloadPath,
    required this.createdAt,
    this.status = 'ready',
    this.localPath,
    this.thumbnailUrl,
    this.width,
    this.height,
    this.durationMs,
  });

  final String id;
  final String name;
  final String mimeType;
  final int byteSize;
  final String downloadPath;
  final DateTime createdAt;
  final String status;
  final String? localPath;

  /// Đường tương đối tới ảnh thu nhỏ (ảnh bìa video); máy chủ cũ không có.
  final String? thumbnailUrl;

  /// Kích thước gốc (điểm ảnh) và thời lượng video (ms); không rõ thì null.
  final int? width;
  final int? height;
  final int? durationMs;

  UploadedMessageFile copyWith({
    String? thumbnailUrl,
    int? width,
    int? height,
    int? durationMs,
  }) {
    return UploadedMessageFile(
      id: id,
      name: name,
      mimeType: mimeType,
      byteSize: byteSize,
      downloadPath: downloadPath,
      createdAt: createdAt,
      status: status,
      localPath: localPath,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      width: width ?? this.width,
      height: height ?? this.height,
      durationMs: durationMs ?? this.durationMs,
    );
  }
}

final class MessageAttachment {
  const MessageAttachment({
    required this.id,
    required this.workspaceId,
    required this.messageId,
    required this.fileId,
    required this.file,
    required this.createdAt,
    this.sortOrder = 0,
  });

  final String id;
  final String workspaceId;
  final String messageId;
  final String fileId;
  final UploadedMessageFile file;
  final DateTime createdAt;
  final int sortOrder;

  MessageAttachmentKind get kind =>
      _attachmentKind(file.mimeType, fileName: file.name);
  bool get isImage => kind == MessageAttachmentKind.image;
  bool get isAudio => kind == MessageAttachmentKind.audio;
  bool get isVideo => kind == MessageAttachmentKind.video;
}

final class MessageAttachmentUploadItem {
  const MessageAttachmentUploadItem({
    required this.clientAttachmentId,
    required this.status,
    this.picked,
    this.uploadedFile,
    this.attachment,
    this.progress = 0,
    this.errorMessage,
    this.compressing = false,
  });

  final String clientAttachmentId;
  final MessageAttachmentUploadStatus status;
  final PickedMessageAttachment? picked;
  final UploadedMessageFile? uploadedFile;
  final MessageAttachment? attachment;
  final double progress;
  final String? errorMessage;

  /// Video đang được nén trước khi tải lên.
  final bool compressing;

  MessageAttachmentUploadItem copyWith({
    MessageAttachmentUploadStatus? status,
    PickedMessageAttachment? picked,
    UploadedMessageFile? uploadedFile,
    MessageAttachment? attachment,
    double? progress,
    String? errorMessage,
    bool clearError = false,
    bool? compressing,
  }) {
    return MessageAttachmentUploadItem(
      clientAttachmentId: clientAttachmentId,
      status: status ?? this.status,
      picked: picked ?? this.picked,
      uploadedFile: uploadedFile ?? this.uploadedFile,
      attachment: attachment ?? this.attachment,
      progress: progress ?? this.progress,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      compressing: compressing ?? this.compressing,
    );
  }
}

final class MessagePage {
  const MessagePage({
    required this.messages,
    this.nextCursor,
    this.hasMore = false,
  });

  final List<ChatMessage> messages;
  final String? nextCursor;
  final bool hasMore;
}

final class MessageReactionSummary {
  const MessageReactionSummary({
    required this.emoji,
    required this.count,
    required this.reactedByMe,
  });

  final String emoji;
  final int count;
  final bool reactedByMe;
}

final class ChannelMember {
  const ChannelMember({
    required this.channelId,
    required this.userId,
    required this.email,
    required this.username,
    required this.displayName,
    required this.status,
    required this.joinedAt,
    this.avatarUrl,
    this.gender,
    this.lastReadMessageId,
    this.lastReadAt,
    this.busyState = UserBusyState.idle,
    this.role = GroupRole.member,
  });

  final String channelId;
  final String userId;
  final String email;
  final String username;
  final String displayName;
  final String status;
  final DateTime joinedAt;

  /// Trạng thái Bận (máy chủ cũ không trả → không bận).
  final UserBusyState busyState;
  final String? avatarUrl;
  final String? gender;
  final String? lastReadMessageId;

  /// Thời điểm thành viên đọc tới (máy chủ cũ không trả thì `null`).
  final DateTime? lastReadAt;

  /// Vai trò trong nhóm; máy chủ cũ không trả thì coi là thành viên.
  final GroupRole role;
}

/// Kiểu MIME máy chủ lưu được tin trước, đuôi tệp chỉ dùng khi MIME thiếu / chung
/// chung. `.webm` vừa là video vừa là âm thanh: tin nhắn thoại ghi trên web là
/// `voice-<thời điểm>.webm` kiểu `audio/webm`, phải hiện thành tin thoại, không
/// phải trình phát video.
MessageAttachmentKind _attachmentKind(String mimeType, {String fileName = ''}) {
  final normalized = mimeType.trim().toLowerCase();
  final name = fileName.trim().toLowerCase();
  final nameParts = name.split('.');
  final extension = nameParts.length > 1 ? nameParts.last : '';
  final isVoiceRecording = name.startsWith('voice-') && extension == 'webm';
  if (normalized.startsWith('audio/') || isVoiceRecording) {
    return MessageAttachmentKind.audio;
  }
  if (normalized.startsWith('image/') ||
      const {
        'gif',
        'heic',
        'heif',
        'jpeg',
        'jpg',
        'png',
        'webp',
      }.contains(extension)) {
    return MessageAttachmentKind.image;
  }
  if (normalized.startsWith('video/') ||
      const {'m4v', 'mov', 'mp4', 'webm'}.contains(extension)) {
    return MessageAttachmentKind.video;
  }
  if (const {'aac', 'm4a', 'mp3', 'ogg', 'opus', 'wav'}.contains(extension)) {
    return MessageAttachmentKind.audio;
  }
  return MessageAttachmentKind.file;
}
