// Luật khoá và chữ ký Ed25519 của đặc tả E2EE v1, mục 3: khoá / R bậc thấp,
// bậc hỗn hợp, không ở dạng chuẩn và S >= L phải bị chặn trước phương trình
// kiểm, để máy dùng bộ kiểm có hay không nhân cofactor đều cùng kết luận.
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/e2ee/crypto/e2ee_crypto.dart';

import 'support/e2ee_vectors.dart';
import 'support/ed_math.dart';

Matcher _e2eeError(E2eeErrorKind kind) =>
    isA<E2eeException>().having((e) => e.kind, 'kind', kind);

final _malformed = throwsA(_e2eeError(E2eeErrorKind.malformed));
final _signature = throwsA(_e2eeError(E2eeErrorKind.signature));

Uint8List _key(int first, int middle, int last) => Uint8List(32)
  ..fillRange(1, 31, middle)
  ..[0] = first
  ..[31] = last;

/// Bộ kiểm của thư viện, không qua các luật chặn của lõi.
Future<bool> _libraryVerify(List<int> pub, List<int> msg, List<int> sig) =>
    Ed25519().verify(
      msg,
      signature: Signature(
        sig,
        publicKey: SimplePublicKey(pub, type: KeyPairType.ed25519),
      ),
    );

void main() {
  final seed = Uint8List.fromList(List.generate(32, (i) => i * 7 + 1));
  final msg = Uint8List.fromList('bản ghi'.codeUnits);
  final identityKey = Uint8List(32)..[0] = 1;
  final order2Key = _key(0xec, 0xff, 0x7f);
  Uint8List forgedIdentitySig() => Uint8List(64)..[0] = 1;

  test('phép tính Edwards của test khớp thư viện', () async {
    final pub = await ed25519PublicKey(seed);
    expect(toHex(edEncode(edMul(edSecret(seed), edBase))), toHex(pub));
    expect(edMul(edL, edBase).isIdentity, isTrue);
    expect(edMul(BigInt.from(4), edOrder8).isIdentity, isFalse);
    expect(edMul(BigInt.from(8), edOrder8).isIdentity, isTrue);
  });

  test('khoá thật qua, kiểm lại (bộ nhớ đệm) vẫn qua', () async {
    final pub = await ed25519PublicKey(seed);
    checkSigningKey(pub);
    checkSigningKey(pub);
  });

  test('mọi điểm bậc thấp bị từ chối', () {
    for (var i = 1; i <= 8; i++) {
      final p = edEncode(edMul(BigInt.from(i), edOrder8));
      expect(() => checkSigningKey(p), _malformed, reason: '[$i]T');
      // Lần hai đọc từ bộ nhớ đệm, vẫn phải là lỗi.
      expect(() => checkSigningKey(p), _malformed, reason: '[$i]T lần hai');
    }
    expect(() => checkSigningKey(identityKey), _malformed);
    expect(() => checkSigningKey(order2Key), _malformed);
  });

  test('khoá bậc hỗn hợp B + [i]T bị từ chối', () {
    for (var i = 1; i < 8; i++) {
      final mixed = edEncode(edAdd(edBase, edMul(BigInt.from(i), edOrder8)));
      expect(() => checkSigningKey(mixed), _malformed, reason: 'B + [$i]T');
    }
  });

  test('khoá không ở dạng chuẩn bị từ chối', () {
    final nonCanonicalY = Uint8List.fromList(order2Key)..[0] = 0xed; // y = p
    final negZero = Uint8List.fromList(identityKey)..[31] = 0x80;
    final negZeroOrder2 = Uint8List.fromList(order2Key)..[31] |= 0x80;
    Uint8List? largeY;
    for (var y0 = 0; y0 < 19 && largeY == null; y0++) {
      final p = edDecodeLenient(le32(BigInt.from(y0)));
      if (p != null && !edMul(BigInt.from(8), p).isIdentity) {
        largeY = le32(edP + BigInt.from(y0));
      }
    }
    for (final k in [nonCanonicalY, negZero, negZeroOrder2, largeY!]) {
      expect(() => checkSigningKey(k), _malformed, reason: toHex(k));
    }
    expect(() => checkSigningKey(Uint8List(31)), _malformed);
  });

  test('chữ ký giả cho khoá đơn vị bị từ chối', () async {
    await expectLater(
      ed25519Verify(identityKey, msg, forgedIdentitySig()),
      _signature,
    );
  });

  test('chữ ký thật qua', () async {
    final pub = await ed25519PublicKey(seed);
    final good = await ed25519Sign(seed, msg);
    expect(cofactoredVerify(pub, msg, good), isTrue);
    await ed25519Verify(pub, msg, good);
  });

  for (final plainAccepts in [true, false]) {
    test('khoá bậc hỗn hợp, bộ kiểm không nhân cofactor '
        '${plainAccepts ? 'cũng nhận' : 'không nhận'}', () async {
      final m = mixedKeySig(
        seed,
        msg,
        'mixed-$plainAccepts',
        plainAccepts: plainAccepts,
      );
      // Ca dựng ra đúng là ca hai kiểu kiểm có thể thấy khác nhau.
      expect(cofactoredVerify(m.pub, msg, m.sig), isTrue);
      if (plainAccepts) {
        expect(await _libraryVerify(m.pub, msg, m.sig), isTrue);
      }
      expect(() => checkSigningKey(m.pub), _malformed);
      await expectLater(ed25519Verify(m.pub, msg, m.sig), _signature);
    });
  }

  test('R có thành phần bậc thấp bị từ chối', () async {
    final pub = await ed25519PublicKey(seed);
    final sig = edSignRaw(
      edSecret(seed),
      pub,
      edNonce('torsion-r'),
      edOrder8,
      msg,
    );
    expect(cofactoredVerify(pub, msg, sig), isTrue);
    await expectLater(ed25519Verify(pub, msg, sig), _signature);
  });

  test('thư viện chỉ so toạ độ x: chữ ký có R\' = T2 − [t]B được thư viện '
      'nhận, lõi từ chối', () async {
    // cryptography 2.9.0 kiểm [S]B == R' + [k]A nhưng Ed25519Point.equals chỉ
    // so toạ độ x, nên nhận cả khi hai vế là "cặp đôi cùng x" (x, y) / (x, −y)
    // = P / −P + T2 (T2 = điểm bậc 2). Dựng: R' = T2 − [t]B, k = H(R' ‖ A ‖ M),
    // S = t − k·a; khi đó R' + [k]A = T2 − [S]B, cùng x với [S]B. R' có thành
    // phần bậc 2 nên lõi phải báo `signature`.
    final pub = await ed25519PublicKey(seed);
    final a = edSecret(seed);
    final t = edNonce('same-x');
    final order2 = EdPoint(BigInt.zero, edP - BigInt.one);
    final rTwin = edAdd(order2, edNeg(edMul(t, edBase)));
    final rEnc = edEncode(rTwin);
    final k = edChallenge(rEnc, pub, msg);
    final s = (t - k * a) % edL;
    final sig = Uint8List.fromList([...rEnc, ...le32(s)]);
    final left = edMul(s, edBase);
    final right = edAdd(rTwin, edMul(k, edDecodeLenient(pub)!));
    // Hai vế cùng x, khác y: đúng là cặp đôi (x, y) / (x, −y).
    expect(right.x, left.x);
    expect(right.y, (edP - left.y) % edP);
    expect(right.y, isNot(left.y));
    // Đúng là ca lỗi của thư viện: bộ kiểm có nhân cofactor không nhận.
    expect(await _libraryVerify(pub, msg, sig), isTrue);
    expect(cofactoredVerify(pub, msg, sig), isFalse);
    await expectLater(ed25519Verify(pub, msg, sig), _signature);
  });

  test('R là điểm đơn vị (ghi chuẩn, S = k·a) bị từ chối', () async {
    // R = điểm đơn vị, S = k·a: [S]B = [k]A = R + [k]A nên bộ kiểm của thư
    // viện và bộ có nhân cofactor đều nhận, bộ kiểm kiểu libsodium thì không.
    // Người ký thật không ra R này nên lõi cấm hẳn.
    final pub = await ed25519PublicKey(seed);
    final r = edEncode(edIdentity);
    expect(toHex(r), toHex(identityKey));
    final s = (edChallenge(r, pub, msg) * edSecret(seed)) % edL;
    final sig = Uint8List.fromList([...r, ...le32(s)]);
    expect(cofactoredVerify(pub, msg, sig), isTrue);
    expect(await _libraryVerify(pub, msg, sig), isTrue);
    await expectLater(ed25519Verify(pub, msg, sig), _signature);
  });

  test('R là điểm đơn vị ghi không chuẩn bị từ chối', () async {
    final pub = await ed25519PublicKey(seed);
    final r = le32(edP + BigInt.one);
    final s = (edChallenge(r, pub, msg) * edSecret(seed)) % edL;
    final sig = Uint8List.fromList([...r, ...le32(s)]);
    expect(cofactoredVerify(pub, msg, sig), isTrue);
    await expectLater(ed25519Verify(pub, msg, sig), _signature);
  });

  test('S >= L bị từ chối', () async {
    final pub = await ed25519PublicKey(seed);
    final good = await ed25519Sign(seed, msg);
    final s = leInt(good.sublist(32)) + edL;
    final bad = Uint8List.fromList([...good.sublist(0, 32), ...le32(s)]);
    await expectLater(ed25519Verify(pub, msg, bad), _signature);
  });

  test('sai độ dài bị từ chối', () async {
    final pub = await ed25519PublicKey(seed);
    final good = await ed25519Sign(seed, msg);
    await expectLater(ed25519Verify(pub, msg, good.sublist(0, 63)), _signature);
    await expectLater(ed25519Verify(pub.sublist(0, 31), msg, good), _signature);
  });
}
