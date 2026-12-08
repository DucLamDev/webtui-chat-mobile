part of 'e2ee_crypto.dart';

// Danh sách máy của một người, do khoá chủ (UMK) của chính người đó ký (đặc tả
// E2EE v1, mục 5.1). Máy chủ không tự thêm được máy vì không có khoá chủ.

/// Mã nền tảng của máy.
const int platformAndroid = 1;
const int platformIos = 2;
const int platformWeb = 3;
const int platformDesktop = 4;

const _maxDevices = 64;
const _deviceEntrySize = e2eeIdSize + e2eeKeySize + e2eeKeySize + 1 + 8; // 89

const _tagDlUserId = 0x03;
const _tagDlUmkPub = 0x04;
const _tagDlSeq = 0x05;
const _tagDlIssuedAt = 0x06;
const _tagDlDevices = 0x07;
const _tagDlBkId = 0x08;
const _tagDlPrevHash = 0x09;

/// Một máy trong danh sách.
final class Device {
  Device({
    required this.id,
    required List<int> dskPub,
    required List<int> dekPub,
    required this.platform,
    required this.addedAt,
  }) : dskPub = Uint8List.fromList(dskPub),
       dekPub = Uint8List.fromList(dekPub);

  final E2eeId id;

  /// Khoá ký Ed25519 của máy.
  final Uint8List dskPub;

  /// Khoá nhận X25519 của máy (HPKE).
  final Uint8List dekPub;
  final int platform;
  final int addedAt;

  @override
  bool operator ==(Object other) =>
      other is Device &&
      other.id == id &&
      _bytesEqual(other.dskPub, dskPub) &&
      _bytesEqual(other.dekPub, dekPub) &&
      other.platform == platform &&
      other.addedAt == addedAt;

  @override
  int get hashCode => Object.hash(id, Object.hashAll(dskPub), platform);
}

/// Danh sách máy đã ký. Các danh sách của một người nối thành chuỗi băm.
final class DeviceList {
  DeviceList({
    required this.userId,
    required List<int> umkPub,
    required this.seq,
    required this.issuedAt,
    required List<Device> devices,
    required this.bkId,
    required List<int> prevHash,
  }) : umkPub = Uint8List.fromList(umkPub),
       devices = List.unmodifiable(devices),
       prevHash = Uint8List.fromList(prevHash);

  final E2eeId userId;
  final Uint8List umkPub;

  /// Danh sách đầu tiên là 1, mỗi danh sách mới tăng đúng 1 (u64).
  final int seq;
  final int issuedAt;

  /// Xếp tăng dần theo mã máy.
  final List<Device> devices;

  /// Mã khoá sao lưu hiện hành.
  final E2eeId bkId;

  /// Băm danh sách ngay trước; toàn 0 khi và chỉ khi seq = 1.
  final Uint8List prevHash;

  Device? find(E2eeId id) {
    for (final d in devices) {
      if (d.id == id) {
        return d;
      }
    }
    return null;
  }

  /// Byte chuẩn của danh sách (máy được xếp theo mã; trùng mã, trùng khoá hay
  /// sai nền tảng là `malformed`).
  Uint8List encode() {
    if (devices.isEmpty || devices.length > _maxDevices) {
      throw _malformed('danh sách cần 1..$_maxDevices máy');
    }
    if (userId.isZero || bkId.isZero || seq == 0) {
      throw _malformed(
        'danh sách thiếu người dùng, mã khoá sao lưu hoặc số thứ tự',
      );
    }
    _checkSigningKeyAs('khoá chủ', umkPub);
    if (prevHash.length != e2eeHashSize ||
        (seq == 1) != _isZeroBytes(prevHash)) {
      throw _malformed(
        'chỉ danh sách đầu tiên (số thứ tự 1) không có băm danh sách trước',
      );
    }
    final sorted = [...devices]..sort((a, b) => a.id.compareTo(b.id));
    final seenKey = <String>{};
    final entries = BytesBuilder(copy: false);
    for (var i = 0; i < sorted.length; i++) {
      final d = sorted[i];
      if (i > 0 && sorted[i - 1].id == d.id) {
        throw _malformed('trùng mã máy');
      }
      if (!_validPlatform(d.platform) || d.id.isZero) {
        throw _malformed('máy sai nền tảng hoặc thiếu mã');
      }
      if (d.dskPub.length != e2eeKeySize || d.dekPub.length != e2eeKeySize) {
        throw _malformed('khoá máy sai độ dài');
      }
      final dsk = _hexEncode(d.dskPub);
      final dek = _hexEncode(d.dekPub);
      if (seenKey.contains(dsk) || seenKey.contains(dek)) {
        throw _malformed('hai máy dùng chung khoá');
      }
      _checkSigningKeyAs('khoá ký của máy', d.dskPub);
      seenKey
        ..add(dsk)
        ..add(dek);
      entries
        ..add(d.id.bytes)
        ..add(d.dskPub)
        ..add(d.dekPub)
        ..addByte(d.platform)
        ..add(_u64be(d.addedAt));
    }
    return encodeTlv([
      ..._versionFields(),
      _idField(_tagDlUserId, userId),
      _bytesField(_tagDlUmkPub, umkPub),
      _u64Field(_tagDlSeq, seq),
      _u64Field(_tagDlIssuedAt, issuedAt),
      TlvField(_tagDlDevices, entries.toBytes()),
      _idField(_tagDlBkId, bkId),
      _bytesField(_tagDlPrevHash, prevHash),
    ]);
  }
}

bool _validPlatform(int p) => p >= platformAndroid && p <= platformDesktop;

void _checkSigningKeyAs(String what, List<int> key) {
  try {
    checkSigningKey(key);
  } on E2eeException catch (e) {
    throw _malformed('$what: ${e.message}');
  }
}

/// SHA-256(bản ghi chuẩn): prev_hash của danh sách kế tiếp. Không băm chữ ký:
/// cùng bản ghi mà khác chữ ký không thành hai "nhánh" (đặc tả E2EE v1, mục 3).
Uint8List deviceListHash(List<int> record) => _sha256Of([record]);

/// Đọc danh sách (chưa kiểm chữ ký). Máy phải xếp tăng dần chặt theo mã.
DeviceList parseDeviceList(List<int> b) {
  final r = _decodeTlv(b, 8192, [
    ..._versionSpecs,
    const _FieldSpec(_tagDlUserId, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagDlUmkPub, required: true, size: e2eeKeySize),
    const _FieldSpec(_tagDlSeq, required: true, size: 8),
    const _FieldSpec(_tagDlIssuedAt, required: true, size: 8),
    const _FieldSpec(
      _tagDlDevices,
      required: true,
      max: _maxDevices * _deviceEntrySize,
    ),
    const _FieldSpec(_tagDlBkId, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagDlPrevHash, required: true, size: e2eeHashSize),
  ]);
  _checkVersion(r);
  final raw = r.raw(_tagDlDevices);
  if (raw.isEmpty || raw.length % _deviceEntrySize != 0) {
    throw _malformed('phần danh sách máy sai độ dài');
  }
  final devices = <Device>[];
  for (var off = 0; off < raw.length; off += _deviceEntrySize) {
    final d = Device(
      id: E2eeId(raw.sublist(off, off + 16)),
      dskPub: raw.sublist(off + 16, off + 48),
      dekPub: raw.sublist(off + 48, off + 80),
      platform: raw[off + 80],
      addedAt: _readU64(raw, off + 81),
    );
    if (devices.isNotEmpty && devices.last.id.compareTo(d.id) >= 0) {
      throw _malformed('máy không xếp tăng dần');
    }
    devices.add(d);
  }
  final l = DeviceList(
    userId: r.id(_tagDlUserId),
    umkPub: r.raw(_tagDlUmkPub),
    seq: r.u64(_tagDlSeq),
    issuedAt: r.u64(_tagDlIssuedAt),
    devices: devices,
    bkId: r.id(_tagDlBkId),
    prevHash: r.raw(_tagDlPrevHash),
  );
  // Mã hoá lại để dùng chung luật của encode và chắc chỉ có một cách mã hoá.
  if (!_bytesEqual(l.encode(), b)) {
    throw _malformed('danh sách máy không ở dạng chuẩn');
  }
  return l;
}

/// Ký danh sách bằng khoá chủ (hạt giống [umkSeed]).
Future<SignedRecord> signDeviceList(List<int> umkSeed, DeviceList l) async {
  final pub = await ed25519PublicKey(umkSeed);
  if (!_bytesEqual(pub, l.umkPub)) {
    throw _mismatch('khoá chủ không khớp danh sách');
  }
  final record = l.encode();
  return SignedRecord(
    record,
    await _signLabeled(umkSeed, _labelSigDeviceList, record),
  );
}

/// Đọc danh sách và kiểm chữ ký bằng khoá chủ ghi trong chính danh sách. Khoá
/// chủ đó có đúng của người dùng không do bên gọi quyết (ghim, mã an toàn).
Future<DeviceList> verifyDeviceList(List<int> record, List<int> sig) async {
  final l = parseDeviceList(record);
  await _verifyLabeled(l.umkPub, _labelSigDeviceList, record, sig);
  return l;
}

/// Kết quả so danh sách mới với danh sách đã tin.
enum DeviceListUpdate {
  /// Nhận được, khoá chủ không đổi.
  accepted,

  /// Nhận được nhưng khoá chủ đã đổi: cảnh báo "mã an toàn đã đổi".
  keyChanged,
}

/// So danh sách mới [next] (đã qua [verifyDeviceList]) với danh sách đã tin
/// [prev] (đặc tả E2EE v1, mục 5.1, `CheckDeviceListUpdate`). Cách từ 2 số thứ
/// tự trở lên: lỗi `mismatch` lý do `deviceListGap` (tải phần ở giữa rồi dùng
/// [checkDeviceListChain]).
DeviceListUpdate checkDeviceListUpdate(
  DeviceList prev,
  List<int> prevRecord,
  DeviceList next,
  List<int> nextRecord,
) {
  if (next.userId != prev.userId) {
    throw _mismatch('danh sách của người khác');
  }
  if (_u64Less(next.seq, prev.seq)) {
    throw _mismatch('danh sách cũ hơn danh sách đã biết');
  }
  if (next.seq == prev.seq) {
    if (!_bytesEqual(prevRecord, nextRecord)) {
      throw _mismatch('hai danh sách khác nhau cùng số thứ tự');
    }
    return DeviceListUpdate.accepted;
  }
  if (_u64Less(prev.seq + 1, next.seq)) {
    throw _mismatch(
      'thiếu các danh sách máy ở giữa',
      E2eeMismatchReason.deviceListGap,
    );
  }
  if (!_bytesEqual(next.prevHash, deviceListHash(prevRecord))) {
    throw _mismatch('danh sách mới không nối tiếp danh sách đã biết');
  }
  if (!_bytesEqual(next.umkPub, prev.umkPub)) {
    return DeviceListUpdate.keyChanged;
  }
  return DeviceListUpdate.accepted;
}

/// Kết quả kiểm chuỗi danh sách: các danh sách đã đọc và khoá chủ có đổi ở
/// bất kỳ bước nào không (kể cả đổi rồi đổi lại).
final class DeviceListChain {
  const DeviceListChain(this.lists, {required this.keyChanged});

  final List<DeviceList> lists;
  final bool keyChanged;
}

/// Kiểm các danh sách mới [chain] (tăng dần) nối tiếp danh sách đã tin
/// [trusted] (`CheckDeviceListChain`).
Future<DeviceListChain> checkDeviceListChain(
  SignedRecord trusted,
  List<SignedRecord> chain,
) async {
  var prev = await verifyDeviceList(trusted.record, trusted.signature);
  if (chain.isEmpty) {
    throw _malformed('chuỗi danh sách rỗng');
  }
  var prevHash = deviceListHash(trusted.record);
  final out = <DeviceList>[];
  var keyChanged = false;
  for (final s in chain) {
    final l = await verifyDeviceList(s.record, s.signature);
    if (l.userId != prev.userId ||
        l.seq != prev.seq + 1 ||
        !_bytesEqual(l.prevHash, prevHash)) {
      throw _mismatch('chuỗi danh sách máy bị đứt');
    }
    if (!_bytesEqual(l.umkPub, prev.umkPub)) {
      keyChanged = true;
    }
    out.add(l);
    prev = l;
    prevHash = deviceListHash(s.record);
  }
  return DeviceListChain(out, keyChanged: keyChanged);
}

/// Kiểm một dãy danh sách liên tiếp của cùng một người, danh sách cuối là danh
/// sách bên gọi đã tin (`VerifyDeviceListChain`): các danh sách cũ (kể cả ký
/// bằng khoá chủ cũ) được xác thực qua chuỗi băm.
Future<List<DeviceList>> verifyDeviceListChain(List<SignedRecord> chain) async {
  if (chain.isEmpty) {
    throw _malformed('chuỗi danh sách rỗng');
  }
  final out = <DeviceList>[];
  for (var i = 0; i < chain.length; i++) {
    final l = await verifyDeviceList(chain[i].record, chain[i].signature);
    if (i > 0) {
      final prev = out[i - 1];
      if (l.userId != prev.userId ||
          l.seq != prev.seq + 1 ||
          !_bytesEqual(l.prevHash, deviceListHash(chain[i - 1].record))) {
        throw _mismatch('chuỗi danh sách máy bị đứt');
      }
    }
    out.add(l);
  }
  return out;
}
