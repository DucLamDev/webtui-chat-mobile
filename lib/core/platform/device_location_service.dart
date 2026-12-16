import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// Lý do không lấy được vị trí (để app báo đúng lời và đúng nút).
enum DeviceLocationProblem {
  /// Người dùng tắt định vị của máy.
  serviceDisabled,

  /// Từ chối quyền lần này (còn xin lại được).
  denied,

  /// Từ chối hẳn: chỉ bật lại được ở Cài đặt của hệ thống.
  deniedForever,

  /// Quá thời gian chờ mà chưa có vị trí.
  timeout,

  /// Lỗi khác của nền tảng.
  unavailable,
}

/// Một lần đo vị trí.
final class DeviceLocationFix {
  const DeviceLocationFix({
    required this.latitude,
    required this.longitude,
    this.accuracyMeters,
  });

  final double latitude;
  final double longitude;
  final double? accuracyMeters;
}

/// Kết quả: có vị trí ([fix]) hoặc lý do ([problem]).
final class DeviceLocationResult {
  const DeviceLocationResult.success(DeviceLocationFix this.fix)
    : problem = null;
  const DeviceLocationResult.failure(DeviceLocationProblem this.problem)
    : fix = null;

  final DeviceLocationFix? fix;
  final DeviceLocationProblem? problem;
}

/// Lấy vị trí hiện tại MỘT lần, chỉ khi người dùng bấm gửi vị trí: xin quyền
/// lúc dùng, không theo dõi nền.
abstract interface class DeviceLocationService {
  Future<DeviceLocationResult> currentPosition();

  /// Mở Cài đặt của app (khi bị từ chối hẳn).
  Future<bool> openAppSettings();

  /// Mở màn bật định vị của máy.
  Future<bool> openLocationSettings();
}

final class GeolocatorDeviceLocationService implements DeviceLocationService {
  const GeolocatorDeviceLocationService({
    this.timeout = const Duration(seconds: 20),
  });

  final Duration timeout;

  @override
  Future<DeviceLocationResult> currentPosition() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const DeviceLocationResult.failure(
          DeviceLocationProblem.serviceDisabled,
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      switch (permission) {
        case LocationPermission.deniedForever:
          return const DeviceLocationResult.failure(
            DeviceLocationProblem.deniedForever,
          );
        case LocationPermission.denied:
        case LocationPermission.unableToDetermine:
          return const DeviceLocationResult.failure(
            DeviceLocationProblem.denied,
          );
        case LocationPermission.whileInUse:
        case LocationPermission.always:
          break;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeout,
        ),
      );
      return DeviceLocationResult.success(
        DeviceLocationFix(
          latitude: position.latitude,
          longitude: position.longitude,
          accuracyMeters: position.accuracy.isFinite && position.accuracy >= 0
              ? position.accuracy
              : null,
        ),
      );
    } on TimeoutException {
      return const DeviceLocationResult.failure(DeviceLocationProblem.timeout);
    } on PermissionDeniedException {
      return const DeviceLocationResult.failure(DeviceLocationProblem.denied);
    } on LocationServiceDisabledException {
      return const DeviceLocationResult.failure(
        DeviceLocationProblem.serviceDisabled,
      );
    } on Object {
      return const DeviceLocationResult.failure(
        DeviceLocationProblem.unavailable,
      );
    }
  }

  @override
  Future<bool> openAppSettings() => _safe(Geolocator.openAppSettings);

  @override
  Future<bool> openLocationSettings() => _safe(Geolocator.openLocationSettings);

  Future<bool> _safe(Future<bool> Function() action) async {
    try {
      return await action();
    } on Object {
      return false;
    }
  }
}
