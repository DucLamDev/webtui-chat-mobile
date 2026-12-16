import '../../../../core/result/result.dart';
import '../../../../core/result/result_guard.dart';
import '../../domain/entities/conversation_state.dart';
import '../../domain/entities/conversation_summary.dart';
import '../../domain/repositories/conversation_state_repository.dart';
import '../datasources/conversation_cache_data_source.dart';
import '../datasources/conversation_remote_data_source.dart';

final class ConversationStateRepositoryImpl
    implements ConversationStateRepository {
  const ConversationStateRepositoryImpl({
    required ConversationRemoteDataSource remote,
    required ConversationCacheDataSource cache,
  }) : _remote = remote,
       _cache = cache;

  final ConversationRemoteDataSource _remote;
  final ConversationCacheDataSource _cache;

  @override
  Future<Result<ConversationUserState>> update({
    required String workspaceId,
    required String channelId,
    bool? pinned,
    bool? hidden,
  }) async {
    final result = await guardResult(
      () => _remote.updateConversationState(
        workspaceId: workspaceId,
        channelId: channelId,
        pinned: pinned,
        hidden: hidden,
      ),
    );
    if (result case Success<ConversationUserState>(value: final state)) {
      // Ghi vào bộ nhớ đệm để mở app lúc mất mạng vẫn thấy trạng thái mới.
      try {
        await _patchCache(workspaceId, state);
      } on Object {
        // Đệm hỏng không làm hỏng việc đã lưu ở máy chủ.
      }
    }
    return result;
  }

  Future<void> _patchCache(
    String workspaceId,
    ConversationUserState state,
  ) async {
    ConversationSummary patch(ConversationSummary item) =>
        item.channelId == state.channelId
        ? item.withConversationState(
            pinnedAt: state.pinnedAt,
            hiddenAt: state.hiddenAt,
            clearedAt: state.clearedAt,
          )
        : item;

    final directs = await _cache.readDirectConversations(
      workspaceId: workspaceId,
    );
    if (directs != null && directs.any((i) => i.channelId == state.channelId)) {
      await _cache.saveDirectConversations(
        workspaceId: workspaceId,
        items: directs.map(patch).toList(growable: false),
      );
    }
    final channels = await _cache.readChannels(workspaceId: workspaceId);
    if (channels != null &&
        channels.any((i) => i.channelId == state.channelId)) {
      await _cache.saveChannels(
        workspaceId: workspaceId,
        items: channels.map(patch).toList(growable: false),
      );
    }
  }
}
