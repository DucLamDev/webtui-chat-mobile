import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/error/failure.dart';
import '../../../../design_system/components/webtui_dialogs.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../application/invoice_text.dart';
import '../../domain/entities/invoice.dart';
import '../controllers/invoice_providers.dart';
import '../widgets/invoice_widgets.dart';

final invoiceCompaniesProvider = FutureProvider.autoDispose
    .family<List<InvoiceCompany>, String>((ref, workspaceId) async {
      ref.watch(invoiceRefreshTickProvider);
      return invoiceUnwrap(
        await ref.watch(invoiceRepositoryProvider).companies(workspaceId),
      );
    });

/// Công ty bot dùng để điền trang lấy hoá đơn và kiểm bên mua.
class InvoiceCompaniesScreen extends ConsumerWidget {
  const InvoiceCompaniesScreen({required this.workspaceId, super.key});

  final String workspaceId;

  Future<void> _edit(BuildContext context, InvoiceCompany? company) =>
      showWebTuiSheet<void>(
        context: context,
        builder: (_) =>
            _CompanySheet(workspaceId: workspaceId, company: company),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final companies = ref.watch(invoiceCompaniesProvider(workspaceId));
    // Máy chủ trả danh sách rút gọn cho người không quản lý: chỉ người quản lý
    // được thêm, sửa.
    final manage =
        ref
            .watch(invoiceOptionsProvider(workspaceId))
            .valueOrNull
            ?.access
            .manage ??
        false;
    return Scaffold(
      backgroundColor: WebTuiColors.page,
      appBar: AppBar(
        title: Text(tr('Công ty', 'Companies')),
        backgroundColor: WebTuiColors.page,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        bottom: false,
        child: companies.when(
          skipLoadingOnReload: true,
          loading: () => const InvoiceSkeleton(),
          error: (error, _) => InvoiceStateView(
            icon: Icons.wifi_off_rounded,
            title: tr('Không tải được công ty', 'Couldn\'t load companies'),
            message: invoiceFailureText(error),
            actionLabel: tr('Thử lại', 'Retry'),
            onAction: () => ref.invalidate(invoiceCompaniesProvider),
          ),
          data: (list) => ListView(
            padding: const EdgeInsets.only(bottom: WebTuiSpacing.xxl),
            children: [
              Padding(
                padding: const EdgeInsets.all(WebTuiSpacing.lg),
                child: Text(
                  tr(
                    'Bot dùng thông tin này để điền trang lấy hoá đơn và kiểm bên mua.',
                    'The bot uses these details to fill in invoice pages and to check the buyer.',
                  ),
                  style: WebTuiTypography.bodySmall.copyWith(
                    color: WebTuiColors.textSecondary,
                  ),
                ),
              ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(WebTuiSpacing.lg),
                  child: Text(
                    tr('Chưa khai công ty nào.', 'No companies yet.'),
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final company in list)
                ListTile(
                  key: ValueKey('invoice_company_${company.id}'),
                  title: Text(
                    company.name,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: invoiceRowTitle,
                  ),
                  subtitle: Text(
                    [
                      tr(
                        'Mã số thuế ${company.taxId}',
                        'Tax ID ${company.taxId}',
                      ),
                      if (company.isMain)
                        tr(
                          'Hệ thống kế toán giữ sổ',
                          'Books kept by the accounting system',
                        ),
                      if (!company.active)
                        tr('Đã ngừng dùng', 'No longer used'),
                    ].join('\n'),
                    style: invoiceRowMeta,
                  ),
                  trailing: manage
                      ? const Icon(Icons.chevron_right_rounded)
                      : null,
                  onTap: manage ? () => _edit(context, company) : null,
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: !manage
          ? null
          : InvoiceBottomBar(
              children: [
                FilledButton.icon(
                  key: const Key('invoice_company_add'),
                  onPressed: () => _edit(context, null),
                  icon: const Icon(WebTuiIcons.workspace, size: 20),
                  label: Text(tr('Thêm công ty', 'Add company')),
                ),
              ],
            ),
    );
  }
}

class _CompanySheet extends ConsumerStatefulWidget {
  const _CompanySheet({required this.workspaceId, this.company});

  final String workspaceId;
  final InvoiceCompany? company;

  @override
  ConsumerState<_CompanySheet> createState() => _CompanySheetState();
}

class _CompanySheetState extends ConsumerState<_CompanySheet> {
  late final _initial = {
    'name': widget.company?.name ?? '',
    'short_name': widget.company?.shortName ?? '',
    'tax_id': widget.company?.taxId ?? '',
    'address': widget.company?.address ?? '',
    'phone': widget.company?.phone ?? '',
    'buyer_name': widget.company?.buyerName ?? '',
  };
  late final _controllers = {
    for (final entry in _initial.entries)
      entry.key: TextEditingController(text: entry.value),
  };
  late bool _active = widget.company?.active ?? true;
  Map<String, String> _fieldErrors = const {};
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final company = widget.company;
    // Sửa thì chỉ gửi ô đã đổi.
    final fields = <String, Object>{
      for (final entry in _controllers.entries)
        if (company == null || entry.value.text.trim() != _initial[entry.key])
          entry.key: entry.value.text.trim(),
      if (company == null || _active != company.active) 'active': _active,
    };
    if (fields.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _fieldErrors = const {};
    });
    final result = await ref
        .read(invoiceRepositoryProvider)
        .saveCompany(
          workspaceId: widget.workspaceId,
          companyId: company?.id,
          fields: fields,
        );
    if (!mounted) return;
    final Failure? failure = result.failureOrNull;
    if (failure == null) {
      bumpInvoices(ref.read);
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      final errors = failure.details['fields'];
      if (failure.hasCode('INVALID_FORM_SUBMISSION') && errors is Map) {
        _fieldErrors = {
          for (final entry in errors.entries)
            entry.key.toString(): entry.value.toString(),
        };
      } else {
        _error = invoiceFailureText(failure);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final labels = {
      'name': tr('Tên đầy đủ', 'Full name'),
      'short_name': tr('Tên gọi tắt', 'Short name'),
      'tax_id': tr('Mã số thuế', 'Tax ID'),
      'address': tr('Địa chỉ', 'Address'),
      'phone': tr('Điện thoại', 'Phone'),
      'buyer_name': tr('Tên người mua hàng', 'Buyer\'s name'),
    };
    return InvoiceSheetBody(
      footer: FilledButton(
        key: const Key('invoice_company_save'),
        onPressed: _busy ? null : _save,
        child: Text(_busy ? tr('Đang gửi…', 'Sending…') : tr('Lưu', 'Save')),
      ),
      children: [
        WebTuiSheetHeader(
          title: widget.company == null
              ? tr('Thêm công ty', 'Add company')
              : tr('Sửa công ty', 'Edit company'),
        ),
        for (final entry in _controllers.entries)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              WebTuiSpacing.lg,
              0,
              WebTuiSpacing.lg,
              WebTuiSpacing.md,
            ),
            child: TextField(
              key: ValueKey('invoice_company_${entry.key}'),
              controller: entry.value,
              minLines: 1,
              maxLines: entry.key == 'name' || entry.key == 'address' ? 3 : 1,
              keyboardType: switch (entry.key) {
                'tax_id' => TextInputType.datetime,
                'phone' => TextInputType.phone,
                _ => TextInputType.text,
              },
              decoration: InputDecoration(
                labelText: labels[entry.key],
                errorText: _fieldErrors[entry.key],
                errorMaxLines: 6,
              ),
            ),
          ),
        SwitchListTile(
          key: const Key('invoice_company_active'),
          title: Text(tr('Đang dùng', 'In use')),
          value: _active,
          onChanged: (value) => setState(() => _active = value),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: WebTuiSpacing.lg),
            child: Text(
              _error!,
              style: WebTuiTypography.bodyMedium.copyWith(
                color: invoiceDangerText,
              ),
            ),
          ),
      ],
    );
  }
}
