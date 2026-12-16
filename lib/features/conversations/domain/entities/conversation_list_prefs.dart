import 'dart:convert';

import 'conversation_summary.dart';

/// Tuỳ chọn danh sách hội thoại lưu trên máy. Ghim và ẩn lưu ở máy chủ (xem
/// [ConversationSummary.pinnedAt] / `hiddenAt`) nên đồng bộ với web; ở đây
/// còn:
///
/// - Chưa đọc: hội thoại không còn tin chưa đọc vẫn hiện chấm / số 1 cho tới
///   khi mở lại (chỉ có trên máy này).
/// - Ghim / ẩn trên máy ([pinned], [hiddenAt]): do bản app trước lưu, chờ đẩy
///   lên máy chủ một lần rồi xoá (xem [withoutLegacyState]); hoặc là nơi lưu
///   chính khi máy chủ chưa có API trạng thái hội thoại (máy chủ cũ).
final class ConversationListPrefs {
  const ConversationListPrefs({
    this.pinned = const {},
    this.unpinned = const {},
    this.markedUnread = const {},
    this.hiddenAt = const {},
  });

  /// Ghim / ẩn trên máy (bản cũ chờ đẩy lên máy chủ, hoặc máy chủ cũ).
  final Set<String> pinned;
  final Set<String> unpinned;
  final Set<String> markedUnread;
  final Map<String, DateTime> hiddenAt;

  static const empty = ConversationListPrefs();

  bool get isEmpty =>
      pinned.isEmpty &&
      unpinned.isEmpty &&
      markedUnread.isEmpty &&
      hiddenAt.isEmpty;

  /// Còn ghim / ẩn cũ trên máy chưa đẩy lên máy chủ.
  bool get hasLegacyState => pinned.isNotEmpty || hiddenAt.isNotEmpty;

  /// Ghim theo máy chủ hoặc ghim trên máy.
  bool isPinned(ConversationSummary item) =>
      item.favorite || pinned.contains(item.channelId);

  bool isMarkedUnread(ConversationSummary item) =>
      markedUnread.contains(item.channelId);

  /// Mốc hoạt động dùng để so với mốc ẩn: tin cuối, không có thì `updatedAt`.
  static DateTime activityOf(ConversationSummary item) =>
      item.lastMessageAt ?? item.updatedAt;

  /// Đang ẩn: có mốc ẩn (của máy chủ, hoặc trên máy) và chưa có tin nào mới
  /// hơn mốc đó; có tin mới thì tự hiện lại. Giống web, chỉ xét mốc ẩn: "xoá
  /// phía tôi" đã đặt luôn mốc ẩn, còn bỏ ẩn thì hiện lại dù đã xoá phía mình.
  bool isHidden(ConversationSummary item) {
    final activity = activityOf(item);
    final hidden = item.hiddenAt;
    if (hidden != null && !activity.isAfter(hidden)) return true;
    final local = hiddenAt[item.channelId];
    return local != null && !activity.isAfter(local);
  }

  /// Bản hội thoại sau khi áp ghim trên máy và đánh dấu chưa đọc.
  ConversationSummary apply(ConversationSummary item) {
    if (markedUnread.isEmpty && pinned.isEmpty) return item;
    final favorite = isPinned(item);
    final unread = isMarkedUnread(item) && item.unreadCount == 0
        ? 1
        : item.unreadCount;
    if (favorite == item.favorite && unread == item.unreadCount) return item;
    return item.copyWith(favorite: favorite, unreadCount: unread);
  }

  /// Ghim / bỏ ghim trên máy (máy chủ cũ chưa lưu được ghim).
  ConversationListPrefs withPinned(String channelId, bool value) {
    final next = {...pinned};
    value ? next.add(channelId) : next.remove(channelId);
    return _copy(pinned: next);
  }

  /// Ẩn trên máy tại mốc [at] hoặc bỏ ẩn khi [at] là `null` (máy chủ cũ).
  ConversationListPrefs withHidden(String channelId, DateTime? at) {
    final next = {...hiddenAt};
    if (at == null) {
      next.remove(channelId);
    } else {
      next[channelId] = at;
    }
    return _copy(hiddenAt: next);
  }

  /// Xoá ghim / ẩn cũ sau khi đã đẩy lên máy chủ; giữ đánh dấu chưa đọc.
  ConversationListPrefs withoutLegacyState() =>
      ConversationListPrefs(markedUnread: markedUnread);

  ConversationListPrefs withMarkedUnread(String channelId, bool value) {
    final next = {...markedUnread};
    value ? next.add(channelId) : next.remove(channelId);
    return _copy(markedUnread: next);
  }

  ConversationListPrefs _copy({
    Set<String>? pinned,
    Set<String>? unpinned,
    Set<String>? markedUnread,
    Map<String, DateTime>? hiddenAt,
  }) {
    return ConversationListPrefs(
      pinned: pinned ?? this.pinned,
      unpinned: unpinned ?? this.unpinned,
      markedUnread: markedUnread ?? this.markedUnread,
      hiddenAt: hiddenAt ?? this.hiddenAt,
    );
  }

  String encode() => jsonEncode({
    'v': 1,
    'pinned': pinned.toList(),
    'unpinned': unpinned.toList(),
    'unread': markedUnread.toList(),
    'hidden': {
      for (final entry in hiddenAt.entries)
        entry.key: entry.value.toUtc().toIso8601String(),
    },
  });

  /// Đọc chuỗi đã lưu; hỏng / lạ thì trả rỗng (không làm hỏng danh sách).
  static ConversationListPrefs decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return empty;
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return empty;
      Set<String> ids(Object? value) => {
        if (value is List)
          for (final item in value)
            if (item is String && item.trim().isNotEmpty) item.trim(),
      };
      final hidden = <String, DateTime>{};
      final rawHidden = map['hidden'];
      if (rawHidden is Map) {
        for (final entry in rawHidden.entries) {
          final key = entry.key;
          final at = entry.value is String
              ? DateTime.tryParse(entry.value as String)
              : null;
          if (key is String && key.trim().isNotEmpty && at != null) {
            hidden[key.trim()] = at;
          }
        }
      }
      return ConversationListPrefs(
        pinned: ids(map['pinned']),
        unpinned: ids(map['unpinned']),
        markedUnread: ids(map['unread']),
        hiddenAt: hidden,
      );
    } on FormatException {
      return empty;
    }
  }
}
