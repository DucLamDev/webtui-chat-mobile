import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/security/protected_data_gate.dart';

/// Keychain iPhone chế độ "khi mở khoá": máy khoá thì mọi lệnh ném lỗi -25308
/// (plugin trả `PlatformException`), không trả `null`.
final class _FakeLockingKeychain {
  _FakeLockingKeychain({required this.locked});

  bool locked;
  int reads = 0;

  Future<String?> read(String key) async {
    reads++;
    if (locked) {
      throw PlatformException(
        code: 'Unexpected security result code',
        message: 'Code: -25308, Message: User interaction is not allowed.',
      );
    }
    return key == 'snapshot' ? 'phiên đã lưu' : null;
  }
}

void main() {
  group('ProtectedDataGate', () {
    test('nền tảng không có khoá dữ liệu (null) hoặc hỏi lỗi: coi như đọc '
        'được, không bao giờ chờ mãi', () async {
      expect(
        await ProtectedDataGate(probe: () async => null).isAvailable(),
        isTrue,
      );
      expect(
        await ProtectedDataGate(
          probe: () async => throw MissingPluginException(),
        ).isAvailable(),
        isTrue,
      );
      expect(
        await ProtectedDataGate(probe: () async => false).isAvailable(),
        isFalse,
      );
    });

    test('chờ tới khi máy mở khoá rồi mới trả về', () async {
      final answers = [false, false, true];
      var asked = 0;
      final gate = ProtectedDataGate(
        probe: () async => answers[asked++],
        pollInterval: Duration.zero,
      );

      await gate.waitUntilAvailable();

      expect(asked, 3);
    });
  });

  // Lỗi màn trắng: app đã tắt, push VoIP mở app lúc iPhone đang khoá, lệnh
  // keychain đầu tiên của bước khởi động ném lỗi nên app không bao giờ dựng.
  group('khởi động khi iPhone đang khoá', () {
    test('máy khoá: không chạm keychain, mở khoá xong mới đọc và đọc '
        'đúng phiên đã lưu', () async {
      final keychain = _FakeLockingKeychain(locked: true);
      var probes = 0;
      final gate = ProtectedDataGate(
        probe: () async {
          probes++;
          // Người dùng mở khoá máy sau vài lần app hỏi.
          if (probes == 3) keychain.locked = false;
          return !keychain.locked;
        },
        pollInterval: Duration.zero,
      );

      final value = await gate.run(() => keychain.read('snapshot'));

      expect(value, 'phiên đã lưu');
      expect(keychain.reads, 1, reason: 'không đọc keychain khi máy còn khoá');
    });

    test('máy khoá lại giữa chừng: chờ mở khoá rồi chạy lại cả bước', () async {
      final keychain = _FakeLockingKeychain(locked: false);
      var probes = 0;
      var attempts = 0;
      final gate = ProtectedDataGate(
        probe: () async {
          probes++;
          if (probes == 4) keychain.locked = false;
          return !keychain.locked;
        },
        pollInterval: Duration.zero,
      );

      final value = await gate.run(() async {
        attempts++;
        // Lần đầu: máy khoá ngay sau khi bước khởi động bắt đầu.
        if (attempts == 1) keychain.locked = true;
        return keychain.read('snapshot');
      });

      expect(value, 'phiên đã lưu');
      expect(attempts, 2);
    });

    test('lỗi khi máy đang mở khoá là lỗi thật: báo ngay để hiện màn Thử '
        'lại, không chạy vòng', () async {
      var attempts = 0;
      final gate = ProtectedDataGate(
        probe: () async => true,
        pollInterval: Duration.zero,
      );

      await expectLater(
        gate.run<String>(() async {
          attempts++;
          throw PlatformException(code: 'Unexpected security result code');
        }),
        throwsA(isA<PlatformException>()),
      );
      expect(attempts, 1);
    });
  });
}
