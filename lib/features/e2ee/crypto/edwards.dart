part of 'e2ee_core.dart';

// Kiểm khoá công khai và R của chữ ký Ed25519 nhận từ ngoài (đặc tả E2EE v1,
// mục 3). Bộ kiểm không nhân cofactor ([S]B = R + [k]A) và có nhân cofactor
// ([8][S]B = [8]R + [8][k]A) cho kết quả khác nhau khi A hay R có thành phần
// bậc thấp, nên mọi khoá ký phải ở dạng chuẩn, không bậc thấp, nằm trong nhóm
// con bậc L, và R cũng ở dạng chuẩn, khác điểm đơn vị, trong nhóm con bậc L.
//
// Tính bằng BigInt (chậm hơn bản hằng thời gian nhưng chỉ chạy trên dữ liệu
// công khai). Toạ độ mở rộng (X : Y : Z : T) để không phải nghịch đảo ở mỗi
// lần cộng.

final BigInt _edP = (BigInt.one << 255) - BigInt.from(19);

/// d = -121665 / 121666 mod p.
final BigInt _edD =
    (_edP - BigInt.from(121665)) * BigInt.from(121666).modInverse(_edP) % _edP;

final BigInt _edD2 = (_edD << 1) % _edP;

/// sqrt(-1) = 2^((p-1)/4) mod p.
final BigInt _edSqrtM1 = BigInt.two.modPow((_edP - BigInt.one) >> 2, _edP);

/// Bậc của nhóm con chính: 2^252 + 27742317777372353535851937790883648493.
final BigInt _edL =
    (BigInt.one << 252) +
    BigInt.parse('27742317777372353535851937790883648493');

/// Điểm ở toạ độ mở rộng: x = X / Z, y = Y / Z, x·y = T / Z.
final class _EdExt {
  const _EdExt(this.x, this.y, this.z, this.t);

  final BigInt x;
  final BigInt y;
  final BigInt z;
  final BigInt t;

  bool get isIdentity => x == BigInt.zero && y == z;
}

final _EdExt _edIdentity = _EdExt(
  BigInt.zero,
  BigInt.one,
  BigInt.one,
  BigInt.zero,
);

_EdExt _edFromAffine(BigInt x, BigInt y) =>
    _EdExt(x, y, BigInt.one, x * y % _edP);

/// Cộng hai điểm (công thức "add-2008-hwcd-3", a = −1): công thức đầy đủ, đúng
/// với mọi cặp điểm kể cả P + P và điểm bậc thấp.
_EdExt _edAdd(_EdExt p, _EdExt q) {
  final a = (p.y - p.x) * (q.y - q.x) % _edP;
  final b = (p.y + p.x) * (q.y + q.x) % _edP;
  final c = p.t * _edD2 % _edP * q.t % _edP;
  final d = (p.z << 1) * q.z % _edP;
  final e = b - a;
  final f = d - c;
  final g = d + c;
  final h = b + a;
  return _EdExt(e * f % _edP, g * h % _edP, f * g % _edP, e * h % _edP);
}

/// [k]P bằng nhân đôi rồi cộng (k >= 0).
_EdExt _edMul(BigInt k, _EdExt p) {
  var r = _edIdentity;
  final bits = k.toRadixString(2);
  if (k == BigInt.zero) {
    return r;
  }
  for (var i = 0; i < bits.length; i++) {
    r = _edAdd(r, r);
    if (bits.codeUnitAt(i) == 0x31) {
      r = _edAdd(r, p);
    }
  }
  return r;
}

BigInt _leToBigInt(List<int> b) {
  var v = BigInt.zero;
  for (var i = b.length - 1; i >= 0; i--) {
    v = (v << 8) | BigInt.from(b[i]);
  }
  return v;
}

/// Đọc 32 byte theo RFC 8032 mục 5.1.3 nhưng chặt hơn: y >= p hay (x = 0, bit
/// dấu 1) là sai dạng chuẩn. Lỗi là `malformed`.
_EdExt _edDecode(List<int> b) {
  final sign = b[31] >> 7;
  final le = Uint8List.fromList(b);
  le[31] &= 0x7f;
  final y = _leToBigInt(le);
  if (y >= _edP) {
    throw _malformed('điểm Ed25519 không ở dạng chuẩn (y >= p)');
  }
  final y2 = y * y % _edP;
  final u = (y2 - BigInt.one) % _edP;
  final v = (_edD * y2 + BigInt.one) % _edP;
  final x2 = u * v.modInverse(_edP) % _edP;
  // p ≡ 5 (mod 8): x = x2^((p+3)/8), nhân thêm sqrt(-1) nếu cần.
  var x = x2.modPow((_edP + BigInt.from(3)) >> 3, _edP);
  if (x * x % _edP != x2) {
    x = x * _edSqrtM1 % _edP;
    if (x * x % _edP != x2) {
      throw _malformed('điểm Ed25519 không nằm trên đường cong');
    }
  }
  if (x == BigInt.zero && sign == 1) {
    throw _malformed('điểm Ed25519 không ở dạng chuẩn (x = 0, bit dấu 1)');
  }
  if ((x.isOdd ? 1 : 0) != sign) {
    x = _edP - x;
  }
  return _edFromAffine(x, y);
}

bool _scalarIsCanonical(List<int> s) => _leToBigInt(s) < _edL;

// Bộ nhớ đệm kết quả kiểm khoá ký: cùng một khoá (khoá chủ, khoá máy) được
// kiểm lại ở mọi chữ ký, mà mỗi lần kiểm tốn một phép nhân [L]A bằng BigInt.
const _signingKeyCacheLimit = 1024;
final LinkedHashMap<String, String?> _signingKeyCache =
    LinkedHashMap<String, String?>();

/// Kiểm khoá công khai Ed25519 nhận từ ngoài (khoá chủ, khoá ký của máy): dạng
/// chuẩn, [8]A khác điểm đơn vị, [L]A = điểm đơn vị (đặc tả E2EE v1, mục 3).
/// Lỗi là `malformed`.
void checkSigningKey(List<int> pub) {
  if (pub.length != e2eeKeySize) {
    throw _malformed('khoá Ed25519 sai độ dài');
  }
  final cacheKey = _hexEncode(pub);
  if (_signingKeyCache.containsKey(cacheKey)) {
    final cached = _signingKeyCache.remove(cacheKey);
    _signingKeyCache[cacheKey] = cached;
    if (cached != null) {
      throw _malformed(cached);
    }
    return;
  }
  String? problem;
  try {
    _checkSigningKeyUncached(pub);
  } on E2eeException catch (e) {
    problem = e.message;
  }
  _signingKeyCache[cacheKey] = problem;
  if (_signingKeyCache.length > _signingKeyCacheLimit) {
    _signingKeyCache.remove(_signingKeyCache.keys.first);
  }
  if (problem != null) {
    throw _malformed(problem);
  }
}

void _checkSigningKeyUncached(List<int> pub) {
  final p = _edDecode(pub);
  var p8 = p;
  for (var i = 0; i < 3; i++) {
    p8 = _edAdd(p8, p8);
  }
  if (p8.isIdentity) {
    throw _malformed('khoá Ed25519 bậc thấp');
  }
  // A = aB + T (T bậc thấp) vẫn ký được bình thường, nhưng bộ kiểm có và không
  // nhân cofactor cho kết quả khác nhau.
  if (!_edMul(_edL, p).isIdentity) {
    throw _malformed(
      'khoá Ed25519 có thành phần bậc thấp (không nằm trong nhóm con bậc L)',
    );
  }
}

/// Kiểm R (32 byte đầu) của chữ ký: dạng chuẩn, khác điểm đơn vị và [L]R =
/// điểm đơn vị. R = điểm đơn vị (S = k·a) qua phương trình kiểm của một số thư
/// viện nhưng bị bộ kiểm khác từ chối, người ký thật không bao giờ ra R này nên
/// cấm hẳn để mọi máy cùng kết luận. Lỗi là `malformed`.
void _checkSignatureR(List<int> r) {
  final _EdExt p;
  try {
    p = _edDecode(r);
  } on E2eeException catch (e) {
    throw _malformed('${e.message} (R của chữ ký)');
  }
  if (p.isIdentity) {
    throw _malformed('R của chữ ký là điểm đơn vị');
  }
  if (!_edMul(_edL, p).isIdentity) {
    throw _malformed('R của chữ ký có thành phần bậc thấp');
  }
}
