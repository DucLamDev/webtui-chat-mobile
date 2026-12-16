import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/result/result.dart';
import '../../../conversations/domain/entities/conversation_realtime_event.dart';
import '../../application/announcement_text.dart';
import '../../domain/entities/announcement.dart';

/// Máy chủ có Thông báo công ty (`capabilities.announcements`); thiếu cờ thì
/// ẩn ô, màn và không gọi API.
final announcementsEnabledProvider = Provider<bool>((ref) {
  return ref.watch(activeServerDiscoveryProvider)?.capabilities.announcements ==
      true;
});

/// Tăng mỗi khi máy chủ báo thông báo đổi (`AnnouncementChanged`) hoặc khi
/// vừa đổi trạng thái ở máy này: danh sách, huy hiệu và bài đang mở tải lại.
final announcementRefreshTickProvider = StateProvider<int>((ref) => 0);

void bumpAnnouncements(T Function<T>(ProviderListenable<T>) read) {
  final tick = read(announcementRefreshTickProvider.notifier);
  tick.state = tick.state + 1;
}

/// Xử lý `AnnouncementChanged`; trả `true` nếu đúng là sự kiện này.
bool handleAnnouncementRealtimeEvent({
  required T Function<T>(ProviderListenable<T>) read,
  required ConversationRealtimeEvent event,
}) {
  if (event.type != ConversationRealtimeEventType.announcementChanged) {
    return false;
  }
  bumpAnnouncements(read);
  return true;
}

T _unwrap<T>(Result<T> result) => result.when(
  success: (value) => value,
  failure: (failure) => throw FailureException(failure),
);

Result<B> _map<A, B>(Result<A> result, B Function(A value) convert) {
  return result.when(
    success: (value) => Success<B>(convert(value)),
    failure: (failure) => FailureResult<B>(failure),
  );
}

/// Số bài cần xử lý (huy hiệu ô và chip "Cần xử lý"). Lỗi / máy chủ chưa hỗ
/// trợ thì không có số, không làm hỏng màn chứa nó.
final announcementSummaryProvider = FutureProvider.autoDispose
    .family<AnnouncementSummary, String>((ref, workspaceId) async {
      ref.watch(announcementRefreshTickProvider);
      if (!ref.watch(announcementsEnabledProvider)) {
        return const AnnouncementSummary();
      }
      return _unwrap(
        await ref
            .watch(announcementRepositoryProvider)
            .summary(workspaceId: workspaceId),
      );
    });

/// Một bài: tải lại khi có sự kiện thay đổi.
typedef AnnouncementKey = ({String workspaceId, String announcementId});

final announcementDetailProvider = FutureProvider.autoDispose
    .family<Announcement, AnnouncementKey>((ref, key) async {
      ref.watch(announcementRefreshTickProvider);
      return _unwrap(
        await ref
            .watch(announcementRepositoryProvider)
            .get(
              workspaceId: key.workspaceId,
              announcementId: key.announcementId,
            ),
      );
    });

/// Trạng thái một danh sách phân trang.
final class PagedState<T> {
  const PagedState({
    this.items = const [],
    this.nextCursor,
    this.loading = true,
    this.loadingMore = false,
    this.error,
    this.forbidden = false,
    this.moreError,
  });

  final List<T> items;
  final String? nextCursor;

  /// Đang tải trang đầu và chưa có gì để hiện.
  final bool loading;
  final bool loadingMore;

  /// Lỗi tải trang đầu (không có dữ liệu cũ để giữ).
  final String? error;

  /// 403: không có quyền xem.
  final bool forbidden;

  /// Lỗi tải thêm trang sau (giữ nguyên các trang đã có).
  final String? moreError;

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;
}

typedef PageFetch<T> =
    Future<Result<({List<T> items, String? nextCursor})>> Function(
      String? cursor,
    );

/// Bộ điều khiển danh sách phân trang theo con trỏ: tải trang đầu, tải thêm,
/// tải lại (giữ dữ liệu cũ trong lúc tải). Bỏ bản trùng mã khi nối trang.
class PagedController<T> extends StateNotifier<PagedState<T>> {
  PagedController(this._fetch, this._idOf) : super(const PagedState()) {
    unawaited(reload());
  }

  final PageFetch<T> _fetch;
  final String Function(T item) _idOf;
  int _generation = 0;

  /// Tải lại trang đầu. `false` khi lỗi (đã có dữ liệu thì giữ nguyên dữ
  /// liệu cũ, nơi gọi tự báo cho người dùng).
  Future<bool> reload() async {
    final mine = ++_generation;
    final hadItems = state.items.isNotEmpty;
    if (!hadItems) state = const PagedState();
    final result = await _fetch(null);
    if (!mounted || mine != _generation) return true;
    final ok = result.failureOrNull == null;
    state = result.when(
      success: (page) => PagedState(
        items: page.items,
        nextCursor: page.nextCursor,
        loading: false,
      ),
      failure: (failure) {
        // Làm mới lỗi mà đã có dữ liệu: giữ dữ liệu cũ, không xoá trắng màn.
        if (hadItems) return state;
        return PagedState(
          loading: false,
          error: announcementFailureText(failure),
          forbidden: failure.kind == FailureKind.forbidden,
        );
      },
    );
    return ok;
  }

  /// Tải trang kế. Trang kế vừa lỗi thì chỉ tải lại khi người dùng bấm thử
  /// lại ([retry]), cuộn không tự gọi lại liên tục.
  Future<void> loadMore({bool retry = false}) async {
    final cursor = state.nextCursor;
    if (state.loading ||
        state.loadingMore ||
        (state.moreError != null && !retry) ||
        cursor == null ||
        cursor.isEmpty) {
      return;
    }
    final mine = _generation;
    state = PagedState(
      items: state.items,
      nextCursor: cursor,
      loading: false,
      loadingMore: true,
    );
    final result = await _fetch(cursor);
    if (!mounted || mine != _generation) return;
    state = result.when(
      success: (page) {
        final seen = {for (final item in state.items) _idOf(item)};
        return PagedState(
          items: [
            ...state.items,
            for (final item in page.items)
              if (seen.add(_idOf(item))) item,
          ],
          nextCursor: page.nextCursor,
          loading: false,
        );
      },
      failure: (failure) => PagedState(
        items: state.items,
        nextCursor: cursor,
        loading: false,
        moreError: announcementFailureText(failure),
      ),
    );
  }
}

typedef AnnouncementListKey = ({String workspaceId, AnnouncementFilter filter});

final announcementListProvider = StateNotifierProvider.autoDispose
    .family<
      PagedController<Announcement>,
      PagedState<Announcement>,
      AnnouncementListKey
    >((ref, key) {
      final repository = ref.watch(announcementRepositoryProvider);
      final controller = PagedController<Announcement>(
        (cursor) async => _map(
          await repository.list(
            workspaceId: key.workspaceId,
            filter: key.filter,
            cursor: cursor,
          ),
          (page) => (items: page.items, nextCursor: page.nextCursor),
        ),
        (item) => item.id,
      );
      ref.listen<int>(announcementRefreshTickProvider, (_, _) {
        unawaited(controller.reload());
      });
      return controller;
    });

typedef AnnouncementRecipientsKey = ({
  String workspaceId,
  String announcementId,
  AnnouncementRecipientFilter status,
});

final announcementRecipientsProvider = StateNotifierProvider.autoDispose
    .family<
      PagedController<AnnouncementRecipient>,
      PagedState<AnnouncementRecipient>,
      AnnouncementRecipientsKey
    >((ref, key) {
      final repository = ref.watch(announcementRepositoryProvider);
      final controller = PagedController<AnnouncementRecipient>(
        (cursor) async => _map(
          await repository.recipients(
            workspaceId: key.workspaceId,
            announcementId: key.announcementId,
            status: key.status,
            cursor: cursor,
          ),
          (page) => (items: page.items, nextCursor: page.nextCursor),
        ),
        (item) => item.userId,
      );
      ref.listen<int>(announcementRefreshTickProvider, (_, _) {
        unawaited(controller.reload());
      });
      return controller;
    });
