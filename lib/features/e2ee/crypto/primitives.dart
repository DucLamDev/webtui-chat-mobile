part of 'e2ee_core.dart';

/// Phiên bản định dạng và bộ thuật toán của đặc tả E2EE v1 (mục 2).
const int e2eeVersion = 1;
const int e2eeSuite = 1;

/// Độ dài cố định (byte).
const int e2eeKeySize = 32;
const int e2eeSignatureSize = 64;
const int e2eeNonceSize = 12;
const int e2eeIdSize = 16;
const int e2eeHashSize = 32;

// Nhãn tách miền (đặc tả E2EE v1, mục 3): mỗi loại chữ ký / khoá dẫn xuất có
// nhãn riêng để không dùng lẫn được giữa các loại.
const _labelSigDeviceList = 'chathub-e2ee/v1/sig/device-list';
const _labelSigEpoch = 'chathub-e2ee/v1/sig/epoch';
const _labelSigEnvelope = 'chathub-e2ee/v1/sig/envelope';
const _labelSigMessage = 'chathub-e2ee/v1/sig/message';
const _labelSigMembership = 'chathub-e2ee/v1/sig/membership';
const _labelEpochCommit = 'chathub-e2ee/v1/epoch-commit';
const _labelEpochDeviceLists = 'chathub-e2ee/v1/epoch-device-lists';
const _labelMessageKeys = 'chathub-e2ee/v1/message-keys';
const _labelMessageKeyCommit = 'chathub-e2ee/v1/message-key-commit';
const _labelEnvelopeInfo = 'chathub-e2ee/v1/envelope';
const _labelLinkInfo = 'chathub-e2ee/v1/link';
const _labelRecoveryKey = 'chathub-e2ee/v1/recovery-key';
const _labelRecoveryCheck = 'chathub-e2ee/v1/recovery-check';
const _labelBackupKey = 'chathub-e2ee/v1/backup-key';
const _labelLinkQrPrefix = 'chathub-link:';
const _fingerprintIterations = 5200;

final Random _secureRandom = Random.secure();

/// Byte ngẫu nhiên an toàn mật mã của hệ điều hành. Mọi hàm mã hoá của API
/// công khai tự lấy nonce / salt / khoá tạm từ đây, bên gọi không chọn được.
Uint8List secureRandomBytes(int length) {
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = _secureRandom.nextInt(256);
  }
  return out;
}

/// Độ dài cố định (Go dùng mảng [N]byte nên không lọt được độ dài khác): sai
/// là `malformed`.
void _checkLength(String name, List<int> b, int n) {
  if (b.length != n) {
    throw _malformed('$name phải dài $n byte, có ${b.length}');
  }
}

/// Mã 16 byte (UUID, thứ tự byte như chuỗi) của người dùng, workspace, kênh,
/// máy, đợt khoá, tin, gói lịch sử, phiên ghép máy.
final class E2eeId implements Comparable<E2eeId> {
  E2eeId(List<int> bytes) : bytes = Uint8List.fromList(bytes) {
    if (bytes.length != e2eeIdSize) {
      throw ArgumentError.value(bytes.length, 'bytes', 'mã phải dài 16 byte');
    }
  }

  /// Đọc dạng UUID chuẩn `xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`.
  factory E2eeId.parse(String text) {
    final match = _uuidPattern.firstMatch(text);
    if (match == null) {
      throw FormatException('mã không phải UUID', text);
    }
    return E2eeId(_hexDecode(text.replaceAll('-', '')));
  }

  static final E2eeId zero = E2eeId(Uint8List(e2eeIdSize));
  static final _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{12}$',
  );

  final Uint8List bytes;

  bool get isZero => bytes.every((b) => b == 0);

  @override
  bool operator ==(Object other) =>
      other is E2eeId && _bytesEqual(bytes, other.bytes);

  @override
  int get hashCode => Object.hashAll(bytes);

  @override
  int compareTo(E2eeId other) => _compareBytes(bytes, other.bytes);

  @override
  String toString() {
    final h = _hexEncode(bytes);
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }
}

/// Một bản ghi kèm chữ ký, đúng như máy chủ trả.
final class SignedRecord {
  const SignedRecord(this.record, this.signature);

  final Uint8List record;
  final Uint8List signature;
}

/// Tra máy [deviceId] của người [userId] trong các danh sách máy đã kiểm; không
/// có thì trả null. Hàm nào nhận lookup ghi rõ cần cách tra nào của [DeviceKeys].
///
/// Không thấy thì PHẢI trả null, KHÔNG được ném lỗi: [applyMemberships] tra
/// [DeviceKeys.current] trước, được null thì tra [DeviceKeys.any] để phân biệt
/// "máy đã gỡ ký" (lý do `recordByRemovedDevice`, chờ đợt mới rồi kiểm lại) với
/// "không có máy này" — giống Go. Hàm tra ném lỗi sẽ làm mất phân biệt đó.
typedef DeviceKeyLookup = Device? Function(E2eeId userId, E2eeId deviceId);

/// Gọi hàm tra khoá do bên gọi truyền vào. Hàm đó ném lỗi thì coi như không
/// tìm thấy máy, để bên gọi báo `mismatch` như bản Go thay vì để lỗi lạ lọt ra
/// ngoài phân loại lỗi của lõi.
Device? _lookupDevice(DeviceKeyLookup lookup, E2eeId userId, E2eeId deviceId) {
  try {
    return lookup(userId, deviceId);
  } catch (_) {
    return null;
  }
}

/// Hai cách tra khoá máy (đặc tả E2EE v1, mục 5.1): máy đã gỡ vẫn giữ khoá ký
/// của nó (máy bị trộm) nên mọi thứ mới phải do máy trong danh sách mới nhất ký.
final class DeviceKeys {
  const DeviceKeys({required this.current, required this.any});

  /// Chỉ danh sách mới nhất đã kiểm: máy đã gỡ không có.
  final DeviceKeyLookup current;

  /// Mọi danh sách của chuỗi đã kiểm, kể cả máy đã gỡ: chỉ cho dữ liệu cũ đã neo.
  final DeviceKeyLookup any;
}

/// Khoá riêng của một máy. Khoá ký lưu dạng hạt giống Ed25519 32 byte, khoá
/// nhận lưu dạng khoá riêng X25519 32 byte (bước sau cất trong kho khoá của máy).
final class DeviceSecrets {
  DeviceSecrets({
    required this.userId,
    required this.deviceId,
    required List<int> dskSeed,
    required List<int> dekPrivate,
  }) : dskSeed = Uint8List.fromList(dskSeed),
       dekPrivate = Uint8List.fromList(dekPrivate);

  final E2eeId userId;
  final E2eeId deviceId;
  final Uint8List dskSeed;
  final Uint8List dekPrivate;
}

// ---- Byte ----

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

/// So hai chuỗi byte với thời gian không phụ thuộc vị trí byte khác đầu tiên.
bool _constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) {
    return false;
  }
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

int _compareBytes(List<int> a, List<int> b) {
  final n = min(a.length, b.length);
  for (var i = 0; i < n; i++) {
    if (a[i] != b[i]) {
      return a[i] < b[i] ? -1 : 1;
    }
  }
  return a.length.compareTo(b.length);
}

bool _isZeroBytes(List<int> b) => b.every((x) => x == 0);

Uint8List _concat(List<List<int>> parts) {
  final out = BytesBuilder(copy: false);
  for (final p in parts) {
    out.add(p);
  }
  return out.toBytes();
}

String _hexEncode(List<int> bytes) {
  final sb = StringBuffer();
  for (final b in bytes) {
    sb.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}

Uint8List _hexDecode(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(2 * i, 2 * i + 2), radix: 16);
  }
  return out;
}

Uint8List _u16be(int v) => Uint8List(2)..buffer.asByteData().setUint16(0, v);

Uint8List _u32be(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v);

// Số u64 lưu trong int 64 bit của Dart: giá trị từ 2^63 thành số âm, nên mọi
// phép so sánh u64 phải so không dấu (lật bit dấu) để giống Go.
Uint8List _u64be(int v) => Uint8List(8)..buffer.asByteData().setInt64(0, v);

int _readU32(List<int> b, int offset) =>
    (b[offset] << 24) |
    (b[offset + 1] << 16) |
    (b[offset + 2] << 8) |
    b[offset + 3];

int _readU64(List<int> b, int offset) {
  var v = 0;
  for (var i = 0; i < 8; i++) {
    v = (v << 8) | b[offset + i];
  }
  return v;
}

const int _u64SignBit = -0x8000000000000000;

/// So hai số u64 (lưu trong int Dart) theo thứ tự không dấu.
int _u64Compare(int a, int b) => (a ^ _u64SignBit).compareTo(b ^ _u64SignBit);

bool _u64Less(int a, int b) => _u64Compare(a, b) < 0;

/// labeled(nhãn, dữ liệu…) = nhãn ASCII ‖ 0x00 ‖ dữ liệu… (đặc tả E2EE v1, mục
/// 3). Nhãn không chứa byte 0 nên không có hai cách tách.
Uint8List _labeled(String label, [List<List<int>> parts = const []]) =>
    _concat([
      ascii.encode(label),
      const [0],
      ...parts,
    ]);

// ---- Băm, HMAC, HKDF ----
// Dùng bản Dart đồng bộ của gói cryptography: các hàm băm dùng trong định dạng
// (băm danh sách máy, nhật ký, cam kết) nhanh và không cần chờ.

final DartSha256 _sha256 = const DartSha256();
final DartSha512 _sha512 = const DartSha512();
final DartHmac _hmacSha256 = DartHmac.sha256();

Uint8List _sha256Of(List<List<int>> parts) =>
    Uint8List.fromList(_sha256.hashSync(_concat(parts)).bytes);

Uint8List _sha512Of(List<int> data) =>
    Uint8List.fromList(_sha512.hashSync(data).bytes);

Uint8List _hmacSha256Of(List<int> key, List<int> data) => Uint8List.fromList(
  _hmacSha256
      .calculateMacSync(
        data,
        secretKeyData: SecretKeyData(key),
        nonce: const <int>[],
      )
      .bytes,
);

// HKDF (RFC 5869) tách hai bước Extract / Expand vì HPKE (RFC 9180) cần dùng
// riêng từng bước; gói cryptography chỉ có HKDF gộp.
Uint8List _hkdfExtract(List<int> salt, List<int> ikm) =>
    _hmacSha256Of(salt.isEmpty ? Uint8List(32) : salt, ikm);

Uint8List _hkdfExpand(List<int> prk, List<int> info, int length) {
  if (length > 255 * 32) {
    throw ArgumentError.value(length, 'length', 'HKDF quá dài');
  }
  final out = BytesBuilder();
  var t = Uint8List(0);
  for (var i = 1; out.length < length; i++) {
    t = _hmacSha256Of(
      prk,
      _concat([
        t,
        info,
        [i],
      ]),
    );
    out.add(t);
  }
  return Uint8List.fromList(out.toBytes().sublist(0, length));
}

Uint8List _hkdfSha256(
  List<int> ikm,
  List<int> salt,
  List<int> info,
  int length,
) => _hkdfExpand(_hkdfExtract(salt, ikm), info, length);

// ---- AES-256-GCM ----
// Mọi khoá AES của định dạng là 32 byte. AES-128-GCM chỉ còn trong đường
// HPKE của dữ liệu thử RFC 9180 ([HpkeContext], _aesGcm*AnySize).

Future<Uint8List> _aesGcmSeal(
  List<int> key,
  List<int> nonce,
  List<int> plaintext,
  List<int> aad,
) {
  if (key.length != e2eeKeySize || nonce.length != e2eeNonceSize) {
    throw ArgumentError('e2ee: khoá hoặc nonce AES-GCM sai độ dài');
  }
  return _aesGcmSealAnySize(key, nonce, plaintext, aad);
}

Future<Uint8List> _aesGcmOpen(
  List<int> key,
  List<int> nonce,
  List<int> ciphertext,
  List<int> aad,
) {
  if (key.length != e2eeKeySize) {
    throw _decryptError();
  }
  return _aesGcmOpenAnySize(key, nonce, ciphertext, aad);
}

/// Như [_aesGcmSeal] nhưng nhận cả khoá 16 byte: CHỈ cho [HpkeContext].
Future<Uint8List> _aesGcmSealAnySize(
  List<int> key,
  List<int> nonce,
  List<int> plaintext,
  List<int> aad,
) async {
  if (key.length != e2eeKeySize && key.length != 16 ||
      nonce.length != e2eeNonceSize) {
    throw ArgumentError('e2ee: khoá hoặc nonce AES-GCM sai độ dài');
  }
  final algorithm = key.length == 16
      ? AesGcm.with128bits()
      : AesGcm.with256bits();
  final box = await algorithm.encrypt(
    plaintext,
    secretKey: SecretKeyData(key),
    nonce: nonce,
    aad: aad,
  );
  return _concat([box.cipherText, box.mac.bytes]);
}

/// Như [_aesGcmOpen] nhưng nhận cả khoá 16 byte: CHỈ cho [HpkeContext].
Future<Uint8List> _aesGcmOpenAnySize(
  List<int> key,
  List<int> nonce,
  List<int> ciphertext,
  List<int> aad,
) async {
  if (key.length != e2eeKeySize && key.length != 16 ||
      nonce.length != e2eeNonceSize ||
      ciphertext.length < 16) {
    throw _decryptError();
  }
  final algorithm = key.length == 16
      ? AesGcm.with128bits()
      : AesGcm.with256bits();
  final split = ciphertext.length - 16;
  try {
    final out = await algorithm.decrypt(
      SecretBox(
        ciphertext.sublist(0, split),
        nonce: nonce,
        mac: Mac(ciphertext.sublist(split)),
      ),
      secretKey: SecretKeyData(key),
      aad: aad,
    );
    return Uint8List.fromList(out);
  } on SecretBoxAuthenticationError {
    throw _decryptError();
  }
}

// ---- Ed25519, X25519 ----

/// Khoá công khai Ed25519 của hạt giống 32 byte.
Future<Uint8List> ed25519PublicKey(List<int> seed) async {
  final pair = await Ed25519().newKeyPairFromSeed(seed);
  return Uint8List.fromList((await pair.extractPublicKey()).bytes);
}

/// Khoá công khai X25519 của khoá riêng 32 byte.
Future<Uint8List> x25519PublicKey(List<int> privateKey) async {
  final pair = await X25519().newKeyPairFromSeed(privateKey);
  return Uint8List.fromList((await pair.extractPublicKey()).bytes);
}

/// Ký Ed25519 (RFC 8032, tất định) bằng hạt giống 32 byte.
Future<Uint8List> ed25519Sign(List<int> seed, List<int> message) async {
  final algorithm = Ed25519();
  final pair = await algorithm.newKeyPairFromSeed(seed);
  final sig = await algorithm.sign(message, keyPair: pair);
  return Uint8List.fromList(sig.bytes);
}

/// Kiểm chữ ký Ed25519 theo đúng thứ tự của đặc tả E2EE v1, mục 3: độ dài →
/// khoá A (dạng chuẩn, không bậc thấp, trong nhóm con bậc L) → R (dạng chuẩn,
/// khác điểm đơn vị, trong nhóm con bậc L) → S < L → phương trình kiểm của thư viện. Lỗi là
/// `signature`.
///
/// Đây là chỗ DUY NHẤT trong lõi được gọi `Ed25519().verify`. Lý do: bộ kiểm
/// của `cryptography` 2.9.0 so [S]B với R + [k]A bằng `Ed25519Point.equals`,
/// mà hàm này chỉ so toạ độ x, nên nhận cả khi hai vế là cặp đôi cùng x
/// (x, y) / (x, −y) = P / −P + T2 (T2 = điểm bậc 2): ai có khoá riêng dựng được
/// chữ ký thứ hai với R = T2 − [t]B mà bộ kiểm chuẩn từ chối. Phương trình của
/// thư viện chỉ an toàn nhờ các bước kiểm trước nó: A và R đều phải nằm trong
/// nhóm con bậc L, khi đó cả hai vế đều trong nhóm con, mà trong nhóm con không
/// có hai điểm khác nhau cùng x (điểm (x, −y) có thành phần bậc 2). Gọi thẳng
/// thư viện là mất bảo đảm này (test: e2ee_edwards_test.dart).
Future<void> ed25519Verify(
  List<int> pub,
  List<int> message,
  List<int> sig,
) async {
  _checkSignatureEncoding(pub, sig);
  final ok = await Ed25519().verify(
    message,
    signature: Signature(
      sig,
      publicKey: SimplePublicKey(pub, type: KeyPairType.ed25519),
    ),
  );
  if (!ok) {
    throw _signatureError('chữ ký không hợp lệ');
  }
}

Future<Uint8List> _signLabeled(List<int> seed, String label, List<int> data) =>
    ed25519Sign(seed, _labeled(label, [data]));

Future<void> _verifyLabeled(
  List<int> pub,
  String label,
  List<int> data,
  List<int> sig,
) => ed25519Verify(pub, _labeled(label, [data]), sig);

/// Kiểm khoá và chữ ký trước phương trình kiểm: thư viện có / không nhân
/// cofactor cho kết quả khác nhau khi A hay R có thành phần bậc thấp, nên chặn
/// ở đây để mọi máy cùng kết luận. Lỗi là `signature`.
void _checkSignatureEncoding(List<int> pub, List<int> sig) {
  if (pub.length != e2eeKeySize || sig.length != e2eeSignatureSize) {
    throw _signatureError('khoá hoặc chữ ký sai độ dài');
  }
  try {
    checkSigningKey(pub);
    _checkSignatureR(sig.sublist(0, 32));
  } on E2eeException catch (e) {
    throw _signatureError(e.message);
  }
  if (!_scalarIsCanonical(sig.sublist(32))) {
    throw _signatureError('S của chữ ký không nhỏ hơn L');
  }
}
