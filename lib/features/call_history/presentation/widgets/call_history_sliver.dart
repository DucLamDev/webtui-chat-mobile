import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/components/webtui_components.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/call_history_item.dart';
import '../controllers/call_history_controller.dart';
import 'call_history_tile.dart';

/// Số dòng còn lại tới cuối danh sách thì tự tải trang sau.
const _loadMoreThreshold = 6;

/// Nội dung tab "Cuộc gọi" trong Danh bạ, dưới dạng sliver để nằm chung khung
/// cuộn với đầu danh bạ: bộ lọc, danh sách, trạng thái đang tải / rỗng / lỗi.
///
/// Kéo xuống để làm mới do khung cuộn bọc ngoài gọi [refreshCallHistory].
class CallHistorySliver extends ConsumerStatefulWidget {
  const CallHistorySliver({
    required this.workspaceId,
    required this.onOpenChat,
    required this.onCallBack,
    this.query = '',
    this.now,
    super.key,
  });

  final String workspaceId;

  /// Chữ đang tìm ở ô tìm của Danh bạ: lọc theo tên trong các dòng đã tải.
  final String query;
  final ValueChanged<CallHistoryItem> onOpenChat;
  final void Function(CallHistoryItem item, CallHistoryMode mode) onCallBack;

  /// Giờ hiện tại để dựng nhãn giờ (kiểm thử truyền giờ cố định).
  final DateTime Function()? now;

  /// Làm mới cho `RefreshIndicator` bọc ngoài.
  static Future<void> refreshCallHistory(WidgetRef ref, String workspaceId) {
    return ref
        .read(callHistoryControllerProvider(workspaceId).notifier)
        .refresh();
  }

  @override
  ConsumerState<CallHistorySliver> createState() => _CallHistorySliverState();
}

class _CallHistorySliverState extends ConsumerState<CallHistorySliver> {
  bool _loadMoreScheduled = false;

  @override
  void initState() {
    super.initState();
    // Mở / quay lại tab: tải lần đầu, hoặc làm mới nếu dữ liệu đã cũ.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref
            .read(callHistoryControllerProvider(widget.workspaceId).notifier)
            .onShown(),
      );
    });
  }

  void _scheduleLoadMore(CallHistoryController controller) {
    if (_loadMoreScheduled) return;
    _loadMoreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadMoreScheduled = false;
      if (mounted) unawaited(controller.loadMore());
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = callHistoryControllerProvider(widget.workspaceId);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final query = widget.query.trim().toLowerCase();
    final items = query.isEmpty
        ? state.items
        : [
            for (final item in state.items)
              if (item.title.toLowerCase().contains(query)) item,
          ];
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: WebTuiSpacing.sm),
            child: WebTuiFilterChipBar(
              key: const ValueKey('call-history-filter'),
              semanticLabel: tr('Lọc cuộc gọi', 'Filter calls'),
              chips: [
                WebTuiFilterChipData(
                  key: const ValueKey('call-history-filter-all'),
                  label: tr('Tất cả', 'All'),
                ),
                WebTuiFilterChipData(
                  key: const ValueKey('call-history-filter-missed'),
                  label: tr('Gọi nhỡ', 'Missed'),
                ),
              ],
              selectedIndex: state.filter == CallHistoryFilter.all ? 0 : 1,
              onSelected: (index) => unawaited(
                controller.setFilter(
                  index == 0 ? CallHistoryFilter.all : CallHistoryFilter.missed,
                ),
              ),
            ),
          ),
        ),
        ..._content(state, controller, items, query),
      ],
    );
  }

  List<Widget> _content(
    CallHistoryState state,
    CallHistoryController controller,
    List<CallHistoryItem> items,
    String query,
  ) {
    if (state.items.isEmpty) {
      if (state.errorMessage != null) {
        return [
          SliverToBoxAdapter(
            child: WebTuiErrorState(
              title: tr('Không tải được cuộc gọi', 'Couldn\'t load calls'),
              message: state.errorMessage!,
              onRetry: controller.retry,
            ),
          ),
        ];
      }
      if (state.isLoading || !state.hasLoaded) {
        return [
          SliverToBoxAdapter(
            child: WebTuiLoadingState(
              message: tr('Đang tải cuộc gọi...', 'Loading calls...'),
            ),
          ),
        ];
      }
      return [
        SliverToBoxAdapter(
          child: WebTuiEmptyState(
            key: const ValueKey('call-history-empty'),
            title: state.filter == CallHistoryFilter.missed
                ? tr('Không có cuộc gọi nhỡ', 'No missed calls')
                : tr('Chưa có cuộc gọi nào', 'No calls yet'),
            message: state.filter == CallHistoryFilter.missed
                ? tr(
                    'Cuộc gọi đến mà bạn chưa nghe sẽ hiện ở đây.',
                    'Incoming calls you didn\'t answer show up here.',
                  )
                : tr(
                    'Cuộc gọi thoại và video của bạn sẽ hiện ở đây.',
                    'Your voice and video calls will show up here.',
                  ),
            icon: WebTuiIcons.phone,
          ),
        ),
      ];
    }
    final now = (widget.now ?? DateTime.now)();
    return [
      if (state.errorMessage != null)
        SliverToBoxAdapter(
          child: _InlineNotice(
            message: state.errorMessage!,
            onRetry: controller.refresh,
          ),
        ),
      if (items.isEmpty)
        SliverToBoxAdapter(
          child: WebTuiEmptyState(
            title: tr('Không tìm thấy', 'No results'),
            message: tr(
              'Không có cuộc gọi nào khớp với "$query" trong danh sách đã tải.',
              'No loaded call matches "$query".',
            ),
            icon: WebTuiIcons.search,
          ),
        )
      else
        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            // Tự tải trang sau khi cuộn gần cuối danh sách THẬT. Đang tìm thì
            // danh sách đã lọc ngắn, dòng nào cũng "gần cuối": không tự tải
            // (sẽ kéo hết lịch sử), người dùng bấm "Tải thêm" ở cuối.
            if (query.isEmpty &&
                state.hasMore &&
                state.moreErrorMessage == null &&
                index >= state.items.length - _loadMoreThreshold) {
              _scheduleLoadMore(controller);
            }
            final item = items[index];
            return CallHistoryTile(
              key: ValueKey('call-history-${item.id}'),
              item: item,
              now: now,
              onOpen: item.channelId.isEmpty
                  ? null
                  : () => widget.onOpenChat(item),
              onCallBack: item.canCallBack
                  ? () => widget.onCallBack(
                      item,
                      item.isVideo
                          ? CallHistoryMode.video
                          : CallHistoryMode.audio,
                    )
                  : null,
            );
          }, childCount: items.length),
        ),
      SliverToBoxAdapter(child: _footer(state, controller, query)),
    ];
  }

  Widget _footer(
    CallHistoryState state,
    CallHistoryController controller,
    String query,
  ) {
    if (state.isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.all(WebTuiSpacing.lg),
        child: Center(
          child: SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    final error = state.moreErrorMessage;
    if (error != null) {
      return _InlineNotice(
        key: const ValueKey('call-history-more-error'),
        message: error,
        onRetry: controller.loadMore,
      );
    }
    if (query.isNotEmpty && state.hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: WebTuiSpacing.sm),
        child: Center(
          child: TextButton(
            key: const ValueKey('call-history-load-more'),
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: () => unawaited(controller.loadMore()),
            child: Text(tr('Tải thêm cuộc gọi cũ hơn', 'Load older calls')),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

/// Dòng lỗi nhỏ có nút Thử lại (làm mới / tải trang sau lỗi).
class _InlineNotice extends StatelessWidget {
  const _InlineNotice({
    required this.message,
    required this.onRetry,
    super.key,
  });

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: WebTuiSpacing.lg,
        vertical: WebTuiSpacing.sm,
      ),
      child: Semantics(
        liveRegion: true,
        child: Row(
          children: [
            Expanded(
              child: Text(
                message,
                style: WebTuiTypography.bodySmall.copyWith(
                  color: WebTuiColors.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton(
              onPressed: () => unawaited(onRetry()),
              child: Text(tr('Thử lại', 'Retry')),
            ),
          ],
        ),
      ),
    );
  }
}
