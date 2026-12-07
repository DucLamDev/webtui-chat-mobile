import 'auth_token_repository.dart';

abstract interface class SessionStateRepository {
  Future<AuthTokenMutationGuard?> captureActiveSessionGuard();

  /// [sameInstance]: kết nối lại đúng máy chủ đang lưu (lúc mở app chưa tải
  /// được discovery). Vẫn dọn phiên như đổi máy chủ, nhưng giữ dữ liệu trang
  /// VPSTTT IDE: cùng máy chủ, cùng tên miền IDE; người khác đăng nhập thì bộ
  /// dọn IDE vẫn xoá trước khi mở.
  Future<void> resetForServerSwitch({bool sameInstance = false});

  Future<void> resetForLogout();

  /// Clears only the session and local data owned by [guard].
  ///
  /// Returns whether [guard] was still the active runtime and its global
  /// projection was cleared. A stale guard may still have its scoped account
  /// record/cache cleaned without touching the newly active server.
  Future<bool> resetForLogoutIfCurrent(AuthTokenMutationGuard guard);

  Future<bool> hasAnySavedSession();
}
