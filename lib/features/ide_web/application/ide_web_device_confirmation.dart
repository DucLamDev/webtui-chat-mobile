import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/foundation_providers.dart';
import '../../../core/platform/biometric_auth_service.dart';
import '../../../l10n/app_strings.dart';
import '../domain/ide_web_owner.dart';
import '../domain/ide_web_ports.dart';
import 'ide_web_access.dart';
import 'ide_web_providers.dart';

/// Hỏi chủ máy (vân tay / khuôn mặt / mã mở máy) với lời [reason].
typedef IdeDeviceConfirmer =
    Future<DeviceConfirmResult> Function(String reason);

/// Lời hiện trong hộp hỏi của hệ thống (Face ID, vân tay, mã mở máy).
String ideConfirmReason() =>
    tr('Xác nhận để mở VPSTTT IDE', 'Confirm to open VPSTTT IDE');

/// Cổng mở VPSTTT IDE, một lần quét dùng cho cả cổng lẫn chữ ký:
///  - người đang đăng nhập có khoá sinh trắc IDE trên máy: hỏi sinh trắc mạnh
///    qua chính khoá đó (không nhận mã mở máy); lần ký đầu của trang ngay sau
///    đó không hỏi lại;
///  - chưa có khoá: hỏi như cũ (sinh trắc hoặc mã mở máy);
///  - khoá hỏng thật (máy báo đã thêm / xoá vân tay, khuôn mặt): xoá sạch dữ
///    liệu IDE trên máy (cả bộ nhớ đệm) rồi mới cho dùng mã mở máy, để mã mở máy chỉ dẫn tới trang đăng
///    nhập mật khẩu + 2FA, không vào thẳng phiên cũ. Xoá không xong thì không
///    cho qua;
///  - quét không được vì trục trặc (nhận mặt hỏng, Face ID khoá tạm, máy lỗi,
///    đọc kho khoá lỗi): KHÔNG BAO GIỜ tự xoá phiên, hỏng bao nhiêu lần cũng
///    vậy. Màn báo [DeviceConfirmResult.biometricFailed]: thử lại, hoặc người
///    dùng tự chọn [fallback] (xoá phiên rồi đăng nhập lại bằng mật khẩu). Trước
///    đây hỏng hai lần trong 10 phút là mất phiên.
final class IdeOwnerGate {
  IdeOwnerGate({
    required IdeDeviceConfirmer plain,
    required Future<IdeWebOwner?> Function() owner,
    required Future<IdeWebArmResult> Function(IdeWebOwner owner, String reason)
    arm,
    required Future<bool> Function() resetWebSession,
    required Future<bool> Function() resetWebData,
  }) : _plain = plain,
       _owner = owner,
       _arm = arm,
       _resetSession = resetWebSession,
       _resetAll = resetWebData;

  final IdeDeviceConfirmer _plain;
  final Future<IdeWebOwner?> Function() _owner;
  final Future<IdeWebArmResult> Function(IdeWebOwner owner, String reason) _arm;

  /// Xoá phiên IDE, giữ bộ nhớ đệm giao diện: chỉ cho lối người dùng tự chọn
  /// đăng nhập lại.
  final Future<bool> Function() _resetSession;

  /// Xoá sạch dữ liệu IDE (cả bộ nhớ đệm): khoá hỏng thật vì máy đổi vân tay /
  /// khuôn mặt, người khác có thể đang cầm máy.
  final Future<bool> Function() _resetAll;

  Future<DeviceConfirmResult> confirm(String reason) async {
    IdeWebArmResult armed;
    try {
      final owner = await _owner();
      // Không đọc được người đang đăng nhập: không biết có khoá hay không, nên
      // không mời mã mở máy. Như quét trục trặc: thử lại hoặc tự chọn [fallback].
      armed = owner == null
          ? IdeWebArmResult.failed
          : await _arm(owner, reason);
    } on Object {
      armed = IdeWebArmResult.failed;
    }
    switch (armed) {
      case IdeWebArmResult.ok:
        return DeviceConfirmResult.ok;
      case IdeWebArmResult.cancelled:
        return DeviceConfirmResult.cancelled;
      case IdeWebArmResult.noKey:
        return _plain(reason);
      case IdeWebArmResult.failed:
        return DeviceConfirmResult.biometricFailed;
      case IdeWebArmResult.keyInvalid:
        return _resetThenPlain(reason, _resetAll);
    }
  }

  /// Người dùng tự chọn "Đăng nhập lại bằng mật khẩu" sau khi quét trục trặc:
  /// xoá phiên IDE trên máy (giữ bộ nhớ đệm giao diện) rồi mới hỏi mã mở máy; trang IDE sau đó là trang
  /// đăng nhập mật khẩu + 2FA.
  Future<DeviceConfirmResult> fallback(String reason) =>
      _resetThenPlain(reason, _resetSession);

  Future<DeviceConfirmResult> _resetThenPlain(
    String reason,
    Future<bool> Function() reset,
  ) async {
    bool cleared;
    try {
      cleared = await reset();
    } on Object {
      cleared = false;
    }
    if (!cleared) return DeviceConfirmResult.resetFailed;
    return _plain(reason);
  }
}

final ideOwnerGateProvider = Provider<IdeOwnerGate>((ref) {
  final service = ref.watch(biometricAuthServiceProvider);
  return IdeOwnerGate(
    plain: (reason) => service.confirmDevice(reason: reason),
    owner: () async =>
        (await ref.read(ideWebSessionReaderProvider).capture())?.owner,
    arm: (owner, reason) =>
        ref.read(ideWebDeviceKeysProvider).armForEntry(owner, reason),
    resetWebSession: () =>
        ref.read(ideWebSessionCleanerProvider).clearSession(),
    resetWebData: () => ref.read(ideWebSessionCleanerProvider).clearAll(),
  );
});

final ideDeviceConfirmerProvider = Provider<IdeDeviceConfirmer>(
  (ref) => ref.watch(ideOwnerGateProvider).confirm,
);

/// Lối "Đăng nhập lại bằng mật khẩu": xoá phiên IDE trên máy rồi hỏi chủ máy.
final ideDeviceFallbackProvider = Provider<IdeDeviceConfirmer>(
  (ref) => ref.watch(ideOwnerGateProvider).fallback,
);

/// Loại sinh trắc của máy, để nút trên lớp khoá hiện Face ID / vân tay.
final ideDeviceBiometryProvider = FutureProvider<DeviceBiometry>(
  (ref) => ref.watch(biometricAuthServiceProvider).biometry(),
);

/// Hạn "khỏi hỏi lại" sau lần xác nhận chủ máy (hoặc lần cuối còn dùng IDE).
/// Chỉ giữ trong bộ nhớ nên tắt hẳn app, đăng xuất, đổi tài khoản, mất quyền
/// IDE vẫn phải xác nhận lại ngay.
const ideConfirmWindow = Duration(days: 7);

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
    this.window = ideConfirmWindow,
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
    _entryFailure = null;
  }

  DeviceConfirmResult? _entryFailure;

  /// Lúc bấm mở IDE đã hỏi mà máy không hỏi được (chưa đặt khoá màn hình,
  /// lỗi): màn IDE báo luôn lý do, không hỏi lần hai liền sau đó.
  void noteEntryFailure(DeviceConfirmResult result) => _entryFailure = result;

  /// Lấy (và xoá) lý do ở [noteEntryFailure].
  DeviceConfirmResult? takeEntryFailure() {
    final result = _entryFailure;
    _entryFailure = null;
    return result;
  }

  /// Màn đã xác nhận ở lượt [generation] vừa thôi được dùng (rời màn, xuống
  /// nền): hạn [window] tính lại từ lúc này, dù lần xác nhận đã quá hạn (người
  /// dùng vẫn cầm máy dùng IDE suốt). Lần xác nhận đã bị xoá thì bỏ qua.
  void markUsed(int generation) {
    if (generation != _generation || _seenMonotonic == null) return;
    markConfirmed();
  }

  void clear() {
    _generation++;
    _entryFailure = null;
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

/// Hỏi chủ máy ngay lúc bấm mở VPSTTT IDE: hộp hỏi của hệ thống (Face ID, vân
/// tay, mã mở máy) hiện đè lên màn đang đứng, xong mới chuyển sang IDE, như
/// app ngân hàng hay khoá app của iOS.
///
/// Trả `true` khi nên mở màn IDE: còn hạn [ideConfirmWindow], vừa xác nhận, hoặc máy không
/// hỏi được (chưa đặt khoá màn hình, lỗi): màn IDE vẫn che và tự báo lý do.
/// Trả `false` khi người dùng huỷ (ở lại chỗ cũ), đang có một lượt hỏi khác
/// (bấm hai lần), hoặc trong lúc hỏi thì đăng xuất / đổi tài khoản.
final ideEntryConfirmProvider = Provider<Future<bool> Function()>((ref) {
  var asking = false;
  return () async {
    final confirmation = ref.read(ideDeviceConfirmationProvider);
    if (confirmation.isFresh) return true;
    if (asking) return false;
    asking = true;
    final generation = confirmation.generation;
    DeviceConfirmResult result;
    try {
      result = await ref.read(ideDeviceConfirmerProvider)(ideConfirmReason());
    } on Object {
      result = DeviceConfirmResult.unavailable;
    } finally {
      asking = false;
    }
    if (confirmation.generation != generation) return false;
    switch (result) {
      case DeviceConfirmResult.ok:
        confirmation.markConfirmed();
        return true;
      case DeviceConfirmResult.cancelled:
        return false;
      case DeviceConfirmResult.noLock ||
          DeviceConfirmResult.unavailable ||
          DeviceConfirmResult.biometricFailed ||
          DeviceConfirmResult.resetFailed:
        confirmation.noteEntryFailure(result);
        return true;
    }
  };
});
