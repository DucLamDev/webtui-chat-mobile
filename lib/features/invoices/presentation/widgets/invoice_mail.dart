import 'package:flutter/material.dart';

import '../../../../design_system/components/webtui_dialogs.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_radii.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/invoice.dart';
import '../../domain/invoice_rules.dart';
import 'invoice_widgets.dart';

/// Thư mang hoá đơn tới: ai gửi, địa chỉ có thật không, hoá đơn khác cùng thư
/// đã về đâu.
class InvoiceMailSection extends StatelessWidget {
  const InvoiceMailSection({
    required this.mail,
    required this.onOpen,
    super.key,
  });

  final InvoiceMail mail;

  /// Mở một hoá đơn khác theo mã.
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final sibling = mail.sibling;
    final caution = invoiceReadable(
      WebTuiColors.accentAmber,
      WebTuiColors.page,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InvoiceSectionTitle(tr('Thư', 'Email')),
        InvoiceInfo(
          tr('Người gửi thư', 'From'),
          [
            mail.fromName,
            mail.from,
          ].where((line) => line.isNotEmpty).join('\n'),
        ),
        if (!mail.verified)
          Padding(
            padding: const EdgeInsets.only(bottom: WebTuiSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded, size: 18, color: caution),
                const SizedBox(width: WebTuiSpacing.xs),
                Expanded(
                  child: Text(
                    tr(
                      'Địa chỉ gửi chưa được xác nhận, có thể là giả.',
                      'The sender\'s address isn\'t verified and may be fake.',
                    ),
                    style: WebTuiTypography.bodySmall.copyWith(color: caution),
                  ),
                ),
              ],
            ),
          ),
        InvoiceInfo(tr('Tiêu đề', 'Subject'), mail.subject),
        InvoiceInfo(
          tr('Nhận lúc', 'Received'),
          formatInvoiceDateTime(mail.receivedAt),
        ),
        if (sibling != null)
          InvoiceLink(
            tr(
              'Hoá đơn khác trong thư này đã ghép vào ${sibling.code}',
              'Another invoice in this email went to ${sibling.code}',
            ),
            key: const Key('invoice_mail_sibling'),
            onPressed: () => onOpen(sibling.id),
          ),
      ],
    );
  }
}

String _waitingTitle(InvoiceWaiting item) =>
    [item.code, item.title].where((text) => text.isNotEmpty).join(' · ');

String _waitingMeta(InvoiceWaiting item) => [
  if (item.senderName.isNotEmpty) item.senderName,
  if (item.createdAt != null) formatInvoiceDateTime(item.createdAt),
].join(' · ');

/// Ô chọn yêu cầu đang chờ: bấm mở tấm danh sách, cái bot thấy hợp đứng trước.
class InvoiceWaitingField extends StatelessWidget {
  const InvoiceWaitingField({
    required this.waiting,
    required this.value,
    required this.onChanged,
    this.errorText,
    super.key,
  });

  final List<InvoiceWaiting> waiting;
  final InvoiceWaiting? value;
  final ValueChanged<String> onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final target = value;
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(WebTuiRadii.md),
        onTap: () async {
          final id = await showWebTuiSheet<String>(
            context: context,
            builder: (_) => _WaitingSheet(waiting: waiting, value: target?.id),
          );
          if (id != null) onChanged(id);
        },
        child: InputDecorator(
          isEmpty: target == null,
          decoration: InputDecoration(
            hintText: tr('Chọn yêu cầu', 'Pick a request'),
            suffixIcon: const Icon(Icons.expand_more_rounded),
            helperText: target == null
                ? _attachNote
                : [
                    _waitingMeta(target),
                    target.note,
                  ].where((text) => text.isNotEmpty).join('\n'),
            helperMaxLines: 6,
            errorText: errorText,
            errorMaxLines: 6,
          ),
          child: target == null
              ? null
              : Text(
                  _waitingTitle(target),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: WebTuiTypography.bodyMedium.copyWith(
                    color: WebTuiColors.textPrimary,
                  ),
                ),
        ),
      ),
    );
  }
}

String get _attachNote => tr(
  'Hoá đơn trong thư sẽ tính cho người gửi yêu cầu bạn chọn.',
  'The invoice in the email will belong to whoever sent the request you pick.',
);

class _WaitingSheet extends StatelessWidget {
  const _WaitingSheet({required this.waiting, required this.value});

  final List<InvoiceWaiting> waiting;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final suggested = waiting.where((item) => item.suggested).toList();
    final others = waiting.where((item) => !item.suggested).toList();
    return InvoiceSheetBody(
      children: [
        WebTuiSheetHeader(
          title: tr('Yêu cầu đang chờ hoá đơn', 'Requests waiting'),
          subtitle: _attachNote,
        ),
        if (suggested.isNotEmpty) ...[
          _heading(tr('Bot thấy hợp', 'Likely matches')),
          for (final item in suggested) _row(context, item),
        ],
        if (others.isNotEmpty) ...[
          if (suggested.isNotEmpty)
            _heading(tr('Các yêu cầu khác', 'Other requests')),
          for (final item in others) _row(context, item),
        ],
      ],
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(
      WebTuiSpacing.xl,
      WebTuiSpacing.sm,
      WebTuiSpacing.xl,
      0,
    ),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: WebTuiTypography.bodySmall.copyWith(
          color: WebTuiColors.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );

  Widget _row(BuildContext context, InvoiceWaiting item) => ListTile(
    key: ValueKey('invoice_waiting_${item.id}'),
    contentPadding: const EdgeInsets.symmetric(horizontal: WebTuiSpacing.xl),
    selected: item.id == value,
    title: Text(
      _waitingTitle(item),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: invoiceRowTitle,
    ),
    subtitle: Text(
      [
        _waitingMeta(item),
        item.note,
      ].where((text) => text.isNotEmpty).join('\n'),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: invoiceRowMeta,
    ),
    trailing: item.id == value
        ? Icon(Icons.check_rounded, semanticLabel: tr('Đang chọn', 'Selected'))
        : null,
    onTap: () => Navigator.of(context).pop(item.id),
  );
}
