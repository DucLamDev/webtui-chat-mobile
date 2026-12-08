part of 'e2ee_core.dart';

// Mã an toàn (đặc tả E2EE v1, mục 5.11): cách NumericFingerprint của Signal áp
// cho khoá chủ của hai người. Mã của hai người = hai dãy 30 chữ số xếp tăng
// dần rồi nối lại, giống nhau ở cả hai máy.

const _labelSafetyQrPrefix = 'chathub-safety:';

const _tagSqUserA = 0x03;
const _tagSqFpA = 0x04;
const _tagSqUserB = 0x05;
const _tagSqFpB = 0x06;

/// 64 byte băm sau 5200 vòng: hash = SHA-512(hash ‖ umk_pub), bắt đầu từ
/// u16(0) ‖ umk_pub ‖ user_id. Khoá chủ [umkPub] đúng 32 byte (sai là
/// `malformed`).
Uint8List fingerprint(E2eeId userId, List<int> umkPub) {
  _checkLength('khoá chủ', umkPub, e2eeKeySize);
  var hash = _concat([_u16be(0), umkPub, userId.bytes]);
  for (var i = 0; i < _fingerprintIterations; i++) {
    hash = _sha512Of(_concat([hash, umkPub]));
  }
  return hash;
}

/// 30 chữ số của một người: 6 khúc 5 byte, mỗi khúc mod 100000.
String fingerprintDigits(List<int> fp) {
  final sb = StringBuffer();
  for (var i = 0; i < 6; i++) {
    var v = 0;
    for (var j = 0; j < 5; j++) {
      v = (v << 8) | fp[i * 5 + j];
    }
    sb.write((v % 100000).toString().padLeft(5, '0'));
  }
  return sb.toString();
}

/// 60 chữ số mã an toàn của hai người (không phụ thuộc ai là "mình").
String safetyNumber(
  E2eeId userA,
  List<int> umkA,
  E2eeId userB,
  List<int> umkB,
) {
  final a = fingerprintDigits(fingerprint(userA, umkA));
  final b = fingerprintDigits(fingerprint(userB, umkB));
  return a.compareTo(b) <= 0 ? a + b : b + a;
}

/// Chia thành nhóm 5 chữ số cách nhau một dấu cách.
String formatSafetyNumber(String s) {
  final groups = <String>[];
  for (var i = 0; i + 5 <= s.length; i += 5) {
    groups.add(s.substring(i, i + 5));
  }
  return groups.join(' ');
}

/// Chuỗi QR so mã an toàn: hai người xếp theo byte user_id, mỗi người kèm 32
/// byte đầu của [fingerprint].
String safetyQr(E2eeId userA, List<int> umkA, E2eeId userB, List<int> umkB) {
  if (userA == userB) {
    throw _malformed('hai người trùng nhau');
  }
  if (userA.compareTo(userB) > 0) {
    return safetyQr(userB, umkB, userA, umkA);
  }
  final fpA = fingerprint(userA, umkA);
  final fpB = fingerprint(userB, umkB);
  final b = encodeTlv([
    ..._versionFields(),
    _idField(_tagSqUserA, userA),
    _bytesField(_tagSqFpA, fpA.sublist(0, 32)),
    _idField(_tagSqUserB, userB),
    _bytesField(_tagSqFpB, fpB.sublist(0, 32)),
  ]);
  return '$_labelSafetyQrPrefix${_base64UrlRaw(b)}';
}

/// So QR quét được với khoá chủ máy này đang tin cho hai người. Không khớp là
/// `mismatch`; QR hỏng là `malformed` / `unsupported`.
void checkSafetyQr(
  String qr,
  E2eeId userA,
  List<int> umkA,
  E2eeId userB,
  List<int> umkB,
) {
  if (!qr.startsWith(_labelSafetyQrPrefix)) {
    throw _malformed('không phải QR mã an toàn');
  }
  final raw = _base64UrlRawDecodeStrict(
    qr.substring(_labelSafetyQrPrefix.length),
  );
  if (raw == null) {
    throw _malformed('QR hỏng');
  }
  final r = _decodeTlv(raw, 256, [
    ..._versionSpecs,
    const _FieldSpec(_tagSqUserA, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagSqFpA, required: true, size: 32),
    const _FieldSpec(_tagSqUserB, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagSqFpB, required: true, size: 32),
  ]);
  _checkVersion(r);
  final want = safetyQr(userA, umkA, userB, umkB);
  if (!_constantTimeEquals(utf8.encode(want), utf8.encode(qr))) {
    throw _mismatch('mã an toàn không khớp');
  }
}
