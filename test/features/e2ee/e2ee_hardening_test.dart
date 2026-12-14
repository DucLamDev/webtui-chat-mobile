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

  group('ghép máy: psk của QR đúng 32 byte', () {
    final lv = listOf(doc, 'link').firstWhere((v) => v['eph_priv'] != null);

    LinkQr qrWithPsk(List<int> psk) {
      final qr = parseLinkQr(strOf(lv, 'qr'));
      return LinkQr(
        origin: qr.origin,
        sessionId: qr.sessionId,
        psk: psk,
        bundleHash: qr.bundleHash,
      );
    }

    // HPKE chế độ psk nhận psk từ 32 byte trở lên, nên psk dài hơn phải bị
    // chặn ở lõi chứ không trông vào HPKE.
    for (final n in [31, 33, 64]) {
      test('psk $n byte bị chặn khi mở và khi tạo câu trả lời', () async {
        final qr = qrWithPsk(Uint8List(n)..fillRange(0, n, 7));
        expect(qr.encode, _malformed);
        final self = DeviceSecrets(
          userId: idOf(lv, 'user_id'),
          deviceId: idOf(lv, 'new_device_id'),
          dskSeed: hx(lv, 'new_dsk_seed'),
          dekPrivate: hx(lv, 'new_dek_priv'),
        );
        final own = parseLinkDevice(hx(lv, 'device_record'));
        final resp = LinkResponse(
          header: hx(lv, 'header'),
          enc: hx(lv, 'enc'),
          ciphertext: hx(lv, 'ciphertext'),
        );
        await expectLater(openLinkResponse(self, qr, own, resp), _malformed);
        final good = await openLinkResponse(
          self,
          parseLinkQr(strOf(lv, 'qr')),
          own,
          resp,
        );
        await expectLater(
          sealLinkResponseWithEphemeral(
            qr,
            own,
            good.header,
            good.secrets,
            hx(lv, 'eph_priv'),
          ),
          _malformed,
        );
      });
    }
  });

  group('hàm tra khoá của bên gọi ném lỗi là mismatch', () {
    Never fail(E2eeId u, E2eeId d) => throw StateError('kho khoá lỗi');

    Future<MembershipState> apply(Json v, DeviceKeys keys) => applyMemberships(
      idOf(v, 'workspace_id'),
      idOf(v, 'channel_id'),
      signedLogOf(listOf(v, 'log')),
      keys,
      now: intOf(v, 'now'),
    );

    test('nhật ký thành viên: cả hai cách tra đều ném lỗi', () async {
      final v = _named(doc, 'membership', 'nhóm: chỉ có bản ghi đầu');
      await apply(v, keysFrom(listOf(v, 'devices')));
      await expectLater(
        apply(v, DeviceKeys(current: fail, any: fail)),
        _mismatch,
      );
    });

    test(
      'nhật ký thành viên: `current` ném lỗi vẫn giữ lý do máy đã gỡ',
      () async {
        final iv = listOf(
          doc,
          'invalid',
        ).firstWhere((v) => v['expect'] == 'record_by_removed_device');
        final v = iv['input'] as Json;
        final base = keysFrom(listOf(v, 'devices'));
        final keys = DeviceKeys(
          current: (u, d) => base.current(u, d) ?? fail(u, d),
          any: base.any,
        );
        await expectLater(
          apply(v, keys),
          throwsA(
            isA<E2eeException>()
                .having((e) => e.kind, 'kind', E2eeErrorKind.mismatch)
                .having(
                  (e) => e.reason,
                  'reason',
                  E2eeMismatchReason.recordByRemovedDevice,
                ),
          ),
        );
        // `any` cũng ném lỗi thì chỉ còn là không tìm thấy máy ký.
        await expectLater(
          apply(v, DeviceKeys(current: keys.current, any: fail)),
          throwsA(
            isA<E2eeException>()
                .having((e) => e.kind, 'kind', E2eeErrorKind.mismatch)
                .having((e) => e.reason, 'reason', isNull),
          ),
        );
      },
    );

    test('đợt khoá trong sao lưu: tra máy tạo đợt ném lỗi', () async {
      final bv = listOf(doc, 'backup').first;
      final entry = BackupEntry(
        header: hx(bv, 'header'),
        nonce: hx(bv, 'nonce'),
        ciphertext: hx(bv, 'ciphertext'),
      );
      await expectLater(
        openBackup(
          hx(bv, 'bk'),
          idOf(bv, 'bk_id'),
          idOf(bv, 'user_id'),
          entry,
          fail,
        ),
        _mismatch,
      );
    });

    test('đợt khoá trong gói lịch sử: tra máy tạo đợt ném lỗi', () async {
      final hv = listOf(doc, 'history').first;
      await expectLater(
        openHistory(
          hx(hv, 'hk'),
          idOf(hv, 'recipient_user_id'),
          HistoryBundle(
            header: hx(hv, 'header'),
            nonce: hx(hv, 'nonce'),
            ciphertext: hx(hv, 'ciphertext'),
          ),
          fail,
        ),
        _mismatch,
      );
    });
  });

  group('tệp đúng bội của khối 64 KiB', () {
    // Khối đủ cỡ cuối cùng mang cờ khối cuối, không thêm khối rỗng phía sau
    // (như EncryptFile của bản Go): cỡ bản mã khớp encryptedFileSize.
    for (final n in [fileChunkSize, 2 * fileChunkSize]) {
      test('$n byte', () async {
        final fk = FileKey(key: Uint8List(32), noncePrefix: Uint8List(7));
        final plain = filePattern(n);
        final ct = await encryptFileWithKey(fk, plain);
        expect(ct.length, encryptedFileSize(n));
        expect(ct.length, n + (n ~/ fileChunkSize) * 16);
        expect(await decryptFile(fk, ct), plain);
      });
    }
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
