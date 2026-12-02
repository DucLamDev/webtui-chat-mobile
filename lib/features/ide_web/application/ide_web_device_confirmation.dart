import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/foundation_providers.dart';
import '../../../core/platform/biometric_auth_service.dart';
import 'ide_web_access.dart';

/// Hỏi chủ máy (vân tay / khuôn mặt / mã mở máy) với lời [reason].
typedef IdeDeviceConfirmer =
    Future<DeviceConfirmResult> Function(String reason);

final ideDeviceConfirmerProvider = Provider<IdeDeviceConfirmer>((ref) {
  final service = ref.watch(biometricAuthServiceProvider);
  return (reason) => service.confirmDevice(reason: reason);
});

/// Lần cuối chủ máy được xác nhận trong VPSTTT IDE. Chỉ giữ trong bộ nhớ
/// (tắt app là phải xác nhận lại).
///
/// "Còn hạn" khi lần xác nhận (hoặc lần cuối còn dùng IDE sau khi đã xác nhận)
/// cách đây không quá [window], đo bằng cả hai đồng hồ:
///  - đồng hồ đơn điệu: đổi giờ máy không kéo dài được hạn;
///  - giờ thật: đồng hồ đơn điệu có thể đứng khi máy ngủ, và giờ lùi thì hết hạn.
final class IdeDeviceConfirmation {
  IdeDeviceConfirmation({
    Duration Function()? monotonic,
    DateTime Function()? wall,
    this.window = const Duration(minutes: 5),
  }) : _monotonic = monotonic ?? _defaultMonotonic,
       _wall = wall ?? DateTime.now;

  static final _watch = Stopwatch()..start();
  static Duration _defaultMonotonic() => _watch.elapsed;

  final Duration window;
  final Duration Function() _monotonic;
  final DateTime Function() _wall;
  Duration? _seenMonotonic;
  DateTime? _seenWall;
  int _generation = 0;

  /// Đổi mỗi lần [clear]: màn đang mở so số này để biết lần xác nhận của nó
  /// đã bị xoá (đăng xuất, mất quyền IDE...) hay chưa.
  int get generation => _generation;

  bool get isFresh {
    final seenMonotonic = _seenMonotonic;
    final seenWall = _seenWall;
    if (seenMonotonic == null || seenWall == null) return false;
    final byMonotonic = _monotonic() - seenMonotonic;
    final byWall = _wall().difference(seenWall);
    return byMonotonic >= Duration.zero &&
        byMonotonic <= window &&
        byWall >= Duration.zero &&
        byWall <= window;
  }

  /// Chủ máy vừa xác nhận xong.
  void markConfirmed() {
    _seenMonotonic = _monotonic();
    _seenWall = _wall();
  }

  /// Màn đã xác nhận ở lượt [generation] vừa thôi được dùng (rời màn, xuống
  /// nền): hạn 5 phút tính lại từ lúc này, dù lần xác nhận đã quá 5 phút (người
  /// dùng vẫn cầm máy dùng IDE suốt). Lần xác nhận đã bị xoá thì bỏ qua.
  void markUsed(int generation) {
    if (generation != _generation || _seenMonotonic == null) return;
    markConfirmed();
  }

  void clear() {
    _generation++;
    _seenMonotonic = null;
    _seenWall = null;
  }
}

/// Một bộ đếm cho cả app; xoá khi đăng xuất / đổi tài khoản / đổi máy chủ /
/// mất quyền IDE.
final ideDeviceConfirmationProvider = Provider<IdeDeviceConfirmation>((ref) {
  final confirmation = IdeDeviceConfirmation();
  ref.listen<AsyncValue<String?>>(authAccessTokenProvider, (previous, next) {
    if (next.isLoading) return;
    if (previous?.valueOrNull != next.valueOrNull) confirmation.clear();
  });
  ref.listen<Uri>(activeServerUriProvider, (_, _) => confirmation.clear());
  ref.listen<bool>(ideWebEnabledProvider, (_, enabled) {
    if (!enabled) confirmation.clear();
  });
  return confirmation;
});
