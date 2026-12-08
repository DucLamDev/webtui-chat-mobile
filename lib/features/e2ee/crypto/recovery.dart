part of 'e2ee_core.dart';

// Mã khôi phục và kho bí mật (đặc tả E2EE v1, mục 5.6): 128 bit ngẫu nhiên
// hiện thành 28 ký tự Crockford base32 (26 ký tự dữ liệu + 2 ký tự kiểm).
// Entropy 128 bit nên không cần hàm làm chậm kiểu Argon2.

const _crockfordAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

const int recoveryCodeSize = 16;
const _recoveryDataChars = 26; // 128 bit + 2 bit 0 = 130 bit
const _recoveryChars = 28;

/// Mã dạng "XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX".
String encodeRecoveryCode(List<int> rc) {
  if (rc.length != recoveryCodeSize) {
    throw ArgumentError.value(rc.length, 'rc', 'mã khôi phục cần 16 byte');
  }
  int bitAt(int i) => i >= 128 ? 0 : (rc[i ~/ 8] >> (7 - i % 8)) & 1;
  final symbols = <int>[];
  for (var c = 0; c < _recoveryDataChars; c++) {
    var v = 0;
    for (var b = 0; b < 5; b++) {
      v = (v << 1) | bitAt(c * 5 + b);
    }
    symbols.add(v);
  }
  final check = _recoveryCheck(rc);
  symbols
    ..add(check >> 5)
    ..add(check & 31);
  final sb = StringBuffer();
  for (var i = 0; i < symbols.length; i++) {
    if (i > 0 && i % 4 == 0) {
      sb.write('-');
    }
    sb.write(_crockfordAlphabet[symbols[i]]);
  }
  return sb.toString();
}

/// 10 bit đầu của SHA-256(labeled(recovery-check, mã)): bắt lỗi gõ nhầm.
int _recoveryCheck(List<int> rc) {
  final h = _sha256Of([
    _labeled(_labelRecoveryCheck, [rc]),
  ]);
  return (h[0] << 2) | (h[1] >> 6);
}

/// Đọc mã người dùng gõ: bỏ khoảng trắng và "-", không phân biệt hoa thường,
/// O → 0, I / L → 1. Gõ sai thì lỗi `recoveryCode`.
Uint8List parseRecoveryCode(String s) {
  final symbols = <int>[];
  for (final r in s.runes) {
    if (r == 0x20 || r == 0x2d || r == 0x09 || r == 0x0a || r == 0x0d) {
      continue;
    }
    if (r > 127) {
      throw _recoveryCodeError('ký tự lạ');
    }
    var c = String.fromCharCode(r).toUpperCase();
    if (c == 'O') {
      c = '0';
    } else if (c == 'I' || c == 'L') {
      c = '1';
    }
    final idx = _crockfordAlphabet.indexOf(c);
    if (idx < 0) {
      throw _recoveryCodeError('ký tự lạ');
    }
    symbols.add(idx);
  }
  if (symbols.length != _recoveryChars) {
    throw _recoveryCodeError('cần $_recoveryChars ký tự, có ${symbols.length}');
  }
  final rc = Uint8List(recoveryCodeSize);
  var bit = 0;
  for (var c = 0; c < _recoveryDataChars; c++) {
    for (var b = 4; b >= 0; b--) {
      final v = (symbols[c] >> b) & 1;
      if (bit < 128) {
        rc[bit ~/ 8] |= v << (7 - bit % 8);
      } else if (v != 0) {
        throw _recoveryCodeError('bit đệm khác 0');
      }
      bit++;
    }
  }
  final check = _recoveryCheck(rc);
  if (symbols[26] != check >> 5 || symbols[27] != (check & 31)) {
    throw _recoveryCodeError('ký tự kiểm không khớp');
  }
  return rc;
}

/// Sinh mã khôi phục mới.
Uint8List newRecoveryCode() => secureRandomBytes(recoveryCodeSize);

/// K_rec = HKDF(ikm = mã, salt = user_id, info = labeled(recovery-key), 32).
/// Mã [rc] phải đúng 16 byte (sai là `malformed`).
Uint8List recoveryKey(List<int> rc, E2eeId userId) {
  _checkLength('mã khôi phục', rc, recoveryCodeSize);
  return _hkdfSha256(
    rc,
    userId.bytes,
    _labeled(_labelRecoveryKey),
    e2eeKeySize,
  );
}

const _tagSsUserId = 0x03;
const _tagSsStorageId = 0x04;
const _tagSsCreatedAt = 0x05;

const _tagSscUmkSeed = 0x01;
const _tagSscBk = 0x02;
const _tagSscBkId = 0x03;

/// Phần đầu (AAD) của kho bí mật.
final class SecretStorageHeader {
  SecretStorageHeader({
    required this.userId,
    required this.storageId,
    required this.createdAt,
  });

  final E2eeId userId;

  /// Đổi mỗi lần ghi kho mới.
  final E2eeId storageId;
  final int createdAt;

  Uint8List _encode() => encodeTlv([
    ..._versionFields(),
    _idField(_tagSsUserId, userId),
    _idField(_tagSsStorageId, storageId),
    _u64Field(_tagSsCreatedAt, createdAt),
  ]);
}

/// Nội dung đã khoá: hạt giống khoá chủ, khoá sao lưu và mã của nó.
final class SecretStorageContent {
  SecretStorageContent({
    required List<int> umkSeed,
    required List<int> bk,
    required this.bkId,
  }) : umkSeed = Uint8List.fromList(umkSeed),
       bk = Uint8List.fromList(bk) {
    _checkLength('hạt giống khoá chủ', this.umkSeed, e2eeKeySize);
    _checkLength('khoá sao lưu', this.bk, e2eeKeySize);
  }

  /// Đúng 32 byte; [bk] cũng vậy (sai là `malformed` ngay khi tạo).
  final Uint8List umkSeed;
  final Uint8List bk;
  final E2eeId bkId;
}

/// Bản lưu trên máy chủ.
final class SecretStorage {
  SecretStorage({
    required List<int> header,
    required List<int> nonce,
    required List<int> ciphertext,
  }) : header = Uint8List.fromList(header),
       nonce = Uint8List.fromList(nonce),
       ciphertext = Uint8List.fromList(ciphertext);

  final Uint8List header;
  final Uint8List nonce;
  final Uint8List ciphertext;
}

/// Đọc phần đầu kho bí mật.
SecretStorageHeader parseSecretStorageHeader(List<int> b) {
  final r = _decodeTlv(b, 256, [
    ..._versionSpecs,
    const _FieldSpec(_tagSsUserId, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagSsStorageId, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagSsCreatedAt, required: true, size: 8),
  ]);
  _checkVersion(r);
  return SecretStorageHeader(
    userId: r.id(_tagSsUserId),
    storageId: r.id(_tagSsStorageId),
    createdAt: r.u64(_tagSsCreatedAt),
  );
}

/// Khoá {UMK, BK} bằng mã khôi phục; nonce sinh ngẫu nhiên.
Future<SecretStorage> sealSecretStorage(
  List<int> rc,
  SecretStorageHeader h,
  SecretStorageContent c,
) => _sealSecretStorage(rc, h, c, secureRandomBytes(e2eeNonceSize));

/// Như [sealSecretStorage] với [nonce] cho trước. CHỈ cho dữ liệu thử: dùng
/// lại nonce với cùng mã khôi phục là lộ nội dung.
@visibleForTesting
Future<SecretStorage> sealSecretStorageWithNonce(
  List<int> rc,
  SecretStorageHeader h,
  SecretStorageContent c,
  List<int> nonce,
) => _sealSecretStorage(rc, h, c, nonce);

Future<SecretStorage> _sealSecretStorage(
  List<int> rc,
  SecretStorageHeader h,
  SecretStorageContent c,
  List<int> nonce,
) async {
  _checkLength('nonce', nonce, e2eeNonceSize);
  // Kiểm lại (nội dung được tạo đúng thì đã qua): kho có khoá sai độ dài thì
  // tạo được nhưng không bao giờ mở lại được.
  _checkLength('hạt giống khoá chủ', c.umkSeed, e2eeKeySize);
  _checkLength('khoá sao lưu', c.bk, e2eeKeySize);
  final key = recoveryKey(rc, h.userId);
  final header = h._encode();
  final content = encodeTlv([
    _bytesField(_tagSscUmkSeed, c.umkSeed),
    _bytesField(_tagSscBk, c.bk),
    _idField(_tagSscBkId, c.bkId),
  ]);
  return SecretStorage(
    header: header,
    nonce: nonce,
    ciphertext: await _aesGcmSeal(key, nonce, content, header),
  );
}

/// Mở kho của đúng [userId] (`OpenSecretStorage`). [current] là danh sách máy
/// mới nhất đã kiểm của chính người đó: khoá chủ và bk_id trong kho phải khớp,
/// nên máy chủ không trả được kho cũ.
Future<({SecretStorageHeader header, SecretStorageContent content})>
openSecretStorage(
  List<int> rc,
  E2eeId userId,
  SecretStorage s,
  DeviceList current,
) async {
  final h = parseSecretStorageHeader(s.header);
  if (h.userId != userId || current.userId != userId) {
    throw _mismatch('kho của người khác');
  }
  final plain = await _aesGcmOpen(
    recoveryKey(rc, userId),
    s.nonce,
    s.ciphertext,
    s.header,
  );
  final r = _decodeTlv(plain, 256, const [
    _FieldSpec(_tagSscUmkSeed, required: true, size: e2eeKeySize),
    _FieldSpec(_tagSscBk, required: true, size: e2eeKeySize),
    _FieldSpec(_tagSscBkId, required: true, size: e2eeIdSize),
  ]);
  final c = SecretStorageContent(
    umkSeed: r.raw(_tagSscUmkSeed),
    bk: r.raw(_tagSscBk),
    bkId: r.id(_tagSscBkId),
  );
  if (!_bytesEqual(await ed25519PublicKey(c.umkSeed), current.umkPub) ||
      c.bkId != current.bkId) {
    throw _mismatch('kho bí mật không khớp danh sách máy hiện tại (kho cũ)');
  }
  return (header: h, content: c);
}

/// Danh sách đang bỏ có máy giữ khoá chủ / K_rec (mọi nền tảng trừ web) thì
/// khôi phục phải đổi khoá chủ và tạo mã khôi phục mới.
bool recoveryNeedsNewUmk(DeviceList latest) =>
    latest.devices.any((d) => d.platform != platformWeb);

/// Danh sách kế tiếp khi khôi phục CHỈ bằng mã (`NewRecoveryDeviceList`): chỉ
/// có máy [self], bk_id mới khác mã cũ, khoá chủ [umkPub] (phải khác khoá cũ
/// khi [recoveryNeedsNewUmk]). Bên gọi ký rồi gửi cùng kho bí mật mới.
DeviceList newRecoveryDeviceList(
  List<int> latestRecord,
  Device self,
  List<int> umkPub,
  E2eeId newBkId,
  int issuedAt,
) {
  final latest = parseDeviceList(latestRecord);
  if (newBkId == latest.bkId) {
    throw _mismatch('khôi phục bằng mã phải tạo khoá sao lưu mới');
  }
  if (recoveryNeedsNewUmk(latest) && _bytesEqual(umkPub, latest.umkPub)) {
    throw _mismatch(
      'danh sách cũ có máy giữ khoá chủ: khôi phục phải đổi khoá chủ',
    );
  }
  final l = DeviceList(
    userId: latest.userId,
    umkPub: umkPub,
    seq: latest.seq + 1,
    issuedAt: issuedAt,
    devices: [self],
    bkId: newBkId,
    prevHash: deviceListHash(latestRecord),
  );
  l.encode();
  return l;
}
