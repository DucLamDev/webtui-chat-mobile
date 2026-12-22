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
    this.errorCode,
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

  /// Mã lỗi máy chủ đi kèm [error] (nếu có).
  final String? errorCode;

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
  /// [errorText]: câu báo lỗi của tính năng dùng bộ điều khiển này.
  PagedController(
    this._fetch,
    this._idOf, {
    String Function(Object error) errorText = announcementFailureText,
  }) : _errorText = errorText,
       super(const PagedState()) {
    unawaited(reload());
  }

  final PageFetch<T> _fetch;
  final String Function(T item) _idOf;
  final String Function(Object error) _errorText;
  int _generation = 0;
  bool _reloading = false;

  /// Người dùng cuộn tới cuối trong lúc đang tải lại: tải thêm ngay sau đó.
  bool _moreAfterReload = false;

  /// Tải lại từ đầu cho đủ số dòng đang có, để người đang xem trang sau không
  /// bị kéo về trang đầu. `false` khi lỗi (đã có dữ liệu thì giữ nguyên dữ
  /// liệu cũ, nơi gọi tự báo cho người dùng).
  Future<bool> reload() async {
    final mine = ++_generation;
    final before = state;
    final wanted = before.items.length;
    // Đã tải xong (kể cả danh sách rỗng): tải lại ngầm, giữ màn đang thấy.
    // Vòng xoay / màn lỗi chỉ cho lần tải đầu và lần thử lại sau lỗi.
    final loaded = !before.loading && before.error == null;
    _reloading = true;
    if (!loaded) {
      state = PagedState<T>();
    } else if (before.loadingMore) {
      // Lượt tải thêm đang chạy sẽ bị bỏ kết quả: không để vòng xoay treo lại.
      state = PagedState<T>(
        items: before.items,
        nextCursor: before.nextCursor,
        loading: false,
      );
      _moreAfterReload = true;
    }
    final items = <T>[];
    final seen = <String>{};
    String? cursor;
    var fresh = 0;
    do {
      final result = await _fetch(cursor);
      if (!mounted || mine != _generation) return true;
      final failure = result.failureOrNull;
      if (failure != null) {
        _reloading = false;
        _moreAfterReload = false;
        // Làm mới lỗi mà đã tải xong: giữ dữ liệu cũ, không xoá trắng màn.
        if (!loaded) {
          state = PagedState<T>(
            loading: false,
            error: _errorText(failure),
            errorCode: failure.code,
            forbidden: failure.kind == FailureKind.forbidden,
          );
        }
        return false;
      }
      final page = result.valueOrNull!;
      fresh = 0;
      for (final item in page.items) {
        if (!seen.add(_idOf(item))) continue;
        items.add(item);
        fresh++;
      }
      cursor = page.nextCursor;
      // Trang không có gì mới thì dừng: con trỏ lặp không được gọi mãi.
    } while (items.length < wanted &&
        fresh > 0 &&
        cursor != null &&
        cursor.isNotEmpty);
    _reloading = false;
    state = PagedState<T>(items: items, nextCursor: cursor, loading: false);
    if (_moreAfterReload) {
      _moreAfterReload = false;
      unawaited(loadMore());
    }
    return true;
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
    if (_reloading) {
      // Con trỏ đang có sắp bị thay: nối trang bây giờ sẽ hụt một đoạn giữa.
      _moreAfterReload = true;
      return;
    }
    final mine = _generation;
    state = PagedState<T>(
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
        return PagedState<T>(
          items: [
            ...state.items,
            for (final item in page.items)
              if (seen.add(_idOf(item))) item,
          ],
          nextCursor: page.nextCursor,
          loading: false,
        );
      },
      failure: (failure) => PagedState<T>(
        items: state.items,
        nextCursor: cursor,
        loading: false,
        moreError: _errorText(failure),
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
