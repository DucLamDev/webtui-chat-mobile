/// Cuộc gọi 1-1 hay gọi nhóm.
enum CallHistoryKind { direct, group }

enum CallHistoryMode { audio, video }

enum CallHistoryDirection { outgoing, incoming }

/// Kết quả cuộc gọi theo máy chủ. `unknown` = giá trị app chưa biết (máy chủ
/// mới thêm), hiện như một dòng cuộc gọi bình thường.
enum CallHistoryResult {
  answered,
  missed,
  declined,
  cancelled,
  noAnswer,
  failed,
  ongoing,
  unknown,
}

enum CallHistoryFilter {
  all,
  missed;

  /// Giá trị `filter` gửi lên máy chủ.
  String get apiValue => name;
}

/// Người ở đầu kia (1-1) hoặc người bắt đầu (gọi nhóm đến).
final class CallHistoryPeer {
  const CallHistoryPeer({
    required this.userId,
    required this.displayName,
    this.avatarUrl,
    this.deleted = false,
  });

  final String userId;
  final String displayName;
  final String? avatarUrl;

  /// Tài khoản người kia đã xoá (`peer.deleted`; máy chủ cũ không có = `false`).
  final bool deleted;
}

/// Một dòng trong danh sách cuộc gọi.
final class CallHistoryItem {
  const CallHistoryItem({
    required this.id,
    required this.kind,
    required this.mode,
    required this.direction,
    required this.result,
    required this.channelId,
    required this.title,
    this.createdAt,
    this.durationSeconds = 0,
    this.avatarUrl,
    this.peer,
  });

  final String id;
  final CallHistoryKind kind;
  final CallHistoryMode mode;
  final CallHistoryDirection direction;
  final CallHistoryResult result;

  /// Đoạn chat của cuộc gọi; rỗng thì dòng không mở được.
  final String channelId;

  /// Tên người kia (1-1) hoặc tên nhóm.
  final String title;
  final DateTime? createdAt;
  final int durationSeconds;
  final String? avatarUrl;
  final CallHistoryPeer? peer;

  bool get isVideo => mode == CallHistoryMode.video;

  /// Cuộc gọi ĐẾN mà mình không nghe (hiện đỏ).
  bool get isMissedIncoming =>
      direction == CallHistoryDirection.incoming &&
      result == CallHistoryResult.missed;

  /// Chỉ gọi lại được cuộc gọi 1-1 (gọi nhóm mở đoạn chat nhóm), và người
  /// kia còn tài khoản.
  bool get canCallBack =>
      kind == CallHistoryKind.direct &&
      channelId.isNotEmpty &&
      (peer?.userId.isNotEmpty ?? false) &&
      !(peer?.deleted ?? false);

  /// Đọc một phần tử `calls`; thiếu `id` thì bỏ (`null`). Trường thiếu / sai
  /// kiểu dùng giá trị an toàn để máy chủ thêm / bớt trường không làm hỏng
  /// cả danh sách.
  static CallHistoryItem? fromJson(Map<String, dynamic> json) {
    final id = _text(json['id']);
    if (id.isEmpty) return null;
    final peerMap = json['peer'];
    CallHistoryPeer? peer;
    if (peerMap is Map) {
      final userId = _text(peerMap['user_id']);
      if (userId.isNotEmpty) {
        peer = CallHistoryPeer(
          userId: userId,
          displayName: _text(peerMap['display_name']).isNotEmpty
              ? _text(peerMap['display_name'])
              : _text(peerMap['username']),
          avatarUrl: _nullableText(peerMap['avatar_url']),
          deleted: peerMap['deleted'] == true,
        );
      }
    }
    final title = _text(json['title']);
    final kind = _text(json['kind']) == 'group'
        ? CallHistoryKind.group
        : CallHistoryKind.direct;
    return CallHistoryItem(
      id: id,
      kind: kind,
      mode: _text(json['mode']) == 'video'
          ? CallHistoryMode.video
          : CallHistoryMode.audio,
      direction: _text(json['direction']) == 'incoming'
          ? CallHistoryDirection.incoming
          : CallHistoryDirection.outgoing,
      result: switch (_text(json['result'])) {
        'answered' => CallHistoryResult.answered,
        'missed' => CallHistoryResult.missed,
        'declined' => CallHistoryResult.declined,
        'cancelled' => CallHistoryResult.cancelled,
        'no_answer' => CallHistoryResult.noAnswer,
        'failed' => CallHistoryResult.failed,
        'ongoing' => CallHistoryResult.ongoing,
        _ => CallHistoryResult.unknown,
      },
      channelId: _text(json['channel_id']),
      title: title.isNotEmpty ? title : (peer?.displayName ?? ''),
      createdAt: DateTime.tryParse(_text(json['created_at']))?.toUtc(),
      durationSeconds: _seconds(json['duration_seconds']),
      // Ảnh người kia chỉ thay cho ảnh của cuộc gọi 1-1; gọi nhóm không có ảnh
      // nhóm thì dùng ảnh mặc định nhóm (peer lúc đó là người bắt đầu gọi).
      avatarUrl:
          _nullableText(json['avatar_url']) ??
          (kind == CallHistoryKind.direct ? peer?.avatarUrl : null),
      peer: peer,
    );
  }
}

/// Một trang kết quả; [nextCursor] `null` = hết.
final class CallHistoryPage {
  const CallHistoryPage({required this.calls, this.nextCursor});

  final List<CallHistoryItem> calls;
  final String? nextCursor;

  factory CallHistoryPage.fromJson(Map<String, dynamic> json) {
    final raw = json['calls'];
    final calls = <CallHistoryItem>[
      if (raw is List)
        for (final entry in raw)
          if (entry is Map)
            ?CallHistoryItem.fromJson({
              for (final e in entry.entries) e.key.toString(): e.value,
            }),
    ];
    final cursor = _nullableText(json['next_cursor']);
    return CallHistoryPage(calls: calls, nextCursor: cursor);
  }
}

String _text(Object? value) => value is String ? value.trim() : '';

String? _nullableText(Object? value) {
  final text = _text(value);
  return text.isEmpty ? null : text;
}

int _seconds(Object? value) {
  if (value is num && value.isFinite) {
    return value < 0 ? 0 : value.toInt();
  }
  return 0;
}
