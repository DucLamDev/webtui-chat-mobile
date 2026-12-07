import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../../core/network/api_response.dart';
import '../../../../core/network/api_transport.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/link_preview.dart';
import '../../domain/entities/message_extras.dart';
import 'conversation_remote_data_source.dart';

/// Gọi các API tin nhắn kiểu Zalo / Telegram (đều dưới
/// `/api/v1/workspaces/{workspace_id}`, phản hồi bọc `{success, data, meta}`).
final class MessageExtrasRemoteDataSource {
  MessageExtrasRemoteDataSource(
    ApiTransport api,
    ConversationRemoteDataSource conversations,
  ) : this.lazy(() => api, () => conversations);

  /// Lấy kết nối khi gọi API lần đầu (phòng chat dựng được trước khi có máy
  /// chủ, như trong test chỉ thay vài kho dữ liệu).
  MessageExtrasRemoteDataSource.lazy(this._apiOf, this._conversationsOf);

  final ApiTransport Function() _apiOf;
  final ConversationRemoteDataSource Function() _conversationsOf;

  ApiTransport get _api => _apiOf();

  /// Lấy danh sách thành viên khi chi tiết kênh chưa trả mốc đã đọc.
  ConversationRemoteDataSource get _conversations => _conversationsOf();

  String _channelPath(String workspaceId, String channelId) =>
      '/api/v1/workspaces/${_e(workspaceId)}/channels/${_e(channelId)}';

  /// `can_mention_all` từ chi tiết kênh; mốc đã đọc lấy ở chi tiết kênh nếu
  /// có, không thì ở dòng thành viên của chính mình.
  Future<ChannelReadMarker> loadReadMarker({
    required String workspaceId,
    required String channelId,
    String? currentUserId,
  }) async {
    final response = await _api.get<Object>(
      _channelPath(workspaceId, channelId),
    );
    final channel = envelopeItem(response.data, 'channel');
    final canMentionAll = boolField(channel, const [
      'can_mention_all',
      'canMentionAll',
    ]);
    var lastReadId = nullableStringField(channel, const [
      'last_read_message_id',
      'lastReadMessageId',
    ]);
    final me = currentUserId?.trim() ?? '';
    if (lastReadId == null && me.isNotEmpty) {
      try {
        final members = await _conversations.listMembers(
          workspaceId: workspaceId,
          channelId: channelId,
        );
        for (final member in members) {
          if (member.userId == me) {
            final id = member.lastReadMessageId?.trim();
            lastReadId = id == null || id.isEmpty ? null : id;
            break;
          }
        }
      } on Object {
        // Không có mốc đã đọc: mở ở cuối như cũ.
      }
    }
    return ChannelReadMarker(
      lastReadMessageId: lastReadId,
      canMentionAll: canMentionAll,
    );
  }

  Future<MessagePage> listMessagesAfter({
    required String workspaceId,
    required String channelId,
    required String afterId,
    int limit = 50,
  }) async {
    final response = await _api.get<Object>(
      '${_channelPath(workspaceId, channelId)}/messages',
      queryParameters: {'after_id': afterId, 'limit': limit},
    );
    final messages = envelopeList(response.data, 'messages')
        .map(
          (map) => chatMessageFromJson(
            map,
            workspaceId: workspaceId,
            channelId: stringField(map, const [
              'channel_id',
              'channelId',
            ], fallback: channelId),
          ),
        )
        .toList(growable: false);
    final meta = jsonMap(field(jsonMap(response.data), const ['meta']));
    return MessagePage(
      messages: messages,
      nextCursor: nullableStringField(meta, const [
        'next_cursor',
        'nextCursor',
      ]),
      hasMore: boolField(meta, const ['has_more', 'hasMore']),
    );
  }

  Future<List<UnreadMention>> listUnreadMentions({
    required String workspaceId,
    required String channelId,
  }) async {
    final response = await _api.get<Object>(
      '${_channelPath(workspaceId, channelId)}/messages/unread-mentions',
    );
    final items = <UnreadMention>[];
    for (final map in envelopeList(response.data, 'items')) {
      final id = stringField(map, const ['id', 'message_id']);
      final createdAt = nullableDateTimeField(map, const [
        'created_at',
        'createdAt',
      ]);
      if (id.isEmpty || createdAt == null) continue;
      items.add(UnreadMention(id: id, createdAt: createdAt));
    }
    // Cũ nhất trước (máy chủ đã sắp; sắp lại cho chắc).
    items.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return items;
  }

  Future<List<String>> hideMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
  }) async {
    final response = await _api.post<Object>(
      '${_channelPath(workspaceId, channelId)}/messages/hide',
      data: {'message_ids': messageIds},
    );
    return _idList(response.data, 'hidden', fallback: messageIds);
  }

  Future<List<String>> unhideMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
  }) async {
    final response = await _api.post<Object>(
      '${_channelPath(workspaceId, channelId)}/messages/unhide',
      data: {'message_ids': messageIds},
    );
    return _idList(response.data, 'unhidden', fallback: messageIds);
  }

  Future<List<ForwardedBatch>> forwardMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
    required List<String> targetChannelIds,
  }) async {
    final response = await _api.post<Object>(
      '${_channelPath(workspaceId, channelId)}/messages/forward',
      data: {'message_ids': messageIds, 'target_channel_ids': targetChannelIds},
    );
    return [
      for (final item in envelopeList(response.data, 'items'))
        () {
          final target = stringField(item, const [
            'target_channel_id',
            'targetChannelId',
          ]);
          return ForwardedBatch(
            targetChannelId: target,
            messages: jsonMapList(field(item, const ['messages']))
                .map(
                  (map) => chatMessageFromJson(
                    map,
                    workspaceId: workspaceId,
                    channelId: target,
                  ),
                )
                .toList(growable: false),
          );
        }(),
    ];
  }

  Future<LinkPreview?> fetchLinkPreview({
    required String workspaceId,
    required String url,
  }) async {
    final response = await _api.post<Object>(
      '/api/v1/workspaces/${_e(workspaceId)}/link-previews',
      data: {'url': url},
    );
    final data = jsonMapOrNull(envelopeData(response.data));
    if (data == null) return null;
    // `data.item` = null: không xem trước được / máy chủ tắt.
    return LinkPreview.fromJson(data.containsKey('item') ? data['item'] : data);
  }

  Future<Uint8List?> loadLinkPreviewImage({
    required String workspaceId,
    required String previewId,
  }) async {
    final response = await _api.get<List<int>>(
      '/api/v1/workspaces/${_e(workspaceId)}/link-previews/${_e(previewId)}/image',
      options: Options(
        responseType: ResponseType.bytes,
        headers: const {'Accept': 'image/*'},
      ),
    );
    final bytes = response.data;
    if (bytes == null || bytes.isEmpty) return null;
    return Uint8List.fromList(bytes);
  }
}

List<String> _idList(
  Object? response,
  String key, {
  required List<String> fallback,
}) {
  final data = jsonMapOrNull(envelopeData(response));
  final raw = data?[key];
  if (raw is! List) return List.unmodifiable(fallback);
  return [
    for (final value in raw)
      if (value is String && value.trim().isNotEmpty) value.trim(),
  ];
}

String _e(String value) => Uri.encodeComponent(value);
