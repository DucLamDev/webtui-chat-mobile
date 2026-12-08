part of 'e2ee_crypto.dart';

// Đợt khoá dùng để GỬI phải còn "mới" (đặc tả E2EE v1, mục 5.2): mọi máy từng
// nhận khoá của đợt vẫn đang hợp lệ. Luật dựa trên danh sách máy và nhật ký
// thành viên, không dựa trên giờ tạo đợt vì giờ đó do chính máy tạo tự ghi.

E2eeException _needDeviceLists() =>
    _mismatch('cần tải thêm danh sách máy', E2eeMismatchReason.needDeviceLists);

E2eeException _deviceListFork() => _mismatch(
  'hai danh sách máy khác nhau cùng số thứ tự',
  E2eeMismatchReason.deviceListFork,
);

E2eeException _epochStale() => _mismatch(
  'đợt khoá đã cũ, phải tạo đợt mới trước khi gửi',
  E2eeMismatchReason.epochStale,
);

/// Các danh sách máy đã kiểm của một người mà máy đang giữ, tăng dần chặt theo
/// seq, phần tử cuối là danh sách mới nhất đã tin; có thể thiếu ở giữa.
/// `hashes[i]` là [deviceListHash] của `lists[i]`.
final class KnownDeviceLists {
  KnownDeviceLists({required this.lists, required this.hashes});

  final List<DeviceList> lists;
  final List<Uint8List> hashes;

  bool get _valid => lists.isNotEmpty && hashes.length == lists.length;

  int _index(int seq) {
    if (!_valid) {
      return -1;
    }
    for (var i = 0; i < lists.length; i++) {
      if (lists[i].seq == seq) {
        return i;
      }
    }
    return -1;
  }

  /// Có đủ mọi danh sách từ số 1 tới danh sách mới nhất.
  bool get _complete {
    for (var i = 0; i < lists.length; i++) {
      if (lists[i].seq != i + 1) {
        return false;
      }
    }
    return _valid;
  }

  DeviceList get _latest => lists.last;

  /// Từ danh sách số [from] tới mới nhất có máy (mã + khoá) nào nay không còn
  /// đúng như vậy, hay khoá chủ đổi ở bất kỳ bước nào. Thiếu danh sách → lỗi.
  bool _staleSince(int from) {
    final latest = _latest;
    final start = _index(from);
    if (start < 0) {
      throw _needDeviceLists();
    }
    for (var i = start; i < lists.length; i++) {
      final l = lists[i];
      if (l.seq != from + (i - start)) {
        throw _needDeviceLists();
      }
      if (!_bytesEqual(l.umkPub, latest.umkPub)) {
        return true;
      }
      for (final d in l.devices) {
        final cur = latest.find(d.id);
        if (cur == null ||
            !_bytesEqual(cur.dskPub, d.dskPub) ||
            !_bytesEqual(cur.dekPub, d.dekPub)) {
          return true;
        }
      }
    }
    return false;
  }
}

/// Tra các danh sách máy đã kiểm của một người; null nếu chưa có.
typedef KnownDeviceListsLookup = KnownDeviceLists? Function(E2eeId userId);

/// Đợt [e] (đã qua [MembershipState.checkEpoch] với cùng [refs]) còn dùng để
/// gửi được không (`CheckEpochSendable`). Lỗi `mismatch` có lý do
/// `needDeviceLists`, `deviceListFork`, `epochStale` để bên gọi xử lý riêng.
void checkEpochSendable(
  Epoch e,
  List<DeviceListRef> refs,
  KnownDeviceListsLookup known,
  MembershipState log,
) {
  final pairs = <(DeviceList, KnownDeviceLists)>[];
  var creatorSeen = false;
  for (final r in refs) {
    final k = known(r.userId);
    if (k == null || !k._valid) {
      throw _needDeviceLists();
    }
    if (k._latest.userId != r.userId) {
      throw _mismatch('danh sách máy của người khác');
    }
    final i = k._index(r.seq);
    if (i < 0) {
      throw _needDeviceLists();
    }
    if (!_bytesEqual(k.hashes[i], r.hash)) {
      throw _deviceListFork();
    }
    final used = k.lists[i];
    if (r.userId == e.creatorUserId) {
      if (used.find(e.creatorDeviceId) == null) {
        throw _mismatch(
          'máy tạo đợt không có trong danh sách máy chính người tạo đã dùng',
        );
      }
      creatorSeen = true;
    }
    pairs.add((used, k));
  }
  if (!creatorSeen) {
    throw _mismatch('đợt không ghi danh sách máy của người tạo');
  }
  if (log.changedSince(e.membershipHead)) {
    throw _epochStale();
  }
  for (final (used, k) in pairs) {
    final latest = k._latest;
    if (latest.userId == e.creatorUserId &&
        latest.find(e.creatorDeviceId) == null) {
      throw _epochStale();
    }
    if (k._staleSince(used.seq)) {
      throw _epochStale();
    }
  }
}

/// Tra khoá ký của máy [deviceId] cho một sự kiện ghi giờ gửi [sentAt]
/// (`SenderDeviceAt`): máy trong danh sách mới nhất → dùng được; máy đã gỡ →
/// chỉ khi [sentAt] trước issued_at của danh sách đã gỡ nó (không thì `mismatch`
/// lý do `deviceRemoved`). Thiếu danh sách → lý do `needDeviceLists`.
Device senderDeviceAt(
  KnownDeviceLists k,
  E2eeId userId,
  E2eeId deviceId,
  int sentAt,
) {
  if (!k._valid) {
    throw _needDeviceLists();
  }
  final latest = k._latest;
  if (latest.userId != userId) {
    throw _mismatch('danh sách máy của người khác');
  }
  final d = latest.find(deviceId);
  if (d != null) {
    return d;
  }
  for (var i = k.lists.length - 2; i >= 0; i--) {
    final old = k.lists[i].find(deviceId);
    if (old == null) {
      continue;
    }
    // Các danh sách sau phải liền nhau: danh sách bị thiếu có thể đã thêm lại máy.
    for (var j = i + 1; j < k.lists.length; j++) {
      if (k.lists[j].seq != k.lists[j - 1].seq + 1) {
        throw _needDeviceLists();
      }
    }
    if (_u64Less(sentAt, k.lists[i + 1].issuedAt)) {
      return old;
    }
    throw _mismatch(
      'máy gửi đã bị gỡ trước giờ gửi',
      E2eeMismatchReason.deviceRemoved,
    );
  }
  if (!k._complete) {
    throw _needDeviceLists();
  }
  throw _mismatch('máy gửi không có trong danh sách máy đã kiểm');
}

/// Máy này có được gửi khoá đợt (bản danh sách máy [refs]) cho máy [deviceId]
/// của người [userId] đang xin khoá không (`CheckKeyRequest`, luồng 9). [log]
/// là nhật ký thành viên mới nhất đã kiểm của kênh của đợt.
void checkKeyRequest(
  List<DeviceListRef> refs,
  KnownDeviceListsLookup known,
  MembershipState log,
  E2eeId userId,
  E2eeId deviceId,
) {
  if (!log.members.contains(userId)) {
    throw _mismatch('người xin khoá không còn là thành viên');
  }
  for (final r in refs) {
    if (r.userId != userId) {
      continue;
    }
    final k = known(userId);
    if (k == null || !k._valid || _u64Less(k._latest.seq, r.seq)) {
      throw _needDeviceLists();
    }
    final latest = k._latest;
    if (latest.userId != userId) {
      throw _mismatch('danh sách máy của người khác');
    }
    final i = k._index(r.seq);
    if (i >= 0 && !_bytesEqual(k.hashes[i], r.hash)) {
      throw _deviceListFork();
    }
    if (latest.find(deviceId) == null) {
      throw _mismatch('máy xin khoá không có trong danh sách mới nhất');
    }
    return;
  }
  throw _mismatch('người xin khoá không nhận khoá đợt này');
}
