import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/error/error_mapper.dart';
import '../../../../core/error/failure.dart';
import '../../../../design_system/components/webtui_avatar.dart';
import '../../../../design_system/components/webtui_dialogs.dart';
import '../../../../design_system/components/webtui_fade_swap.dart';
import '../../../../design_system/components/webtui_filter_chips.dart';
import '../../../../design_system/components/webtui_states.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../application/announcement_text.dart';
import '../../domain/announcement_id.dart';
import '../../domain/entities/announcement.dart';
import '../controllers/announcement_providers.dart';
import '../widgets/announcement_widgets.dart';

/// Chi tiết một thông báo: mở là đánh dấu đã đọc, nút xác nhận ở cuối bài, và
/// (người có quyền) tiến độ, danh sách người nhận, nhắc, thu hồi.
class AnnouncementDetailScreen extends ConsumerStatefulWidget {
  const AnnouncementDetailScreen({
    required this.workspaceId,
    required this.announcementId,
    super.key,
  });

  final String workspaceId;
  final String announcementId;

  @override
  ConsumerState<AnnouncementDetailScreen> createState() =>
      _AnnouncementDetailScreenState();
}

class _AnnouncementDetailScreenState
    extends ConsumerState<AnnouncementDetailScreen> {
  /// Mốc đọc / xác nhận vừa ghi ở máy này, phủ lên bản tải về cho tới khi tải lại.
  AnnouncementReceipt? _receipt;

  /// Bản tải về đã thử đánh dấu đọc (lỗi thì chỉ thử lại khi có bản tải mới:
  /// kéo làm mới, Thử lại, AnnouncementChanged; không lặp mỗi lần vẽ lại).
  Announcement? _readAttemptFor;
  bool _readDone = false;
  bool _acknowledging = false;
  bool _reminding = false;
  bool _withdrawing = false;
  AnnouncementRecipientFilter _recipientFilter =
      AnnouncementRecipientFilter.all;

  AnnouncementKey get _key => (
    workspaceId: widget.workspaceId,
    announcementId: widget.announcementId.trim(),
  );

  /// Gộp mốc vừa nhận với mốc đã có: trả lời "đã đọc" về sau trả lời "đã xác
  /// nhận" (mạng chậm) không được làm nút xác nhận hiện lại.
  void _applyReceipt(AnnouncementReceipt receipt) {
    setState(() {
      _receipt = AnnouncementReceipt(
        myReadAt: receipt.myReadAt ?? _receipt?.myReadAt,
        myAcknowledgedAt:
            receipt.myAcknowledgedAt ?? _receipt?.myAcknowledgedAt,
      );
    });
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Chỉ người nhận, chưa đọc, chưa thu hồi; lỗi mạng không chặn gì. [loaded]
  /// là bản tải về (chưa phủ mốc vừa ghi ở máy này).
  void _markReadOnce(Announcement loaded, Announcement item) {
    if (_readDone || !item.isUnread) return;
    if (identical(_readAttemptFor, loaded)) return;
    _readAttemptFor = loaded;
    unawaited(() async {
      final result = await ref
          .read(announcementRepositoryProvider)
          .markRead(workspaceId: widget.workspaceId, announcementId: item.id);
      final receipt = result.valueOrNull;
      if (!mounted || receipt == null) return;
      _readDone = true;
      _applyReceipt(receipt);
      ref.invalidate(announcementSummaryProvider);
    }());
  }

  Future<void> _acknowledge(Announcement item) async {
    if (_acknowledging) return;
    setState(() => _acknowledging = true);
    final result = await ref
        .read(announcementRepositoryProvider)
        .acknowledge(workspaceId: widget.workspaceId, announcementId: item.id);
    if (!mounted) return;
    final receipt = result.valueOrNull;
    // Xác nhận xong: giữ vòng xoay tới khi nút mờ hẳn, không nháy lại chữ.
    setState(() => _acknowledging = receipt?.myAcknowledgedAt != null);
    final failure = result.failureOrNull;
    if (failure != null) {
      _snack(announcementFailureText(failure, action: true));
      // Bài vừa bị thu hồi / đổi: tải lại để màn khớp máy chủ.
      if (failure.hasCode('ANNOUNCEMENT_WITHDRAWN')) {
        bumpAnnouncements(ref.read);
      }
      return;
    }
    if (receipt != null) _applyReceipt(receipt);
    ref.invalidate(announcementSummaryProvider);
  }

  Future<void> _remind(Announcement item) async {
    if (_reminding) return;
    setState(() => _reminding = true);
    final result = await ref
        .read(announcementRepositoryProvider)
        .remind(workspaceId: widget.workspaceId, announcementId: item.id);
    if (!mounted) return;
    setState(() => _reminding = false);
    final failure = result.failureOrNull;
    if (failure != null) {
      _snack(announcementFailureText(failure, action: true));
      // Vừa bị thu quyền quản lý: tải lại để ẩn nút Nhắc / Thu hồi.
      if (failure.kind == FailureKind.forbidden) bumpAnnouncements(ref.read);
      return;
    }
    final count = result.valueOrNull?.remindedCount ?? 0;
    _snack(
      count > 0
          ? tr('Đã nhắc $count người.', 'Reminded $count people.')
          : tr('Không còn ai cần nhắc.', 'There\'s nobody left to remind.'),
    );
  }

  Future<void> _withdraw(Announcement item) async {
    if (_withdrawing) return;
    final confirmed = await showWebTuiConfirmDialog(
      context,
      title: tr('Thu hồi thông báo?', 'Withdraw this announcement?'),
      message: tr(
        'Người nhận sẽ chỉ còn thấy tiêu đề và nhãn "Đã thu hồi". Không hoàn tác được.',
        'Recipients will only see the title and a "Withdrawn" label. This can\'t be undone.',
      ),
      confirmLabel: tr('Thu hồi', 'Withdraw'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _withdrawing = true);
    final result = await ref
        .read(announcementRepositoryProvider)
        .withdraw(workspaceId: widget.workspaceId, announcementId: item.id);
    if (!mounted) return;
    setState(() => _withdrawing = false);
    final failure = result.failureOrNull;
    if (failure != null) {
      _snack(announcementFailureText(failure, action: true));
      if (failure.hasCode('ANNOUNCEMENT_WITHDRAWN') ||
          failure.kind == FailureKind.forbidden) {
        bumpAnnouncements(ref.read);
      }
      return;
    }
    _snack(tr('Đã thu hồi thông báo.', 'Announcement withdrawn.'));
    bumpAnnouncements(ref.read);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(announcementsEnabledProvider);
    final Widget body;
    if (!enabled || !isValidAnnouncementId(widget.announcementId)) {
      body = _message(
        Icons.campaign_outlined,
        tr('Không mở được thông báo', 'Can\'t open the announcement'),
        tr(
          'Thông báo này không tồn tại hoặc máy chủ chưa hỗ trợ.',
          'This announcement doesn\'t exist or your server doesn\'t support it.',
        ),
      );
    } else {
      final async = ref.watch(announcementDetailProvider(_key));
      final data = async.valueOrNull;
      if (data != null) {
        final item = _receipt == null ? data : data.withReceipt(_receipt!);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _markReadOnce(data, item);
        });
        body = _content(item);
      } else if (async.hasError) {
        body = _error(async.error!);
      } else {
        body = const WebTuiLoadingState(key: Key('announcement_loading'));
      }
    }
    return Scaffold(
      backgroundColor: WebTuiColors.page,
      appBar: AppBar(
        title: Text(tr('Thông báo công ty', 'Company announcement')),
        backgroundColor: WebTuiColors.page,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(child: body),
    );
  }

  Widget _message(IconData icon, String title, String message) =>
      WebTuiEmptyState(
        key: const Key('announcement_message'),
        title: title,
        message: message,
        icon: icon,
      );

  Widget _error(Object error) {
    final kind = failureKindOf(error);
    if (kind == FailureKind.forbidden) {
      return WebTuiEmptyState(
        key: const Key('announcement_forbidden'),
        title: tr('Không có quyền xem', 'No access'),
        message: tr(
          'Bạn không có quyền xem thông báo này.',
          'You don\'t have permission to view this announcement.',
        ),
        icon: WebTuiIcons.lock,
      );
    }
    if (kind == FailureKind.notFound) {
      return _message(
        Icons.campaign_outlined,
        tr('Không tìm thấy thông báo', 'Announcement not found'),
        announcementFailureText(error),
      );
    }
    return WebTuiErrorState(
      key: const Key('announcement_error'),
      title: tr('Không tải được thông báo', 'Couldn\'t load the announcement'),
      message: announcementFailureText(error),
      onRetry: () => ref.invalidate(announcementDetailProvider(_key)),
    );
  }

  Widget _content(Announcement item) {
    final author = item.author;
    final authorName = author.displayName.trim();
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(announcementSummaryProvider);
        ref.invalidate(announcementDetailProvider(_key));
        try {
          await ref.read(announcementDetailProvider(_key).future);
        } on Object {
          // Màn vẫn giữ bản cũ: báo là chưa tải lại được.
          _snack(
            tr(
              'Chưa tải lại được thông báo. Kiểm tra mạng rồi thử lại.',
              'Couldn\'t refresh the announcement. Check your connection and try again.',
            ),
          );
        }
      },
      child: ListView(
        key: const Key('announcement_detail_list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            item.title,
            key: const Key('announcement_title'),
            style: WebTuiTypography.titleLarge.copyWith(
              color: WebTuiColors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              WebTuiAvatar(
                label: authorName.isEmpty ? '?' : authorName,
                imageUrl: author.avatarUrl,
                size: 36,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (authorName.isNotEmpty)
                      Text(
                        authorName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: WebTuiTypography.bodyMedium.copyWith(
                          color: WebTuiColors.textPrimary,
                        ),
                      ),
                    if (item.createdAt != null)
                      Text(
                        formatAnnouncementTime(item.createdAt),
                        key: const Key('announcement_time'),
                        style: WebTuiTypography.bodySmall.copyWith(
                          color: WebTuiColors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (item.detailBadges.isNotEmpty) ...[
            const SizedBox(height: 12),
            AnnouncementBadges(badges: item.detailBadges),
          ],
          const SizedBox(height: 16),
          if (item.isWithdrawn) _withdrawnNote(item),
          // Bài đã thu hồi: máy chủ chỉ còn gửi nội dung cho người có quyền
          // quản lý, để xem lại đã đăng gì.
          if (item.isWithdrawn && item.body.trim().isNotEmpty)
            const SizedBox(height: 16),
          if (!item.isWithdrawn || item.body.trim().isNotEmpty)
            LinkifiedText(
              text: item.body,
              onOpenLink: (url) => openAnnouncementLink(context, ref, url),
            ),
          if (item.canAcknowledge || item.hasAcknowledged) ...[
            const SizedBox(height: 24),
            WebTuiFadeSwap<bool>(
              // Có khoá: số dòng phía trên đổi thì khối này vẫn được giữ lại
              // (không dựng mới, mất đoạn mờ dần).
              key: const ValueKey('announcement_ack'),
              value: item.hasAcknowledged,
              builder: (context, done) =>
                  done ? _ackDone(item) : _ackButton(item),
            ),
          ],
          if (item.canManage) ...[
            const SizedBox(height: 24),
            _manageBlock(item),
          ],
        ],
      ),
    );
  }

  Widget _withdrawnNote(Announcement item) => Container(
    key: const Key('announcement_withdrawn_note'),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: WebTuiColors.backgroundMuted,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      item.withdrawnAt == null
          ? tr(
              'Thông báo này đã được thu hồi.',
              'This announcement was withdrawn.',
            )
          : tr(
              'Thông báo này đã được thu hồi lúc ${formatAnnouncementTime(item.withdrawnAt)}.',
              'This announcement was withdrawn at ${formatAnnouncementTime(item.withdrawnAt)}.',
            ),
      style: WebTuiTypography.bodyMedium.copyWith(
        color: WebTuiColors.textSecondary,
      ),
    ),
  );

  Widget _ackButton(Announcement item) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      key: const Key('announcement_ack_button'),
      // Nền có chữ trắng: primaryFill (nền tối đậm hơn primary cho đủ tương
      // phản), như nút chính của hộp thoại.
      style: FilledButton.styleFrom(
        backgroundColor: WebTuiColors.of(context).primaryFill,
        foregroundColor: WebTuiColors.of(context).textOnPrimary,
        minimumSize: const Size.fromHeight(52),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      onPressed: _acknowledging ? null : () => _acknowledge(item),
      child: _acknowledging
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(
              tr('Đã đọc và xác nhận', 'I\'ve read and confirm'),
              textAlign: TextAlign.center,
            ),
    ),
  );

  Widget _ackDone(Announcement item) => Row(
    key: const Key('announcement_ack_done'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Icons.check_circle_rounded, color: WebTuiColors.accentGreen),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          tr(
            'Bạn đã xác nhận lúc ${formatAnnouncementTime(item.myAcknowledgedAt)}',
            'You confirmed at ${formatAnnouncementTime(item.myAcknowledgedAt)}',
          ),
          style: WebTuiTypography.bodyMedium.copyWith(
            color: WebTuiColors.textPrimary,
          ),
        ),
      ),
    ],
  );

  Widget _manageBlock(Announcement item) {
    final filters = <AnnouncementRecipientFilter>[
      AnnouncementRecipientFilter.all,
      if (item.requireAck) AnnouncementRecipientFilter.pending,
      if (item.requireAck) AnnouncementRecipientFilter.acknowledged,
      AnnouncementRecipientFilter.unread,
    ];
    String label(AnnouncementRecipientFilter filter) => switch (filter) {
      AnnouncementRecipientFilter.all => tr('Tất cả', 'All'),
      AnnouncementRecipientFilter.pending => tr(
        'Chưa xác nhận',
        'Not confirmed',
      ),
      AnnouncementRecipientFilter.acknowledged => tr(
        'Đã xác nhận',
        'Confirmed',
      ),
      AnnouncementRecipientFilter.unread => tr('Chưa đọc', 'Unread'),
    };
    final selected = filters
        .indexOf(_recipientFilter)
        .clamp(0, filters.length - 1);
    final recipientsKey = (
      workspaceId: widget.workspaceId,
      announcementId: item.id,
      status: filters[selected],
    );
    final recipients = ref.watch(announcementRecipientsProvider(recipientsKey));
    return Container(
      key: const Key('announcement_manage'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: WebTuiColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WebTuiColors.border.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Tiến độ', 'Progress'),
            style: WebTuiTypography.titleMedium.copyWith(
              color: WebTuiColors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          AnnouncementProgress(announcement: item),
          const SizedBox(height: 12),
          WebTuiFilterChipBar(
            semanticLabel: tr('Lọc người nhận', 'Filter recipients'),
            // Trong thẻ đã có lề 16: chip thẳng hàng với chữ "Tiến độ".
            horizontalPadding: 0,
            selectedIndex: selected,
            onSelected: (index) =>
                setState(() => _recipientFilter = filters[index]),
            chips: [
              for (final filter in filters)
                WebTuiFilterChipData(
                  key: Key('recipients_filter_${filter.name}'),
                  label: label(filter),
                ),
            ],
          ),
          _recipientList(item, recipientsKey, recipients),
          const SizedBox(height: 12),
          // Giống web: bài cần xác nhận nhắc người chưa xác nhận, bài thường
          // nhắc người chưa đọc; không còn ai thì nút mờ.
          if (!item.isWithdrawn)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const Key('announcement_remind_button'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: _reminding || _nobodyToRemind(item)
                    ? null
                    : () => _remind(item),
                icon: const Icon(Icons.notifications_active_outlined),
                label: Text(
                  item.requireAck
                      ? tr(
                          'Nhắc người chưa xác nhận',
                          'Remind people who haven\'t confirmed',
                        )
                      : tr(
                          'Nhắc người chưa đọc',
                          'Remind people who haven\'t read it',
                        ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          if (!item.isWithdrawn) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: TextButton.icon(
                key: const Key('announcement_withdraw_button'),
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: WebTuiColors.danger,
                ),
                onPressed: _withdrawing ? null : () => _withdraw(item),
                icon: const Icon(Icons.undo_rounded),
                label: Text(tr('Thu hồi', 'Withdraw')),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Đã biết số đếm và ai cũng đã xác nhận (bài cần xác nhận) / đã đọc.
  bool _nobodyToRemind(Announcement item) {
    final total = item.recipientCount;
    final done = item.requireAck ? item.acknowledgedCount : item.readCount;
    if (total == null || done == null) return false;
    return total - done <= 0;
  }

  Widget _recipientList(
    Announcement item,
    AnnouncementRecipientsKey key,
    PagedState<AnnouncementRecipient> state,
  ) {
    final Widget child;
    if (state.loading) {
      child = const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    } else if (state.error != null) {
      child = Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            Text(
              state.error!,
              key: const Key('recipients_error'),
              textAlign: TextAlign.center,
              style: WebTuiTypography.bodySmall.copyWith(
                color: WebTuiColors.textSecondary,
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => ref
                  .read(announcementRecipientsProvider(key).notifier)
                  .reload(),
              child: Text(tr('Thử lại', 'Retry')),
            ),
          ],
        ),
      );
    } else if (state.items.isEmpty) {
      child = Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(
          tr('Không có ai trong mục này.', 'Nobody in this list.'),
          key: const Key('recipients_empty'),
          textAlign: TextAlign.center,
          style: WebTuiTypography.bodyMedium.copyWith(
            color: WebTuiColors.textMuted,
          ),
        ),
      );
    } else {
      child = Column(
        key: const Key('recipients_list'),
        children: [
          for (final recipient in state.items)
            AnnouncementRecipientTile(
              key: ValueKey('recipient_${recipient.userId}'),
              recipient: recipient,
              requireAck: item.requireAck,
            ),
          if (state.loadingMore)
            const Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (state.hasMore || state.moreError != null)
            TextButton(
              key: const Key('recipients_more'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => ref
                  .read(announcementRecipientsProvider(key).notifier)
                  .loadMore(retry: true),
              child: Text(
                state.moreError ?? tr('Xem thêm', 'Show more'),
                textAlign: TextAlign.center,
              ),
            ),
        ],
      );
    }
    return Padding(padding: const EdgeInsets.only(top: 8), child: child);
  }
}
