import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/platform/biometric_auth_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('webtui/biometric');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  void answer(Object? Function(MethodCall call) handler) => messenger
      .setMockMethodCallHandler(channel, (call) async => handler(call));

  test('đọc đúng loại sinh trắc máy báo', () async {
    const cases = {
      'faceId': DeviceBiometry.faceId,
      'touchId': DeviceBiometry.touchId,
      'face': DeviceBiometry.face,
      'fingerprint': DeviceBiometry.fingerprint,
      'none': DeviceBiometry.none,
      'opticId': DeviceBiometry.none,
    };
    for (final MapEntry(key: raw, value: kind) in cases.entries) {
      final calls = <String>[];
      answer((call) {
        calls.add(call.method);
        return raw;
      });
      expect(await const BiometricAuthService().biometry(), kind, reason: raw);
      expect(calls, ['biometryKind']);
    }
  });

  test('kênh lỗi / máy chưa có lệnh: coi như không có sinh trắc', () async {
    answer((_) => throw PlatformException(code: 'x'));
    expect(await const BiometricAuthService().biometry(), DeviceBiometry.none);
    messenger.setMockMethodCallHandler(channel, null);
    expect(await const BiometricAuthService().biometry(), DeviceBiometry.none);
  });
}
