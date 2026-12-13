import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart' as pc;
import 'package:webtui_chat/core/security/secure_key_value_store.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_device_keys.dart';
import 'package:webtui_chat/features/ide_web/data/ide_web_stores.dart';
import 'package:webtui_chat/features/ide_web/data/method_channel_ide_web_keys.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_device_key.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_ports.dart';

import 'support/fakes.dart';

/// TC6: khoá thiết bị.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Matcher keyError(String code) =>
      throwsA(isA<IdeWebKeyException>().having((e) => e.code, 'code', code));

  test('véc-tơ thử của hợp đồng', () {
    final v = fixture('sign-vector.json');
    String text(IdeWebSigningAction action, IdeWebKeyPurpose purpose) =>
        ideWebSigningString(
          action: action,
          purpose: purpose,
          origin: v['origin'] as String,
          keyId: v['key_id'] as String,
          challenge: v['challenge'] as String,
        );
    final sign = text(IdeWebSigningAction.sign, IdeWebKeyPurpose.possession);
    expect(sign, v['string_sign']);
    expect('${sha256.convert(utf8.encode(sign))}', v['sha256_sign']);
    final register = text(
      IdeWebSigningAction.register,
      IdeWebKeyPurpose.biometric,
    );
    expect('${sha256.convert(utf8.encode(register))}', v['sha256_register']);
    List<int> decode(String key) =>
        base64Url.decode(base64Url.normalize(v[key] as String));
    final spki = decode('public_key');
    final key = pc.ECPublicKey(
      p256.curve.decodePoint(spki.sublist(spki.length - 65)),
      p256,
    );
    expect(verifyP256(key, sign, decode('signature_example')), isTrue);
    expect(verifyP256(key, '$sign ', decode('signature_example')), isFalse);
  });

  test('challenge: base64url không đệm, 32–64 byte, dạng chuẩn', () {
    String b64(int n) => ideWebBase64Url(List.filled(n, 7));
    expect(isIdeWebChallenge(b64(32)), isTrue);
    expect(isIdeWebChallenge(b64(64)), isTrue);
    for (final bad in [
      b64(31),
      b64(65),
      '${b64(32)}=',
      '${b64(31)}+/',
      '',
      // 43 ký tự nhưng bit thừa khác 0.
      '${'A' * 42}B',
    ]) {
      expect(isIdeWebChallenge(bad), isFalse, reason: bad);
    }
  });

  group('kho khoá', () {
    late FakeKeyChip chip;
    late MemoryKeyStore store;
    late IdeWebDeviceKeys keys;
    setUp(() {
      chip = FakeKeyChip();
      store = MemoryKeyStore();
      keys = IdeWebDeviceKeys(chip: chip, store: store);
    });
    Future<IdeWebRegisteredKey> create([
      IdeWebKeyPurpose purpose = IdeWebKeyPurpose.possession,
      bool Function()? wanted,
    ]) => keys.create(
      owner: testOwner,
      purpose: purpose,
      origin: testOrigin,
      challenge: testChallenge,
      stillWanted: wanted ?? () => true,
    );
    Future<String> signWith(String keyId) => keys.sign(
      owner: testOwner,
      keyId: keyId,
      origin: testOrigin,
      challenge: testChallenge,
    );
    Future<List<String>> keptIds() async => [
      for (final s in await keys.status(testOwner)) s.key.keyId,
    ];

    test('tạo, ký, xoá; alias đúng dạng hợp đồng native', () async {
      final key = await create();
      final alias = chip.keys.keys.single;
      expect(
        alias,
        matches(r'^ideweb\.p\.[0-9a-f]{24}\.[A-Za-z0-9_-]{16,128}$'),
      );
      expect(alias, endsWith(key.keyId));
      expect(
        verifyP256(
          chip.public[alias]!,
          'AppChat-IDE-v1:register\npossession\n$testOrigin\n${key.keyId}\n$testChallenge',
          base64Url.decode(base64Url.normalize(key.proof)),
        ),
        isTrue,
      );
      final signature = await keys.sign(
        owner: testOwner,
        keyId: key.keyId,
        origin: testOrigin,
        challenge: testChallenge,
      );
      expect(signature, isNot(contains('=')));
      expect(
        verifyP256(
          chip.public[alias]!,
          'AppChat-IDE-v1:sign\npossession\n$testOrigin\n${key.keyId}\n$testChallenge',
          base64Url.decode(base64Url.normalize(signature)),
        ),
        isTrue,
      );
      expect(
        await keys.hint(testOwner, IdeWebKeyPurpose.possession),
        key.keyId,
      );
      await keys.delete(testOwner, key.keyId);
      expect(chip.keys, isEmpty);
      expect(await keys.status(testOwner), isEmpty);
    });

    test('khoá của người khác không dùng được', () async {
      final key = await create();
      expect(await keys.status(otherOwner), isEmpty);
      await expectLater(
        keys.sign(
          owner: otherOwner,
          keyId: key.keyId,
          origin: testOrigin,
          challenge: testChallenge,
        ),
        keyError('key_missing'),
      );
      await expectLater(
        keys.delete(otherOwner, key.keyId),
        keyError('key_missing'),
      );
    });

    test('cùng người giữ khoá, người khác đăng nhập thì xoá hẳn', () async {
      await create();
      await keys.dropOtherOwner(testOwner);
      expect(chip.keys, hasLength(1));
      await keys.dropOtherOwner(otherOwner);
      expect(chip.keys, isEmpty);
      expect(store.value, isNull);
    });

    test('chip chưa xoá được thì giữ bản ghi để xoá tiếp', () async {
      await create();
      chip.deleteFails = true;
      await expectLater(keys.purge(), keyError('failed'));
      expect(store.value!.keys, hasLength(1));
      chip.deleteFails = false;
      await keys.purge();
      expect(store.value, isNull);
    });

    test(
      'ký đăng ký bị huỷ / trang đã đổi: không để lại khoá mồ côi',
      () async {
        chip.signError = 'cancelled';
        await expectLater(create(), keyError('cancelled'));
        chip.signError = null;
        await expectLater(
          create(IdeWebKeyPurpose.biometric, () => false),
          keyError('cancelled'),
        );
        expect(chip.keys, isEmpty);
        expect(store.value!.keys, isEmpty);
      },
    );

    test(
      'người khác đăng nhập giữa lúc hỏi sinh trắc: huỷ, xoá khoá',
      () async {
        chip.signGate = Completer<void>();
        final expectation = expectLater(
          create(IdeWebKeyPurpose.biometric),
          throwsA(isA<IdeWebKeyException>()),
        );
        await settle();
        await keys.dropOtherOwner(otherOwner);
        chip.signGate!.complete();
        await expectation;
        expect(chip.keys, isEmpty);
        expect(store.value, isNull);
      },
    );

    test(
      'key_invalid được nhớ; xoay khoá: khoá mới ký đăng nhập thì khoá cũ tự xoá',
      () async {
        final old = await create(IdeWebKeyPurpose.biometric);
        chip.signError = 'key_invalid';
        Future<String> sign() => keys.sign(
          owner: testOwner,
          keyId: old.keyId,
          origin: testOrigin,
          challenge: testChallenge,
        );
        await expectLater(sign(), keyError('key_invalid'));
        chip.signError = null;
        await expectLater(sign(), keyError('key_invalid'));
        expect((await keys.status(testOwner)).single.usable, isFalse);
        expect(await keys.hint(testOwner, IdeWebKeyPurpose.biometric), isNull);
        final fresh = await create(IdeWebKeyPurpose.biometric);
        expect(await keys.status(testOwner), hasLength(2));
        await signWith(fresh.keyId);
        // Khoá cũ đã tự xoá khi khoá mới ký đăng nhập: trang xoá nữa thì nhận
        // key_missing (trang IDE bỏ qua lỗi này khi tự dọn khoá).
        await expectLater(
          keys.delete(testOwner, old.keyId),
          keyError('key_missing'),
        );
        final status = await keys.status(testOwner);
        expect(status.single.key.keyId, fresh.keyId);
        expect(status.single.usable, isTrue);
        expect(chip.keys.keys.single, endsWith(fresh.keyId));
      },
    );

    test(
      'tạo khoá sinh trắc mới (kể cả ký register) không xoá khoá cũ',
      () async {
        // Bật lại có thể hỏng sau bước tạo khoá (gõ sai mã 2 lớp, máy chủ từ
        // chối): khoá cũ phải còn dùng được.
        final first = await create(IdeWebKeyPurpose.biometric);
        final second = await create(IdeWebKeyPurpose.biometric);
        expect(second.proof, isNotEmpty);
        expect(chip.deleted, isEmpty);
        expect(await keptIds(), [first.keyId, second.keyId]);
        expect(await signWith(first.keyId), isNotEmpty);
        expect(chip.deleted, isEmpty);
      },
    );

    test(
      'mỗi máy một khoá sinh trắc: khoá mới ký đăng nhập thì xoá khoá cũ',
      () async {
        final first = await create(IdeWebKeyPurpose.biometric);
        final possession = await create();
        final second = await create(IdeWebKeyPurpose.biometric);
        await signWith(second.keyId);
        expect(
          await keptIds(),
          unorderedEquals([possession.keyId, second.keyId]),
        );
        expect(chip.keys, hasLength(2));
        expect(chip.deleted.single, endsWith(first.keyId));
        expect(chip.keys.keys.any((a) => a.endsWith(first.keyId)), isFalse);
      },
    );

    test('khoá cũ ký đăng nhập: không xoá khoá tạo sau nó', () async {
      final first = await create(IdeWebKeyPurpose.biometric);
      final second = await create(IdeWebKeyPurpose.biometric);
      final third = await create(IdeWebKeyPurpose.biometric);
      await signWith(second.keyId);
      expect(await keptIds(), [second.keyId, third.keyId]);
      expect(chip.deleted.single, endsWith(first.keyId));
    });

    test('khoá giữ máy ký: không xoá khoá nào', () async {
      await create(IdeWebKeyPurpose.biometric);
      final possession = await create();
      await create(IdeWebKeyPurpose.biometric);
      await signWith(possession.keyId);
      expect(chip.deleted, isEmpty);
      expect(await keptIds(), hasLength(3));
    });

    test('xoá khoá cũ hỏng: chữ ký vẫn trả về, lần ký sau xoá tiếp', () async {
      final first = await create(IdeWebKeyPurpose.biometric);
      final second = await create(IdeWebKeyPurpose.biometric);
      chip.deleteFails = true;
      expect(await signWith(second.keyId), isNotEmpty);
      expect(await keptIds(), [first.keyId, second.keyId]);
      chip.deleteFails = false;
      await signWith(second.keyId);
      expect(await keptIds(), [second.keyId]);
      expect(chip.keys.keys.single, endsWith(second.keyId));
      expect(chip.deleted.single, endsWith(first.keyId));
    });

    test(
      'kho lỗi lúc xoá khoá cũ: chữ ký vẫn trả về, khoá mới dùng được',
      () async {
        final first = await create(IdeWebKeyPurpose.biometric);
        final second = await create(IdeWebKeyPurpose.biometric);
        // Chỉ hỏng lần ghi bỏ khoá cũ (bản ghi không còn khoá đầu).
        store.rejectWrite = (record) =>
            !record.keys.any((k) => k.keyId == first.keyId);
        expect(await signWith(second.keyId), isNotEmpty);
        store.rejectWrite = null;
        expect(await keptIds(), contains(second.keyId));
        expect(await keys.armForEntry(testOwner, 'r'), IdeWebArmResult.ok);
        expect(chip.armed.single, endsWith(second.keyId));
      },
    );

    test('khoá sinh trắc đang chờ quét không bị khoá khác ký xoá', () async {
      final gate = chip.createGate = Completer<void>();
      final first = create(IdeWebKeyPurpose.biometric);
      await settle();
      chip.createGate = null;
      final second = await create(IdeWebKeyPurpose.biometric);
      await signWith(second.keyId);
      expect(chip.deleted, isEmpty);
      gate.complete();
      final pending = await first;
      expect(chip.deleted, isEmpty);
      expect(await keptIds(), [pending.keyId, second.keyId]);
    });

    test('khoá tạo dở của lần trước bị dọn, không chiếm chỗ', () async {
      final unfinished = [
        for (var i = 0; i < IdeWebDeviceKeys.maxKeys; i++)
          IdeWebDeviceKey(
            keyId: '6b1f0e3a-8c57-4c8e-9b39-2f1f5b0d7a1$i',
            purpose: IdeWebKeyPurpose.biometric,
            createdAt: DateTime.utc(2026),
          ),
      ];
      await store.write(
        IdeWebKeyRecord(ownerDigest: testOwner.digest, keys: unfinished),
      );
      final fresh = await create();
      expect(chip.deleted, hasLength(IdeWebDeviceKeys.maxKeys));
      expect(store.value!.keys.single.keyId, fresh.keyId);
    });

    test('khoá đang chờ sinh trắc không bị lượt tạo khác dọn', () async {
      chip.createGate = Completer<void>();
      final first = create(IdeWebKeyPurpose.biometric);
      await settle();
      final second = create();
      await settle();
      chip.createGate!.complete();
      await first;
      await second;
      expect(await keys.status(testOwner), hasLength(2));
      expect(chip.deleted, isEmpty);
    });

    test('không vượt số khoá tối đa', () async {
      for (var i = 0; i < IdeWebDeviceKeys.maxKeys; i++) {
        await create();
      }
      await expectLater(create(), keyError('failed'));
      expect(chip.keys, hasLength(IdeWebDeviceKeys.maxKeys));
    });

    group('cổng mở IDE (armForEntry)', () {
      const b = IdeWebKeyPurpose.biometric;
      String aliasOf(String keyId) =>
          chip.keys.keys.singleWhere((alias) => alias.endsWith(keyId));

      test('chưa có khoá sinh trắc: noKey, không hỏi chip', () async {
        await create();
        expect(await keys.armForEntry(testOwner, 'r'), IdeWebArmResult.noKey);
        expect(chip.armed, isEmpty);
      });

      test('dùng khoá sinh trắc mới nhất của đúng người', () async {
        final old = await create(b);
        chip.deleteFails = true; // giữ khoá cũ như dữ liệu của bản app trước
        final newest = await create(b);
        chip.deleteFails = false;
        await create();
        expect(await keys.armForEntry(testOwner, 'r'), IdeWebArmResult.ok);
        expect(chip.armed, [aliasOf(newest.keyId)]);
        expect(chip.armed.single, isNot(aliasOf(old.keyId)));
        expect(await keys.armForEntry(otherOwner, 'r'), IdeWebArmResult.noKey);
      });

      test('khoá hỏng: đánh dấu hỏng, lần sau dùng khoá khác', () async {
        final old = await create(b);
        chip.deleteFails = true; // giữ khoá cũ như dữ liệu của bản app trước
        final newest = await create(b);
        chip.deleteFails = false;
        chip.armResult = IdeWebArmResult.keyInvalid;
        expect(
          await keys.armForEntry(testOwner, 'r'),
          IdeWebArmResult.keyInvalid,
        );
        await expectLater(
          keys.sign(
            owner: testOwner,
            keyId: newest.keyId,
            origin: testOrigin,
            challenge: testChallenge,
          ),
          keyError('key_invalid'),
        );
        chip.armResult = null;
        expect(await keys.armForEntry(testOwner, 'r'), IdeWebArmResult.ok);
        expect(chip.armed.last, aliasOf(old.keyId));
        chip.armResult = IdeWebArmResult.keyInvalid;
        await keys.armForEntry(testOwner, 'r');
        // Chỉ còn khoá hỏng: không lùi về mã mở máy, không hỏi chip.
        chip.armResult = null;
        final asked = chip.armed.length;
        expect(
          await keys.armForEntry(testOwner, 'r'),
          IdeWebArmResult.keyInvalid,
        );
        expect(chip.armed, hasLength(asked));
        // Trang đăng ký khoá mới: cổng dùng khoá đó.
        final fresh = await create(b);
        expect(await keys.armForEntry(testOwner, 'r'), IdeWebArmResult.ok);
        expect(chip.armed.last, aliasOf(fresh.keyId));
      });

      test(
        'ký báo key_invalid: lần mở sau cổng không nhận mã mở máy',
        () async {
          final key = await create(b);
          chip.signError = 'key_invalid';
          await expectLater(
            keys.sign(
              owner: testOwner,
              keyId: key.keyId,
              origin: testOrigin,
              challenge: testChallenge,
            ),
            keyError('key_invalid'),
          );
          expect(
            await keys.armForEntry(testOwner, 'r'),
            IdeWebArmResult.keyInvalid,
          );
          expect(chip.armed, isEmpty);
        },
      );

      test(
        'đang quét thì khoá bị khoá mới thay: thử khoá mới, không báo hỏng',
        () async {
          await create(b);
          final gate = chip.armGate = Completer<void>();
          final result = keys.armForEntry(testOwner, 'r');
          await settle();
          final fresh = await create(b);
          await signWith(fresh.keyId);
          chip.armGate = null;
          gate.complete();
          expect(await result, IdeWebArmResult.ok);
          expect(chip.armed, hasLength(2));
          expect(chip.armed.last, aliasOf(fresh.keyId));
          expect((await keys.status(testOwner)).single.key.invalid, isFalse);
        },
      );

      test('huỷ / không quét được: không đánh dấu hỏng', () async {
        await create(b);
        for (final result in [
          IdeWebArmResult.cancelled,
          IdeWebArmResult.failed,
        ]) {
          chip.armResult = result;
          expect(await keys.armForEntry(testOwner, 'r'), result);
        }
        expect((await keys.status(testOwner)).single.key.invalid, isFalse);
      });
    });
  });

  test('kho bền: đi về đúng, dữ liệu hỏng coi như chưa có', () async {
    final secure = MemorySecureStore();
    final store = SecureIdeWebKeyMetadataStore(secure);
    final key = IdeWebDeviceKey(
      keyId: '6b1f0e3a-8c57-4c8e-9b39-2f1f5b0d7a11',
      purpose: IdeWebKeyPurpose.biometric,
      createdAt: DateTime.utc(2026),
      ready: true,
    );
    await store.write(
      IdeWebKeyRecord(ownerDigest: testOwner.digest, keys: [key]),
    );
    final read = (await store.read())!;
    expect(read.ownerDigest, testOwner.digest);
    expect(read.keys.single.toJson(), key.toJson());
    // Đăng xuất giữ khoá, xoá lượt chờ.
    secure.values[SecureStoreKey.ideWebPending] = 'x';
    await secure.clearSession();
    expect(await store.read(), isNotNull);
    for (final raw in ['', '{', '[]', '{"v":2}', '{"v":1,"owner":"../x"}']) {
      secure.values[SecureStoreKey.ideWebDevice] = raw;
      expect(await store.read(), isNull, reason: raw);
    }
    expect(await SecureIdeWebPendingStore(secure).read(), isNull);
  });

  group('kênh native', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('webtui/ide_web_keys');
    const biometric = MethodChannel('webtui/biometric');
    const chip = MethodChannelIdeWebKeyChip();
    final calls = <MethodCall>[];
    tearDown(() {
      calls.clear();
      messenger
        ..setMockMethodCallHandler(channel, null)
        ..setMockMethodCallHandler(biometric, null);
    });

    test('possession đúng tên hàm, đối số, kiểu', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'createPossessionKey' => {'publicKey': 'pk', 'hardware': 'strongbox'},
          'signPossession' => Uint8List.fromList([1, 2]),
          'keyState' => {'exists': true, 'usable': true, 'hardware': 'tee'},
          _ => null,
        };
      });
      const p = IdeWebKeyPurpose.possession;
      final created = await chip.create(p, 'a');
      expect(created.hardware, 'strongbox');
      expect(await chip.sign(p, 'a', Uint8List.fromList([9])), [1, 2]);
      expect(await chip.isUsable(p, 'a'), isTrue);
      await chip.delete(p, 'a');
      expect(calls.map((c) => c.method), [
        'createPossessionKey',
        'signPossession',
        'keyState',
        'deleteKey',
      ]);
      final args = calls[1].arguments as Map<Object?, Object?>;
      expect(args['data'], isA<Uint8List>());
      expect(args['alias'], 'a');
    });

    test('biometricState: đọc đúng kênh mới, thiếu thì coi như không có, lỗi '
        'đọc thì báo failed', () async {
      List<bool> flags(IdeWebBiometricState s) => [
        s.available,
        s.enrolled,
        s.strong,
      ];
      Object? answer;
      messenger
        ..setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'biometricState');
          return answer;
        })
        // Kênh cũ tính cả sinh trắc yếu: không được hỏi.
        ..setMockMethodCallHandler(biometric, (call) async => true);
      answer = {'available': true, 'enrolled': false, 'strong': true};
      expect(flags(await chip.biometricState()), [true, false, true]);
      answer = null;
      expect(flags(await chip.biometricState()), [false, false, false]);
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'failed'),
      );
      // Lỗi đọc chốc lát không được thành "máy không có sinh trắc" (trang IDE
      // sẽ bỏ Face ID, về form mật khẩu).
      await expectLater(
        chip.biometricState(),
        throwsA(
          isA<IdeWebKeyException>().having((e) => e.code, 'code', 'failed'),
        ),
      );
      await expectLater(
        chip.isUsable(IdeWebKeyPurpose.biometric, 'a'),
        throwsA(isA<IdeWebKeyException>()),
      );
      messenger.setMockMethodCallHandler(channel, null);
      expect(flags(await chip.biometricState()), [false, false, false]);
    });

    test('biometric dùng kênh sẵn có, đổi base64 sang base64url', () async {
      final order = <String>[];
      messenger
        ..setMockMethodCallHandler(biometric, (call) async {
          calls.add(call);
          order.add(call.method);
          return base64.encode([251, 255, 254]);
        })
        ..setMockMethodCallHandler(channel, (call) async {
          order.add(call.method);
          return {'exists': true, 'usable': true, 'hardware': 'strongbox'};
        });
      const b = IdeWebKeyPurpose.biometric;
      final created = await chip.create(b, 'a');
      // Kênh mới chạy trước: iOS dọn khoá bản cài cũ ở lần gọi đầu.
      expect(order, ['keyState', 'createStepKey', 'keyState']);
      expect(created.publicKey, '-__-');
      expect(created.hardware, 'strongbox');
      expect(await chip.sign(b, 'a', Uint8List.fromList([1])), [251, 255, 254]);
      await chip.delete(b, 'a');
      expect(calls.map((c) => c.method), [
        'createStepKey',
        'signWithStepKey',
        'deleteStepKey',
      ]);
    });

    test(
      'arm: đúng tên hàm, đối số; đổi kết quả, lỗi kênh không ném',
      () async {
        Object? answer;
        messenger.setMockMethodCallHandler(biometric, (call) async {
          calls.add(call);
          return answer;
        });
        for (final entry in {
          'ok': IdeWebArmResult.ok,
          'cancelled': IdeWebArmResult.cancelled,
          'locked': IdeWebArmResult.locked,
          'key_missing': IdeWebArmResult.keyInvalid,
          'key_invalid': IdeWebArmResult.keyInvalid,
          'unavailable': IdeWebArmResult.failed,
          'la': IdeWebArmResult.failed,
        }.entries) {
          answer = entry.key;
          expect(await chip.arm('a', 'lời'), entry.value, reason: entry.key);
        }
        answer = null;
        expect(await chip.arm('a', 'lời'), IdeWebArmResult.failed);
        expect(calls.first.method, 'armStepKey');
        expect(calls.first.arguments, {'alias': 'a', 'reason': 'lời'});
        messenger.setMockMethodCallHandler(
          biometric,
          (_) => throw PlatformException(code: 'x'),
        );
        expect(await chip.arm('a', 'lời'), IdeWebArmResult.failed);
        messenger.setMockMethodCallHandler(biometric, null);
        expect(await chip.arm('a', 'lời'), IdeWebArmResult.failed);
      },
    );

    test('đổi mã lỗi', () async {
      for (final entry in {
        'cancelled': 'cancelled',
        'notEnrolled': 'not_enrolled',
        'biometricRequired': 'not_enrolled',
        'key_invalid': 'key_invalid',
        'la': 'failed',
      }.entries) {
        messenger.setMockMethodCallHandler(
          biometric,
          (_) => throw PlatformException(code: entry.key),
        );
        await expectLater(
          chip.sign(IdeWebKeyPurpose.biometric, 'a', Uint8List(1)),
          keyError(entry.value),
        );
      }
      messenger.setMockMethodCallHandler(
        channel,
        (_) => throw PlatformException(code: 'key_missing'),
      );
      await expectLater(
        chip.sign(IdeWebKeyPurpose.possession, 'a', Uint8List(1)),
        keyError('key_missing'),
      );
      messenger.setMockMethodCallHandler(channel, null);
      await expectLater(
        chip.create(IdeWebKeyPurpose.possession, 'a'),
        keyError('unsupported'),
      );
    });
  });
}
