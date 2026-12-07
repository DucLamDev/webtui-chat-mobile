import 'package:uuid/uuid.dart';

import '../domain/ide_web_device_key.dart';
import '../domain/ide_web_owner.dart';
import '../domain/ide_web_ports.dart';
import 'ide_web_serial.dart';

final class IdeWebKeyStatus {
  const IdeWebKeyStatus({required this.key, required this.usable});

  final IdeWebDeviceKey key;
  final bool usable;
}

final class IdeWebRegisteredKey {
  const IdeWebRegisteredKey({
    required this.keyId,
    required this.publicKey,
    required this.hardware,
    required this.proof,
  });

  final String keyId;
  final String publicKey;
  final String hardware;
  final String proof;
}

/// Khoá thiết bị của VPSTTT IDE theo người + máy chủ. Đăng xuất GIỮ khoá (cùng
/// người đăng nhập lại còn dùng Smart OTP); người khác đăng nhập hoặc xoá tài
/// khoản thì xoá hẳn.
final class IdeWebDeviceKeys {
  IdeWebDeviceKeys({
    required IdeWebKeyChip chip,
    required IdeWebKeyMetadataStore store,
    Uuid uuid = const Uuid(),
    DateTime Function()? clock,
  }) : _chip = chip,
       _store = store,
       _uuid = uuid,
       _clock = clock ?? DateTime.now;

  /// Đủ cho xoay khoá cả hai loại; chặn trang tạo khoá vô hạn.
  static const maxKeys = 10;

  final IdeWebKeyChip _chip;
  final IdeWebKeyMetadataStore _store;
  final Uuid _uuid;
  final DateTime Function() _clock;
  final _serial = IdeWebSerial();

  /// Khoá đang tạo dở (chờ sinh trắc).
  final _creating = <String>{};

  Future<IdeWebBiometricState> biometricState() => _chip.biometricState();

  Future<List<IdeWebKeyStatus>> status(IdeWebOwner owner) async {
    final keys = await _serial.run(() => _keysOf(owner));
    return [
      for (final key in keys)
        if (key.ready)
          IdeWebKeyStatus(
            key: key,
            usable:
                !key.invalid &&
                await _chip.isUsable(key.purpose, _alias(owner, key)),
          ),
    ];
  }

  /// Mã khoá mới nhất từng loại, chỉ là gợi ý cho máy chủ.
  Future<String?> hint(IdeWebOwner owner, IdeWebKeyPurpose purpose) async {
    final keys = await _serial.run(() => _keysOf(owner));
    for (final key in keys.reversed) {
      if (key.purpose == purpose && key.ready && !key.invalid) return key.keyId;
    }
    return null;
  }

  /// Cổng mở IDE: [owner] có khoá sinh trắc dùng được (mới nhất) thì hỏi sinh
  /// trắc mạnh qua chính khoá đó, không nhận mã mở máy; lần ký đầu của khoá này
  /// ngay sau đó không hỏi lại. Khoá mất / hỏng thì đánh dấu hỏng (trang thấy
  /// `key_invalid`, lần sau cổng không dùng khoá này nữa). Chỉ còn khoá sinh
  /// trắc đã hỏng thì trả [IdeWebArmResult.keyInvalid] (không hỏi), để cổng xoá
  /// phiên thay vì nhận mã mở máy vào phiên đang sống; trang đăng ký khoá mới
  /// thì cổng dùng lại khoá đó. Không ném lỗi.
  Future<IdeWebArmResult> armForEntry(IdeWebOwner owner, String reason) =>
      _armForEntry(owner, reason, retry: true);

  Future<IdeWebArmResult> _armForEntry(
    IdeWebOwner owner,
    String reason, {
    required bool retry,
  }) async {
    IdeWebDeviceKey? key;
    var hadBroken = false;
    try {
      final keys = await _serial.run(() => _keysOf(owner));
      for (final item in keys.reversed) {
        if (item.purpose != IdeWebKeyPurpose.biometric || !item.ready) continue;
        if (item.invalid) {
          hadBroken = true;
          continue;
        }
        key = item;
        break;
      }
    } on Object {
      // Không đọc được kho: không biết có khoá hay không, coi như quét hỏng.
      return IdeWebArmResult.failed;
    }
    if (key == null) {
      return hadBroken ? IdeWebArmResult.keyInvalid : IdeWebArmResult.noKey;
    }
    final result = await _chip.arm(_alias(owner, key), reason);
    if (result == IdeWebArmResult.keyInvalid) {
      var recorded = true;
      try {
        recorded = await _update(
          owner,
          key.keyId,
          (k) => k.copyWith(invalid: true),
        );
      } on Object {
        // Lần ký sau chip vẫn báo key_invalid.
      }
      // Bản ghi đã mất trong lúc quét: khoá vừa bị khoá mới thay (khoá mới ký
      // đăng nhập, [_dropOlderBiometric]), không phải khoá hỏng. Thử khoá mới
      // nhất một lần thay vì để cổng xoá phiên IDE.
      if (!recorded && retry) {
        return _armForEntry(owner, reason, retry: false);
      }
    }
    return result;
  }

  /// Tạo khoá và ký chuỗi đăng ký. Ký hỏng hoặc [stillWanted] sai thì xoá khoá
  /// vừa tạo (không để lại khoá mồ côi trong chip).
  Future<IdeWebRegisteredKey> create({
    required IdeWebOwner owner,
    required IdeWebKeyPurpose purpose,
    required String origin,
    required String challenge,
    required bool Function() stillWanted,
  }) async {
    final key = IdeWebDeviceKey(
      keyId: _uuid.v4(),
      purpose: purpose,
      createdAt: _clock().toUtc(),
    );
    final alias = _alias(owner, key);
    await _serial.run(() async {
      await _dropOther(owner);
      final keys = await _dropUnfinished(owner, await _keysOf(owner));
      if (keys.length >= maxKeys) throw const IdeWebKeyException('failed');
      await _save(owner, [...keys, key]);
      _creating.add(key.keyId);
    });
    try {
      final created = await _chip.create(purpose, alias);
      if (!stillWanted()) throw const IdeWebKeyException('cancelled');
      final signature = await _chip.sign(
        purpose,
        alias,
        ideWebUtf8(
          ideWebSigningString(
            action: IdeWebSigningAction.register,
            purpose: purpose,
            origin: origin,
            keyId: key.keyId,
            challenge: challenge,
          ),
        ),
      );
      if (!stillWanted()) throw const IdeWebKeyException('cancelled');
      // Bản ghi có thể đã bị xoá (người khác đăng nhập) trong lúc hỏi sinh trắc.
      if (!await _update(owner, key.keyId, (k) => k.copyWith(ready: true))) {
        throw const IdeWebKeyException('cancelled');
      }
      // Không xoá khoá cũ ở đây: máy chủ chưa nhận khoá mới (bật có thể hỏng
      // ở bước sau, ví dụ gõ sai mã 2 lớp). Khoá cũ được dọn ở [sign].
      return IdeWebRegisteredKey(
        keyId: key.keyId,
        publicKey: created.publicKey,
        hardware: created.hardware,
        proof: ideWebBase64Url(signature),
      );
    } on Object {
      await _discard(owner, key);
      rethrow;
    } finally {
      _creating.remove(key.keyId);
    }
  }

  /// Mỗi máy một khoá sinh trắc: khoá [signedKeyId] vừa ký đăng nhập thành
  /// công (máy chủ đã nhận khoá này) thì xoá các khoá sinh trắc tạo TRƯỚC nó
  /// của [owner]; khoá tạo sau giữ nguyên. Trang IDE chỉ nhớ khoá mới nhất (bộ
  /// nhớ trang mất khi đăng xuất), nên khoá cũ để lại sẽ bị trang chờ lấy ra
  /// dùng khi máy chủ đã thu hồi, mỗi lần một khoá, mỗi lần một thẻ "đăng nhập
  /// lại". Không dọn lúc tạo khoá: bật hỏng thì khoá cũ còn dùng được. Khoá xoá
  /// hỏng thì giữ bản ghi (lần ký sau xoá tiếp). Không ném lỗi: chữ ký đã có.
  Future<void> _dropOlderBiometric(
    IdeWebOwner owner,
    String signedKeyId,
  ) async {
    try {
      await _serial.run(() async {
        final keys = await _keysOf(owner);
        // Khoá thêm vào cuối danh sách theo lúc bắt đầu tạo.
        final position = keys.indexWhere((key) => key.keyId == signedKeyId);
        if (position <= 0) return;
        final kept = <IdeWebDeviceKey>[];
        var dropped = false;
        for (final (index, key) in keys.indexed) {
          if (index >= position ||
              key.purpose != IdeWebKeyPurpose.biometric ||
              _creating.contains(key.keyId)) {
            kept.add(key);
            continue;
          }
          try {
            await _chip.delete(key.purpose, _alias(owner, key));
            dropped = true;
          } on Object {
            kept.add(key);
          }
        }
        if (dropped) await _save(owner, kept);
      });
    } on Object {
      // Kho không đọc / ghi được: khoá cũ còn đó, lần ký sau xoá tiếp.
    }
  }

  /// Bỏ khoá tạo dở của lần trước (app bị tắt lúc chờ sinh trắc): trang không
  /// thấy nên không xoá được, để lại sẽ chiếm hết số khoá.
  Future<List<IdeWebDeviceKey>> _dropUnfinished(
    IdeWebOwner owner,
    List<IdeWebDeviceKey> keys,
  ) async {
    final kept = <IdeWebDeviceKey>[];
    for (final key in keys) {
      if (key.ready || _creating.contains(key.keyId)) {
        kept.add(key);
        continue;
      }
      try {
        await _chip.delete(key.purpose, _alias(owner, key));
      } on Object {
        kept.add(key);
      }
    }
    return kept;
  }

  Future<String> sign({
    required IdeWebOwner owner,
    required String keyId,
    required String origin,
    required String challenge,
  }) async {
    final key = await find(owner, keyId);
    if (key == null) throw const IdeWebKeyException('key_missing');
    if (key.invalid) throw const IdeWebKeyException('key_invalid');
    final List<int> signature;
    try {
      signature = await _chip.sign(
        key.purpose,
        _alias(owner, key),
        ideWebUtf8(
          ideWebSigningString(
            action: IdeWebSigningAction.sign,
            purpose: key.purpose,
            origin: origin,
            keyId: key.keyId,
            challenge: challenge,
          ),
        ),
      );
    } on IdeWebKeyException catch (error) {
      if (error.code == 'key_invalid') {
        await _update(owner, keyId, (k) => k.copyWith(invalid: true));
      }
      rethrow;
    }
    // Chỉ lần ký đăng nhập (không phải lần ký `register` lúc tạo khoá): trang
    // chỉ đăng nhập bằng khoá máy chủ đã nhận.
    if (key.purpose == IdeWebKeyPurpose.biometric) {
      await _dropOlderBiometric(owner, key.keyId);
    }
    return ideWebBase64Url(signature);
  }

  /// Khoá đã đăng ký của đúng người này.
  Future<IdeWebDeviceKey?> find(IdeWebOwner owner, String keyId) async {
    final keys = await _serial.run(() => _keysOf(owner));
    for (final key in keys) {
      if (key.keyId == keyId && key.ready) return key;
    }
    return null;
  }

  Future<void> delete(IdeWebOwner owner, String keyId) async {
    final key = await find(owner, keyId);
    if (key == null) throw const IdeWebKeyException('key_missing');
    await _chip.delete(key.purpose, _alias(owner, key));
    await _serial.run(() async {
      final keys = await _keysOf(owner);
      await _save(owner, [
        for (final item in keys)
          if (item.keyId != keyId) item,
      ]);
    });
  }

  /// Người [current] vừa đăng nhập: xoá khoá của người khác (nếu có).
  Future<void> dropOtherOwner(IdeWebOwner current) =>
      _serial.run(() => _dropOther(current));

  /// Tài khoản bị xoá: xoá mọi khoá đang có.
  Future<void> purge() => _serial.run(_purge);

  Future<void> _dropOther(IdeWebOwner current) async {
    final record = await _store.read();
    if (record != null && record.ownerDigest != current.digest) await _purge();
  }

  /// Khoá nào chip chưa xoá được thì giữ lại bản ghi để lần sau xoá tiếp.
  Future<void> _purge() async {
    final record = await _store.read();
    if (record == null) return;
    final left = <IdeWebDeviceKey>[];
    for (final key in record.keys) {
      try {
        await _chip.delete(
          key.purpose,
          ideWebKeyAliasOfDigest(
            ownerDigest: record.ownerDigest,
            purpose: key.purpose,
            keyId: key.keyId,
          ),
        );
      } on Object {
        left.add(key);
      }
    }
    if (left.isEmpty) {
      await _store.clear();
      return;
    }
    await _store.write(
      IdeWebKeyRecord(ownerDigest: record.ownerDigest, keys: left),
    );
    throw const IdeWebKeyException('failed');
  }

  Future<List<IdeWebDeviceKey>> _keysOf(IdeWebOwner owner) async {
    final record = await _store.read();
    if (record == null || record.ownerDigest != owner.digest) return const [];
    return record.keys;
  }

  Future<void> _save(IdeWebOwner owner, List<IdeWebDeviceKey> keys) =>
      _store.write(IdeWebKeyRecord(ownerDigest: owner.digest, keys: keys));

  Future<bool> _update(
    IdeWebOwner owner,
    String keyId,
    IdeWebDeviceKey Function(IdeWebDeviceKey key) change,
  ) => _serial.run(() async {
    final keys = await _keysOf(owner);
    if (!keys.any((key) => key.keyId == keyId)) return false;
    await _save(owner, [
      for (final key in keys) key.keyId == keyId ? change(key) : key,
    ]);
    return true;
  });

  Future<void> _discard(IdeWebOwner owner, IdeWebDeviceKey key) async {
    try {
      await _chip.delete(key.purpose, _alias(owner, key));
      await _serial.run(() async {
        final keys = await _keysOf(owner);
        if (!keys.any((item) => item.keyId == key.keyId)) return;
        await _save(owner, [
          for (final item in keys)
            if (item.keyId != key.keyId) item,
        ]);
      });
    } on Object {
      // Bản ghi chưa `ready` còn đó: không dùng được, đổi người sẽ xoá tiếp.
    }
  }

  String _alias(IdeWebOwner owner, IdeWebDeviceKey key) =>
      ideWebKeyAlias(owner: owner, purpose: key.purpose, keyId: key.keyId);
}
