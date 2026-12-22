import 'package:flutter/material.dart';

import '../../../../core/error/failure.dart';
import '../../../../design_system/components/webtui_dialogs.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../application/invoice_text.dart';
import '../../domain/entities/invoice.dart';
import '../../domain/invoice_rules.dart';
import 'invoice_mail.dart';
import 'invoice_widgets.dart';

/// Khối kế toán xử lý: ghép thư vào yêu cầu đang chờ, nhận vào sổ, ghi hoá đơn
/// dịch vụ số, giữ riêng, đã xem. Chỉ hiện việc có trong `actions`. Chữ đang gõ
/// được giữ khi màn làm mới.
class InvoiceResolvePanel extends StatefulWidget {
  const InvoiceResolvePanel({
    required this.detail,
    required this.options,
    required this.onDecide,
    required this.onOpen,
    this.headline,
    super.key,
  });

  final InvoiceDetail detail;
  final InvoiceOptions options;
  final Future<Failure?> Function(InvoiceDecision decision) onDecide;

  /// Mở một hoá đơn khác theo mã.
  final ValueChanged<String> onOpen;

  /// Câu nêu chỗ vướng đang hiện ngay trên khối này; `null` khi hoá đơn không
  /// vướng gì, lúc đó các ô điền gập lại.
  final String? headline;

  @override
  State<InvoiceResolvePanel> createState() => _InvoiceResolvePanelState();
}

class _InvoiceResolvePanelState extends State<InvoiceResolvePanel> {
  final _controllers = <String, TextEditingController>{};

  /// Ô người dùng đã gõ: làm mới không ghi đè, và chỉ các ô này có thể gửi đi.
  final _edited = <String>{};
  final _confirmed = <String>{};
  Map<String, String> _fieldErrors = const {};
  List<InvoiceProblem>? _rejected;
  int _rejectedVersion = 0;
  ({String action, String text})? _error;
  String? _sending;

  /// Việc người dùng đã chọn để mở ô điền.
  String? _opened;
  bool _otherFields = false;

  String _provider = '';
  String _month = '';
  String _currency = '';
  String _companyId = '';

  /// Yêu cầu người dùng đã chọn để ghép.
  String? _targetId;

  InvoiceDetail get _detail => widget.detail;

  /// Bot thấy hợp với yêu cầu nào đó thì ghép là việc chính.
  bool get _attachFirst => _detail.waiting.any((item) => item.suggested);

  /// Yêu cầu sẽ nhận hoá đơn: cái người dùng chọn, hoặc cái duy nhất bot thấy
  /// hợp. Nó có thể vừa nhận thư khác, lúc đó ô chọn trống lại.
  InvoiceWaiting? get _target {
    final suggested = _detail.waiting.where((item) => item.suggested);
    final id = _targetId ?? (suggested.length == 1 ? suggested.first.id : null);
    return _detail.waiting.where((item) => item.id == id).firstOrNull;
  }

  bool get _canAccept =>
      _detail.actions.contains('accept') && _detail.invoice != null;

  bool get _canDigital => _detail.actions.contains('digital');

  /// Ô điền đang mở: việc người dùng chọn, không thì việc chính của hoá đơn.
  String get _form {
    if (_opened == 'accept' && _canAccept) return 'accept';
    if (_opened == 'digital' && _canDigital) return 'digital';
    if (_attachFirst || widget.headline == null) return '';
    if (_canDigital && _detail.item.kind == 'digital') return 'digital';
    return _canAccept ? 'accept' : '';
  }

  /// Chỗ lệch mới nhất: máy chủ vừa trả khi từ chối, không thì của chi tiết.
  List<InvoiceProblem> get _problems =>
      _rejected != null && _rejectedVersion == _detail.version
      ? _rejected!
      : _detail.problems;

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _controller(String field, String current) {
    final controller = _controllers.putIfAbsent(
      field,
      () => TextEditingController(text: current),
    );
    if (!_edited.contains(field) && controller.text != current) {
      controller.text = current;
    }
    return controller;
  }

  Widget _input(
    String field,
    String label,
    String current, {
    String? errorKey,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: WebTuiSpacing.md),
    child: TextField(
      key: ValueKey('invoice_input_$field'),
      controller: _controller(field, current),
      keyboardType: keyboard,
      scrollPadding: const EdgeInsets.all(120),
      onChanged: (_) => _edited.add(field),
      decoration: InputDecoration(
        labelText: label,
        errorText: _fieldErrors[errorKey ?? field],
        errorMaxLines: 6,
      ),
    ),
  );

  /// [done]: câu báo khi xong. Khối này thường biến mất ngay sau đó, và người
  /// dùng đang ở cuối khối nên không thấy tình trạng đổi ở đầu màn.
  Future<void> _send(InvoiceDecision decision, String done) async {
    if (_sending != null) return;
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    setState(() {
      _sending = decision.action;
      _error = null;
      _fieldErrors = const {};
    });
    final failure = await widget.onDecide(decision);
    if (failure == null) {
      say(done);
    } else if (failure.hasCode('INVOICE_ACTION_CLOSED')) {
      say(invoiceFailureText(failure));
    }
    if (!mounted) return;
    setState(() {
      _sending = null;
      if (failure == null) {
        _edited.clear();
        _confirmed.clear();
        _rejected = null;
        _opened = null;
        _targetId = null;
      } else if (!failure.hasCode('INVOICE_ACTION_CLOSED')) {
        _showFailure(failure, decision);
      }
    });
  }

  void _showFailure(Failure failure, InvoiceDecision decision) {
    final fields = failure.details['fields'];
    final problems = invoiceProblemsFrom(failure.details['problems']);
    var text = invoiceFailureText(failure);
    if (decision.action == 'attach') {
      _fieldErrors = {'target_id': text};
      return;
    }
    if (failure.hasCode('INVALID_FORM_SUBMISSION') && fields is Map) {
      _fieldErrors = {
        for (final entry in fields.entries)
          entry.key.toString(): entry.value.toString(),
      };
      // Ô bị lỗi đang gập thì mở ra cho thấy.
      _otherFields = true;
      text = tr(
        'Có ô chưa đúng, bạn xem lại.',
        'Some fields need fixing. Please check them.',
      );
    } else if (failure.hasCode('INVOICE_PROBLEMS') && problems.isNotEmpty) {
      _rejected = problems;
      _rejectedVersion = decision.version;
      text = tr(
        'Còn chỗ chưa khớp, bạn xem lại.',
        'Some figures still don\'t match. Please check them.',
      );
    }
    _error = (action: decision.action, text: text);
  }

  void _attach() {
    final target = _target;
    if (target == null) {
      setState(
        () => _fieldErrors = {
          'target_id': tr(
            'Bạn chọn một yêu cầu để ghép.',
            'Pick a request to match.',
          ),
        },
      );
      return;
    }
    _send(
      InvoiceDecision(
        action: 'attach',
        version: _detail.version,
        targetId: target.id,
      ),
      tr('Đã ghép vào ${target.code}.', 'Matched to ${target.code}.'),
    );
  }

  void _accept() {
    final figures = _detail.invoice;
    if (figures == null) return;
    _send(
      InvoiceDecision(
        action: 'accept',
        version: _detail.version,
        corrections: figures.fromXml
            ? const {}
            : changedCorrections(figures, {
                for (final field in invoiceCorrectionFields)
                  if (_edited.contains(field)) field: _controllers[field]!.text,
              }),
        confirm: [
          for (final problem in _problems)
            if (problem.confirmable && _confirmed.contains(problem.identity))
              problem.code,
        ],
      ),
      tr('Đã nhận hoá đơn.', 'Invoice recorded.'),
    );
  }

  String _digitalAmount(InvoiceDigital digital, String currency) {
    final value = num.tryParse(digital.amount);
    return value == null
        ? digital.amount
        : formatInvoiceNumber(value, minDecimals: currency == 'VND' ? 0 : 2);
  }

  String _digitalCurrency(InvoiceDigital digital) => _currency.isNotEmpty
      ? _currency
      : digital.currency.isNotEmpty
      ? digital.currency
      : widget.options.currencies.firstOrNull ?? '';

  void _sendDigital() {
    final digital = _detail.digital ?? const InvoiceDigital();
    String typed(String field, String server) =>
        _edited.contains(field) ? _controllers[field]!.text.trim() : server;
    _send(
      InvoiceDecision(
        action: 'digital',
        version: _detail.version,
        companyId: _changedCompany,
        digital: InvoiceDigital(
          provider: _provider.isEmpty ? digital.provider : _provider,
          folderMonth: _month.isEmpty ? digital.folderMonth : _month,
          invoiceDate: typed('invoice_date', digital.invoiceDate),
          amount: typed('amount', digital.amount),
          currency: _digitalCurrency(digital),
          invoiceNumber: typed('invoice_number', digital.invoiceNumber),
          billingPeriod: typed('billing_period', digital.billingPeriod),
        ),
      ),
      tr('Đã ghi hoá đơn dịch vụ số.', 'Recorded as a digital service.'),
    );
  }

  String get _changedCompany =>
      _companyId == _detail.companyId ? '' : _companyId;

  List<InvoiceOption> get _companyOptions => [
    for (final company in widget.options.companies)
      if (company.active || company.id == _detail.companyId)
        InvoiceOption(value: company.id, label: company.label),
  ];

  Future<void> _keep() async {
    final version = _detail.version;
    final companyId = await showWebTuiSheet<String>(
      context: context,
      builder: (_) =>
          _KeepSheet(options: _companyOptions, current: _detail.companyId),
    );
    if (companyId == null || !mounted) return;
    await _send(
      InvoiceDecision(
        action: 'keep',
        version: version,
        companyId: companyId == _detail.companyId ? '' : companyId,
      ),
      tr('Đã giữ trong Sổ hoá đơn.', 'Kept in this list.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actions = _detail.actions;
    final form = _form;
    void open(String action) => setState(() {
      _opened = action;
      _error = null;
      _fieldErrors = const {};
    });
    void seen() => _send(
      InvoiceDecision(action: 'seen', version: _detail.version),
      tr('Đã đánh dấu đã xem.', 'Marked as seen.'),
    );
    final blocks = [
      if (_attachFirst) _attachForm(),
      if (form == 'accept') _acceptForm(),
      if (form == 'digital') _digitalForm(),
      if (_detail.waiting.isNotEmpty && !_attachFirst) _attachForm(),
      [
        if (_canAccept && form != 'accept')
          _outlined('accept', _acceptLabel, () => open('accept')),
        if (_canDigital && form != 'digital')
          _outlined('digital', _digitalLabel, () => open('digital')),
        if (actions.contains('keep'))
          _outlined(
            'keep',
            tr('Chỉ giữ trong Sổ hoá đơn', 'Keep in this list only'),
            _keep,
          ),
        if (actions.contains('seen'))
          form.isEmpty && !_attachFirst
              ? _filled('seen', tr('Đã xem', 'Mark as seen'), seen)
              : _outlined('seen', tr('Đã xem', 'Mark as seen'), seen),
      ],
    ].where((block) => block.isNotEmpty).toList();
    return Column(
      key: const Key('invoice_resolve_panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, block) in blocks.indexed) ...[
          if (index > 0) const SizedBox(height: WebTuiSpacing.lg),
          ...block,
        ],
      ],
    );
  }

  String get _acceptLabel => tr('Nhận vào sổ', 'Record in the books');

  String get _digitalLabel =>
      tr('Ghi hoá đơn dịch vụ số', 'Record as a digital service');

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(bottom: WebTuiSpacing.sm),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: WebTuiTypography.bodyMedium.copyWith(
          color: WebTuiColors.textPrimary,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );

  Widget _filled(String action, String label, VoidCallback onPressed) =>
      _withFailure(
        action,
        FilledButton(
          key: Key('invoice_submit_$action'),
          onPressed: _sending == null ? onPressed : null,
          child: _label(action, label),
        ),
      );

  Widget _outlined(String action, String label, VoidCallback onPressed) =>
      _withFailure(
        action,
        OutlinedButton(
          key: Key('invoice_action_$action'),
          onPressed: _sending == null ? onPressed : null,
          child: _label(action, label),
        ),
      );

  Widget _label(String action, String label) => Text(
    _sending == action ? tr('Đang gửi…', 'Sending…') : label,
    textAlign: TextAlign.center,
  );

  /// Lỗi của một việc nằm ngay dưới nút vừa bấm.
  Widget _withFailure(String action, Widget button) => Padding(
    padding: const EdgeInsets.only(top: WebTuiSpacing.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        button,
        if (_error?.action == action)
          Padding(
            padding: const EdgeInsets.only(top: WebTuiSpacing.sm),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!.text,
                key: const Key('invoice_resolve_error'),
                style: WebTuiTypography.bodyMedium.copyWith(
                  color: invoiceDangerText,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  List<Widget> _attachForm() {
    final target = _target;
    final label = target == null
        ? tr('Ghép', 'Match')
        : tr('Ghép vào ${target.code}', 'Match to ${target.code}');
    return [
      _title(tr('Ghép vào yêu cầu đang chờ', 'Match to a waiting request')),
      InvoiceWaitingField(
        key: const Key('invoice_waiting'),
        waiting: _detail.waiting,
        value: target,
        errorText: _fieldErrors['target_id'],
        onChanged: (id) => setState(() {
          _targetId = id;
          _fieldErrors = const {};
        }),
      ),
      _attachFirst
          ? _filled('attach', label, _attach)
          : _outlined('attach', label, _attach),
      if (target != null)
        Align(
          alignment: Alignment.centerLeft,
          child: InvoiceLink(
            tr('Xem ${target.code}', 'View ${target.code}'),
            key: const Key('invoice_open_waiting'),
            onPressed: () => widget.onOpen(target.id),
          ),
        ),
    ];
  }

  List<Widget> _acceptForm() {
    final figures = _detail.invoice!;
    final problems = _problems;
    final flagged = {for (final problem in problems) ...problem.fields};
    final shown = [
      for (final field in invoiceCorrectionFields)
        if (flagged.contains(field)) field,
    ];
    final others = [
      for (final field in invoiceCorrectionFields)
        if (!flagged.contains(field)) field,
    ];
    Widget input(String field) => _input(
      field,
      invoiceFieldText(field),
      invoiceFieldValue(figures, field),
      keyboard: switch (field) {
        'serial' => TextInputType.text,
        'issue_date' => TextInputType.datetime,
        _ => const TextInputType.numberWithOptions(decimal: true),
      },
    );
    return [
      _title(_acceptLabel),
      for (final problem in problems) ...[
        // Chỉ có một chỗ lệch và câu ở đầu khối đã nêu thì không lặp lại.
        if (problems.length > 1 || problem.message != widget.headline)
          Padding(
            padding: const EdgeInsets.only(bottom: WebTuiSpacing.xs),
            child: Text(
              problem.message,
              style: WebTuiTypography.bodyMedium.copyWith(
                color: WebTuiColors.textPrimary,
              ),
            ),
          ),
        if (problem.confirmable)
          CheckboxListTile(
            key: ValueKey('invoice_confirm_${problem.code}'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _confirmed.contains(problem.identity),
            horizontalTitleGap: WebTuiSpacing.xs,
            title: Text(
              invoiceConfirmText(problem.code),
              style: WebTuiTypography.bodyMedium,
            ),
            onChanged: (checked) => setState(
              () => checked == true
                  ? _confirmed.add(problem.identity)
                  : _confirmed.remove(problem.identity),
            ),
          ),
        if (problem.code == 'conflict' && _detail.actions.contains('cancel'))
          Padding(
            padding: const EdgeInsets.only(bottom: WebTuiSpacing.sm),
            child: _hint(
              tr(
                'Muốn giữ như cũ thì bấm Bỏ hoá đơn ở cuối trang.',
                'To keep things as they were, tap Cancel invoice at the bottom.',
              ),
            ),
          ),
      ],
      const SizedBox(height: WebTuiSpacing.sm),
      if (figures.fromXml)
        _hint(
          tr(
            'Tệp XML là bản gốc nên không sửa.',
            'The XML file is the original, so it can\'t be edited.',
          ),
        )
      else ...[
        for (final field in shown) input(field),
        if (others.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('invoice_other_fields'),
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => setState(() => _otherFields = !_otherFields),
              icon: Icon(
                _otherFields
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
              ),
              label: Text(tr('Sửa ô khác', 'Edit other fields')),
            ),
          ),
        if (_otherFields)
          Padding(
            padding: const EdgeInsets.only(top: WebTuiSpacing.sm),
            child: Column(children: [for (final field in others) input(field)]),
          ),
      ],
      _attachFirst
          ? _outlined('accept', _acceptLabel, _accept)
          : _filled('accept', _acceptLabel, _accept),
    ];
  }

  Widget _hint(String text) => Text(
    text,
    style: WebTuiTypography.bodySmall.copyWith(
      color: WebTuiColors.textSecondary,
    ),
  );

  List<Widget> _digitalForm() {
    final digital = _detail.digital ?? const InvoiceDigital();
    if (_companyId.isEmpty) _companyId = _detail.companyId;
    final currency = _digitalCurrency(digital);
    final month = _month.isEmpty ? digital.folderMonth : _month;
    Widget spaced(Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: WebTuiSpacing.md),
      child: child,
    );
    return [
      _title(_digitalLabel),
      spaced(
        InvoiceDropdown(
          label: tr('Loại dịch vụ', 'Service'),
          value: _provider.isEmpty ? digital.provider : _provider,
          options: widget.options.digitalProviders,
          errorText: _fieldErrors['provider'],
          onChanged: (value) => setState(() => _provider = value),
        ),
      ),
      spaced(
        InvoiceDropdown(
          label: tr('Tháng lưu hoá đơn', 'Filing month'),
          value: month,
          options: invoiceMonthOptions(DateTime.now(), include: month),
          errorText: _fieldErrors['folder_month'],
          onChanged: (value) => setState(() => _month = value),
        ),
      ),
      _input(
        'invoice_date',
        tr('Ngày hoá đơn', 'Invoice date'),
        formatInvoiceDate(digital.invoiceDate),
        keyboard: TextInputType.datetime,
      ),
      _input(
        'amount',
        tr('Số tiền', 'Amount'),
        _digitalAmount(digital, currency),
        keyboard: const TextInputType.numberWithOptions(decimal: true),
      ),
      spaced(
        InvoiceDropdown(
          label: tr('Loại tiền', 'Currency'),
          value: currency,
          options: [
            for (final code in widget.options.currencies)
              InvoiceOption(value: code, label: code),
          ],
          errorText: _fieldErrors['currency'],
          onChanged: (value) => setState(() => _currency = value),
        ),
      ),
      _input(
        'invoice_number',
        tr('Số hoá đơn', 'Invoice number'),
        digital.invoiceNumber,
      ),
      _input(
        'billing_period',
        tr('Kỳ dịch vụ', 'Billing period'),
        digital.billingPeriod,
      ),
      if (_companyOptions.length > 1)
        spaced(
          InvoiceDropdown(
            label: tr('Công ty', 'Company'),
            value: _companyId,
            options: _companyOptions,
            errorText: _fieldErrors['company_id'],
            onChanged: (value) => setState(() => _companyId = value),
          ),
        ),
      _attachFirst
          ? _outlined('digital', _digitalLabel, _sendDigital)
          : _filled('digital', _digitalLabel, _sendDigital),
    ];
  }
}

class _KeepSheet extends StatefulWidget {
  const _KeepSheet({required this.options, required this.current});

  final List<InvoiceOption> options;
  final String current;

  @override
  State<_KeepSheet> createState() => _KeepSheetState();
}

class _KeepSheetState extends State<_KeepSheet> {
  late String _companyId = widget.current;

  @override
  Widget build(BuildContext context) => InvoiceSheetBody(
    footer: FilledButton(
      key: const Key('invoice_keep_confirm'),
      onPressed: () => Navigator.of(context).pop(_companyId),
      child: Text(
        tr('Chỉ giữ trong Sổ hoá đơn', 'Keep in this list only'),
        textAlign: TextAlign.center,
      ),
    ),
    children: [
      WebTuiSheetHeader(
        title: tr('Giữ lại hoá đơn này?', 'Keep this invoice here?'),
        subtitle: tr(
          'Hoá đơn chỉ nằm trong Sổ hoá đơn, không đưa sang hệ thống kế toán.',
          'It stays in this list only and is not sent to the accounting system.',
        ),
      ),
      if (widget.options.length > 1)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: WebTuiSpacing.lg),
          child: InvoiceDropdown(
            label: tr('Công ty', 'Company'),
            value: _companyId,
            options: widget.options,
            onChanged: (value) => setState(() => _companyId = value),
          ),
        ),
    ],
  );
}
