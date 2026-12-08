part of 'e2ee_core.dart';

// Ghép máy bằng QR (đặc tả E2EE v1, mục 5.10). Máy mới gửi bộ khoá công khai
// lên máy chủ rồi hiện QR (địa chỉ máy chủ, mã phiên, PSK 32 byte, băm bộ
// khoá). Máy cũ quét QR, kiểm băm bộ khoá lấy từ máy chủ, ký danh sách máy mới
// rồi gửi khoá về bằng HPKE psk: chỉ máy đã quét QR mới tạo được câu trả lời.

const _tagQrOrigin = 0x03;
const _tagQrSession = 0x04;
const _tagQrPsk = 0x05;
const _tagQrBundleHash = 0x06;

const _tagLdUser = 0x03;
const _tagLdDevice = 0x04;
const _tagLdDsk = 0x05;
const _tagLdDek = 0x06;
const _tagLdPlatform = 0x07;
const _tagLdCreatedAt = 0x08;
const _tagLdName = 0x09;

const _tagLrUser = 0x03;
const _tagLrSession = 0x04;
const _tagLrBundleHash = 0x05;
const _tagLrSenderDevice = 0x06;
const _tagLrCreatedAt = 0x07;

const _tagLsUmkPub = 0x01;
const _tagLsUmkSeed = 0x02;
const _tagLsBk = 0x03;
const _tagLsBkId = 0x04;
const _tagLsDeviceList = 0x05;
const _tagLsDeviceListSig = 0x06;

const _maxOriginLength = 255;
const _maxDeviceNameLength = 64;

/// base64url không đệm, đọc chặt như Go (`RawURLEncoding.Strict`): ký tự lạ,
/// dấu đệm hay bit thừa khác 0 đều là lỗi.
String _base64UrlRaw(List<int> b) => base64Url.encode(b).replaceAll('=', '');

/// CHẶT HƠN Go có chủ ý: bộ giải mã của Go bỏ qua `\r` / `\n` xen trong chuỗi,
/// ở đây từ chối (QR ghép máy / mã an toàn không bao giờ có xuống dòng; nhận
/// thêm chỉ mở rộng bề mặt đọc). Giữ nguyên, không nới cho giống Go.
Uint8List? _base64UrlRawDecodeStrict(String s) {
  if (!RegExp(r'^[A-Za-z0-9_-]*$').hasMatch(s) || s.length % 4 == 1) {
    return null;
  }
  try {
    final out = base64Url.decode(s.padRight((s.length + 3) ~/ 4 * 4, '='));
    if (_base64UrlRaw(out) != s) {
      return null;
    }
    return out;
  } on FormatException {
    return null;
  }
}

String? _utf8Strict(List<int> b) {
  try {
    return utf8.decode(b);
  } on FormatException {
    return null;
  }
}

/// Nội dung QR ghép máy.
final class LinkQr {
  LinkQr({
    required this.origin,
    required this.sessionId,
    required List<int> psk,
    required List<int> bundleHash,
  }) : psk = Uint8List.fromList(psk),
       bundleHash = Uint8List.fromList(bundleHash);

  /// Máy cũ chỉ nhận QR của đúng máy chủ mình đang dùng.
  final String origin;
  final E2eeId sessionId;
  final Uint8List psk;
  final Uint8List bundleHash;

  /// psk và băm bộ khoá đúng 32 byte. HPKE chế độ psk chỉ đòi psk tối thiểu
  /// 32 byte nên phải tự chặn ở mọi chỗ dùng QR, như kiểu [32]byte của bản Go.
  void _checkKeySizes() {
    if (psk.length != 32 || bundleHash.length != 32) {
      throw _malformed('QR sai độ dài khoá');
    }
  }

  /// "chathub-link:" + base64url (không đệm) của bản ghi.
  String encode() {
    final originBytes = utf8.encode(origin);
    if (origin.isEmpty ||
        originBytes.length > _maxOriginLength ||
        sessionId.isZero) {
      throw _malformed('QR thiếu địa chỉ hoặc mã phiên');
    }
    _checkKeySizes();
    final b = encodeTlv([
      ..._versionFields(),
      _bytesField(_tagQrOrigin, originBytes),
      _idField(_tagQrSession, sessionId),
      _bytesField(_tagQrPsk, psk),
      _bytesField(_tagQrBundleHash, bundleHash),
    ]);
    return '$_labelLinkQrPrefix${_base64UrlRaw(b)}';
  }
}

/// Đọc chuỗi QR ghép máy.
LinkQr parseLinkQr(String s) {
  if (!s.startsWith(_labelLinkQrPrefix)) {
    throw _malformed('không phải QR ghép máy');
  }
  final b = _base64UrlRawDecodeStrict(s.substring(_labelLinkQrPrefix.length));
  if (b == null) {
    throw _malformed('QR hỏng');
  }
  final r = _decodeTlv(b, 512, [
    ..._versionSpecs,
    const _FieldSpec(_tagQrOrigin, required: true, max: _maxOriginLength),
    const _FieldSpec(_tagQrSession, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagQrPsk, required: true, size: e2eeKeySize),
    const _FieldSpec(_tagQrBundleHash, required: true, size: e2eeHashSize),
  ]);
  _checkVersion(r);
  final origin = _utf8Strict(r.raw(_tagQrOrigin));
  final session = r.id(_tagQrSession);
  if (origin == null || origin.isEmpty || session.isZero) {
    throw _malformed('QR thiếu địa chỉ hoặc mã phiên');
  }
  return LinkQr(
    origin: origin,
    sessionId: session,
    psk: r.raw(_tagQrPsk),
    bundleHash: r.raw(_tagQrBundleHash),
  );
}

/// Bộ khoá công khai máy mới gửi lên máy chủ khi xin ghép.
final class LinkDevice {
  LinkDevice({
    required this.userId,
    required this.deviceId,
    required List<int> dskPub,
    required List<int> dekPub,
    required this.platform,
    required this.createdAt,
    required this.name,
  }) : dskPub = Uint8List.fromList(dskPub),
       dekPub = Uint8List.fromList(dekPub);

  final E2eeId userId;
  final E2eeId deviceId;
  final Uint8List dskPub;
  final Uint8List dekPub;
  final int platform;
  final int createdAt;

  /// Tên máy hiện ở máy cũ, tối đa 64 byte UTF-8, không ký tự điều khiển.
  final String name;

  /// Byte chuẩn của bộ khoá máy mới.
  Uint8List encode() {
    if (userId.isZero ||
        deviceId.isZero ||
        !_validPlatform(platform) ||
        !_validDeviceName(name) ||
        dskPub.length != 32 ||
        dekPub.length != 32 ||
        _bytesEqual(dskPub, dekPub)) {
      throw _malformed('bộ khoá máy mới sai');
    }
    _checkSigningKeyAs('khoá ký của máy mới', dskPub);
    return encodeTlv([
      ..._versionFields(),
      _idField(_tagLdUser, userId),
      _idField(_tagLdDevice, deviceId),
      _bytesField(_tagLdDsk, dskPub),
      _bytesField(_tagLdDek, dekPub),
      _u8Field(_tagLdPlatform, platform),
      _u64Field(_tagLdCreatedAt, createdAt),
      _bytesField(_tagLdName, utf8.encode(name)),
    ]);
  }

  @override
  bool operator ==(Object other) =>
      other is LinkDevice &&
      other.userId == userId &&
      other.deviceId == deviceId &&
      _bytesEqual(other.dskPub, dskPub) &&
      _bytesEqual(other.dekPub, dekPub) &&
      other.platform == platform &&
      other.createdAt == createdAt &&
      other.name == name;

  @override
  int get hashCode => Object.hash(userId, deviceId, name);
}

/// Ký tự điều khiển theo Unicode (Cc): C0, DEL, C1.
bool _validDeviceName(String s) {
  if (utf8.encode(s).length > _maxDeviceNameLength) {
    return false;
  }
  for (final r in s.runes) {
    if (r < 0x20 || (r >= 0x7f && r <= 0x9f)) {
      return false;
    }
  }
  return true;
}

/// Đọc bộ khoá máy mới.
LinkDevice parseLinkDevice(List<int> b) {
  final r = _decodeTlv(b, 512, [
    ..._versionSpecs,
    const _FieldSpec(_tagLdUser, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagLdDevice, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagLdDsk, required: true, size: e2eeKeySize),
    const _FieldSpec(_tagLdDek, required: true, size: e2eeKeySize),
    const _FieldSpec(_tagLdPlatform, required: true, size: 1),
    const _FieldSpec(_tagLdCreatedAt, required: true, size: 8),
    const _FieldSpec(_tagLdName, required: true, max: _maxDeviceNameLength),
  ]);
  _checkVersion(r);
  final name = _utf8Strict(r.raw(_tagLdName));
  if (name == null) {
    throw _malformed('bộ khoá máy mới sai');
  }
  final d = LinkDevice(
    userId: r.id(_tagLdUser),
    deviceId: r.id(_tagLdDevice),
    dskPub: r.raw(_tagLdDsk),
    dekPub: r.raw(_tagLdDek),
    platform: r.u8(_tagLdPlatform),
    createdAt: r.u64(_tagLdCreatedAt),
    name: name,
  );
  d.encode();
  return d;
}

/// SHA-256(byte chuẩn của bộ khoá máy mới): giá trị ghi trong QR.
Uint8List linkBundleHash(List<int> deviceRecord) => _sha256Of([deviceRecord]);

/// Phần đầu (AAD) câu trả lời của máy cũ.
final class LinkResponseHeader {
  LinkResponseHeader({
    required this.userId,
    required this.sessionId,
    required List<int> bundleHash,
    required this.senderDeviceId,
    required this.createdAt,
  }) : bundleHash = Uint8List.fromList(bundleHash);

  final E2eeId userId;
  final E2eeId sessionId;
  final Uint8List bundleHash;
  final E2eeId senderDeviceId;
  final int createdAt;

  Uint8List _encode() => encodeTlv([
    ..._versionFields(),
    _idField(_tagLrUser, userId),
    _idField(_tagLrSession, sessionId),
    _bytesField(_tagLrBundleHash, bundleHash),
    _idField(_tagLrSenderDevice, senderDeviceId),
    _u64Field(_tagLrCreatedAt, createdAt),
  ]);
}

LinkResponseHeader _parseLinkResponseHeader(List<int> b) {
  final r = _decodeTlv(b, 256, [
    ..._versionSpecs,
    const _FieldSpec(_tagLrUser, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagLrSession, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagLrBundleHash, required: true, size: e2eeHashSize),
    const _FieldSpec(_tagLrSenderDevice, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagLrCreatedAt, required: true, size: 8),
  ]);
  _checkVersion(r);
  return LinkResponseHeader(
    userId: r.id(_tagLrUser),
    sessionId: r.id(_tagLrSession),
    bundleHash: r.raw(_tagLrBundleHash),
    senderDeviceId: r.id(_tagLrSenderDevice),
    createdAt: r.u64(_tagLrCreatedAt),
  );
}

/// Phần máy cũ gửi cho máy mới.
final class LinkSecrets {
  LinkSecrets({
    required List<int> umkPub,
    List<int>? umkSeed,
    required List<int> bk,
    required this.bkId,
    required List<int> deviceList,
    required List<int> deviceListSignature,
  }) : umkPub = Uint8List.fromList(umkPub),
       umkSeed = umkSeed == null ? null : Uint8List.fromList(umkSeed),
       bk = Uint8List.fromList(bk),
       deviceList = Uint8List.fromList(deviceList),
       deviceListSignature = Uint8List.fromList(deviceListSignature) {
    _checkLinkSecretSizes(this);
  }

  /// Khoá chủ, hạt giống (nếu có) và [bk] đều đúng 32 byte (sai là
  /// `malformed` ngay khi tạo).
  final Uint8List umkPub;

  /// Chỉ gửi cho điện thoại / máy tính cài app; không bao giờ gửi cho web.
  final Uint8List? umkSeed;
  final Uint8List bk;
  final E2eeId bkId;

  /// Danh sách máy mới (đã có máy mới), ký bằng khoá chủ.
  final Uint8List deviceList;
  final Uint8List deviceListSignature;
}

void _checkLinkSecretSizes(LinkSecrets s) {
  _checkLength('khoá chủ', s.umkPub, e2eeKeySize);
  if (s.umkSeed != null) {
    _checkLength('hạt giống khoá chủ', s.umkSeed!, e2eeKeySize);
  }
  _checkLength('khoá sao lưu', s.bk, e2eeKeySize);
}

/// Câu trả lời gửi qua máy chủ.
final class LinkResponse {
  LinkResponse({
    required List<int> header,
    required List<int> enc,
    required List<int> ciphertext,
  }) : header = Uint8List.fromList(header),
       enc = Uint8List.fromList(enc),
       ciphertext = Uint8List.fromList(ciphertext);

  final Uint8List header;
  final Uint8List enc;
  final Uint8List ciphertext;
}

Uint8List _linkInfo(E2eeId sessionId) =>
    _labeled(_labelLinkInfo, [sessionId.bytes]);

/// Máy cũ gửi khoá cho máy mới [newDevice] (đã kiểm băm bằng [qr]). Khoá tạm
/// X25519 sinh ngẫu nhiên.
Future<LinkResponse> sealLinkResponse(
  LinkQr qr,
  LinkDevice newDevice,
  LinkResponseHeader h,
  LinkSecrets s,
) => _sealLinkResponse(qr, newDevice, h, s, secureRandomBytes(32));

/// Như [sealLinkResponse] với khoá tạm [ephemeralPrivate] cho trước. CHỈ cho
/// dữ liệu thử: dùng lại khoá tạm là trùng khoá / nonce HPKE.
@visibleForTesting
Future<LinkResponse> sealLinkResponseWithEphemeral(
  LinkQr qr,
  LinkDevice newDevice,
  LinkResponseHeader h,
  LinkSecrets s,
  List<int> ephemeralPrivate,
) => _sealLinkResponse(qr, newDevice, h, s, ephemeralPrivate);

Future<LinkResponse> _sealLinkResponse(
  LinkQr qr,
  LinkDevice newDevice,
  LinkResponseHeader h,
  LinkSecrets s,
  List<int> ephemeral,
) async {
  qr._checkKeySizes();
  final record = newDevice.encode();
  if (!_bytesEqual(linkBundleHash(record), qr.bundleHash) ||
      !_bytesEqual(h.bundleHash, qr.bundleHash) ||
      h.sessionId != qr.sessionId ||
      h.userId != newDevice.userId) {
    throw _mismatch('bộ khoá máy mới không khớp QR');
  }
  final seed = s.umkSeed;
  if (seed != null && !_bytesEqual(await ed25519PublicKey(seed), s.umkPub)) {
    throw _mismatch('khoá chủ không khớp');
  }
  if (s.deviceListSignature.length != e2eeSignatureSize) {
    throw _malformed('chữ ký danh sách máy sai độ dài');
  }
  _checkLinkSecretSizes(s);
  final plain = encodeTlv([
    _bytesField(_tagLsUmkPub, s.umkPub),
    if (seed != null) _bytesField(_tagLsUmkSeed, seed),
    _bytesField(_tagLsBk, s.bk),
    _idField(_tagLsBkId, s.bkId),
    _bytesField(_tagLsDeviceList, s.deviceList),
    _bytesField(_tagLsDeviceListSig, s.deviceListSignature),
  ]);
  final header = h._encode();
  final sealed = await HpkeSuite.v1.sealWithEphemeral(
    hpkeModePsk,
    ephemeral,
    newDevice.dekPub,
    _linkInfo(qr.sessionId),
    header,
    plain,
    psk: qr.psk,
    pskId: qr.sessionId.bytes,
  );
  return LinkResponse(
    header: header,
    enc: sealed.enc,
    ciphertext: sealed.ciphertext,
  );
}

/// Máy mới mở câu trả lời (`OpenLinkResponse`): mở HPKE bằng PSK → đúng phiên,
/// băm bộ khoá, người dùng → hạt giống UMK (nếu có) sinh đúng umk_pub → danh
/// sách ký bằng đúng umk_pub, ghi đúng bk_id, có chính máy mới với đúng khoá,
/// có máy cũ. Trả kèm danh sách máy đã kiểm.
Future<
  ({LinkResponseHeader header, LinkSecrets secrets, DeviceList deviceList})
>
openLinkResponse(
  DeviceSecrets self,
  LinkQr qr,
  LinkDevice ownDevice,
  LinkResponse resp,
) async {
  qr._checkKeySizes();
  final record = ownDevice.encode();
  if (!_bytesEqual(linkBundleHash(record), qr.bundleHash) ||
      ownDevice.deviceId != self.deviceId ||
      ownDevice.userId != self.userId) {
    throw _mismatch('QR không phải của máy này');
  }
  final plain = await HpkeSuite.v1.open(
    hpkeModePsk,
    self.dekPrivate,
    resp.enc,
    _linkInfo(qr.sessionId),
    resp.header,
    resp.ciphertext,
    psk: qr.psk,
    pskId: qr.sessionId.bytes,
  );
  final h = _parseLinkResponseHeader(resp.header);
  if (h.sessionId != qr.sessionId ||
      !_bytesEqual(h.bundleHash, qr.bundleHash) ||
      h.userId != self.userId) {
    throw _mismatch('câu trả lời của phiên khác');
  }
  final r = _decodeTlv(plain, 16 * 1024, const [
    _FieldSpec(_tagLsUmkPub, required: true, size: e2eeKeySize),
    _FieldSpec(_tagLsUmkSeed, size: e2eeKeySize),
    _FieldSpec(_tagLsBk, required: true, size: e2eeKeySize),
    _FieldSpec(_tagLsBkId, required: true, size: e2eeIdSize),
    _FieldSpec(_tagLsDeviceList, required: true, max: 8192),
    _FieldSpec(_tagLsDeviceListSig, required: true, size: e2eeSignatureSize),
  ]);
  final s = LinkSecrets(
    umkPub: r.raw(_tagLsUmkPub),
    umkSeed: r.has(_tagLsUmkSeed) ? r.raw(_tagLsUmkSeed) : null,
    bk: r.raw(_tagLsBk),
    bkId: r.id(_tagLsBkId),
    deviceList: r.raw(_tagLsDeviceList),
    deviceListSignature: r.raw(_tagLsDeviceListSig),
  );
  final seed = s.umkSeed;
  if (seed != null && !_bytesEqual(await ed25519PublicKey(seed), s.umkPub)) {
    throw _mismatch('khoá chủ không khớp');
  }
  final list = await verifyDeviceList(s.deviceList, s.deviceListSignature);
  if (!_bytesEqual(list.umkPub, s.umkPub) || list.userId != self.userId) {
    throw _mismatch('danh sách máy không thuộc khoá chủ gửi kèm');
  }
  if (list.bkId != s.bkId) {
    throw _mismatch(
      'khoá sao lưu gửi kèm không phải khoá hiện hành của danh sách máy',
    );
  }
  final mine = list.find(self.deviceId);
  if (mine == null ||
      !_bytesEqual(mine.dskPub, ownDevice.dskPub) ||
      !_bytesEqual(mine.dekPub, ownDevice.dekPub) ||
      mine.platform != ownDevice.platform) {
    throw _mismatch('danh sách máy không có đúng máy này');
  }
  if (list.find(h.senderDeviceId) == null) {
    throw _mismatch('máy gửi không có trong danh sách');
  }
  return (header: h, secrets: s, deviceList: list);
}
