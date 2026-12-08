// Dữ liệu thử chính thức RFC 8032 (Ed25519) và RFC 9180 (HPKE), cùng các ca
// HPKE sai ngữ cảnh (đặc tả E2EE v1, mục 3 và 4).
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/e2ee/crypto/e2ee_crypto.dart';
import 'package:webtui_chat/features/e2ee/crypto/testing.dart';

import 'support/e2ee_vectors.dart';

Matcher _e2eeError(E2eeErrorKind kind) =>
    isA<E2eeException>().having((e) => e.kind, 'kind', kind);

void main() {
  final doc = loadVectors();

  group('RFC 8032', () {
    final vectors = loadFixtureList('ed25519-rfc8032.json').cast<Json>();

    test('bộ dữ liệu thử trong tệp chung trùng tệp RFC', () {
      expect(vectors, hasLength(3));
      expect(doc['ed25519_rfc8032'], vectors);
    });

    for (final v in vectors) {
      test('${v['name']}', () async {
        final seed = hx(v, 'seed');
        final msg = hx(v, 'message');
        expect(toHex(await ed25519PublicKey(seed)), v['public_key']);
        expect(toHex(await ed25519Sign(seed, msg)), v['signature']);
        await ed25519Verify(hx(v, 'public_key'), msg, hx(v, 'signature'));
      });
    }
  });

  group('RFC 9180', () {
    final vectors = loadFixtureList('hpke-rfc9180.json').cast<Json>();

    test('đủ 4 bộ base / psk × AES-128 / AES-256', () {
      expect(vectors, hasLength(4));
      expect(doc['hpke_rfc9180'], vectors);
    });

    for (final v in vectors) {
      final mode = intOf(v, 'mode');
      final aead = intOf(v, 'aead_id');
      test('mode $mode aead $aead', () async {
        expect(intOf(v, 'kem_id'), 0x20);
        expect(intOf(v, 'kdf_id'), 0x01);
        final suite = aead == 1 ? HpkeSuite.aes128 : HpkeSuite.v1;
        final skE = hpkeDeriveKeyPair(hx(v, 'ikmE'));
        final skR = hpkeDeriveKeyPair(hx(v, 'ikmR'));
        expect(toHex(skE), v['skEm']);
        expect(toHex(await x25519PublicKey(skE)), v['pkEm']);
        expect(toHex(skR), v['skRm']);
        expect(toHex(await x25519PublicKey(skR)), v['pkRm']);

        final encap = await hpkeEncap(skE, await x25519PublicKey(skR));
        expect(toHex(encap.enc), v['enc']);
        expect(toHex(encap.sharedSecret), v['shared_secret']);

        final psk = hx(v, 'psk');
        final pskId = hx(v, 'psk_id');
        final info = hx(v, 'info');
        final ctx = suite.keySchedule(
          mode,
          encap.sharedSecret,
          info,
          psk: psk,
          pskId: pskId,
        );
        expect(toHex(ctx.keyScheduleContext), v['key_schedule_context']);
        expect(toHex(ctx.secret), v['secret']);
        expect(toHex(ctx.key), v['key']);
        expect(toHex(ctx.baseNonce), v['base_nonce']);
        expect(toHex(ctx.exporterSecret), v['exporter_secret']);

        // Mỗi ngữ cảnh chỉ mã hoá một lần: so bản mã đầu tiên (nonce = base).
        final first = listOf(v, 'encryptions').first;
        expect(first['nonce'], v['base_nonce']);
        final aad = hx(first, 'aad');
        final pt = hx(first, 'pt');
        expect(toHex(await ctx.seal(aad, pt)), first['ct']);
        // Lần mã hoá thứ hai sẽ dùng lại đúng nonce: bị chặn.
        expect(() => ctx.seal(aad, pt), throwsStateError);
        final opened = await suite.open(
          mode,
          skR,
          encap.enc,
          info,
          aad,
          hx(first, 'ct'),
          psk: psk,
          pskId: pskId,
        );
        expect(opened, pt);

        // Dựng lại cả bản mã từ khoá tạm.
        final sealed = await suite.sealWithEphemeral(
          mode,
          skE,
          await x25519PublicKey(skR),
          info,
          aad,
          pt,
          psk: psk,
          pskId: pskId,
        );
        expect(toHex(sealed.enc), v['enc']);
        expect(toHex(sealed.ciphertext), first['ct']);
      });
    }
  });

  group('HPKE sai ngữ cảnh', () {
    final skR = hpkeDeriveKeyPair(Uint8List.fromList('người nhận'.codeUnits));
    final psk = Uint8List(32)..fillRange(0, 32, 7);
    final pskId = Uint8List.fromList('phien'.codeUnits);
    final info = Uint8List.fromList('info'.codeUnits);
    final aad = Uint8List.fromList('aad'.codeUnits);

    test('sai psk / info / chế độ đều không mở được', () async {
      final pkR = await x25519PublicKey(skR);
      final sealed = await hpkeSealPsk(pkR, info, aad, [1, 2, 3], psk, pskId);
      expect(
        await hpkeOpenPsk(
          skR,
          sealed.enc,
          info,
          aad,
          sealed.ciphertext,
          psk,
          pskId,
        ),
        [1, 2, 3],
      );
      final wrongPsk = Uint8List(32)..fillRange(0, 32, 8);
      await expectLater(
        hpkeOpenPsk(
          skR,
          sealed.enc,
          info,
          aad,
          sealed.ciphertext,
          wrongPsk,
          pskId,
        ),
        throwsA(_e2eeError(E2eeErrorKind.decrypt)),
      );
      await expectLater(
        hpkeOpenPsk(
          skR,
          sealed.enc,
          Uint8List.fromList('info khác'.codeUnits),
          aad,
          sealed.ciphertext,
          psk,
          pskId,
        ),
        throwsA(_e2eeError(E2eeErrorKind.decrypt)),
      );
      await expectLater(
        hpkeOpenBase(skR, sealed.enc, info, aad, sealed.ciphertext),
        throwsA(_e2eeError(E2eeErrorKind.decrypt)),
      );
    });

    test('psk 16 byte bị từ chối (RFC 9180 đòi >= 32 byte)', () async {
      await expectLater(
        hpkeSealPsk(
          await x25519PublicKey(skR),
          info,
          aad,
          [1],
          psk.sublist(0, 16),
          pskId,
        ),
        throwsArgumentError,
      );
    });

    test('khoá nhận bậc thấp (toàn 0): DH toàn 0 bị từ chối', () async {
      await expectLater(
        hpkeSealBase(Uint8List(32), info, aad, [1]),
        throwsA(isA<E2eeException>()),
      );
      // Phía nhận: enc toàn 0 cũng cho DH toàn 0.
      await expectLater(
        hpkeOpenBase(skR, Uint8List(32), info, aad, Uint8List(17)),
        throwsA(_e2eeError(E2eeErrorKind.decrypt)),
      );
    });
  });
}
