import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/error/failure.dart';
import '../../../../design_system/components/webtui_dialogs.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_radii.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../application/invoice_text.dart';
import '../../domain/entities/invoice.dart';
import '../../domain/invoice_rules.dart';
import '../controllers/invoice_providers.dart';
import '../invoice_bot_room.dart';
import '../invoice_routes.dart';
import '../widgets/invoice_files.dart';
import '../widgets/invoice_history.dart';
import '../widgets/invoice_mail.dart';
import '../widgets/invoice_resolve_panel.dart';
import '../widgets/invoice_widgets.dart';

/// Chi tiết một hoá đơn: đang vướng gì, số liệu, tệp, bot đã làm gì.
class InvoiceDetailScreen extends ConsumerStatefulWidget {
  const InvoiceDetailScreen({
    required this.workspaceId,
    required this.invoiceId,
    super.key,
  });

  final String workspaceId;
  final String invoiceId;

  @override
  ConsumerState<InvoiceDetailScreen> createState() =>
      _InvoiceDetailScreenState();
}

class _InvoiceDetailScreenState extends ConsumerState<InvoiceDetailScreen> {
  final _note = TextEditingController();
  bool _noteEdited = false;
  String? _busy;

  InvoiceKey get _key =>
      (workspaceId: widget.workspaceId, invoiceId: widget.invoiceId);

  InvoiceDetailController get _controller =>
      ref.read(invoiceDetailProvider(_key).notifier);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _refresh() {
    retryInvoiceOptions(ref, widget.workspaceId);
    return _controller.reload();
  }

  /// Một việc tại một thời điểm; xong thì báo [done], lỗi thì báo câu dễ hiểu.
  Future<bool> _run(
    String name,
    Future<Failure?> Function() action,
    String done,
  ) async {
    if (_busy != null) return false;
    setState(() => _busy = name);
    final failure = await action();
    if (!mounted) return false;
    setState(() => _busy = null);
    _say(failure == null ? done : invoiceFailureText(failure));
    return failure == null;
  }

  Future<void> _cancel() async {
    final reason = await showWebTuiSheet<String>(
      context: context,
      builder: (_) => const _CancelSheet(),
    );
    if (reason == null || !mounted) return;
    await _run(
      'cancel',
      () => _controller.cancel(reason),
      tr('Đã bỏ hoá đơn.', 'Invoice cancelled.'),
    );
  }

  void _openInvoice(String id) {
    final location = invoiceDetailLocation(
      workspaceId: widget.workspaceId,
      invoiceId: id,
    );
    if (location != null) context.push<void>(location);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(invoiceDetailProvider(_key));
    final options = ref
        .watch(invoiceOptionsProvider(widget.workspaceId))
        .valueOrNull;
    final detail = state.detail;
    return Scaffold(
      backgroundColor: WebTuiColors.page,
      appBar: AppBar(
        title: Text(detail?.item.code ?? tr('Hoá đơn', 'Invoice')),
        backgroundColor: WebTuiColors.page,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        child: detail == null
            ? state.failure == null
                  ? const InvoiceSkeleton()
                  : _failure(state.failure!)
            : InvoicePoller(
                interval: invoiceDetailInterval(detail),
                onTick: _refresh,
                child: RefreshIndicator(
                  onRefresh: _refresh,
                  child: SingleChildScrollView(
                    key: const Key('invoice_detail'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(WebTuiSpacing.lg),
                    child: _body(detail, options),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _failure(Failure failure) {
    final off = failure.hasCode('INVOICE_BOT_OFF');
    final forbidden = failure.kind == FailureKind.forbidden;
    final missing = !off && failure.kind == FailureKind.notFound;
    return InvoiceStateView(
      key: const Key('invoice_detail_error'),
      icon: forbidden
          ? WebTuiIcons.lock
          : missing || off
          ? WebTuiIcons.file
          : Icons.wifi_off_rounded,
      title: off
          ? invoiceFailureText(failure)
          : forbidden
          ? tr(
              'Bạn chưa được cấp quyền dùng Sổ hoá đơn',
              'You don\'t have access to invoices',
            )
          : missing
          ? tr(
              'Không tìm thấy hoá đơn này hoặc bạn không được xem.',
              'This invoice doesn\'t exist or you can\'t view it.',
            )
          : tr('Không tải được hoá đơn', 'Couldn\'t load the invoice'),
      message: off
          ? invoiceAskBotText
          : forbidden
          ? invoiceAskAccessText
          : missing
          ? ''
          : invoiceFailureText(failure),
      actionLabel: off || forbidden || missing ? null : tr('Thử lại', 'Retry'),
      onAction: _refresh,
    );
  }

  Widget _body(InvoiceDetail detail, InvoiceOptions? options) {
    final item = detail.item;
    final headline = !item.isStuck
        ? null
        : item.attention.isNotEmpty
        ? item.attention
        : item.message.isNotEmpty
        ? item.message
        : invoiceStatusText(item.status, item.statusLabel);
    final panel = detail.canResolve && options != null
        ? InvoiceResolvePanel(
            key: ValueKey('resolve_${item.id}'),
            detail: detail,
            options: options,
            headline: headline,
            onDecide: _controller.resolve,
            onOpen: _openInvoice,
          )
        : null;
    final sections = <Widget>[
      _head(detail),
      if (headline != null) _blocker(detail, headline, panel),
      if (headline == null && panel != null)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InvoiceSectionTitle(tr('Kế toán xử lý', 'Accounting actions')),
            panel,
          ],
        ),
      if (detail.mail != null)
        InvoiceMailSection(mail: detail.mail!, onOpen: _openInvoice),
      ?_figures(detail, options),
      if (detail.portalStatusLabel.isNotEmpty || item.portalMatched)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InvoiceSectionTitle(tr('Sổ kế toán và thuế', 'Books and tax')),
            InvoiceInfo(
              tr('Cổng thuế', 'Tax portal'),
              detail.portalStatusLabel,
            ),
            if (item.portalMatched)
              InvoiceInfo(
                tr('Đối chiếu', 'Matching'),
                tr('Đã khớp Cổng thuế', 'Matched with the tax portal'),
              ),
          ],
        ),
      if (detail.files.isNotEmpty)
        InvoiceFilesSection(invoiceKey: _key, files: detail.files),
      if (detail.steps.isNotEmpty)
        InvoiceHistory(invoiceKey: _key, detail: detail),
      ?_noteSection(detail),
      ?_otherActions(detail),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, section) in sections.indexed) ...[
          if (index > 0) const SizedBox(height: WebTuiSpacing.xxl),
          section,
        ],
      ],
    );
  }

  Widget _head(InvoiceDetail detail) {
    final item = detail.item;
    final total = formatInvoiceMoney(item.total, item.currency);
    final line = [
      if (item.serial.isNotEmpty)
        tr('Ký hiệu ${item.serial}', 'Serial ${item.serial}'),
      if (item.number.isNotEmpty) tr('Số ${item.number}', 'No. ${item.number}'),
      if (item.issueDate.isNotEmpty) formatInvoiceDate(item.issueDate),
    ].join(' · ');
    // Vì sao đã dừng: "Đã ghép vào HD-7.", "Thư này không có hoá đơn."
    final reason = !item.isStuck && item.group == 'closed' ? item.message : '';
    final twin = detail.duplicateOf;
    final parent = detail.parent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.title,
          style: WebTuiTypography.titleLarge.copyWith(
            color: WebTuiColors.textPrimary,
          ),
        ),
        const SizedBox(height: WebTuiSpacing.sm),
        InvoicePill(item: item),
        if (total.isNotEmpty) ...[
          const SizedBox(height: WebTuiSpacing.sm),
          InvoiceAmount(
            total,
            style: WebTuiTypography.titleLarge.copyWith(
              fontSize: 28,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
        if (line.isNotEmpty)
          Text(
            line,
            style: WebTuiTypography.bodySmall.copyWith(
              color: WebTuiColors.textSecondary,
              fontFeatures: invoiceTabular,
            ),
          ),
        if (reason.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: WebTuiSpacing.sm),
            child: Text(
              reason,
              style: WebTuiTypography.bodyMedium.copyWith(
                color: WebTuiColors.textPrimary,
              ),
            ),
          ),
        if (twin != null)
          InvoiceLink(
            reason.contains(twin.code)
                ? tr('Xem ${twin.code}', 'View ${twin.code}')
                : tr(
                    'Cùng hoá đơn với ${twin.code}',
                    'Same invoice as ${twin.code}',
                  ),
            key: const Key('invoice_duplicate_of'),
            onPressed: () => _openInvoice(twin.id),
          ),
        if (parent != null)
          InvoiceLink(
            tr('Tách từ ${parent.code}', 'Split from ${parent.code}'),
            key: const Key('invoice_parent'),
            onPressed: () => _openInvoice(parent.id),
          ),
      ],
    );
  }

  Widget _blocker(InvoiceDetail detail, String headline, Widget? panel) {
    final item = detail.item;
    final tone = invoiceTone('person', item.status);
    final question = detail.question;
    final sender = item.senderName.isEmpty
        ? tr('người gửi', 'the sender')
        : item.senderName;
    // Material (không phải DecoratedBox) để ô tích bên trong còn thấy gợn bấm.
    return Material(
      key: const Key('invoice_blocker'),
      color: WebTuiColors.page,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(WebTuiRadii.md),
        side: BorderSide(color: tone, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(WebTuiSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: invoiceReadable(tone, WebTuiColors.page),
                  semanticLabel: tr('Đang vướng', 'Needs attention'),
                ),
                const SizedBox(width: WebTuiSpacing.sm),
                Expanded(
                  child: Text(
                    headline,
                    style: WebTuiTypography.bodyMedium.copyWith(
                      color: WebTuiColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            if (question != null) ...[
              const SizedBox(height: WebTuiSpacing.md),
              if (question.channelId.isNotEmpty)
                FilledButton(
                  key: const Key('invoice_answer_in_chat'),
                  onPressed: () => context.push<void>(
                    invoiceChatLocation(
                      workspaceId: widget.workspaceId,
                      channelId: question.channelId,
                      messageId: question.messageId,
                    ),
                  ),
                  child: Text(tr('Trả lời trong chat', 'Reply in chat')),
                )
              else
                Text(
                  [
                    tr(
                      'Bot đang chờ $sender trả lời trong chat.',
                      'The bot is waiting for $sender to reply in chat.',
                    ),
                    if (panel != null)
                      tr(
                        'Bạn có thể xử lý ngay ở dưới.',
                        'You can handle it right below.',
                      ),
                  ].join(' '),
                  style: WebTuiTypography.bodyMedium.copyWith(
                    color: WebTuiColors.textSecondary,
                  ),
                ),
            ],
            if (panel != null) ...[
              const SizedBox(height: WebTuiSpacing.md),
              panel,
            ],
          ],
        ),
      ),
    );
  }

  Widget? _figures(InvoiceDetail detail, InvoiceOptions? options) {
    final item = detail.item;
    final digital = detail.digital;
    final figures = detail.invoice;
    final title = InvoiceSectionTitle(tr('Số liệu', 'Figures'));
    if (digital != null && (item.kind == 'digital' || figures == null)) {
      var provider = digital.provider;
      for (final option in options?.digitalProviders ?? const []) {
        if (option.value == digital.provider) provider = option.label;
      }
      final amount = num.tryParse(digital.amount);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          InvoiceInfo(tr('Loại dịch vụ', 'Service'), provider),
          InvoiceInfo(
            tr('Tháng', 'Month'),
            formatInvoiceMonth(digital.folderMonth),
          ),
          InvoiceInfo(
            tr('Số tiền', 'Amount'),
            amount == null
                ? digital.amount
                : formatInvoiceMoney(amount, digital.currency),
          ),
          InvoiceInfo(
            tr('Số hoá đơn', 'Invoice number'),
            digital.invoiceNumber,
          ),
          InvoiceInfo(
            tr('Kỳ dịch vụ', 'Billing period'),
            digital.billingPeriod,
          ),
        ],
      );
    }
    if (figures == null) return null;
    String party(InvoiceParty value) => [
      value.name,
      if (value.taxId.isNotEmpty)
        tr('Mã số thuế ${value.taxId}', 'Tax ID ${value.taxId}'),
    ].where((line) => line.isNotEmpty).join('\n');
    final corrected = detail.corrected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title,
        InvoiceSumView(figures: figures, corrected: corrected),
        const SizedBox(height: WebTuiSpacing.lg),
        InvoiceInfo(
          tr('Bên bán', 'Seller'),
          party(figures.seller),
          edited: corrected.contains('seller_tax_id'),
        ),
        InvoiceInfo(
          tr('Bên mua', 'Buyer'),
          party(figures.buyer),
          edited: corrected.contains('buyer_tax_id'),
        ),
        for (final field in const ['number', 'serial', 'issue_date'])
          if (corrected.contains(field))
            InvoiceInfo(
              invoiceFieldText(field),
              invoiceFieldValue(figures, field),
              edited: true,
            ),
        Text(
          figures.fromXml
              ? tr('Đọc từ tệp XML', 'Read from the XML file')
              : tr('Máy đọc từ ảnh, PDF', 'Machine-read from a photo or PDF'),
          style: WebTuiTypography.bodySmall.copyWith(
            color: WebTuiColors.textSecondary,
          ),
        ),
        if (figures.items.isNotEmpty)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const Key('invoice_lines'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              title: Text(
                tr(
                  'Xem ${figures.items.length} dòng hàng',
                  figures.items.length == 1
                      ? 'Show 1 line item'
                      : 'Show ${figures.items.length} line items',
                ),
                style: WebTuiTypography.bodyMedium,
              ),
              children: [
                for (final line in figures.items) _line(line, figures.currency),
              ],
            ),
          ),
      ],
    );
  }

  Widget _line(InvoiceLine line, String currency) {
    final quantity = line.quantity;
    final price = formatInvoiceMoney(line.unitPrice, currency);
    final detail = [
      if (quantity != null)
        '${formatInvoiceNumber(quantity, maxDecimals: 3)} ${line.unit}'.trim(),
      if (price.isNotEmpty) '× $price',
      if (line.taxRate.isNotEmpty)
        tr('thuế ${line.taxRate}', 'tax ${line.taxRate}'),
    ].join(' ');
    return Padding(
      padding: const EdgeInsets.only(bottom: WebTuiSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(line.description, style: WebTuiTypography.bodyMedium),
          if (detail.isNotEmpty)
            Text(
              detail,
              style: WebTuiTypography.bodySmall.copyWith(
                color: WebTuiColors.textSecondary,
              ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: InvoiceAmount(formatInvoiceMoney(line.amount, currency)),
          ),
        ],
      ),
    );
  }

  Widget? _noteSection(InvoiceDetail detail) {
    final note = detail.item.note;
    final editable = detail.actions.contains('note');
    if (!editable && note.isEmpty) return null;
    if (!_noteEdited && _note.text != note) _note.text = note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InvoiceSectionTitle(tr('Ghi chú', 'Note')),
        if (!editable)
          Text(note, style: WebTuiTypography.bodyMedium)
        else ...[
          TextField(
            key: const Key('invoice_note'),
            controller: _note,
            minLines: 1,
            maxLines: 6,
            maxLength: 500,
            onChanged: (_) => setState(() => _noteEdited = true),
            decoration: InputDecoration(
              hintText: tr('Thêm ghi chú', 'Add a note'),
            ),
          ),
          if (_noteEdited && _note.text.trim() != note)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: const Key('invoice_note_save'),
                onPressed: _busy != null
                    ? null
                    : () async {
                        final saved = await _run(
                          'note',
                          () => _controller.setNote(_note.text.trim()),
                          tr('Đã lưu ghi chú.', 'Note saved.'),
                        );
                        if (saved && mounted) {
                          setState(() => _noteEdited = false);
                        }
                      },
                child: Text(
                  _busy == 'note'
                      ? tr('Đang gửi…', 'Sending…')
                      : tr('Lưu ghi chú', 'Save note'),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget? _otherActions(InvoiceDetail detail) {
    final rerun = detail.actions.contains('rerun');
    final cancel = detail.actions.contains('cancel');
    final chat = detail.channelId.isNotEmpty && detail.cardMessageId.isNotEmpty;
    if (!rerun && !cancel && !chat) return null;
    Widget button(
      String name,
      IconData icon,
      String label,
      VoidCallback onPressed, {
      Color? color,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: WebTuiSpacing.sm),
      child: OutlinedButton.icon(
        key: Key('invoice_$name'),
        style: color == null
            ? null
            : OutlinedButton.styleFrom(foregroundColor: color),
        onPressed: _busy == null ? onPressed : null,
        icon: Icon(icon, size: 20),
        label: Text(
          _busy == name ? tr('Đang gửi…', 'Sending…') : label,
          textAlign: TextAlign.center,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InvoiceSectionTitle(tr('Việc khác', 'More actions')),
        if (rerun)
          button(
            'rerun',
            Icons.refresh_rounded,
            tr('Chạy lại', 'Run again'),
            () => _run(
              'rerun',
              _controller.rerun,
              tr('Đã cho chạy lại.', 'Running again.'),
            ),
          ),
        if (chat)
          button(
            'open_chat',
            WebTuiIcons.messages,
            tr('Mở trong chat', 'Open in chat'),
            () => context.push<void>(
              invoiceChatLocation(
                workspaceId: widget.workspaceId,
                channelId: detail.channelId,
                messageId: detail.cardMessageId,
              ),
            ),
          ),
        if (cancel)
          button(
            'cancel',
            Icons.block_rounded,
            tr('Bỏ hoá đơn', 'Cancel invoice'),
            _cancel,
            color: invoiceDangerText,
          ),
      ],
    );
  }
}

/// Hỏi lại trước khi bỏ; lý do không bắt buộc.
class _CancelSheet extends StatefulWidget {
  const _CancelSheet();

  @override
  State<_CancelSheet> createState() => _CancelSheetState();
}

class _CancelSheetState extends State<_CancelSheet> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InvoiceSheetBody(
    footer: FilledButton(
      key: const Key('invoice_cancel_confirm'),
      style: FilledButton.styleFrom(
        backgroundColor: invoiceDangerText,
        foregroundColor: WebTuiColors.page,
      ),
      onPressed: () => Navigator.of(context).pop(_reason.text.trim()),
      child: Text(tr('Bỏ hoá đơn', 'Cancel invoice')),
    ),
    children: [
      WebTuiSheetHeader(
        title: tr('Bỏ hoá đơn này?', 'Cancel this invoice?'),
        subtitle: tr(
          'Bot dừng xử lý hoá đơn này.',
          'The bot stops working on this invoice.',
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: WebTuiSpacing.lg),
        child: TextField(
          key: const Key('invoice_cancel_reason'),
          controller: _reason,
          maxLength: 300,
          minLines: 1,
          maxLines: 4,
          decoration: InputDecoration(
            labelText: tr('Lý do (không bắt buộc)', 'Reason (optional)'),
          ),
        ),
      ),
    ],
  );
}
