import '../domain/entities/chat_message.dart';

// Hàm thuần cho các tính năng tin nhắn kiểu Zalo / Telegram: vạch tin chưa
// đọc, gợi ý nhắc tên, chọn nhiều tin, liên kết đầu tiên trong ô soạn.

// ---------------------------------------------------------------------------
// Vạch "Tin nhắn chưa đọc"
// ---------------------------------------------------------------------------

bool _countsAsUnread(ChatMessage message, String? currentUserId) {
  if (message.isLocalOptimistic || message.isSystem) return false;
  if (message.isMine) return false;
  final me = currentUserId?.trim() ?? '';
  return me.isEmpty || message.senderId != me;
}

/// Tin chưa đọc đầu tiên trong [messages] (xếp cũ → mới): tin đầu tiên SAU tin
/// [lastReadMessageId] không phải của mình. [windowStartsAfterMarker] = danh
/// sách đã tải bằng `after_id = lastReadMessageId` (mốc không nằm trong danh
/// sách, mọi tin đều mới hơn mốc). `null` = không có tin chưa đọc / không biết.
String? firstUnreadMessageId(
  List<ChatMessage> messages, {
  required String? lastReadMessageId,
  required String? currentUserId,
  bool windowStartsAfterMarker = false,
}) {
  final marker = lastReadMessageId?.trim() ?? '';
  if (marker.isEmpty) return null;
  var start = 0;
  if (!windowStartsAfterMarker) {
    final index = messages.indexWhere((message) => message.id == marker);
    if (index < 0) return null;
    start = index + 1;
  }
  for (var i = start; i < messages.length; i++) {
    if (_countsAsUnread(messages[i], currentUserId)) return messages[i].id;
  }
  return null;
}

/// Trang tin mới nhất không chứa mốc đã đọc nhưng còn tin cũ hơn: tin chưa đọc
/// đầu tiên nằm ngoài trang, phải tải bằng `after_id`.
bool unreadStartsBeforePage(
  List<ChatMessage> latestPage, {
  required String? lastReadMessageId,
  required bool hasOlder,
}) {
  final marker = lastReadMessageId?.trim() ?? '';
  if (marker.isEmpty || !hasOlder || latestPage.isEmpty) return false;
  return !latestPage.any((message) => message.id == marker);
}

// ---------------------------------------------------------------------------
// Gợi ý nhắc tên (@)
// ---------------------------------------------------------------------------

/// Đoạn `@...` đang gõ ngay trước con trỏ.
final class MentionToken {
  const MentionToken({
    required this.start,
    required this.end,
    required this.query,
  });

  /// Vị trí ký tự `@`.
  final int start;

  /// Vị trí con trỏ (hết đoạn đang gõ).
  final int end;
  final String query;
}

/// `@` đứng đầu hoặc sau khoảng trắng, theo sau tối đa 32 ký tự không phải
/// khoảng trắng, kết thúc ở con trỏ [cursor]. `null` khi không gõ nhắc tên.
MentionToken? activeMentionToken(String text, int cursor) {
  if (cursor < 0 || cursor > text.length) return null;
  final before = text.substring(0, cursor);
  final match = RegExp(r'(^|\s)@([^\s@]{0,32})$').firstMatch(before);
  if (match == null) return null;
  final prefix = match.group(1) ?? '';
  return MentionToken(
    start: match.start + prefix.length,
    end: cursor,
    query: match.group(2) ?? '',
  );
}

/// Một mục trong ô gợi ý nhắc tên.
final class MentionCandidate {
  const MentionCandidate({
    required this.userId,
    required this.name,
    this.avatarUrl,
    this.gender,
  });

  /// Mục "Nhắc cả nhóm" (chèn `@All`).
  const MentionCandidate.all()
    : userId = '',
      name = 'All',
      avatarUrl = null,
      gender = null;

  final String userId;
  final String name;
  final String? avatarUrl;
  final String? gender;

  bool get isAll => userId.isEmpty;

  /// Chữ chèn vào ô soạn (kèm một khoảng trắng phía sau).
  String get insertText => '@$name ';
}

const _groupMentionWords = [
  'all',
  'everyone',
  'group',
  'nhom',
  'nhóm',
  'cả nhóm',
];

/// Mục gợi ý theo chữ đang gõ: "Nhắc cả nhóm" đứng đầu khi [canMentionAll]
/// (máy chủ trả `can_mention_all`, không có ở chat 1-1), rồi tối đa [limit]
/// thành viên khớp tên (bỏ chính mình, bỏ trùng).
List<MentionCandidate> buildMentionSuggestions({
  required Iterable<MentionCandidate> members,
  required String query,
  required bool canMentionAll,
  String? currentUserId,
  int limit = 6,
}) {
  final normalized = query.trim().toLowerCase();
  final me = currentUserId?.trim() ?? '';
  final result = <MentionCandidate>[];
  if (canMentionAll &&
      _groupMentionWords.any((word) => word.startsWith(normalized))) {
    result.add(const MentionCandidate.all());
  }
  final seen = <String>{};
  var added = 0;
  for (final member in members) {
    if (added >= limit) break;
    final id = member.userId.trim();
    if (id.isEmpty || id == me || !seen.add(id)) continue;
    if (member.name.trim().isEmpty) continue;
    if (normalized.isNotEmpty &&
        !_foldVietnamese(member.name).contains(_foldVietnamese(normalized))) {
      continue;
    }
    result.add(member);
    added++;
  }
  return result;
}

/// Thay đoạn [token] bằng chữ của [candidate]; trả nội dung mới và vị trí con
/// trỏ sau chữ vừa chèn.
({String text, int cursor}) applyMentionCandidate(
  String text,
  MentionToken token,
  MentionCandidate candidate,
) {
  final insert = candidate.insertText;
  final after = text.substring(token.end);
  // Đã có khoảng trắng ngay sau thì không thêm khoảng trắng thứ hai.
  final trimmedInsert = after.startsWith(' ')
      ? insert.substring(0, insert.length - 1)
      : insert;
  final next = text.substring(0, token.start) + trimmedInsert + after;
  final cursor = token.start + insert.length;
  return (text: next, cursor: cursor > next.length ? next.length : cursor);
}

/// Mã người được nhắc bằng `@Tên` trong [body] (tên khớp trọn, không dính chữ
/// phía sau). `@All` không cần: máy chủ tự mở rộng theo quyền người gửi.
List<String> collectMentionedUserIds(
  String body,
  Iterable<MentionCandidate> members,
) {
  if (!body.contains('@')) return const [];
  final lower = body.toLowerCase();
  final ids = <String>[];
  final seen = <String>{};
  // Tên dài trước để "@Lan Anh" không bị bắt thành "@Lan".
  final sorted = members.where((m) => !m.isAll).toList()
    ..sort((a, b) => b.name.length.compareTo(a.name.length));
  for (final member in sorted) {
    final name = member.name.trim().toLowerCase();
    if (name.isEmpty || seen.contains(member.userId)) continue;
    final needle = '@$name';
    var from = 0;
    while (true) {
      final index = lower.indexOf(needle, from);
      if (index < 0) break;
      final before = index == 0 ? ' ' : lower[index - 1];
      final endIndex = index + needle.length;
      final after = endIndex >= lower.length ? ' ' : lower[endIndex];
      if (!_isWordChar(before) && !_isWordChar(after)) {
        seen.add(member.userId);
        ids.add(member.userId);
        break;
      }
      from = index + 1;
    }
  }
  return ids;
}

bool _isWordChar(String char) =>
    RegExp(r'[\p{L}\p{N}_]', unicode: true).hasMatch(char);

String _foldVietnamese(String value) {
  const groups = {
    'a': 'àáạảãâầấậẩẫăằắặẳẵ',
    'e': 'èéẹẻẽêềếệểễ',
    'i': 'ìíịỉĩ',
    'o': 'òóọỏõôồốộổỗơờớợởỡ',
    'u': 'ùúụủũưừứựửữ',
    'y': 'ỳýỵỷỹ',
    'd': 'đ',
  };
  final buffer = StringBuffer();
  for (final rune in value.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    var replacement = char;
    for (final entry in groups.entries) {
      if (entry.value.contains(char)) {
        replacement = entry.key;
        break;
      }
    }
    buffer.write(replacement);
  }
  return buffer.toString();
}

// ---------------------------------------------------------------------------
// Liên kết trong ô soạn
// ---------------------------------------------------------------------------

/// URL http(s) đầu tiên trong [text] (bỏ dấu câu dính cuối), `null` nếu không có.
String? firstHttpUrl(String text) {
  final match = RegExp(
    r'https?://[^\s<>]+',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return null;
  var url = match.group(0)!;
  while (url.isNotEmpty &&
      RegExp(
        r'[.,!?;:)\]}"'
        "'"
        r']$',
      ).hasMatch(url)) {
    url = url.substring(0, url.length - 1);
  }
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return null;
  return url;
}

// ---------------------------------------------------------------------------
// Chọn nhiều tin
// ---------------------------------------------------------------------------

/// Tin chọn được: đã lên máy chủ (không phải tin đang gửi), không phải tin hệ
/// thống, không phải tin bí mật.
bool isSelectableMessage(ChatMessage message) =>
    !message.id.startsWith('local-') && !message.isSystem && !message.isSecret;

/// Thu hồi chỉ bật khi mọi tin chọn là của mình và còn thu hồi được.
bool canRecallSelection(List<ChatMessage> selected) =>
    selected.isNotEmpty &&
    selected.every(
      (message) =>
          message.isMine &&
          !message.isDeleted &&
          !message.isSecret &&
          !message.id.startsWith('local-'),
    );

/// Chuyển tiếp được khi không có tin đã thu hồi / bí mật / sự kiện.
bool canForwardSelection(List<ChatMessage> selected) =>
    selected.isNotEmpty &&
    selected.every(
      (message) =>
          !message.isDeleted && !message.isSecret && message.kind != 'event',
    );

final _attachmentPlaceholder = RegExp(
  r'^(đã gửi(?: \d+)? (?:ảnh|file|tin nhắn thoại)|đã gửi tệp đính kèm|đã gửi file .+)$',
);

/// Chữ sao chép của các tin chọn, theo thứ tự thời gian, mỗi tin một dòng
/// `Tên [HH:mm]: nội dung`. Bỏ tin bí mật / đã thu hồi / chỉ có tệp.
String buildSelectionCopyText(
  List<ChatMessage> selected, {
  required String Function(ChatMessage message) senderName,
}) {
  final sorted = [...selected]
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  final lines = <String>[];
  for (final message in sorted) {
    if (message.isSecret || message.isDeleted) continue;
    final body = message.body.trim();
    if (body.isEmpty) continue;
    if (message.attachments.isNotEmpty || message.kind == 'file') {
      final compact = body.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (_attachmentPlaceholder.hasMatch(compact)) continue;
    }
    final local = message.createdAt.toLocal();
    final time =
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    lines.add('${senderName(message)} [$time]: $body');
  }
  return lines.join('\n');
}

// ---------------------------------------------------------------------------
// Tô nhắc tên trong bong bóng tin
// ---------------------------------------------------------------------------

/// Vị trí các đoạn `@Tên` trong [body] ứng với [names] (tên hiển thị của người
/// được nhắc, có dấu / khoảng trắng đều được) và `@All` / `@everyone` /
/// `@group`. Không phân biệt hoa thường; không dính chữ phía trước / sau. Tên
/// dài được ưu tiên ("@Lan Anh" không bị bắt thành "@Lan"). Xếp theo vị trí.
List<({int start, int end})> mentionNameRanges(
  String body,
  Iterable<String> names,
) {
  if (!body.contains('@')) return const [];
  final candidates = {
    for (final name in names)
      if (name.trim().isNotEmpty) name.trim().toLowerCase(),
    'all',
    'everyone',
    'group',
  }.toList()..sort((a, b) => b.length.compareTo(a.length));
  final lower = body.toLowerCase();
  final ranges = <({int start, int end})>[];
  var index = 0;
  while (index < body.length) {
    final at = lower.indexOf('@', index);
    if (at < 0) break;
    final before = at == 0 ? ' ' : body[at - 1];
    if (_isWordChar(before)) {
      index = at + 1;
      continue;
    }
    ({int start, int end})? found;
    for (final name in candidates) {
      final end = at + 1 + name.length;
      if (end > lower.length) continue;
      if (lower.substring(at + 1, end) != name) continue;
      final after = end >= body.length ? ' ' : body[end];
      if (_isWordChar(after)) continue;
      found = (start: at, end: end);
      break;
    }
    if (found == null) {
      index = at + 1;
    } else {
      ranges.add(found);
      index = found.end;
    }
  }
  return ranges;
}
