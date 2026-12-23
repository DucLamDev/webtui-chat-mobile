import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_radii.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../../work_hub/presentation/widgets/work_apps_grid.dart'
    show workAppViolet;
import '../../application/invoice_text.dart';
import '../../domain/entities/invoice.dart';
import '../../domain/invoice_rules.dart';

/// Tông màu theo nhóm; `failed` dùng đỏ. Luôn đi kèm chữ.
Color invoiceTone(String group, [String status = '']) {
  if (status == 'failed') return WebTuiColors.danger;
  return switch (group) {
    'person' => WebTuiColors.accentAmber,
    'working' => WebTuiColors.primary,
    'outside' => workAppViolet,
    'done' => WebTuiColors.accentGreen,
    _ => WebTuiColors.textMuted,
  };
}

double invoiceContrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return la > lb ? (la + 0.05) / (lb + 0.05) : (lb + 0.05) / (la + 0.05);
}

/// Đậm (nền sáng) / nhạt (nền tối) màu tông dần về màu chữ chính tới khi đọc
/// được trên [background] (≥ 4,5:1).
Color invoiceReadable(Color tone, Color background) {
  for (var step = 0; step <= 10; step++) {
    final color = Color.lerp(tone, WebTuiColors.textPrimary, step / 10)!;
    if (invoiceContrast(color, background) >= 4.6) return color;
  }
  return WebTuiColors.textPrimary;
}

/// Nền nhạt của một tông trên nền trang.
Color invoiceToneFill(Color tone) =>
    Color.alphaBlend(tone.withValues(alpha: 0.12), WebTuiColors.page);

/// Chữ màu cảnh báo / lỗi đặt thẳng trên nền trang.
Color get invoiceDangerText =>
    invoiceReadable(WebTuiColors.danger, invoiceToneFill(WebTuiColors.danger));

const invoiceTabular = [FontFeature.tabularFigures()];

class InvoicePill extends StatelessWidget {
  const InvoicePill({required this.item, super.key});

  final InvoiceItem item;

  @override
  Widget build(BuildContext context) {
    final tone = invoiceTone(item.group, item.status);
    final fill = invoiceToneFill(tone);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(WebTuiRadii.xs),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          invoiceStatusText(item.status, item.statusLabel),
          style: WebTuiTypography.labelSmall.copyWith(
            fontSize: 12,
            color: invoiceReadable(tone, fill),
          ),
        ),
      ),
    );
  }
}

IconData invoiceSourceIcon(String source) => switch (source) {
  'link' => Icons.link_rounded,
  'image' => WebTuiIcons.image,
  'mail' => WebTuiIcons.email,
  _ => WebTuiIcons.file,
};

String _sourceText(String source) => switch (source) {
  'link' => tr('Gửi bằng liên kết', 'Sent as a link'),
  'image' => tr('Gửi bằng ảnh', 'Sent as a photo'),
  'mail' => tr('Gửi bằng thư', 'Sent by email'),
  _ => tr('Gửi bằng tệp', 'Sent as a file'),
};

/// Tổng tiền co lại khi quá dài thay vì tràn hay bị cắt mất chữ số.
class InvoiceAmount extends StatelessWidget {
  const InvoiceAmount(this.text, {this.style, super.key});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerRight,
    child: Text(
      text,
      maxLines: 1,
      style:
          (style ??
                  WebTuiTypography.bodyMedium.copyWith(
                    fontWeight: FontWeight.w800,
                  ))
              .copyWith(
                color: WebTuiColors.textPrimary,
                fontFeatures: invoiceTabular,
              ),
    ),
  );
}

/// Một dòng hoá đơn trong danh sách.
class InvoiceRow extends StatelessWidget {
  const InvoiceRow({
    required this.item,
    required this.onTap,
    this.showSender = false,
    this.showCompany = false,
    super.key,
  });

  final InvoiceItem item;
  final VoidCallback onTap;
  final bool showSender;
  final bool showCompany;

  @override
  Widget build(BuildContext context) {
    final tone = invoiceTone(item.group, item.status);
    final total = formatInvoiceMoney(item.total, item.currency);
    final meta = [
      if (item.number.isNotEmpty) tr('số ${item.number}', 'no. ${item.number}'),
      if (item.issueDate.isNotEmpty) formatInvoiceDate(item.issueDate),
      if (showCompany && item.companyName.isNotEmpty) item.companyName,
      if (showSender) invoiceSenderText(item),
    ].where((text) => text.isNotEmpty).join(' · ');
    final note = item.attention.isNotEmpty ? item.attention : item.message;
    final showNote = note.isNotEmpty && item.isStuck;
    final secondary = invoiceRowMeta;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: WebTuiSpacing.lg,
            vertical: WebTuiSpacing.md,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                label: _sourceText(item.source),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: invoiceToneFill(tone),
                    borderRadius: BorderRadius.circular(WebTuiRadii.md),
                  ),
                  child: Icon(
                    invoiceSourceIcon(item.source),
                    size: 20,
                    color: invoiceReadable(tone, invoiceToneFill(tone)),
                  ),
                ),
              ),
              const SizedBox(width: WebTuiSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) => Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: invoiceRowTitle,
                            ),
                          ),
                          if (total.isNotEmpty) ...[
                            const SizedBox(width: WebTuiSpacing.sm),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: constraints.maxWidth * 0.6,
                              ),
                              child: InvoiceAmount(total),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: WebTuiSpacing.xs),
                    Wrap(
                      spacing: WebTuiSpacing.sm,
                      runSpacing: WebTuiSpacing.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        InvoicePill(item: item),
                        if (meta.isNotEmpty)
                          Text(
                            meta,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: secondary,
                          ),
                      ],
                    ),
                    if (showNote) ...[
                      const SizedBox(height: WebTuiSpacing.xs),
                      Text(
                        note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: secondary.copyWith(
                          color: WebTuiColors.textPrimary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tiêu đề một phần của trang chi tiết.
class InvoiceSectionTitle extends StatelessWidget {
  const InvoiceSectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: WebTuiSpacing.sm),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: WebTuiTypography.titleMedium.copyWith(
          color: WebTuiColors.textPrimary,
        ),
      ),
    ),
  );
}

/// Chữ của một hàng (hoá đơn, tệp, yêu cầu, công ty, trang): tên đậm, dòng phụ
/// nhạt hơn.
TextStyle get invoiceRowTitle => WebTuiTypography.bodyMedium.copyWith(
  color: WebTuiColors.textPrimary,
  fontWeight: FontWeight.w700,
);

TextStyle get invoiceRowMeta =>
    WebTuiTypography.bodySmall.copyWith(color: WebTuiColors.textSecondary);

/// Liên kết sang hoá đơn hay trang khác, thẳng lề trái với chữ xung quanh.
class InvoiceLink extends StatelessWidget {
  const InvoiceLink(this.text, {required this.onPressed, super.key});

  final String text;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      padding: EdgeInsets.zero,
      alignment: Alignment.centerLeft,
    ),
    onPressed: onPressed,
    child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis),
  );
}

/// Nhãn trên, giá trị dưới: chịu được tên công ty rất dài.
class InvoiceInfo extends StatelessWidget {
  const InvoiceInfo(this.label, this.value, {this.edited = false, super.key});

  final String label;
  final String value;
  final bool edited;

  @override
  Widget build(BuildContext context) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: WebTuiSpacing.sm),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              edited ? '$label · ${tr('đã sửa', 'edited')}' : label,
              style: WebTuiTypography.bodySmall.copyWith(
                color: WebTuiColors.textSecondary,
              ),
            ),
            Text(
              value,
              style: WebTuiTypography.bodyMedium.copyWith(
                color: WebTuiColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Phép cộng như viết trên giấy, chữ số thẳng cột phải.
class InvoiceSumView extends StatelessWidget {
  const InvoiceSumView({
    required this.figures,
    this.corrected = const [],
    super.key,
  });

  final InvoiceFigures figures;
  final List<String> corrected;

  @override
  Widget build(BuildContext context) {
    final sum = InvoiceSum.of(figures);
    String money(num? value) => formatInvoiceMoney(value, figures.currency);
    Widget line(
      String label,
      num? value, {
      String? field,
      bool strong = false,
      bool warn = false,
      Key? key,
    }) {
      if (value == null) return const SizedBox.shrink();
      final color = warn ? invoiceDangerText : WebTuiColors.textPrimary;
      final style = WebTuiTypography.bodyMedium.copyWith(
        color: color,
        fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
        fontFeatures: invoiceTabular,
      );
      final edited = field != null && corrected.contains(field);
      return MergeSemantics(
        key: key,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  edited ? '$label · ${tr('đã sửa', 'edited')}' : label,
                  style: style,
                ),
              ),
              const SizedBox(width: WebTuiSpacing.sm),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.5,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(money(value), style: style),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      key: const Key('invoice_sum'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line(tr('Tiền hàng', 'Subtotal'), figures.subtotal, field: 'subtotal'),
        line(tr('Thuế', 'Tax'), figures.tax, field: 'tax'),
        if ((figures.fees ?? 0) != 0)
          line(tr('Phí khác', 'Other fees'), figures.fees),
        Divider(height: 12, color: WebTuiColors.textSecondary),
        if (sum.mismatch)
          line(
            tr('Cộng lại', 'Adds up to'),
            sum.computed,
            key: const Key('invoice_sum_computed'),
          ),
        line(
          tr('Tổng trên hoá đơn', 'Total on the invoice'),
          figures.total,
          field: 'total',
          strong: true,
          warn: sum.mismatch,
        ),
        if (sum.mismatch)
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(top: WebTuiSpacing.xs),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: invoiceDangerText,
                  ),
                  const SizedBox(width: WebTuiSpacing.xs),
                  Flexible(
                    child: Text(
                      tr('Lệch ${money(sum.gap)}', 'Off by ${money(sum.gap)}'),
                      key: const Key('invoice_sum_gap'),
                      style: WebTuiTypography.bodyMedium.copyWith(
                        color: invoiceDangerText,
                        fontWeight: FontWeight.w800,
                        fontFeatures: invoiceTabular,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Màn trạng thái (rỗng / lỗi / không quyền): câu dài vẫn đọc hết, cuộn được.
class InvoiceStateView extends StatelessWidget {
  const InvoiceStateView({
    required this.icon,
    required this.title,
    this.message = '',
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(WebTuiSpacing.xxl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 40, color: WebTuiColors.textMuted),
                const SizedBox(height: WebTuiSpacing.md),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: WebTuiTypography.titleMedium.copyWith(
                    color: WebTuiColors.textPrimary,
                  ),
                ),
                if (message.isNotEmpty) ...[
                  const SizedBox(height: WebTuiSpacing.sm),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: WebTuiTypography.bodyMedium.copyWith(
                      color: WebTuiColors.textSecondary,
                    ),
                  ),
                ],
                if (actionLabel != null) ...[
                  const SizedBox(height: WebTuiSpacing.lg),
                  FilledButton(onPressed: onAction, child: Text(actionLabel!)),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Khung xám lúc đang tải.
class InvoiceSkeleton extends StatelessWidget {
  const InvoiceSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: WebTuiColors.chipBackground,
        borderRadius: BorderRadius.circular(WebTuiRadii.xs),
      ),
    );
    return Semantics(
      label: tr('Đang tải', 'Loading'),
      liveRegion: true,
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (var i = 0; i < 6; i++)
            Padding(
              padding: const EdgeInsets.all(WebTuiSpacing.lg),
              child: Row(
                children: [
                  bar(40, 40),
                  const SizedBox(width: WebTuiSpacing.md),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      bar(200, 14),
                      const SizedBox(height: WebTuiSpacing.sm),
                      bar(130, 12),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Hỏi lại máy chủ theo nhịp, chỉ khi màn đang hiện và app đang mở.
class InvoicePoller extends StatefulWidget {
  const InvoicePoller({
    required this.interval,
    required this.onTick,
    required this.child,
    super.key,
  });

  final Duration interval;
  final Future<void> Function() onTick;
  final Widget child;

  @override
  State<InvoicePoller> createState() => _InvoicePollerState();
}

class _InvoicePollerState extends State<InvoicePoller>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  @override
  void didUpdateWidget(InvoicePoller oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.interval != widget.interval) _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (foreground) {
      _tick();
    } else {
      _timer?.cancel();
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (_foreground) _timer = Timer(widget.interval, _tick);
  }

  Future<void> _tick() async {
    _timer?.cancel();
    // Đang ở màn khác đè lên: không gọi, tới lượt sau xem lại.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
      await widget.onTick();
    }
    if (mounted) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Thanh nút chính ở đáy màn.
class InvoiceBottomBar extends StatelessWidget {
  const InvoiceBottomBar({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: WebTuiColors.page,
      border: Border(top: BorderSide(color: WebTuiColors.hairline)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: WebTuiSpacing.md,
          vertical: WebTuiSpacing.sm,
        ),
        child: Row(
          children: [
            for (final (index, child) in children.indexed) ...[
              if (index > 0) const SizedBox(width: WebTuiSpacing.sm),
              Expanded(child: child),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Thân tấm trượt: cuộn được khi chữ to hoặc máy nhỏ, nút chính ở đáy.
class InvoiceSheetBody extends StatelessWidget {
  const InvoiceSheetBody({required this.children, this.footer, super.key});

  final List<Widget> children;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              WebTuiSpacing.lg,
              WebTuiSpacing.sm,
              WebTuiSpacing.lg,
              WebTuiSpacing.md,
            ),
            child: SizedBox(width: double.infinity, child: footer),
          ),
      ],
    ),
  );
}

/// Ô chọn một giá trị; chữ dài được cắt gọn thay vì tràn.
class InvoiceDropdown extends StatelessWidget {
  const InvoiceDropdown({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.errorText,
    super.key,
  });

  final String label;
  final String value;
  final List<InvoiceOption> options;
  final ValueChanged<String> onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final known = options.any((option) => option.value == value);
    return DropdownButtonFormField<String>(
      key: ValueKey('$label|$value|${options.length}'),
      initialValue: known ? value : null,
      isExpanded: true,
      itemHeight: null,
      // Cùng cỡ, cùng độ đậm với ô nhập đứng cạnh.
      style: Theme.of(context).textTheme.bodyLarge,
      icon: const Icon(Icons.expand_more_rounded),
      decoration: InputDecoration(
        labelText: label,
        errorText: errorText,
        errorMaxLines: 6,
      ),
      items: [
        for (final option in options)
          DropdownMenuItem(
            value: option.value,
            child: Text(
              option.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (next) => onChanged(next ?? ''),
    );
  }
}

/// Các tháng gần đây (mới trước), kèm [include] nếu nằm ngoài khoảng.
List<InvoiceOption> invoiceMonthOptions(
  DateTime now, {
  String include = '',
  String? emptyLabel,
}) {
  final local = vietnamTime(now);
  final values = [
    for (var back = -1; back < 36; back++)
      () {
        final month = DateTime.utc(local.year, local.month - back);
        return '${month.year}-${month.month.toString().padLeft(2, '0')}';
      }(),
  ];
  if (include.isNotEmpty && !values.contains(include)) values.add(include);
  return [
    if (emptyLabel != null) InvoiceOption(value: '', label: emptyLabel),
    for (final value in values)
      InvoiceOption(value: value, label: formatInvoiceMonth(value)),
  ];
}
