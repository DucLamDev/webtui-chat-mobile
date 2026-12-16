import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/result/result.dart';
import '../../../../core/result/result_guard.dart';
import '../../data/datasources/user_status_remote_data_source.dart';
import '../../domain/entities/user_busy_state.dart';

/// Trạng thái Bận của mình. Chỉ tạo (và gọi GET) khi màn Hồ sơ hiện dòng
/// "Trạng thái", tức máy chủ có cờ `user_status`.
final userStatusControllerProvider =
    StateNotifierProvider.autoDispose<UserStatusController, UserStatusState>((
      ref,
    ) {
      return UserStatusController(ref.watch(userStatusRemoteDataSourceProvider))
        ..load();
    });

final class UserStatusState {
  const UserStatusState({
    this.status,
    this.isLoading = false,
    this.isSaving = false,
    this.errorMessage,
  });

  /// `null` = chưa tải được.
  final UserBusyState? status;
  final bool isLoading;
  final bool isSaving;
  final String? errorMessage;

  UserStatusState copyWith({
    UserBusyState? status,
    bool? isLoading,
    bool? isSaving,
    String? errorMessage,
    bool clearError = false,
  }) {
    return UserStatusState(
      status: status ?? this.status,
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    );
  }
}

final class UserStatusController extends StateNotifier<UserStatusState> {
  UserStatusController(this._remote) : super(const UserStatusState());

  final UserStatusRemoteDataSource _remote;

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearError: true);
    final result = await guardResult(_remote.load);
    if (!mounted) return;
    switch (result) {
      case Success<UserBusyState>(value: final status):
        state = state.copyWith(status: status, isLoading: false);
      case FailureResult<UserBusyState>(failure: final failure):
        state = state.copyWith(isLoading: false, errorMessage: failure.message);
    }
  }

  /// Bật Bận. [now] là giờ máy (truyền vào để test cố định giờ). Trả `true`
  /// khi máy chủ nhận; lỗi (ghi chú quá dài, hạn sai...) để lại lời báo.
  Future<bool> setBusy({
    required BusyDuration duration,
    String note = '',
    DateTime? now,
  }) {
    final expiresAt = duration.expiresAt(now ?? DateTime.now());
    return _save(() => _remote.setBusy(note: note, expiresAt: expiresAt));
  }

  Future<bool> clear() => _save(_remote.clear);

  Future<bool> _save(Future<UserBusyState> Function() action) async {
    if (state.isSaving) return false;
    state = state.copyWith(isSaving: true, clearError: true);
    final result = await guardResult(action);
    if (!mounted) return false;
    switch (result) {
      case Success<UserBusyState>(value: final status):
        state = state.copyWith(status: status, isSaving: false);
        return true;
      case FailureResult<UserBusyState>(failure: final failure):
        state = state.copyWith(isSaving: false, errorMessage: failure.message);
        return false;
    }
  }
}
