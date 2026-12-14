part of 'e2ee_core.dart';

// HPKE theo RFC 9180, chỉ phần đặc tả cần (đặc tả E2EE v1, mục 2): KEM
// DHKEM(X25519, HKDF-SHA256), KDF HKDF-SHA256, AEAD AES-256-GCM; chế độ base
// cho phong bì và psk cho ghép máy; mỗi ngữ cảnh chỉ mã hoá một lần (nonce =
// base_nonce). AES-128-GCM chỉ để chạy dữ liệu thử chính thức của RFC.
// Tự ghép vì thư viện không có HPKE (nhất là chế độ psk).
//
// API công khai chỉ có hpkeSealBase / hpkeOpenBase / hpkeSealPsk / hpkeOpenPsk
// (khoá tạm luôn sinh ngẫu nhiên). [HpkeSuite], [HpkeContext], [hpkeEncap],
// [hpkeDeriveKeyPair] chỉ xuất qua testing.dart cho dữ liệu thử của RFC.

const int _hpkeKemX25519 = 0x0020;
const int _hpkeKdfHkdfSha256 = 0x0001;

/// Chế độ HPKE.
const int hpkeModeBase = 0x00;
const int hpkeModePsk = 0x01;

/// RFC 9180 mục 5.1.2: PSK phải có ít nhất 32 byte entropy.
const int hpkeMinPskSize = 32;

/// Bộ AEAD của HPKE. Chỉ cho test (dữ liệu thử RFC 9180); mã thật dùng
/// [hpkeSealBase] / [hpkeSealPsk].
@visibleForTesting
final class HpkeSuite {
  const HpkeSuite._(this.aeadId, this.nk);

  /// Bộ v1: AES-256-GCM.
  static const HpkeSuite v1 = HpkeSuite._(0x0002, 32);

  /// AES-128-GCM: chỉ để chạy dữ liệu thử của RFC 9180.
  static const HpkeSuite aes128 = HpkeSuite._(0x0001, 16);

  final int aeadId;
  final int nk;

  Uint8List get _suiteId => _concat([
    ascii.encode('HPKE'),
    _u16be(_hpkeKemX25519),
    _u16be(_hpkeKdfHkdfSha256),
    _u16be(aeadId),
  ]);

  /// KeySchedule (RFC 9180 mục 5.1). Lỗi tham số (psk sai) là ArgumentError.
  HpkeContext keySchedule(
    int mode,
    List<int> sharedSecret,
    List<int> info, {
    List<int> psk = const [],
    List<int> pskId = const [],
  }) {
    switch (mode) {
      case hpkeModeBase:
        if (psk.isNotEmpty || pskId.isNotEmpty) {
          throw ArgumentError('e2ee: chế độ base không nhận psk');
        }
      case hpkeModePsk:
        if (psk.length < hpkeMinPskSize || pskId.isEmpty) {
          throw ArgumentError('e2ee: chế độ psk cần psk >= 32 byte và psk_id');
        }
      default:
        throw ArgumentError('e2ee: chế độ HPKE không hỗ trợ');
    }
    final sid = _suiteId;
    final pskIdHash = _labeledExtract(sid, const [], 'psk_id_hash', pskId);
    final infoHash = _labeledExtract(sid, const [], 'info_hash', info);
    final ksc = _concat([
      [mode],
      pskIdHash,
      infoHash,
    ]);
    final secret = _labeledExtract(sid, sharedSecret, 'secret', psk);
    return HpkeContext._(
      suite: this,
      keyScheduleContext: ksc,
      secret: secret,
      key: _labeledExpand(sid, secret, 'key', ksc, nk),
      baseNonce: _labeledExpand(sid, secret, 'base_nonce', ksc, 12),
      exporterSecret: _labeledExpand(sid, secret, 'exp', ksc, 32),
    );
  }

  /// Mã hoá một lần bằng khoá tạm [ephemeralPrivate] tới khoá công khai [pkR].
  /// Dùng lại khoá tạm là trùng nonce: chỉ cho dữ liệu thử.
  Future<({Uint8List enc, Uint8List ciphertext})> sealWithEphemeral(
    int mode,
    List<int> ephemeralPrivate,
    List<int> pkR,
    List<int> info,
    List<int> aad,
    List<int> plaintext, {
    List<int> psk = const [],
    List<int> pskId = const [],
  }) async {
    final encap = await _hpkeEncap(ephemeralPrivate, pkR);
    final ctx = keySchedule(
      mode,
      encap.sharedSecret,
      info,
      psk: psk,
      pskId: pskId,
    );
    return (enc: encap.enc, ciphertext: await ctx.seal(aad, plaintext));
  }

  /// Mở bản mã một lần bằng khoá riêng [skR] của người nhận.
  Future<Uint8List> open(
    int mode,
    List<int> skR,
    List<int> enc,
    List<int> info,
    List<int> aad,
    List<int> ciphertext, {
    List<int> psk = const [],
    List<int> pskId = const [],
  }) async {
    final shared = await _hpkeDecap(skR, enc);
    final ctx = keySchedule(mode, shared, info, psk: psk, pskId: pskId);
    return ctx.open(aad, ciphertext);
  }
}

/// Kết quả KeySchedule; giữ giá trị trung gian để so với dữ liệu thử. Chỉ cho
/// test. Mỗi ngữ cảnh chỉ mã hoá được MỘT lần (nonce cố định = base_nonce):
/// gọi [seal] lần hai là lỗi, không bao giờ ra hai bản mã cùng nonce.
@visibleForTesting
final class HpkeContext {
  HpkeContext._({
    required this.suite,
    required this.keyScheduleContext,
    required this.secret,
    required this.key,
    required this.baseNonce,
    required this.exporterSecret,
  });

  final HpkeSuite suite;
  final Uint8List keyScheduleContext;
  final Uint8List secret;
  final Uint8List key;
  final Uint8List baseNonce;
  final Uint8List exporterSecret;

  var _sealed = false;

  /// Mỗi ngữ cảnh chỉ mã hoá một lần nên nonce = base_nonce XOR 0 = base_nonce.
  /// Lần gọi thứ hai ném [StateError].
  Future<Uint8List> seal(List<int> aad, List<int> plaintext) {
    if (_sealed) {
      throw StateError('e2ee: ngữ cảnh HPKE chỉ mã hoá được một lần');
    }
    _sealed = true;
    return _aesGcmSealAnySize(key, baseNonce, plaintext, aad);
  }

  Future<Uint8List> open(List<int> aad, List<int> ciphertext) =>
      _aesGcmOpenAnySize(key, baseNonce, ciphertext, aad);
}

Uint8List _kemSuiteId() =>
    _concat([ascii.encode('KEM'), _u16be(_hpkeKemX25519)]);

Uint8List _labeledExtract(
  List<int> suiteId,
  List<int> salt,
  String label,
  List<int> ikm,
) => _hkdfExtract(
  salt,
  _concat([ascii.encode('HPKE-v1'), suiteId, ascii.encode(label), ikm]),
);

Uint8List _labeledExpand(
  List<int> suiteId,
  List<int> prk,
  String label,
  List<int> info,
  int length,
) => _hkdfExpand(
  prk,
  _concat([
    _u16be(length),
    ascii.encode('HPKE-v1'),
    suiteId,
    ascii.encode(label),
    info,
  ]),
  length,
);

/// DeriveKeyPair (RFC 9180 mục 7.1.3) cho X25519: trả khoá riêng 32 byte. Chỉ
/// dùng cho dữ liệu thử; mã thật sinh khoá tạm bằng nguồn ngẫu nhiên.
@visibleForTesting
Uint8List hpkeDeriveKeyPair(List<int> ikm) {
  final sid = _kemSuiteId();
  final prk = _labeledExtract(sid, const [], 'dkp_prk', ikm);
  return _labeledExpand(sid, prk, 'sk', const [], 32);
}

Future<Uint8List> _x25519(List<int> privateKey, List<int> publicKey) async {
  final algorithm = X25519();
  final pair = await algorithm.newKeyPairFromSeed(privateKey);
  final shared = await algorithm.sharedSecretKey(
    keyPair: pair,
    remotePublicKey: SimplePublicKey(publicKey, type: KeyPairType.x25519),
  );
  return Uint8List.fromList(await shared.extractBytes());
}

Uint8List _extractAndExpand(List<int> dh, List<int> kemContext) {
  final sid = _kemSuiteId();
  final prk = _labeledExtract(sid, const [], 'eae_prk', dh);
  return _labeledExpand(sid, prk, 'shared_secret', kemContext, 32);
}

/// Encap bằng khoá tạm cho trước (chỉ cho dữ liệu thử; mã thật đi qua
/// [hpkeSealBase] / [hpkeSealPsk]).
@visibleForTesting
Future<({Uint8List sharedSecret, Uint8List enc})> hpkeEncap(
  List<int> ephemeralPrivate,
  List<int> pkR,
) => _hpkeEncap(ephemeralPrivate, pkR);

/// Encap bằng khoá tạm cho trước. Khoá người nhận là điểm bậc thấp (DH ra toàn
/// 0) thì lỗi `mismatch`, như thư viện X25519 của Go.
Future<({Uint8List sharedSecret, Uint8List enc})> _hpkeEncap(
  List<int> ephemeralPrivate,
  List<int> pkR,
) async {
  if (ephemeralPrivate.length != 32 || pkR.length != 32) {
    throw _malformed('khoá X25519 sai độ dài');
  }
  final dh = await _x25519(ephemeralPrivate, pkR);
  if (_isZeroBytes(dh)) {
    throw _mismatch('X25519 ra toàn 0 (khoá nhận bậc thấp)');
  }
  final enc = await x25519PublicKey(ephemeralPrivate);
  return (sharedSecret: _extractAndExpand(dh, _concat([enc, pkR])), enc: enc);
}

Future<Uint8List> _hpkeDecap(List<int> skR, List<int> enc) async {
  if (enc.length != 32 || skR.length != 32) {
    throw _decryptError();
  }
  final dh = await _x25519(skR, enc);
  if (_isZeroBytes(dh)) {
    throw _decryptError();
  }
  final pkR = await x25519PublicKey(skR);
  return _extractAndExpand(dh, _concat([enc, pkR]));
}

/// Mã hoá một lần tới khoá công khai X25519 [pkR] (chế độ base, bộ v1).
Future<({Uint8List enc, Uint8List ciphertext})> hpkeSealBase(
  List<int> pkR,
  List<int> info,
  List<int> aad,
  List<int> plaintext,
) => HpkeSuite.v1.sealWithEphemeral(
  hpkeModeBase,
  secureRandomBytes(32),
  pkR,
  info,
  aad,
  plaintext,
);

/// Mở bản mã của [hpkeSealBase].
Future<Uint8List> hpkeOpenBase(
  List<int> skR,
  List<int> enc,
  List<int> info,
  List<int> aad,
  List<int> ciphertext,
) => HpkeSuite.v1.open(hpkeModeBase, skR, enc, info, aad, ciphertext);

/// Như [hpkeSealBase] nhưng chế độ psk: chỉ ai biết psk mới tạo được bản mã.
Future<({Uint8List enc, Uint8List ciphertext})> hpkeSealPsk(
  List<int> pkR,
  List<int> info,
  List<int> aad,
  List<int> plaintext,
  List<int> psk,
  List<int> pskId,
) => HpkeSuite.v1.sealWithEphemeral(
  hpkeModePsk,
  secureRandomBytes(32),
  pkR,
  info,
  aad,
  plaintext,
  psk: psk,
  pskId: pskId,
);

/// Mở bản mã của [hpkeSealPsk].
Future<Uint8List> hpkeOpenPsk(
  List<int> skR,
  List<int> enc,
  List<int> info,
  List<int> aad,
  List<int> ciphertext,
  List<int> psk,
  List<int> pskId,
) => HpkeSuite.v1.open(
  hpkeModePsk,
  skR,
  enc,
  info,
  aad,
  ciphertext,
  psk: psk,
  pskId: pskId,
);
