import '../../../../core/result/result.dart';
import '../../../../core/result/result_guard.dart';
import '../../../../core/storage/outgoing_temp_files.dart';
import '../../../profile/domain/entities/avatar_upload.dart';
import '../../domain/entities/conversation_summary.dart';
import '../../domain/repositories/channel_avatar_repository.dart';
import '../datasources/conversation_remote_data_source.dart';

final class ChannelAvatarRepositoryImpl implements ChannelAvatarRepository {
  const ChannelAvatarRepositoryImpl(this._remote);

  final ConversationRemoteDataSource _remote;

  @override
  Future<Result<ConversationSummary>> upload({
    required String workspaceId,
    required String channelId,
    required PickedAvatar avatar,
  }) async {
    try {
      return await guardResult(
        () => _remote.uploadChannelAvatar(
          workspaceId: workspaceId,
          channelId: channelId,
          filePath: avatar.path,
          fileName: avatar.fileName,
          mimeType: avatar.mimeType,
        ),
      );
    } finally {
      // Ảnh đã cắt là bản rõ trong thư mục tạm: không để lại trên máy.
      await discardPickedAvatarFile(avatar.path);
    }
  }
}
