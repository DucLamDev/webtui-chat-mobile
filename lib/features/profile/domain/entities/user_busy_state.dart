import '../../../../core/network/api_response.dart';
import '../../../../l10n/app_strings.dart';

/// Ghi chú Bận dài tối đa (ký tự), khớp giới hạn máy chủ.
const maxBusyNoteLength = 80;

/// Số ký tự Unicode (code point) của [text], cách máy chủ đếm ghi chú.
int busyNoteLength(String text) => text.runes.length;

/// Cắt [text] còn tối đa [maxBusyNoteLength] ký tự Unicode (không cắt giữa
/// một ký tự; emoji ghép gồm nhiều ký tự nên có thể bị cắt giữa chuỗi ghép).
String clampBusyNote(String text) {
  if (busyNoteLength(text) <= maxBusyNoteLength) return text;
  return String.fromCharCodes(text.runes.take(maxBusyNoteLength));
}

/// Trạng thái Bận của một người: của mình (`/users/me/status`) hoặc của người
/// khác (trường `busy`, `status_text`, `busy_until` ở hiện diện / thành viên).
/// Chỉ hiển thị, không chặn nhắn tin hay gọi.
final class UserBusyState {
  const UserBusyState({this.busy = false, this.note = '', this.until});

  /// Không bận (thiếu trường cũng là không bận).
  static const idle = UserBusyState();

  final bool busy;
  final String note;

  /// Hết bận lúc này; `null` = tới khi người đó tắt.
  final DateTime? until;

  /// Đọc `data` của `/users/me/status`: `busy`, `note`, `expires_at`.
  factory UserBusyState.fromStatusMap(Map<String, dynamic> map) {
    return UserBusyState._parse(
      map,
      noteKeys: const ['note'],
      untilKeys: const ['expires_at'],
    );
  }

  /// Đọc ba trường thêm ở hiện diện / thành viên: `busy`, `status_text`,
  /// `busy_until`. Thiếu `busy` = không bận.
  factory UserBusyState.fromPresenceMap(Map<String, dynamic> map) {
    return UserBusyState._parse(
      map,
      noteKeys: const ['status_text', 'statusText'],
      untilKeys: const ['busy_until', 'busyUntil'],
    );
  }

  factory UserBusyState._parse(
    Map<String, dynamic> map, {
    required List<String> noteKeys,
    required List<String> untilKeys,
  }) {
    // Chỉ `true` thật sự mới là bận; trường lạ / sai kiểu coi như không bận.
    final raw = map['busy'];
    final busy = raw is bool ? raw : boolField(map, const ['busy']);
    if (!busy) return idle;
    return UserBusyState(
      busy: true,
      note: stringField(map, noteKeys).trim(),
      until: nullableDateTimeField(map, untilKeys),
    );
  }

  /// Còn bận tại [now]: đã qua [until] thì tự coi là hết (không cần gọi lại).
  bool activeAt(DateTime now) => busy && (until == null || until!.isAfter(now));

  /// Dòng mô tả: ghi chú + "tới HH:mm" (khác ngày thì kèm ngày). Rỗng nếu
  /// không có gì để nói.
  String detailText(DateTime now) {
    final parts = <String>[
      if (note.isNotEmpty) note,
      if (until != null) busyUntilLabel(until!, now),
    ];
    return parts.join(' · ');
  }

  /// "Bận", hoặc "Bận · ghi chú · tới HH:mm" (dòng phụ ở Danh bạ, danh sách
  /// thành viên nhóm, đầu phòng chat 1-1).
  String labelText(DateTime now) {
    final detail = detailText(now);
    return detail.isEmpty
        ? tr('Bận', 'Busy')
        : tr('Bận · $detail', 'Busy · $detail');
  }

  @override
  bool operator ==(Object other) =>
      other is UserBusyState &&
      other.busy == busy &&
      other.note == note &&
      other.until == until;

  @override
  int get hashCode => Object.hash(busy, note, until);
}

/// "tới 15:30", hoặc "tới 17/12 09:00" khi không cùng ngày với [now].
String busyUntilLabel(DateTime until, DateTime now) {
  final local = until.toLocal();
  final today = now.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  final time = '${two(local.hour)}:${two(local.minute)}';
  final sameDay =
      local.year == today.year &&
      local.month == today.month &&
      local.day == today.day;
  final text = sameDay ? time : '${two(local.day)}/${two(local.month)} $time';
  return tr('tới $text', 'until $text');
}

/// Các lựa chọn thời hạn ở bảng "Trạng thái".
enum BusyDuration {
  thirtyMinutes,
  oneHour,
  endOfDay,
  untilTurnedOff;

  /// `expires_at` (UTC) gửi máy chủ; `null` = tới khi tắt. [now] là giờ máy.
  DateTime? expiresAt(DateTime now) {
    final local = now.toLocal();
    switch (this) {
      case BusyDuration.thirtyMinutes:
        return local.add(const Duration(minutes: 30)).toUtc();
      case BusyDuration.oneHour:
        return local.add(const Duration(hours: 1)).toUtc();
      case BusyDuration.endOfDay:
        return DateTime(local.year, local.month, local.day, 23, 59, 59).toUtc();
      case BusyDuration.untilTurnedOff:
        return null;
    }
  }
}
