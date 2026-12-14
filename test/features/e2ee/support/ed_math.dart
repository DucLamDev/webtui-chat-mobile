// Phép tính Edwards25519 riêng cho test (toạ độ affine, BigInt): dựng khoá và
// chữ ký bậc hỗn hợp, R có thành phần bậc thấp, R / S không chuẩn để chứng minh
// lõi chặn đúng các ca mà bộ kiểm có / không nhân cofactor thấy khác nhau.
import 'dart:typed_data';

import 'package:cryptography/dart.dart';

final BigInt edP = (BigInt.one << 255) - BigInt.from(19);
final BigInt edL =
    (BigInt.one << 252) +
    BigInt.parse('27742317777372353535851937790883648493');
final BigInt _d =
    (-BigInt.from(121665) * BigInt.from(121666).modInverse(edP)) % edP;
final BigInt _sqrtM1 = BigInt.two.modPow(
  (edP - BigInt.one) ~/ BigInt.from(4),
  edP,
);

final class EdPoint {
  const EdPoint(this.x, this.y);

  final BigInt x;
  final BigInt y;

  bool get isIdentity => x == BigInt.zero && y == BigInt.one;
}

final EdPoint edIdentity = EdPoint(BigInt.zero, BigInt.one);

EdPoint edAdd(EdPoint a, EdPoint b) {
  final t = (_d * a.x * b.x * a.y * b.y) % edP;
  final x = ((a.x * b.y + a.y * b.x) * (BigInt.one + t).modInverse(edP)) % edP;
  final y = ((a.y * b.y + a.x * b.x) * (BigInt.one - t).modInverse(edP)) % edP;
  return EdPoint(x, y);
}

EdPoint edMul(BigInt k, EdPoint p) {
  var r = edIdentity;
  var q = p;
  var n = k;
  while (n > BigInt.zero) {
    if (n.isOdd) {
      r = edAdd(r, q);
    }
    q = edAdd(q, q);
    n >>= 1;
  }
  return r;
}

EdPoint edNeg(EdPoint p) => EdPoint((edP - p.x) % edP, p.y);

BigInt leInt(List<int> b) {
  var v = BigInt.zero;
  for (var i = b.length - 1; i >= 0; i--) {
    v = (v << 8) | BigInt.from(b[i]);
  }
  return v;
}

Uint8List le32(BigInt v) {
  final out = Uint8List(32);
  var n = v;
  for (var i = 0; i < 32; i++) {
    out[i] = (n & BigInt.from(0xff)).toInt();
    n >>= 8;
  }
  return out;
}

/// Đọc điểm lỏng (y lấy mod p, chấp nhận x = 0 bit dấu 1): null nếu không có
/// điểm.
EdPoint? edDecodeLenient(List<int> b) {
  final sign = b[31] >> 7;
  final y = (leInt(b) & ((BigInt.one << 255) - BigInt.one)) % edP;
  final y2 = y * y % edP;
  final x2 = (y2 - BigInt.one) * (_d * y2 + BigInt.one).modInverse(edP) % edP;
  var x = x2.modPow((edP + BigInt.from(3)) ~/ BigInt.from(8), edP);
  if ((x * x - x2) % edP != BigInt.zero) {
    x = x * _sqrtM1 % edP;
  }
  if ((x * x - x2) % edP != BigInt.zero) {
    return null;
  }
  if ((x.isOdd ? 1 : 0) != sign) {
    x = (edP - x) % edP;
  }
  return EdPoint(x, y);
}

Uint8List edEncode(EdPoint p) {
  final out = le32(p.y);
  if (p.x.isOdd) {
    out[31] |= 0x80;
  }
  return out;
}

final EdPoint edBase = edDecodeLenient([0x58, ...List.filled(31, 0x66)])!;

/// Điểm bậc 8: [L]P với P là điểm y nhỏ đầu tiên có thành phần bậc 8.
final EdPoint edOrder8 = () {
  for (var y = 2; y < 200; y++) {
    final p = edDecodeLenient(le32(BigInt.from(y)));
    if (p == null) {
      continue;
    }
    final q = edMul(edL, p);
    if (!edMul(BigInt.from(4), q).isIdentity) {
      return q;
    }
  }
  throw StateError('không tìm được điểm bậc 8');
}();

Uint8List _sha512(List<int> b) =>
    Uint8List.fromList(const DartSha512().hashSync(b).bytes);

/// Vô hướng bí mật a của hạt giống (RFC 8032 mục 5.1.5).
BigInt edSecret(List<int> seed) {
  final h = _sha512(seed).sublist(0, 32);
  h[0] &= 248;
  h[31] &= 127;
  h[31] |= 64;
  return leInt(h);
}

BigInt edChallenge(List<int> r, List<int> pub, List<int> msg) =>
    leInt(_sha512([...r, ...pub, ...msg])) % edL;

BigInt edNonce(String label) =>
    leInt(_sha512('ed25519-nonce/$label'.codeUnits)) % edL;

/// Ký với vô hướng [a], khoá [pub], nonce [r]; R = [r]B + [rTwist].
Uint8List edSignRaw(
  BigInt a,
  List<int> pub,
  BigInt r,
  EdPoint rTwist,
  List<int> msg,
) {
  final rEnc = edEncode(edAdd(edMul(r, edBase), rTwist));
  final k = edChallenge(rEnc, pub, msg);
  final s = (r + k * a) % edL;
  return Uint8List.fromList([...rEnc, ...le32(s)]);
}

/// Khoá bậc hỗn hợp A' = [a]B + T và chữ ký cho [msg]. [plainAccepts]: chọn
/// nonce để k ≡ 0 (mod 8) — khi đó cả bộ kiểm không nhân cofactor cũng nhận.
({Uint8List pub, Uint8List sig}) mixedKeySig(
  List<int> seed,
  List<int> msg,
  String label, {
  required bool plainAccepts,
}) {
  final a = edSecret(seed);
  final pub = edEncode(edAdd(edMul(a, edBase), edOrder8));
  for (var i = 0; i < 1000; i++) {
    final sig = edSignRaw(a, pub, edNonce('$label/$i'), edIdentity, msg);
    final k = edChallenge(sig.sublist(0, 32), pub, msg);
    if ((k % BigInt.from(8) == BigInt.zero) == plainAccepts) {
      return (pub: pub, sig: sig);
    }
  }
  throw StateError('không tìm được nonce');
}

/// Bộ kiểm có nhân cofactor (kiểu ZIP215, đọc lỏng): chỉ để chứng minh các ca
/// dựng ra đúng là ca hai kiểu kiểm thấy khác nhau.
bool cofactoredVerify(List<int> pub, List<int> msg, List<int> sig) {
  final a = edDecodeLenient(pub);
  final r = edDecodeLenient(sig.sublist(0, 32));
  final s = leInt(sig.sublist(32));
  if (a == null || r == null || s >= edL) {
    return false;
  }
  final k = edChallenge(sig.sublist(0, 32), pub, msg);
  final d = edAdd(edAdd(edMul(s, edBase), edNeg(r)), edNeg(edMul(k, a)));
  return edMul(BigInt.from(8), d).isIdentity;
}
