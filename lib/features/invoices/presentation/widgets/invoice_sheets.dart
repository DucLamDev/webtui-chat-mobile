import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../design_system/components/webtui_dialogs.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../application/invoice_text.dart';
import '../../domain/entities/invoice.dart';
import '../controllers/invoice_providers.dart';
import 'invoice_files.dart';
import 'invoice_widgets.dart';

const _side = EdgeInsets.fromLTRB(
  WebTuiSpacing.lg,
  0,
  WebTuiSpacing.lg,
  WebTuiSpacing.md,
);

/// Bộ lọc phụ; trả bộ lọc mới, `null` khi đóng.
Future<InvoiceFilter?> showInvoiceFilterSheet(
  BuildContext context, {
  required InvoiceFilter filter,
  required InvoiceOptions options,
}) => showWebTuiSheet<InvoiceFilter>(
  context: context,
  builder: (_) => _FilterSheet(filter: filter, options: options),
);

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.filter, required this.options});

  final InvoiceFilter filter;
  final InvoiceOptions options;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late InvoiceFilter _filter = widget.filter;

  @override
  Widget build(BuildContext context) {
    final options = widget.options;
    return InvoiceSheetBody(
      footer: FilledButton(
        key: const Key('invoice_filter_apply'),
        onPressed: () => Navigator.of(context).pop(_filter),
        child: Text(tr('Áp dụng', 'Apply')),
      ),
      children: [
        WebTuiSheetHeader(
          title: tr('Bộ lọc', 'Filters'),
          trailing: _filter.extraCount == 0
              ? null
              : TextButton(
                  onPressed: () => setState(
                    () => _filter = _filter.copyWith(
                      month: '',
                      companyId: '',
                      senderId: '',
                      mine: false,
                    ),
                  ),
                  child: Text(tr('Bỏ lọc', 'Clear')),
                ),
        ),
        Padding(
          padding: _side,
          child: InvoiceDropdown(
            key: const Key('invoice_filter_month'),
            label: tr('Tháng trên hoá đơn', 'Invoice month'),
            value: _filter.month,
            options: invoiceMonthOptions(
              DateTime.now(),
              include: _filter.month,
              emptyLabel: tr('Mọi tháng', 'All months'),
            ),
            onChanged: (value) =>
                setState(() => _filter = _filter.copyWith(month: value)),
          ),
        ),
        if (options.companies.length > 1)
          Padding(
            padding: _side,
            child: InvoiceDropdown(
              key: const Key('invoice_filter_company'),
              label: tr('Công ty', 'Company'),
              value: _filter.companyId,
              options: [
                InvoiceOption(
                  value: '',
                  label: tr('Mọi công ty', 'All companies'),
                ),
                for (final company in options.companies)
                  InvoiceOption(value: company.id, label: company.label),
              ],
              onChanged: (value) =>
                  setState(() => _filter = _filter.copyWith(companyId: value)),
            ),
          ),
        if (options.access.viewAll && !_filter.mine)
          Padding(
            padding: _side,
            child: InvoiceDropdown(
              key: const Key('invoice_filter_sender'),
              label: tr('Người gửi', 'Sender'),
              value: _filter.senderId,
              options: [
                InvoiceOption(value: '', label: tr('Mọi người', 'Everyone')),
                for (final sender in options.senders)
                  InvoiceOption(value: sender.id, label: sender.displayName),
              ],
              onChanged: (value) =>
                  setState(() => _filter = _filter.copyWith(senderId: value)),
            ),
          ),
        if (options.access.viewAll && options.access.use)
          SwitchListTile(
            key: const Key('invoice_filter_mine'),
            title: Text(tr('Chỉ của tôi', 'Only mine')),
            value: _filter.mine,
            onChanged: (value) => setState(
              () => _filter = _filter.copyWith(mine: value, senderId: ''),
            ),
          ),
      ],
    );
  }
}

/// Tải gộp theo tháng và công ty.
Future<void> showInvoiceExportSheet(
  BuildContext context, {
  required String workspaceId,
  required InvoiceOptions options,
  required InvoiceFilter filter,
}) => showWebTuiSheet<void>(
  context: context,
  builder: (_) =>
      _ExportSheet(workspaceId: workspaceId, options: options, filter: filter),
);

class _ExportSheet extends ConsumerStatefulWidget {
  const _ExportSheet({
    required this.workspaceId,
    required this.options,
    required this.filter,
  });

  final String workspaceId;
  final InvoiceOptions options;
  final InvoiceFilter filter;

  @override
  ConsumerState<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends ConsumerState<_ExportSheet> {
  late String _month = widget.filter.month;
  late String _companyId = widget.filter.companyId;
  late final InvoiceSaver _saver;
  bool _busy = false;
  String? _error;
  String? _done;

  @override
  void initState() {
    super.initState();
    _saver = InvoiceSaver(ref);
  }

  @override
  void dispose() {
    _saver.dispose();
    super.dispose();
  }

  Future<void> _download() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _done = null;
    });
    final result = await ref
        .read(invoiceRepositoryProvider)
        .export(
          workspaceId: widget.workspaceId,
          month: _month,
          companyId: _companyId,
        );
    if (!mounted) return;
    final file = result.valueOrNull;
    String? done;
    String? error;
    if (file == null) {
      error = invoiceFailureText(result.failureOrNull!);
    } else {
      final saved = await _saver.save(
        context,
        name: file.name,
        mime: 'application/zip',
        bytes: file.bytes,
      );
      done = saved.message;
      error = saved.error;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = done;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final status = _error ?? _done;
    return InvoiceSheetBody(
      footer: FilledButton(
        key: const Key('invoice_export_download'),
        onPressed: _busy ? null : _download,
        child: Text(
          _busy ? tr('Đang tải…', 'Downloading…') : tr('Tải về', 'Download'),
        ),
      ),
      children: [
        WebTuiSheetHeader(
          title: tr('Tải gộp', 'Bulk download'),
          subtitle: tr(
            'Tệp ZIP kèm bảng kê, chỉ gồm hoá đơn đã xong.',
            'A ZIP file with a summary sheet, finished invoices only.',
          ),
        ),
        Padding(
          padding: _side,
          child: InvoiceDropdown(
            label: tr('Tháng trên hoá đơn', 'Invoice month'),
            value: _month,
            options: invoiceMonthOptions(
              DateTime.now(),
              include: _month,
              emptyLabel: tr('Mọi tháng', 'All months'),
            ),
            onChanged: (value) => setState(() => _month = value),
          ),
        ),
        Padding(
          padding: _side,
          child: InvoiceDropdown(
            label: tr('Công ty', 'Company'),
            value: _companyId,
            options: [
              InvoiceOption(
                value: '',
                label: tr('Mọi công ty', 'All companies'),
              ),
              for (final company in widget.options.companies)
                InvoiceOption(value: company.id, label: company.label),
            ],
            onChanged: (value) => setState(() => _companyId = value),
          ),
        ),
        if (status != null)
          Padding(
            padding: _side,
            child: Semantics(
              liveRegion: true,
              child: Text(
                status,
                key: const Key('invoice_export_status'),
                style: WebTuiTypography.bodyMedium.copyWith(
                  color: _error != null
                      ? invoiceDangerText
                      : WebTuiColors.textPrimary,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Công ty mặc định của chính mình.
Future<void> showInvoiceMyCompanySheet(
  BuildContext context, {
  required String workspaceId,
}) => showWebTuiSheet<void>(
  context: context,
  builder: (_) => _MyCompanySheet(workspaceId: workspaceId),
);

class _MyCompanySheet extends ConsumerStatefulWidget {
  const _MyCompanySheet({required this.workspaceId});

  final String workspaceId;

  @override
  ConsumerState<_MyCompanySheet> createState() => _MyCompanySheetState();
}

class _MyCompanySheetState extends ConsumerState<_MyCompanySheet> {
  bool _busy = false;
  String? _error;

  Future<void> _choose(String companyId) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref
        .read(invoiceRepositoryProvider)
        .chooseCompany(workspaceId: widget.workspaceId, companyId: companyId);
    if (!mounted) return;
    final failure = result.failureOrNull;
    if (failure != null) {
      setState(() {
        _busy = false;
        _error = invoiceFailureText(failure);
      });
      return;
    }
    bumpInvoices(ref.read);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final options = ref
        .watch(invoiceOptionsProvider(widget.workspaceId))
        .valueOrNull;
    final companies = [
      for (final company in options?.companies ?? const <InvoiceCompany>[])
        if (company.active) company,
    ];
    final chosen = options?.myCompanyId ?? '';
    return InvoiceSheetBody(
      children: [
        WebTuiSheetHeader(
          title: tr('Công ty của tôi', 'My company'),
          subtitle: chosen.isEmpty
              ? tr(
                  'Chưa chọn, bot sẽ hỏi lần đầu.',
                  'Not chosen yet; the bot will ask the first time.',
                )
              : tr(
                  'Bot dùng công ty này cho hoá đơn bạn gửi.',
                  'The bot uses this company for invoices you send.',
                ),
        ),
        if (_error != null)
          Padding(
            padding: _side,
            child: Text(
              _error!,
              style: WebTuiTypography.bodyMedium.copyWith(
                color: invoiceDangerText,
              ),
            ),
          ),
        for (final company in companies)
          ListTile(
            key: ValueKey('invoice_my_company_${company.id}'),
            selected: company.id == chosen,
            title: Text(
              company.name,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: company.id == chosen
                ? Icon(
                    Icons.check_rounded,
                    semanticLabel: tr('Đang chọn', 'Selected'),
                  )
                : null,
            onTap: _busy ? null : () => _choose(company.id),
          ),
      ],
    );
  }
}
