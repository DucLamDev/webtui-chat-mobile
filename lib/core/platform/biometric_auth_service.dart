import 'dart:convert';

import 'package:flutter/services.dart';

import '../../l10n/app_strings.dart';

/// Lỗi khi tạo / dùng khoá xác nhận trong chip bảo mật.
final class StepKeyException implements Exception {
  const StepKeyException(this.code);

  /// `cancelled | notEnrolled | key_missing | key_invalid | unavailable`.
  final String code;

  bool get cancelled => code == 'cancelled';

  @override
  String toString() => 'StepKeyException($code)';
}

/// Kết quả hỏi chủ máy (vân tay / khuôn mặt / mã mở máy).
enum DeviceConfirmResult {
  ok,
  cancelled,

  /// Máy chưa đặt khoá màn hình (mã / mật mã): không hỏi được.
  noLock,
  unavailable,

  /// VPSTTT IDE: quét sinh trắc qua khoá IDE không được vì trục trặc (nhận mặt
  /// hỏng, sinh trắc khoá tạm, máy lỗi). Phiên giữ nguyên; người dùng chọn thử
  /// lại hoặc tự chọn đăng nhập lại bằng mật khẩu.
  biometricFailed,

  /// VPSTTT IDE: người dùng chọn đăng nhập lại bằng mật khẩu (hoặc khoá hỏng)
  /// mà xoá phiên IDE trên máy chưa xong, nên chưa hỏi mã mở máy.
  resetFailed,
}

/// Cách máy mở khoá nhanh, để nút mở khoá hiện đúng hình và lời.
enum DeviceBiometry {
  faceId,
  touchId,

  /// Android: khuôn mặt (máy không có cảm biến vân tay).
  face,
  fingerprint,

  /// Chưa đăng ký sinh trắc / không biết: hệ thống hỏi mã mở máy.
  none,
}

final class BiometricAuthService {
  const BiometricAuthService();

  /// Loại sinh trắc máy đang dùng được (chỉ để vẽ nút, không dùng để cho qua).
  /// Lỗi kênh coi như [DeviceBiometry.none].
  Future<DeviceBiometry> biometry() async {
    try {
      final value = await _channel.invokeMethod<String>('biometryKind');
      return switch (value) {
        'faceId' => DeviceBiometry.faceId,
        'touchId' => DeviceBiometry.touchId,
        'face' => DeviceBiometry.face,
        'fingerprint' => DeviceBiometry.fingerprint,
        _ => DeviceBiometry.none,
      };
    } on MissingPluginException {
      return DeviceBiometry.none;
    } on PlatformException {
      return DeviceBiometry.none;
    }
  }

  /// Hỏi vân tay / khuôn mặt, cho dùng mã mở máy thay thế (không đổi hộp mở
  /// khoá app của [authenticate]). [credentialOnly]: Android chỉ nhận mã mở máy
  /// (để mở lại sinh trắc mạnh đang tạm khoá; khuôn mặt mức thường không mở
  /// được); iOS đang tạm khoá thì tự hỏi mật mã. Lỗi kênh coi như `unavailable`.
  Future<DeviceConfirmResult> confirmDevice({
    required String reason,
    bool credentialOnly = false,
  }) async {
    try {
      final value = await _channel.invokeMethod<String>('confirmDevice', {
        'reason': reason,
        if (credentialOnly) 'credentialOnly': true,
      });
      return switch (value) {
        'ok' => DeviceConfirmResult.ok,
        'cancelled' => DeviceConfirmResult.cancelled,
        'noLock' => DeviceConfirmResult.noLock,
        _ => DeviceConfirmResult.unavailable,
      };
    } on MissingPluginException {
      return DeviceConfirmResult.unavailable;
    } on PlatformException {
      return DeviceConfirmResult.unavailable;
    }
  }

  static const _channel = MethodChannel('webtui/biometric');

  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> authenticate({String? reason}) async {
    try {
      return await _channel.invokeMethod<bool>('authenticate', {
            'reason':
                reason ??
                tr(
                  'Xác thực để mở khóa WebTUI Chat',
                  'Authenticate to unlock WebTUI Chat',
                ),
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Tạo khoá ký P-256 trong chip bảo mật (mỗi lần ký phải xác nhận). Trả
  /// khoá công khai SPKI DER base64.
  Future<String> createStepKey(String alias) async {
    try {
      final value = await _channel.invokeMethod<String>('createStepKey', {
        'alias': alias,
      });
      if (value == null || value.isEmpty) {
        throw const StepKeyException('unavailable');
      }
      return value;
    } on MissingPluginException {
      throw const StepKeyException('unavailable');
    } on PlatformException catch (error) {
      throw StepKeyException(_stepCode(error));
    }
  }

  /// Xoá khoá xác nhận [alias] (không có thì thôi). Ném [StepKeyException].
  Future<void> deleteStepKey(String alias) async {
    try {
      await _channel.invokeMethod<void>('deleteStepKey', {'alias': alias});
    } on MissingPluginException {
      throw const StepKeyException('unavailable');
    } on PlatformException catch (error) {
      throw StepKeyException(_stepCode(error));
    }
  }

  /// Ký [data] bằng khoá xác nhận; máy hiện hộp vân tay với lời [reason].
  /// Trả chữ ký DER ECDSA-SHA256 base64.
  Future<String> signWithStepKey({
    required String alias,
    required List<int> data,
    required String reason,
  }) async {
    try {
      final value = await _channel.invokeMethod<String>('signWithStepKey', {
        'alias': alias,
        'data': base64Encode(data),
        'reason': reason,
      });
      if (value == null || value.isEmpty) {
        throw const StepKeyException('unavailable');
      }
      return value;
    } on MissingPluginException {
      throw const StepKeyException('unavailable');
    } on PlatformException catch (error) {
      throw StepKeyException(_stepCode(error));
    }
  }

  /// Cổng mở IDE khi đã có khoá xác nhận [alias]: hỏi sinh trắc mức mạnh qua
  /// chính khoá (không nhận mã mở máy). Trả `ok`, `cancelled`, `key_missing`,
  /// `key_invalid`, `locked` (sinh trắc tạm khoá vì sai nhiều lần) hoặc
  /// `unavailable`; lỗi kênh coi như `unavailable`.
  Future<String> armStepKey({
    required String alias,
    required String reason,
  }) async {
    try {
      final value = await _channel.invokeMethod<String>('armStepKey', {
        'alias': alias,
        'reason': reason,
      });
      return switch (value) {
        'ok' ||
        'cancelled' ||
        'key_missing' ||
        'key_invalid' ||
        'locked' => value!,
        _ => 'unavailable',
      };
    } on MissingPluginException {
      return 'unavailable';
    } on PlatformException {
      return 'unavailable';
    }
  }

  static String _stepCode(PlatformException error) => switch (error.code) {
    'cancelled' ||
    'notEnrolled' ||
    'key_missing' ||
    'key_invalid' ||
    'unsupported' ||
    'biometricRequired' => error.code,
    _ => 'unavailable',
  };
}
