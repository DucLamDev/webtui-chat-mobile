import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../design_system/components/webtui_dialogs.dart';
import '../../../../design_system/components/webtui_filter_chips.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_radii.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../../announcements/presentation/controllers/announcement_providers.dart'
    show PagedState;
import '../../application/invoice_text.dart';
import '../../domain/entities/invoice.dart';
import '../../domain/invoice_rules.dart';
import '../controllers/invoice_providers.dart';
import '../invoice_bot_room.dart';
import '../invoice_routes.dart';
import '../widgets/invoice_sheets.dart';
import '../widgets/invoice_widgets.dart';

/// Sổ hoá đơn: tìm, lọc theo nhóm, danh sách mới trước chia theo ngày gửi.
class InvoicesScreen extends ConsumerStatefulWidget {
  const InvoicesScreen({required this.workspaceId, this.now, super.key});

  final String workspaceId;

  /// Đồng hồ để chia "Hôm nay / Hôm qua" (test truyền giờ cố định).
  final DateTime Function()? now;

  @override
  ConsumerState<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends ConsumerState<InvoicesScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  InvoiceFilter _filter = const InvoiceFilter();

  InvoiceListKey get _listKey =>
      (workspaceId: widget.workspaceId, filter: _filter);

  InvoiceListKey get _summaryKey => (
    workspaceId: widget.workspaceId,
    filter: _filter.copyWith(group: '', attention: false),
  );

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) {
        setState(() => _filter = _filter.copyWith(search: text.trim()));
      }
    });
    setState(() {});
  }

  void _clearFilters() {
    _debounce?.cancel();
    _search.clear();
    setState(() => _filter = const InvoiceFilter());
  }

  Future<void> _refresh() async {
    retryInvoiceOptions(ref, widget.workspaceId);
    ref.invalidate(invoiceSummaryProvider);
    await ref.read(invoiceListProvider(_listKey).notifier).reload();
  }

  Future<void> _open(InvoiceItem item) async {
    final location = invoiceDetailLocation(
      workspaceId: widget.workspaceId,
      invoiceId: item.id,
    );
    if (location == null) return;
    await context.push<void>(location);
    if (mounted) unawaited(_refresh());
  }

  Future<void> _openFilters(InvoiceOptions options) async {
    final next = await showInvoiceFilterSheet(
      context,
      filter: _filter,
      options: options,
    );
    if (next != null && mounted) setState(() => _filter = next);
  }

  Future<void> _openMenu(InvoiceOptions options) async {
    final access = options.access;
    final choice = await showWebTuiSheet<String>(
      context: context,
      builder: (sheetContext) {
        Widget tile(String value, IconData icon, String title) =>
            WebTuiSheetActionTile(
              key: Key('invoice_menu_$value'),
              icon: icon,
              title: title,
              onTap: () => Navigator.of(sheetContext).pop(value),
            );
        return InvoiceSheetBody(
          children: [
            if (access.use)
              tile(
                'mine',
                Icons.apartment_rounded,
                tr('Công ty của tôi', 'My company'),
              ),
            if (access.viewAll)
              tile(
                'export',
                WebTuiIcons.download,
                tr('Tải gộp', 'Bulk download'),
              ),
            if (access.manage) ...[
              tile(
                'companies',
                WebTuiIcons.workspace,
                tr('Công ty', 'Companies'),
              ),
              tile(
                'sites',
                WebTuiIcons.language,
                tr('Trang đã tin', 'Trusted sites'),
              ),
            ],
            const SizedBox(height: WebTuiSpacing.sm),
          ],
        );
      },
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'mine':
        await showInvoiceMyCompanySheet(
          context,
          workspaceId: widget.workspaceId,
        );
      case 'export':
        await showInvoiceExportSheet(
          context,
          workspaceId: widget.workspaceId,
          options: options,
          filter: _filter,
        );
      case 'companies':
        await context.push<void>(invoiceCompaniesLocation(widget.workspaceId));
      case 'sites':
        await context.push<void>(invoiceSitesLocation(widget.workspaceId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(invoicesEnabledProvider);
    final options = enabled
        ? ref.watch(invoiceOptionsProvider(widget.workspaceId))
        : null;
    final loaded = options?.valueOrNull;
    return Scaffold(
      backgroundColor: WebTuiColors.page,
      appBar: AppBar(
        title: Text(tr('Sổ hoá đơn', 'Invoices')),
        backgroundColor: WebTuiColors.page,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        bottom: false,
        child: !enabled
            ? InvoiceStateView(
                icon: WebTuiIcons.file,
                title: tr(
                  'Tổ chức này chưa bật Bot Kế toán',
                  'The accounting bot is not turned on',
                ),
                message: invoiceAskBotText,
              )
            : _content(loaded),
      ),
      bottomNavigationBar: loaded == null || !loaded.access.any
          ? null
          : InvoiceBottomBar(
              children: [
                OutlinedButton.icon(
                  key: const Key('invoice_filter_button'),
                  onPressed: () => _openFilters(loaded),
                  icon: const Icon(WebTuiIcons.filter, size: 20),
                  label: Text(
                    _filter.extraCount == 0
                        ? tr('Bộ lọc', 'Filters')
                        : tr(
                            'Bộ lọc (${_filter.extraCount})',
                            'Filters (${_filter.extraCount})',
                          ),
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('invoice_menu_button'),
                  onPressed: () => _openMenu(loaded),
                  icon: const Icon(WebTuiIcons.more, size: 20),
                  label: Text(tr('Việc khác', 'More')),
                ),
              ],
            ),
    );
  }

  Widget _content(InvoiceOptions? options) {
    final state = ref.watch(invoiceListProvider(_listKey));
    final summary = ref.watch(invoiceSummaryProvider(_summaryKey)).valueOrNull;
    final groups = summary?.groups ?? const <InvoiceGroupCount>[];
    final manage = options?.access.manage ?? false;
    final attention = summary?.attention ?? 0;
    final interval = state.items.any((item) => item.isWorking)
        ? const Duration(seconds: 15)
        : const Duration(seconds: 60);
    // Không được xem / bot tắt: chỉ còn câu báo, không ô tìm, không nhóm.
    if (state.forbidden || state.errorCode == 'INVOICE_BOT_OFF') {
      return _list(state, options);
    }
    return InvoicePoller(
      interval: interval,
      onTick: _refresh,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              WebTuiSpacing.lg,
              WebTuiSpacing.xs,
              WebTuiSpacing.lg,
              WebTuiSpacing.sm,
            ),
            child: TextField(
              key: const Key('invoice_search'),
              controller: _search,
              onChanged: _onSearch,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: tr(
                  'Tìm bên bán, số hoá đơn, mã số thuế',
                  'Search seller, number, tax ID',
                ),
                prefixIcon: const Icon(WebTuiIcons.search, size: 20),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: tr('Xoá ô tìm', 'Clear search'),
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _search.clear();
                          _onSearch('');
                        },
                      ),
                filled: true,
                fillColor: WebTuiColors.chipBackground,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(WebTuiRadii.md),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          if (groups.isNotEmpty) _chips(summary!.total, groups),
          if (_filter.isActive) _activeFilter(options),
          if (manage && attention > 0 && !_filter.attention)
            _attentionLine(attention),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: _list(state, options),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chips(int total, List<InvoiceGroupCount> groups) {
    final values = ['', for (final group in groups) group.group];
    final selected = values.indexOf(_filter.group);
    return WebTuiFilterChipBar(
      semanticLabel: tr('Lọc theo tình trạng', 'Filter by status'),
      selectedIndex: selected < 0 ? 0 : selected,
      // Số trên nhóm và số ở dòng "cần xem lại" đếm riêng, nên chọn cái này thì
      // bỏ cái kia.
      onSelected: (index) => setState(
        () =>
            _filter = _filter.copyWith(group: values[index], attention: false),
      ),
      chips: [
        WebTuiFilterChipData(
          key: const Key('invoice_group_all'),
          label: tr('Tất cả', 'All'),
          count: total,
        ),
        for (final group in groups)
          WebTuiFilterChipData(
            key: Key('invoice_group_${group.group}'),
            label: invoiceGroupText(group.group, group.label),
            count: group.count,
          ),
      ],
    );
  }

  Widget _activeFilter(InvoiceOptions? options) {
    String? companyName(String id) {
      for (final company in options?.companies ?? const <InvoiceCompany>[]) {
        if (company.id == id) return company.label;
      }
      return null;
    }

    String? senderName(String id) {
      for (final sender in options?.senders ?? const <InvoicePerson>[]) {
        if (sender.id == id) return sender.displayName;
      }
      return null;
    }

    final text = [
      if (_filter.attention) tr('Cần xem lại', 'Needs another look'),
      if (_filter.month.isNotEmpty) formatInvoiceMonth(_filter.month),
      ?companyName(_filter.companyId),
      ?senderName(_filter.senderId),
      if (_filter.mine) tr('Chỉ của tôi', 'Only mine'),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: WebTuiSpacing.lg),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.isEmpty ? tr('Đang lọc', 'Filtered') : text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: WebTuiTypography.bodySmall.copyWith(
                color: WebTuiColors.textSecondary,
              ),
            ),
          ),
          TextButton(
            key: const Key('invoice_clear_filter'),
            onPressed: _clearFilters,
            child: Text(tr('Bỏ lọc', 'Clear filters')),
          ),
        ],
      ),
    );
  }

  Widget _attentionLine(int count) {
    final fill = invoiceToneFill(WebTuiColors.accentAmber);
    final color = WebTuiColors.textPrimary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        WebTuiSpacing.lg,
        WebTuiSpacing.xs,
        WebTuiSpacing.lg,
        WebTuiSpacing.xs,
      ),
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(WebTuiRadii.md),
        child: InkWell(
          key: const Key('invoice_attention'),
          borderRadius: BorderRadius.circular(WebTuiRadii.md),
          onTap: () => setState(
            () => _filter = _filter.copyWith(group: '', attention: true),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: WebTuiSpacing.md,
                vertical: WebTuiSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(
                        '$count hoá đơn đã xong nhưng cần xem lại',
                        count == 1
                            ? '1 finished invoice needs another look'
                            : '$count finished invoices need another look',
                      ),
                      style: WebTuiTypography.bodyMedium.copyWith(color: color),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(PagedState<InvoiceItem> state, InvoiceOptions? options) {
    if (state.loading) return const InvoiceSkeleton();
    if (state.errorCode == 'INVOICE_BOT_OFF') {
      return InvoiceStateView(
        key: const Key('invoice_bot_off'),
        icon: WebTuiIcons.file,
        title: state.error!,
        message: invoiceAskBotText,
      );
    }
    if (state.forbidden) {
      return InvoiceStateView(
        key: const Key('invoice_forbidden'),
        icon: WebTuiIcons.lock,
        title: tr(
          'Bạn chưa được cấp quyền dùng Sổ hoá đơn',
          'You don\'t have access to invoices',
        ),
        message: invoiceAskAccessText,
      );
    }
    if (state.error != null) {
      return InvoiceStateView(
        key: const Key('invoice_error'),
        icon: Icons.wifi_off_rounded,
        title: tr('Không tải được hoá đơn', 'Couldn\'t load invoices'),
        message: state.error!,
        actionLabel: tr('Thử lại', 'Retry'),
        onAction: _refresh,
      );
    }
    if (state.items.isEmpty) {
      if (_filter.isActive) {
        return InvoiceStateView(
          key: const Key('invoice_empty_filtered'),
          icon: WebTuiIcons.search,
          title: tr(
            'Không có hoá đơn khớp bộ lọc',
            'No invoices match the filters',
          ),
          actionLabel: tr('Bỏ lọc', 'Clear filters'),
          onAction: _clearFilters,
        );
      }
      final use = options?.access.use ?? false;
      final email = options?.botEmail ?? '';
      return InvoiceStateView(
        key: const Key('invoice_empty'),
        icon: Icons.receipt_long_rounded,
        title: tr('Chưa có hoá đơn nào', 'No invoices yet'),
        message: email.isEmpty
            ? tr(
                'Gửi link, ảnh hoặc tệp hoá đơn cho Bot Kế toán trong chat.',
                'Send an invoice link, photo or file to the accounting bot in chat.',
              )
            : tr(
                'Gửi link, ảnh hoặc tệp hoá đơn cho Bot Kế toán trong chat, hoặc chuyển tiếp thư hoá đơn tới $email.',
                'Send an invoice link, photo or file to the accounting bot in chat, or forward invoice emails to $email.',
              ),
        actionLabel: use
            ? tr('Mở Bot Kế toán', 'Open the accounting bot')
            : null,
        onAction: () => openInvoiceBot(context, ref, widget.workspaceId),
      );
    }

    final showSender = options?.access.viewAll ?? false;
    final showCompany = (options?.companies.length ?? 0) > 1;
    final now = (widget.now ?? DateTime.now)();
    final rows = <Object>[];
    String? day;
    for (final item in state.items) {
      final label = _dayLabel(item.createdAt, now);
      if (label != null && label != day) rows.add(day = label);
      rows.add(item);
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 240) {
          ref.read(invoiceListProvider(_listKey).notifier).loadMore();
        }
        return false;
      },
      child: ListView.builder(
        key: const Key('invoice_list'),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: rows.length + 1,
        itemBuilder: (context, index) {
          if (index == rows.length) return _footer(state);
          final row = rows[index];
          if (row is String) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(
                WebTuiSpacing.lg,
                WebTuiSpacing.md,
                WebTuiSpacing.lg,
                0,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  row,
                  style: WebTuiTypography.bodySmall.copyWith(
                    color: WebTuiColors.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            );
          }
          final item = row as InvoiceItem;
          return InvoiceRow(
            key: ValueKey('invoice_${item.id}'),
            item: item,
            showSender: showSender,
            showCompany: showCompany,
            onTap: () => _open(item),
          );
        },
      ),
    );
  }

  String? _dayLabel(DateTime? at, DateTime now) {
    if (at == null) return null;
    final ago = invoiceDaysAgo(at, now);
    if (ago == 0) return tr('Hôm nay', 'Today');
    if (ago == 1) return tr('Hôm qua', 'Yesterday');
    return formatInvoiceDay(at);
  }

  Widget _footer(PagedState<InvoiceItem> state) {
    if (state.loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(WebTuiSpacing.lg),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (state.moreError == null) {
      return const SizedBox(height: WebTuiSpacing.xxl);
    }
    return Padding(
      padding: const EdgeInsets.all(WebTuiSpacing.sm),
      child: Column(
        children: [
          Text(state.moreError!, textAlign: TextAlign.center),
          TextButton(
            onPressed: () => ref
                .read(invoiceListProvider(_listKey).notifier)
                .loadMore(retry: true),
            child: Text(tr('Thử lại', 'Retry')),
          ),
        ],
      ),
    );
  }
}
