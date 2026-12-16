import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/result/result.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/scheduled_items.dart';
import '../../domain/repositories/scheduled_items_repository.dart';

enum ScheduledSectionPhase { loading, loaded, error, unsupported }

/// Một phần của màn (Tin hẹn giờ hoặc Lời nhắc) với trạng thái tải riêng.
final class ScheduledSection<T> {
  const ScheduledSection({
    this.phase = ScheduledSectionPhase.loading,
    this.items = const [],
    this.error = '',
  });

  final ScheduledSectionPhase phase;
  final List<T> items;
  final String error;

  ScheduledSection<T> copyWith({
    ScheduledSectionPhase? phase,
    List<T>? items,
    String? error,
  }) => ScheduledSection(
    phase: phase ?? this.phase,
    items: items ?? this.items,
    error: error ?? this.error,
  );
}

final class ScheduledItemsState {
  const ScheduledItemsState({
    this.scheduled = const ScheduledSection(),
    this.reminders = const ScheduledSection(),
    this.busyIds = const {},
  });

  final ScheduledSection<ScheduledMessageItem> scheduled;
  final ScheduledSection<MessageReminderItem> reminders;

  /// Mục đang huỷ / xoá: không cho bấm lần hai.
  final Set<String> busyIds;

  ScheduledItemsState copyWith({
    ScheduledSection<ScheduledMessageItem>? scheduled,
    ScheduledSection<MessageReminderItem>? reminders,
    Set<String>? busyIds,
  }) => ScheduledItemsState(
    scheduled: scheduled ?? this.scheduled,
    reminders: reminders ?? this.reminders,
    busyIds: busyIds ?? this.busyIds,
  );
}

/// Máy chủ cũ chưa có đường dẫn (404) hoặc chưa bật tính năng (501 / 503).
bool _isUnsupported(Failure failure) =>
    failure.kind == FailureKind.notFound ||
    failure.hasCode('CAPABILITY_UNAVAILABLE');

/// Danh sách tin hẹn giờ + lời nhắc của mình, và huỷ / xoá từng mục.
final class ScheduledItemsController
    extends StateNotifier<ScheduledItemsState> {
  ScheduledItemsController({
    required ScheduledItemsRepository repository,
    required this.workspaceId,
  }) : _repository = repository,
       super(const ScheduledItemsState());

  final ScheduledItemsRepository _repository;
  final String workspaceId;
  // Lượt tải mới nhất mới được ghi kết quả (kéo làm mới liên tiếp không lẫn).
  int _generation = 0;
  // Mục đã huỷ / xoá xong: lượt tải bắt đầu trước đó về sau không hiện lại.
  final Set<String> _removedIds = {};

  /// Tải cả hai phần; [silent] giữ danh sách đang hiện (kéo để làm mới).
  Future<void> load({bool silent = false}) async {
    final generation = ++_generation;
    if (!silent) {
      state = state.copyWith(
        scheduled: state.scheduled.copyWith(
          phase: ScheduledSectionPhase.loading,
        ),
        reminders: state.reminders.copyWith(
          phase: ScheduledSectionPhase.loading,
        ),
      );
    }
    final scheduledFuture = _repository.listScheduled(workspaceId: workspaceId);
    final remindersFuture = _repository.listReminders(workspaceId: workspaceId);
    final scheduledResult = await scheduledFuture;
    final remindersResult = await remindersFuture;
    if (!mounted || generation != _generation) return;
    state = state.copyWith(
      scheduled: _section(
        scheduledResult,
        state.scheduled,
        // Tin đã gửi / đã huỷ không cần hiện; tin gửi lỗi vẫn hiện để biết.
        (items) => [
          for (final item in items)
            if ((item.isPending || item.isFailed) &&
                !_removedIds.contains(item.id))
              item,
        ],
      ),
      reminders: _section(
        remindersResult,
        state.reminders,
        (items) => [
          for (final item in items)
            if (item.isPending && !_removedIds.contains(item.id)) item,
        ],
      ),
    );
  }

  ScheduledSection<T> _section<T>(
    Result<List<T>> result,
    ScheduledSection<T> previous,
    List<T> Function(List<T>) keep,
  ) {
    return switch (result) {
      Success<List<T>>(value: final items) => ScheduledSection(
        phase: ScheduledSectionPhase.loaded,
        items: keep(items),
      ),
      FailureResult<List<T>>(failure: final failure) =>
        _isUnsupported(failure)
            ? const ScheduledSection(phase: ScheduledSectionPhase.unsupported)
            : ScheduledSection(
                phase: ScheduledSectionPhase.error,
                items: previous.items,
                error: failure.message,
              ),
    };
  }

  /// Huỷ tin hẹn giờ. Trả `null` khi xong, hoặc câu báo lỗi. Bấm lần hai khi
  /// đang chờ thì bỏ qua (trả `null`, không gọi lại).
  Future<String?> cancelScheduled(String id) => _remove(
    id,
    () => _repository.cancelScheduled(workspaceId: workspaceId, id: id),
    (failure) => tr(
      'Chưa huỷ được tin hẹn giờ. ${failure.message}',
      'Couldn\'t cancel the scheduled message. ${failure.message}',
    ),
    onRemoved: () => state = state.copyWith(
      scheduled: state.scheduled.copyWith(
        items: [
          for (final item in state.scheduled.items)
            if (item.id != id) item,
        ],
      ),
    ),
  );

  /// Xoá lời nhắc, cách làm như [cancelScheduled].
  Future<String?> deleteReminder(String id) => _remove(
    id,
    () => _repository.deleteReminder(workspaceId: workspaceId, id: id),
    (failure) => tr(
      'Chưa xoá được lời nhắc. ${failure.message}',
      'Couldn\'t delete the reminder. ${failure.message}',
    ),
    onRemoved: () => state = state.copyWith(
      reminders: state.reminders.copyWith(
        items: [
          for (final item in state.reminders.items)
            if (item.id != id) item,
        ],
      ),
    ),
  );

  Future<String?> _remove(
    String id,
    Future<Result<void>> Function() call,
    String Function(Failure) message, {
    required void Function() onRemoved,
  }) async {
    if (state.busyIds.contains(id)) return null;
    state = state.copyWith(busyIds: {...state.busyIds, id});
    final result = await call();
    if (!mounted) return null;
    state = state.copyWith(busyIds: {...state.busyIds}..remove(id));
    switch (result) {
      case Success<void>():
        _removedIds.add(id);
        onRemoved();
        return null;
      case FailureResult<void>(failure: final failure):
        // Mục có thể đã được gửi / xoá ở nơi khác: tải lại cho đúng.
        unawaited(load(silent: true));
        return message(failure);
    }
  }
}

final scheduledItemsControllerProvider = StateNotifierProvider.autoDispose
    .family<ScheduledItemsController, ScheduledItemsState, String>((
      ref,
      workspaceId,
    ) {
      return ScheduledItemsController(
        repository: ref.watch(scheduledItemsRepositoryProvider),
        workspaceId: workspaceId,
      )..load();
    });
