import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../design_system/components/webtui_filter_chips.dart';
import '../../../../design_system/components/webtui_states.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/announcement.dart';
import '../announcement_routes.dart';
import '../controllers/announcement_providers.dart';
import '../widgets/announcement_widgets.dart';

/// Thông báo công ty: lọc Tất cả / Cần xử lý, kéo để làm mới, phân trang.
class AnnouncementsScreen extends ConsumerStatefulWidget {
  const AnnouncementsScreen({required this.workspaceId, super.key});

  final String workspaceId;

  @override
  ConsumerState<AnnouncementsScreen> createState() =>
      _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends ConsumerState<AnnouncementsScreen> {
  AnnouncementFilter _filter = AnnouncementFilter.all;

  AnnouncementListKey get _key =>
      (workspaceId: widget.workspaceId, filter: _filter);

  Future<void> _refresh() async {
    ref.invalidate(announcementSummaryProvider);
    final hadItems = ref.read(announcementListProvider(_key)).items.isNotEmpty;
    final ok = await ref.read(announcementListProvider(_key).notifier).reload();
    // Đã có dữ liệu thì màn vẫn giữ danh sách cũ: phải báo là chưa tải lại được.
    if (!ok && hadItems && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            key: const Key('announcements_refresh_failed'),
            content: Text(
              tr(
                'Chưa tải lại được thông báo. Kiểm tra mạng rồi thử lại.',
                'Couldn\'t refresh announcements. Check your connection and try again.',
              ),
            ),
          ),
        );
    }
  }

  Future<void> _open(Announcement item) async {
    final location = announcementDetailLocation(
      workspaceId: widget.workspaceId,
      announcementId: item.id,
    );
    if (location == null) return;
    await context.push<void>(location);
    if (!mounted) return;
    // Bài vừa mở có thể đã đổi trạng thái đọc / xác nhận.
    unawaited(_refresh());
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(announcementsEnabledProvider);
    return Scaffold(
      backgroundColor: WebTuiColors.page,
      appBar: AppBar(
        title: Text(tr('Thông báo công ty', 'Company announcements')),
        backgroundColor: WebTuiColors.page,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(child: enabled ? _content() : _unsupported()),
    );
  }

  Widget _unsupported() => WebTuiEmptyState(
    key: const Key('announcements_unsupported'),
    title: tr('Chưa có thông báo công ty', 'No company announcements'),
    message: tr(
      'Máy chủ của bạn chưa hỗ trợ tính năng này.',
      'Your server doesn\'t support this feature yet.',
    ),
    icon: WebTuiIcons.announcement,
  );

  Widget _content() {
    final pending =
        ref
            .watch(announcementSummaryProvider(widget.workspaceId))
            .valueOrNull
            ?.pendingCount ??
        0;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          child: WebTuiFilterChipBar(
            semanticLabel: tr('Lọc thông báo', 'Filter announcements'),
            selectedIndex: _filter == AnnouncementFilter.all ? 0 : 1,
            onSelected: (index) => setState(
              () => _filter = index == 0
                  ? AnnouncementFilter.all
                  : AnnouncementFilter.pending,
            ),
            chips: [
              WebTuiFilterChipData(
                key: const Key('announcements_filter_all'),
                label: tr('Tất cả', 'All'),
              ),
              WebTuiFilterChipData(
                key: const Key('announcements_filter_pending'),
                label: tr('Cần xử lý', 'To do'),
                count: pending,
              ),
            ],
          ),
        ),
        Expanded(child: _list()),
      ],
    );
  }

  Widget _list() {
    final state = ref.watch(announcementListProvider(_key));
    final Widget body;
    if (state.loading) {
      body = const WebTuiLoadingState(key: Key('announcements_loading'));
    } else if (state.forbidden) {
      body = _scrollable(
        WebTuiEmptyState(
          key: const Key('announcements_forbidden'),
          title: tr('Không có quyền xem', 'No access'),
          message: tr(
            'Bạn không có quyền xem thông báo công ty.',
            'You don\'t have permission to view company announcements.',
          ),
          icon: WebTuiIcons.lock,
        ),
      );
    } else if (state.error != null) {
      body = _scrollable(
        WebTuiErrorState(
          key: const Key('announcements_error'),
          title: tr('Không tải được thông báo', 'Couldn\'t load announcements'),
          message: state.error!,
          onRetry: () =>
              ref.read(announcementListProvider(_key).notifier).reload(),
        ),
      );
    } else if (state.items.isEmpty) {
      final pendingOnly = _filter == AnnouncementFilter.pending;
      body = _scrollable(
        WebTuiEmptyState(
          key: const Key('announcements_empty'),
          title: pendingOnly
              ? tr('Không còn gì cần xử lý', 'Nothing to do')
              : tr('Chưa có thông báo nào', 'No announcements yet'),
          message: pendingOnly
              ? tr(
                  'Bạn đã đọc và xác nhận hết các thông báo.',
                  'You have read and confirmed everything.',
                )
              : tr(
                  'Thông báo của công ty sẽ hiện ở đây.',
                  'Company announcements will show up here.',
                ),
          icon: WebTuiIcons.announcement,
        ),
      );
    } else {
      body = NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          // Trang sau vừa lỗi: loadMore bỏ qua, chỉ nút Thử lại gọi lại.
          if (notification.metrics.extentAfter < 240) {
            ref.read(announcementListProvider(_key).notifier).loadMore();
          }
          return false;
        },
        child: ListView.separated(
          key: const Key('announcements_list'),
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: state.items.length + 1,
          separatorBuilder: (_, _) => Divider(
            height: 0.5,
            thickness: 0.5,
            color: WebTuiColors.hairline,
          ),
          itemBuilder: (context, index) {
            if (index == state.items.length) return _footer(state);
            final item = state.items[index];
            return AnnouncementTile(
              key: ValueKey('announcement_${item.id}'),
              announcement: item,
              onTap: () => _open(item),
            );
          },
        ),
      );
    }
    return RefreshIndicator(onRefresh: _refresh, child: body);
  }

  Widget _footer(PagedState<Announcement> state) {
    if (state.loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (state.moreError != null) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Text(
              state.moreError!,
              textAlign: TextAlign.center,
              style: WebTuiTypography.bodySmall.copyWith(
                color: WebTuiColors.textSecondary,
              ),
            ),
            TextButton(
              key: const Key('announcements_retry_more'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => ref
                  .read(announcementListProvider(_key).notifier)
                  .loadMore(retry: true),
              child: Text(tr('Thử lại', 'Retry')),
            ),
          ],
        ),
      );
    }
    return const SizedBox(height: 24);
  }

  /// Cho phép kéo làm mới cả khi màn rỗng / lỗi.
  Widget _scrollable(Widget child) => LayoutBuilder(
    builder: (context, constraints) => ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: child,
        ),
      ],
    ),
  );
}
