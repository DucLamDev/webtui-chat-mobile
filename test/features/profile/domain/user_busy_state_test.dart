import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/profile/domain/entities/user_busy_state.dart';

void main() {
  final now = DateTime(2026, 12, 16, 10, 0);

  test('đọc /users/me/status: bận, ghi chú, hạn; trường lạ bị bỏ', () {
    final state = UserBusyState.fromStatusMap({
      'busy': true,
      'status': 'busy',
      'note': ' Đang họp ',
      'expires_at': '2026-12-16T09:00:00Z',
      'updated_at': '2026-12-16T03:00:00Z',
      'la': 1,
    });
    expect(state.busy, isTrue);
    expect(state.note, 'Đang họp');
    expect(state.until, DateTime.utc(2026, 12, 16, 9));
    expect(
      UserBusyState.fromStatusMap({'busy': false, 'note': ''}).busy,
      isFalse,
    );
    expect(UserBusyState.fromStatusMap(const {}), UserBusyState.idle);
  });

  test('đọc ba trường hiện diện; thiếu trường = không bận', () {
    final state = UserBusyState.fromPresenceMap({
      'busy': true,
      'status_text': 'Họp',
      'busy_until': '2099-01-01T00:00:00Z',
    });
    expect(state.note, 'Họp');
    expect(state.activeAt(now), isTrue);
    expect(UserBusyState.fromPresenceMap({'status_text': 'x'}).busy, isFalse);
    expect(UserBusyState.fromPresenceMap({'busy': 'abc'}).busy, isFalse);
  });

  test('hết hạn: qua busy_until thì không còn bận; không hạn thì bận mãi', () {
    final until = DateTime(2026, 12, 16, 10, 30);
    final state = UserBusyState(busy: true, until: until);
    expect(state.activeAt(now), isTrue);
    expect(state.activeAt(until), isFalse);
    expect(state.activeAt(until.add(const Duration(minutes: 1))), isFalse);
    expect(const UserBusyState(busy: true).activeAt(now), isTrue);
  });

  test('dòng mô tả: ghi chú + tới HH:mm (khác ngày kèm ngày)', () {
    final same = UserBusyState(
      busy: true,
      note: 'Họp',
      until: DateTime(2026, 12, 16, 15, 5),
    );
    expect(same.detailText(now), 'Họp · tới 15:05');
    final other = UserBusyState(
      busy: true,
      until: DateTime(2026, 12, 17, 9, 0),
    );
    expect(other.detailText(now), 'tới 17/12 09:00');
    expect(const UserBusyState(busy: true).detailText(now), '');
  });

  test('expires_at theo từng lựa chọn (giờ cố định)', () {
    expect(
      BusyDuration.thirtyMinutes.expiresAt(now),
      DateTime(2026, 12, 16, 10, 30).toUtc(),
    );
    expect(
      BusyDuration.oneHour.expiresAt(now),
      DateTime(2026, 12, 16, 11, 0).toUtc(),
    );
    expect(
      BusyDuration.endOfDay.expiresAt(now),
      DateTime(2026, 12, 16, 23, 59, 59).toUtc(),
    );
    expect(BusyDuration.untilTurnedOff.expiresAt(now), isNull);
  });
}
