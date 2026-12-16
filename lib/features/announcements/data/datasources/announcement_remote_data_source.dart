import '../../../../core/network/api_response.dart';
import '../../../../core/network/api_transport.dart';
import '../../domain/entities/announcement.dart';

/// API Thông báo công ty. Đọc JSON kiểu "thiếu trường vẫn chạy": bản ghi
/// không có `id` bị bỏ, trường lạ bị bỏ qua.
final class AnnouncementRemoteDataSource {
  const AnnouncementRemoteDataSource(this._api);

  final ApiTransport _api;

  String _base(String workspaceId) =>
      '/api/v1/workspaces/${Uri.encodeComponent(workspaceId)}/announcements';

  String _one(String workspaceId, String announcementId) =>
      '${_base(workspaceId)}/${Uri.encodeComponent(announcementId)}';

  Future<AnnouncementPage> list({
    required String workspaceId,
    required AnnouncementFilter filter,
    int limit = 20,
    String? cursor,
  }) async {
    final response = await _api.get<Object>(
      _base(workspaceId),
      queryParameters: {
        'filter': filter.wire,
        'limit': limit,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    final data = jsonMap(envelopeData(response.data));
    return AnnouncementPage(
      items: _items(envelopeList(response.data, 'announcements')),
      nextCursor: nullableStringField(data, const [
        'next_cursor',
        'nextCursor',
      ]),
    );
  }

  Future<AnnouncementSummary> summary({required String workspaceId}) async {
    final response = await _api.get<Object>('${_base(workspaceId)}/summary');
    final map = jsonMap(envelopeData(response.data));
    return AnnouncementSummary(
      unreadCount: intField(map, const ['unread_count']),
      pendingAckCount: intField(map, const ['pending_ack_count']),
      pendingCount: intField(map, const ['pending_count']),
      canManage: boolField(map, const ['can_manage']),
    );
  }

  Future<Announcement> get({
    required String workspaceId,
    required String announcementId,
  }) async {
    final response = await _api.get<Object>(_one(workspaceId, announcementId));
    final item = announcementFromMap(
      envelopeItem(response.data, 'announcement'),
    );
    if (item == null) {
      throw const FormatException('Thông báo thiếu mã định danh.');
    }
    return item;
  }

  Future<AnnouncementReceipt> markRead({
    required String workspaceId,
    required String announcementId,
  }) async {
    final response = await _api.post<Object>(
      '${_one(workspaceId, announcementId)}/read',
    );
    return _receipt(response.data);
  }

  Future<AnnouncementReceipt> acknowledge({
    required String workspaceId,
    required String announcementId,
  }) async {
    final response = await _api.post<Object>(
      '${_one(workspaceId, announcementId)}/acknowledge',
    );
    return _receipt(response.data);
  }

  Future<AnnouncementRecipientPage> recipients({
    required String workspaceId,
    required String announcementId,
    required AnnouncementRecipientFilter status,
    int limit = 30,
    String? cursor,
  }) async {
    final response = await _api.get<Object>(
      '${_one(workspaceId, announcementId)}/recipients',
      queryParameters: {
        'status': status.wire,
        'limit': limit,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    final data = jsonMap(envelopeData(response.data));
    return AnnouncementRecipientPage(
      items: [
        for (final map in envelopeList(response.data, 'recipients'))
          ?_recipientFromMap(map),
      ],
      nextCursor: nullableStringField(data, const [
        'next_cursor',
        'nextCursor',
      ]),
    );
  }

  Future<AnnouncementRemindResult> remind({
    required String workspaceId,
    required String announcementId,
  }) async {
    final response = await _api.post<Object>(
      '${_one(workspaceId, announcementId)}/remind',
    );
    final map = jsonMap(envelopeData(response.data));
    return AnnouncementRemindResult(
      remindedCount: intField(map, const ['reminded_count']),
      remindedAt: nullableDateTimeField(map, const ['reminded_at']),
    );
  }

  /// Thu hồi: 204, không có thân.
  Future<void> withdraw({
    required String workspaceId,
    required String announcementId,
  }) async {
    await _api.delete<Object>(_one(workspaceId, announcementId));
  }
}

List<Announcement> _items(List<JsonMap> maps) => [
  for (final map in maps) ?announcementFromMap(map),
];

AnnouncementReceipt _receipt(Object? body) {
  final map = jsonMap(envelopeData(body));
  return AnnouncementReceipt(
    myReadAt: nullableDateTimeField(map, const ['my_read_at']),
    myAcknowledgedAt: nullableDateTimeField(map, const ['my_acknowledged_at']),
  );
}

AnnouncementRecipient? _recipientFromMap(JsonMap map) {
  final userId = stringField(map, const ['user_id', 'userId']).trim();
  if (userId.isEmpty) return null;
  return AnnouncementRecipient(
    userId: userId,
    displayName: stringField(map, const ['display_name', 'displayName']),
    avatarUrl: nullableStringField(map, const ['avatar_url', 'avatarUrl']),
    readAt: nullableDateTimeField(map, const ['read_at']),
    acknowledgedAt: nullableDateTimeField(map, const ['acknowledged_at']),
  );
}

/// Đọc một thông báo từ JSON; thiếu `id` thì `null`. Công khai để test.
Announcement? announcementFromMap(JsonMap map) {
  final id = stringField(map, const ['id']).trim();
  if (id.isEmpty) return null;
  final author = jsonMap(map['author']);
  int? count(String key) =>
      field(map, [key]) == null ? null : intField(map, [key]);
  final departments = map['department_ids'];
  return Announcement(
    id: id,
    title: stringField(map, const ['title']),
    body: stringField(map, const ['body']),
    requireAck: boolField(map, const ['require_ack']),
    audience: stringField(map, const ['audience'], fallback: 'all'),
    departmentIds: departments is List
        ? [for (final item in departments) item.toString()]
        : const [],
    author: AnnouncementAuthor(
      userId: stringField(author, const ['user_id']),
      displayName: stringField(author, const ['display_name']),
      avatarUrl: nullableStringField(author, const ['avatar_url']),
    ),
    createdAt: nullableDateTimeField(map, const ['created_at']),
    withdrawnAt: nullableDateTimeField(map, const ['withdrawn_at']),
    myReadAt: nullableDateTimeField(map, const ['my_read_at']),
    myAcknowledgedAt: nullableDateTimeField(map, const ['my_acknowledged_at']),
    isRecipient: boolField(map, const ['is_recipient']),
    canManage: boolField(map, const ['can_manage']),
    recipientCount: count('recipient_count'),
    readCount: count('read_count'),
    acknowledgedCount: count('acknowledged_count'),
  );
}
