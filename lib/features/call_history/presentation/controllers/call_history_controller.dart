import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/result/result.dart';
import '../../../../core/security/active_call_tracker.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../application/use_cases/load_call_history_use_case.dart';
import '../../data/datasources/call_history_remote_data_source.dart';
import '../../data/repositories/call_history_repository_impl.dart';
import '../../domain/entities/call_history_item.dart';

/// Máy chủ có danh sách cuộc gọi (`call_history`). Thiếu = ẩn tab Cuộc gọi.
final callHistoryEnabledProvider = Provider<bool>((ref) {
  return ref.watch(
        activeServerDiscoveryProvider.select(
          (value) => value?.capabilities.callHistory,
        ),
      ) ??
      false;
});

final loadCallHistoryUseCaseProvider = Provider<LoadCallHistoryUseCase>((ref) {
  return LoadCallHistoryUseCase(
    CallHistoryRepositoryImpl(
      CallHistoryRemoteDataSource(ref.watch(apiTransportProvider)),
    ),
  );
});

/// Danh sách cuộc gọi theo workspace. Gắn với tài khoản đang đăng nhập: đổi
/// tài khoản / đăng xuất thì dựng lại, không giữ dữ liệu người trước.
final callHistoryControllerProvider =
    StateNotifierProvider.family<
      CallHistoryController,
      CallHistoryState,
      String
    >((ref, workspaceId) {
      ref.watch(profileControllerProvider.select((state) => state.profile?.id));
      ref.watch(activeServerDiscoveryProvider.select((value) => value?.domain));
      final controller = CallHistoryController(
        workspaceId: workspaceId,
        loadUseCase: ref.watch(loadCallHistoryUseCaseProvider),
      );
      // Một cuộc gọi vừa kết thúc (màn gọi đóng): danh sách có dòng mới.
      ref.listen<Set<String>>(activeCallTrackerProvider, (previous, next) {
        if ((previous?.length ?? 0) > next.length) controller.invalidate();
      });
      return controller;
    });

final class CallHistoryState {
  const CallHistoryState({
    this.filter = CallHistoryFilter.all,
    this.items = const [],
    this.nextCursor,
    this.hasLoaded = false,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.errorMessage,
    this.moreErrorMessage,
  });

  final CallHistoryFilter filter;
  final List<CallHistoryItem> items;
  final String? nextCursor;

  /// Đã có ít nhất một lần tải thành công với bộ lọc hiện tại.
  final bool hasLoaded;

  /// Đang tải trang đầu (không có dữ liệu để hiện).
  final bool isLoading;
  final bool isLoadingMore;

  /// Lỗi tải trang đầu / làm mới.
  final String? errorMessage;

  /// Lỗi tải trang sau (hiện nút Thử lại ở cuối danh sách).
  final String? moreErrorMessage;

  bool get hasMore => nextCursor != null;

  CallHistoryState copyWith({
    CallHistoryFilter? filter,
    List<CallHistoryItem>? items,
    String? nextCursor,
    bool clearCursor = false,
    bool? hasLoaded,
    bool? isLoading,
    bool? isLoadingMore,
    String? errorMessage,
    bool clearError = false,
    String? moreErrorMessage,
    bool clearMoreError = false,
  }) {
    return CallHistoryState(
      filter: filter ?? this.filter,
      items: items ?? this.items,
      nextCursor: clearCursor ? null : nextCursor ?? this.nextCursor,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      moreErrorMessage: clearMoreError
          ? null
          : moreErrorMessage ?? this.moreErrorMessage,
    );
  }
}

final class CallHistoryController extends StateNotifier<CallHistoryState> {
  CallHistoryController({
    required this.workspaceId,
    required LoadCallHistoryUseCase loadUseCase,
    DateTime Function()? now,
    this.freshFor = const Duration(seconds: 20),
  }) : _loadUseCase = loadUseCase,
       _now = now ?? DateTime.now,
       super(const CallHistoryState());

  final String workspaceId;
  final Duration freshFor;
  final LoadCallHistoryUseCase _loadUseCase;
  final DateTime Function() _now;

  /// Tăng mỗi khi đổi bộ lọc / làm mới: kết quả của lượt cũ về muộn bị bỏ,
  /// không đè lên danh sách của bộ lọc hiện tại.
  int _generation = 0;
  DateTime? _loadedAt;
  bool _stale = false;

  /// Tab được mở: lần đầu thì tải; lần sau chỉ tải lại khi dữ liệu đã cũ
  /// (quá [freshFor] hoặc vừa có cuộc gọi kết thúc), tránh hỏi máy chủ lặp.
  Future<void> onShown() {
    if (!state.hasLoaded) {
      return state.isLoading ? Future.value() : _loadFirstPage(silent: false);
    }
    final loadedAt = _loadedAt;
    final fresh =
        !_stale && loadedAt != null && _now().difference(loadedAt) < freshFor;
    return fresh ? Future.value() : _loadFirstPage(silent: true);
  }

  /// Kéo xuống để làm mới (luôn hỏi máy chủ).
  Future<void> refresh() => _loadFirstPage(silent: true);

  /// Có cuộc gọi vừa kết thúc: đánh dấu cũ và, nếu danh sách đã từng mở trong
  /// phiên này, làm mới ngầm một lần.
  void invalidate() {
    _stale = true;
    if (state.hasLoaded) unawaited(_loadFirstPage(silent: true));
  }

  Future<void> setFilter(CallHistoryFilter filter) {
    if (filter == state.filter) return Future.value();
    _generation++;
    state = CallHistoryState(filter: filter);
    return _loadFirstPage(silent: false);
  }

  /// Trang đầu thử lại sau lỗi.
  Future<void> retry() => _loadFirstPage(silent: false);

  Future<void> loadMore() async {
    final cursor = state.nextCursor;
    if (cursor == null || state.isLoadingMore || state.isLoading) return;
    final generation = _generation;
    final filter = state.filter;
    state = state.copyWith(isLoadingMore: true, clearMoreError: true);
    final result = await _loadUseCase.execute(
      workspaceId: workspaceId,
      filter: filter,
      cursor: cursor,
    );
    if (!mounted || generation != _generation) return;
    switch (result) {
      case Success<CallHistoryPage>(value: final page):
        state = state.copyWith(
          items: _merge(state.items, page.calls),
          nextCursor: page.nextCursor,
          clearCursor: page.nextCursor == null,
          isLoadingMore: false,
        );
      case FailureResult<CallHistoryPage>(failure: final failure):
        state = state.copyWith(
          isLoadingMore: false,
          moreErrorMessage: failure.message,
        );
    }
  }

  Future<void> _loadFirstPage({required bool silent}) async {
    final generation = ++_generation;
    final filter = state.filter;
    // Làm mới ngầm giữ danh sách đang hiện; tải lần đầu hiện màn chờ.
    state = state.copyWith(
      isLoading: !silent || !state.hasLoaded,
      isLoadingMore: false,
      clearError: true,
      clearMoreError: true,
    );
    final result = await _loadUseCase.execute(
      workspaceId: workspaceId,
      filter: filter,
    );
    if (!mounted || generation != _generation) return;
    switch (result) {
      case Success<CallHistoryPage>(value: final page):
        _loadedAt = _now();
        _stale = false;
        state = state.copyWith(
          items: _merge(const [], page.calls),
          nextCursor: page.nextCursor,
          clearCursor: page.nextCursor == null,
          hasLoaded: true,
          isLoading: false,
        );
      case FailureResult<CallHistoryPage>(failure: final failure):
        state = state.copyWith(isLoading: false, errorMessage: failure.message);
    }
  }

  /// Nối trang mới, bỏ dòng trùng `id` (cuộc gọi mới đẩy các dòng xuống nên
  /// trang sau có thể lặp lại dòng cuối của trang trước).
  static List<CallHistoryItem> _merge(
    List<CallHistoryItem> current,
    List<CallHistoryItem> incoming,
  ) {
    final seen = {for (final item in current) item.id};
    return [
      ...current,
      for (final item in incoming)
        if (seen.add(item.id)) item,
    ];
  }
}
