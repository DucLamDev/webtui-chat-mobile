// Lọc chữ nhạy cảm trên máy trước khi báo lỗi được ghi ra tệp: token, khoá bí
// mật, email, số điện thoại, địa chỉ IP, tham số truy vấn của URL, đường dẫn
// thư mục người dùng, tên tệp, chữ trong nháy kép (thường là nội dung người
// dùng nhập) và đoạn nguồn của FormatException. Báo cáo chỉ cần loại lỗi và vị
// trí trong mã, không cần dữ liệu của người dùng. Máy chủ lọc lại một lần nữa
// theo cùng các luật.

final _jwt = RegExp(
  r'eyJ[A-Za-z0-9_\-]{5,}\.[A-Za-z0-9_\-]{5,}\.?[A-Za-z0-9_\-]*',
);
final _bearer = RegExp(
  r'\bbearer\s+[A-Za-z0-9._~+/=\-]+',
  caseSensitive: false,
);
// `token=...`, `password: ...`, `"api_key": "..."`.
final _secret = RegExp(
  r'''\b(password|passwd|pwd|secret|client[_-]?secret|api[_-]?key|apikey|access[_-]?token|refresh[_-]?token|id[_-]?token|token|authorization)(\s*["']?\s*[:=]\s*)((?:bearer\s+)?(?:"[^"]*"|'[^']*'|[^\s,;&]+))''',
  caseSensitive: false,
);
// Giữ phần đường dẫn của URL, bỏ `?query` và `#fragment` (hay chứa token).
final _urlTail = RegExp(
  r'''([a-zA-Z][a-zA-Z0-9+.\-]*://[^\s?#"'<>)\]]+)[?#][^\s"'<>)\]]*''',
);
// Đường dẫn tương đối (tên màn / route) cũng có thể mang tham số.
final _relativeQuery = RegExp(r'''\?[A-Za-z0-9_.%\-]+=[^\s"'<>)\]]*''');
final _email = RegExp(
  r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}',
);
// Số quốc tế bắt đầu bằng + / 00; số trong nước bắt đầu bằng 0 (di động 10
// số liền hoặc có dấu cách / chấm / gạch, số bàn có mã vùng).
final _phoneIntl = RegExp(r'(?:\+|\b00)\d(?:[\s.\-]?\d){7,13}');
final _phoneLocal = RegExp(r'\b0\d{1,3}[\s.\-]?\d{3,4}[\s.\-]?\d{3,4}\b');
final _ipv4 = RegExp(
  r'\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b',
);
final _ipv6Full = RegExp(r'\b(?:[0-9a-fA-F]{1,4}:){7}[0-9a-fA-F]{1,4}\b');
final _ipv6Short = RegExp(
  r'\b(?:[0-9a-fA-F]{1,4}:){1,6}:(?:[0-9a-fA-F]{1,4}\b)?',
);
final _homePath = RegExp(
  r'''(/home/|/Users/|[A-Z]:[\\/]+Users[\\/]+)[^/\\\s:"')]+''',
  caseSensitive: false,
);
// Khoá có tiền tố quen thuộc và chuỗi chữ-số dài ≥ 32 ký tự (khoá / băm).
final _keyPrefix = RegExp(
  r'\b(?:sk|pk|rk|ghp|gho|ghs|glpat|xox[abprs]|AKIA|AIza)[\-_A-Za-z0-9]{16,}',
);
final _longKey = RegExp(r'[A-Za-z0-9_\-]{32,}');
final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);
// Tên tệp trong đường dẫn tuyệt đối (khác `.dart`): có thể là tên tệp người dùng.
final _filePath = RegExp(
  r'''((?:file://)?/(?:[^\s/'":]+/)+)([^\s/'":]+\.[A-Za-z0-9]{1,8})(?![\w/])''',
);
// FormatException.toString() in kèm đoạn nguồn (JSON / tin nhắn) ở dòng sau,
// có thể thêm một dòng dấu `^`: chỉ giữ dòng thông điệp.
final _formatSource = RegExp(r'(FormatException[^\n]*)\n[^\n]*(?:\n[ \t]*\^)?');
// Chữ trong nháy kép (kể cả nháy cong): thường là nội dung người dùng nhập.
// Nháy đơn không xử lý vì thông điệp lỗi của Dart dùng nó cho tên kiểu
// (`type 'Null' is not a subtype of type 'String'`).
final _doubleQuoted = RegExp(r'"[^"\n]+"|“[^”\n]+”');

/// Che mọi thứ nhạy cảm trong [input]. Thứ tự giống bộ lọc của máy chủ: token,
/// URL, khoá bí mật trước, rồi email / số điện thoại / IP / đường dẫn / khoá dài.
String sanitizeErrorText(String input) {
  var text = input.replaceAll('\u0000', '');
  if (text.isEmpty) return text;
  text = text.replaceAllMapped(_formatSource, (match) => match.group(1)!);
  text = text.replaceAll(_jwt, '[jwt]');
  text = text.replaceAllMapped(
    _urlTail,
    (match) => '${match.group(1)}?[query]',
  );
  text = text.replaceAll(_relativeQuery, '?[query]');
  text = text.replaceAllMapped(
    _secret,
    (match) => '${match.group(1)}${match.group(2)}[redacted]',
  );
  text = text.replaceAll(_bearer, 'Bearer [token]');
  text = text.replaceAll(_email, '[email]');
  text = text.replaceAll(_phoneIntl, '[phone]');
  text = text.replaceAll(_phoneLocal, '[phone]');
  text = text.replaceAll(_ipv4, '[ip]');
  text = text.replaceAll(_ipv6Full, '[ip]');
  text = text.replaceAll(_ipv6Short, '[ip]');
  text = text.replaceAllMapped(_homePath, (match) => '${match.group(1)}[user]');
  text = text.replaceAll(_keyPrefix, '[key]');
  text = text.replaceAllMapped(_longKey, (match) {
    final value = match.group(0)!;
    if (_uuid.hasMatch(value) || !_looksLikeKey(value)) return value;
    return '[key]';
  });
  text = text.replaceAllMapped(_filePath, (match) {
    final name = match.group(2)!;
    if (name.endsWith('.dart')) return match.group(0)!;
    return '${match.group(1)}[file]';
  });
  text = text.replaceAll(_doubleQuoted, '"…"');
  return text;
}

/// Khoá thật gần như luôn trộn chữ và số; tên lớp / hàm dài chỉ gồm chữ thì
/// giữ lại cho stack dễ đọc.
bool _looksLikeKey(String value) {
  var hasDigit = false;
  var hasLetter = false;
  for (final unit in value.codeUnits) {
    if (unit >= 0x30 && unit <= 0x39) {
      hasDigit = true;
    } else if ((unit >= 0x41 && unit <= 0x5a) ||
        (unit >= 0x61 && unit <= 0x7a)) {
      hasLetter = true;
    }
  }
  return hasDigit && hasLetter;
}

/// Thông điệp của một lỗi để báo cáo. FormatException chỉ lấy thông điệp và
/// vị trí, bỏ đoạn nguồn (thường là JSON / nội dung tin nhắn).
String describeClientError(Object error) {
  if (error is FormatException) {
    final message = error.message.trim();
    final offset = error.offset;
    final buffer = StringBuffer('FormatException');
    if (message.isNotEmpty) buffer.write(': $message');
    if (offset != null) buffer.write(' (at offset $offset)');
    return buffer.toString();
  }
  try {
    return error.toString();
  } on Object {
    return error.runtimeType.toString();
  }
}

final _fpUuid = RegExp(
  r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
);
final _fpHex = RegExp(r'\b0x[0-9a-fA-F]+\b|\b[0-9a-fA-F]{12,}\b');
final _fpDigit = RegExp(r'\d+');
final _fpSpace = RegExp(r'\s+');

/// Bỏ UUID, mã hex dài, số (giống cách máy chủ gộp nhóm) để cùng một lỗi có
/// số khác nhau (chỉ số, kích thước, thời gian) vẫn là một.
String normalizeErrorLine(String line) {
  var text = line.replaceAll(_fpUuid, '<id>');
  text = text.replaceAll(_fpHex, '<id>');
  text = text.replaceAll(_fpDigit, '#');
  return text.replaceAll(_fpSpace, ' ').trim();
}

/// Cắt [value] còn tối đa [max] ký tự (đếm theo điểm mã, không cắt giữa ký tự).
String truncateErrorText(String value, int max) {
  final runes = value.runes;
  if (runes.length <= max) return value;
  return String.fromCharCodes(runes.take(max));
}
