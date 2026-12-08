// Các luật chặn thêm của lõi (đặc tả E2EE v1): khoá chủ đổi là lỗi riêng, mọi
// khoá đúng độ dài cố định như mảng [N]byte của bản Go, API công khai tự sinh
// khoá / nonce, bộ thử chặn trường JSON lạ.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/e2ee/crypto/e2ee_crypto.dart';
import 'package:webtui_chat/features/e2ee/crypto/testing.dart';

import 'support/e2ee_vectors.dart';

Matcher _e2eeError(E2eeErrorKind kind) =>
    isA<E2eeException>().having((e) => e.kind, 'kind', kind);

final _malformed = throwsA(_e2eeError(E2eeErrorKind.malformed));
final _mismatch = throwsA(_e2eeError(E2eeErrorKind.mismatch));

Json _named(Json doc, String group, String name) =>
    listOf(doc, group).firstWhere((v) => v['name'] == name);

Json _firstWhere(Json doc, String group, bool Function(Json v) test) =>
    listOf(doc, group).firstWhere(test);

void main() {
  final doc = loadVectors();

  group('khoá chủ đổi là lỗi, không phải cờ', () {
    final update = _firstWhere(
      doc,
      'device_list',
      (v) => v['expect_update'] == 'key_changed' && v['chain'] == null,
    );
    final chained = _firstWhere(
      doc,
      'device_list',
      (v) => v['expect_update'] == 'key_changed' && v['chain'] != null,
    );

    test('checkDeviceListUpdate ném E2eeKeyChangedException kèm '
        'danh sách mới', () async {
      final prevRecord = hx(update['previous'] as Json, 'record');
      final prev = await verifyDeviceList(
        prevRecord,
        hx(update['previous'] as Json, 'signature'),
      );
      final record = hx(update, 'record');
      final next = await verifyDeviceList(record, hx(update, 'signature'));
      Object? caught;
      try {
        checkDeviceListUpdate(prev, prevRecord, next, record);
      } on E2eeKeyChangedException catch (e) {
        caught = e;
        expect(e.kind, E2eeErrorKind.keyChanged);
        expect(e.lists, hasLength(1));
        expect(e.latest.seq, next.seq);
        expect(toHex(e.latest.umkPub), toHex(next.umkPub));
      }
      expect(caught, isNotNull, reason: 'khoá chủ đổi phải ném lỗi');
      // Cùng bản ghi đã tin: không lỗi.
      checkDeviceListUpdate(prev, prevRecord, prev, prevRecord);
    });

    test('checkDeviceListChain ném kèm cả chuỗi đã kiểm', () async {
      final chain = [
        for (final c in listOf(chained, 'chain')) signedOf(c),
        SignedRecord(hx(chained, 'record'), hx(chained, 'signature')),
      ];
      await expectLater(
        checkDeviceListChain(signedOf(chained['previous'] as Json), chain),
        throwsA(
          isA<E2eeKeyChangedException>()
              .having((e) => e.lists.length, 'số danh sách', chain.length)
              .having(
                (e) => toHex(e.latest.umkPub),
                'khoá chủ mới nhất',
                toHex(hx(chained, 'umk_pub')),
              ),
        ),
      );
    });

    test('lỗi khác phía sau chuỗi vẫn báo trước khoá chủ đổi', () async {
      final previous = signedOf(chained['previous'] as Json);
      final chain = [
        for (final c in listOf(chained, 'chain')) signedOf(c),
        SignedRecord(hx(chained, 'record'), hx(chained, 'signature')),
        // Danh sách cũ nối sau danh sách mới nhất: chuỗi bị đứt.
        previous,
      ];
      await expectLater(checkDeviceListChain(previous, chain), _mismatch);
      await expectLater(
        checkDeviceListChain(previous, chain),
        throwsA(isNot(isA<E2eeKeyChangedException>())),
      );
    });
  });

  group('khoá AES chỉ 32 byte', () {
    final v = _firstWhere(doc, 'message', (v) => v['preview'] != null);

    test('cặp khoá 16 + 48 byte (cùng cam kết) không mở được tin bị báo '
        'cáo', () async {
      final em = EncryptedMessage(
        header: hx(v, 'header'),
        signature: hx(v, 'signature'),
        body: hx(v, 'body'),
        preview: hxOpt(v, 'preview'),
      );
      final pub = hx(v, 'sender_dsk_pub');
      final both = Uint8List.fromList([
        ...hx(v, 'body_key'),
        ...hx(v, 'preview_key'),
      ]);
      // Cặp đúng mở được.
      await openReportedMessage(pub, em, both.sublist(0, 32), both.sublist(32));
      // Cùng chuỗi byte ghép lại nên cùng cam kết, nhưng sai độ dài.
      await expectLater(
        openReportedMessage(pub, em, both.sublist(0, 16), both.sublist(16)),
        _mismatch,
      );
      await expectLater(
        openReportedMessage(pub, em, both.sublist(0, 48), both.sublist(48)),
        _mismatch,
      );
      expect(
        () => messageKeyCommit(both.sublist(0, 16), both.sublist(16)),
        _malformed,
      );
    });

    test('khoá nhóm sai độ dài bị chặn', () {
      final e = parseEpoch(hx(listOf(doc, 'epoch').first, 'record'));
      final gk = hx(listOf(doc, 'epoch').first, 'gk');
      e.checkKey(gk);
      expect(() => e.checkKey(gk.sublist(0, 16)), _mismatch);
      expect(
        () => epochCommit(
          gk.sublist(0, 16),
          e.workspaceId,
          e.channelId,
          e.epochId,
        ),
        _malformed,
      );
      final h = parseMessageHeader(hx(v, 'header'));
      expect(() => messageKeys(hx(v, 'gk').sublist(0, 16), h), _malformed);
    });

    test('khoá gói lịch sử 16 byte: không mở, không tạo được', () async {
      final hv = listOf(doc, 'history').first;
      final bundle = HistoryBundle(
        header: hx(hv, 'header'),
        nonce: hx(hv, 'nonce'),
        ciphertext: hx(hv, 'ciphertext'),
      );
      final lookup = lookupFrom(listOf(hv, 'devices'), withRemoved: true);
      final recipient = idOf(hv, 'recipient_user_id');
      final opened = await openHistory(hx(hv, 'hk'), recipient, bundle, lookup);
      await expectLater(
        openHistory(hx(hv, 'hk').sublist(0, 16), recipient, bundle, lookup),
        throwsA(_e2eeError(E2eeErrorKind.decrypt)),
      );
      await expectLater(
        sealHistoryWithKey(
          opened.header,
          opened.items,
          hx(hv, 'hk').sublist(0, 16),
          hx(hv, 'nonce'),
        ),
        _malformed,
      );
    });
  });

  group('độ dài cố định như mảng của bản Go', () {
    final ss = _named(doc, 'secret_storage', 'kho bí mật của alice');

    test('kho bí mật: khoá sao lưu / hạt giống 16 byte không tạo được', () {
      expect(
        () => SecretStorageContent(
          umkSeed: hx(ss, 'umk_seed'),
          bk: hx(ss, 'bk').sublist(0, 16),
          bkId: idOf(ss, 'bk_id'),
        ),
        _malformed,
      );
      expect(
        () => SecretStorageContent(
          umkSeed: hx(ss, 'umk_seed').sublist(0, 16),
          bk: hx(ss, 'bk'),
          bkId: idOf(ss, 'bk_id'),
        ),
        _malformed,
      );
    });

    test('kho bí mật: mã khôi phục sai độ dài bị chặn', () async {
      final rc = hx(ss, 'recovery_code');
      final userId = idOf(ss, 'user_id');
      expect(() => recoveryKey(rc.sublist(0, 15), userId), _malformed);
      expect(() => recoveryKey([...rc, 0], userId), _malformed);
      await expectLater(
        sealSecretStorage(
          rc.sublist(0, 15),
          SecretStorageHeader(
            userId: userId,
            storageId: idOf(ss, 'storage_id'),
            createdAt: 1,
          ),
          SecretStorageContent(
            umkSeed: hx(ss, 'umk_seed'),
            bk: hx(ss, 'bk'),
            bkId: idOf(ss, 'bk_id'),
          ),
        ),
        _malformed,
      );
    });

    test('ghép máy: khoá chủ / khoá sao lưu / hạt giống sai độ dài', () {
      final lv = listOf(doc, 'link').first;
      LinkSecrets secrets({
        List<int>? umkPub,
        List<int>? umkSeed,
        List<int>? bk,
      }) => LinkSecrets(
        umkPub: umkPub ?? hx(lv, 'umk_pub'),
        umkSeed: umkSeed,
        bk: bk ?? hx(lv, 'bk'),
        bkId: idOf(lv, 'bk_id'),
        deviceList: hx(lv, 'device_list'),
        deviceListSignature: hx(lv, 'device_list_signature'),
      );
      secrets();
      expect(() => secrets(bk: hx(lv, 'bk').sublist(0, 16)), _malformed);
      expect(
        () => secrets(umkPub: hx(lv, 'umk_pub').sublist(0, 31)),
        _malformed,
      );
      expect(() => secrets(umkSeed: Uint8List(16)), _malformed);
    });

    test('sao lưu: khoá nhóm / khoá sao lưu sai độ dài', () async {
      final bv = listOf(doc, 'backup').first;
      expect(
        () => BackupContent(
          gk: hx(bv, 'gk').sublist(0, 16),
          epochRecord: hx(bv, 'epoch_record'),
          epochSignature: hx(bv, 'epoch_signature'),
        ),
        _malformed,
      );
      final h = parseBackupHeader(hx(bv, 'header'));
      final c = BackupContent(
        gk: hx(bv, 'gk'),
        epochRecord: hx(bv, 'epoch_record'),
        epochSignature: hx(bv, 'epoch_signature'),
      );
      await expectLater(
        sealBackup(hx(bv, 'bk').sublist(0, 16), h, c),
        _malformed,
      );
      expect(() => backupKey(hx(bv, 'bk').sublist(0, 16)), _malformed);
    });

    test('gói lịch sử: khoá nhóm sai độ dài không tạo được mục', () {
      final item = listOf(listOf(doc, 'history').first, 'items').first;
      expect(
        () => HistoryItem(
          epochRecord: hx(item, 'epoch_record'),
          epochSignature: hx(item, 'epoch_signature'),
          gk: hx(item, 'gk').sublist(0, 16),
        ),
        _malformed,
      );
    });

    test('mã an toàn: khoá chủ sai độ dài', () {
      final sv = listOf(doc, 'safety_number').first;
      final umk = hx(sv, 'umk_a');
      expect(
        () => fingerprint(idOf(sv, 'user_a'), umk.sublist(0, 31)),
        _malformed,
      );
      expect(
        () => safetyNumber(
          idOf(sv, 'user_a'),
          [...umk, 0],
          idOf(sv, 'user_b'),
          hx(sv, 'umk_b'),
        ),
        _malformed,
      );
    });
  });

  group('API công khai tự sinh khoá', () {
    test('encryptFile mỗi lần một khoá tệp mới', () async {
      final plain = filePattern(100);
      final a = await encryptFile(plain);
      final b = await encryptFile(plain);
      expect(toHex(a.key.key), isNot(toHex(b.key.key)));
      expect(toHex(a.ciphertext), isNot(toHex(b.ciphertext)));
      expect(await decryptFile(a.key, a.ciphertext), plain);
      expect(await decryptFile(b.key, b.ciphertext), plain);
    });
  });

  group('bộ thử chặn trường JSON lạ', () {
    test('trường lạ ở cấp mục và trong object lồng bị phát hiện', () {
      final v = Json.from(listOf(doc, 'device_list').last);
      checkKnownFields('device_list', v);
      expect(
        () => checkKnownFields('device_list', {...v, 'expect_updat': 'ok'}),
        throwsA(isA<VectorOutputError>()),
      );
      final devices = [
        {...listOf(v, 'devices').first, 'removed': true},
      ];
      expect(
        () => checkKnownFields('device_list', {...v, 'devices': devices}),
        throwsA(isA<VectorOutputError>()),
      );
      expect(
        () => checkKnownFields('device_list', {
          ...v,
          'previous': {...v['previous'] as Json, 'sig': ''},
        }),
        throwsA(isA<VectorOutputError>()),
      );
    });

    test('ca tấn công có trường lạ không đạt được "expect"', () async {
      final iv = listOf(
        doc,
        'invalid',
      ).firstWhere((iv) => iv['check'] == 'message');
      final bad = {
        ...iv,
        'input': {...iv['input'] as Json, 'gk_typo': '00'},
      };
      final err = await capture(() => runInvalid(bad));
      expect(err, isA<VectorOutputError>());
      expect(unknownTopLevelFields({...doc, 'lạ': 1}), ['lạ']);
    });
  });
}
