/// Quy tắc hiển thị của Sổ hoá đơn (hàm thuần): tiền, ngày, phép cộng, ô sửa.
library;

import 'entities/invoice.dart';

/// `5.400.000 đ`, đơn giá lẻ `1.984,5 đ`, ngoại tệ `20,00 USD`. Không có số thì
/// chuỗi rỗng (không ghi 0).
String formatInvoiceMoney(num? value, [String currency = '']) {
  if (value == null) return '';
  final code = currency.trim().toUpperCase();
  return code.isEmpty || code == 'VND'
      ? '${formatInvoiceNumber(value)} đ'
      : '${formatInvoiceNumber(value, minDecimals: 2)} $code';
}

/// Số có dấu chấm ngăn nghìn, dấu phẩy phần lẻ. Số 0 thừa ở cuối phần lẻ bị
/// bỏ, giữ ít nhất [minDecimals] chữ số.
String formatInvoiceNumber(
  num value, {
  int minDecimals = 0,
  int maxDecimals = 2,
}) {
  final parts = value.abs().toStringAsFixed(maxDecimals).split('.');
  final whole = parts.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  var fraction = parts.length > 1 ? parts[1] : '';
  while (fraction.length > minDecimals && fraction.endsWith('0')) {
    fraction = fraction.substring(0, fraction.length - 1);
  }
  return '${value < 0 ? '-' : ''}$whole'
      '${fraction.isEmpty ? '' : ',$fraction'}';
}

/// `2026-12-20` thành `20/12/2026`; không phải ngày thì giữ nguyên.
String formatInvoiceDate(String value) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value.trim());
  return match == null ? value : '${match[3]}/${match[2]}/${match[1]}';
}

/// `2026-12` thành `12/2026`.
String formatInvoiceMonth(String value) {
  final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(value.trim());
  return match == null ? value : '${match[2]}/${match[1]}';
}

/// Giờ Việt Nam (UTC+7) bất kể múi giờ của máy.
DateTime vietnamTime(DateTime value) =>
    value.toUtc().add(const Duration(hours: 7));

String formatInvoiceTime(DateTime value) {
  final local = vietnamTime(value);
  String two(int number) => number.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}';
}

/// `20/12/2026`, theo ngày ở Việt Nam.
String formatInvoiceDay(DateTime value) =>
    formatInvoiceDate(vietnamTime(value).toIso8601String().substring(0, 10));

/// `16:50 20/12/2026`.
String formatInvoiceDateTime(DateTime? value) => value == null
    ? ''
    : '${formatInvoiceTime(value)} ${formatInvoiceDay(value)}';

/// Số ngày lịch (giờ Việt Nam) từ [value] tới [now]: 0 hôm nay, 1 hôm qua.
int invoiceDaysAgo(DateTime value, DateTime now) {
  DateTime day(DateTime time) {
    final local = vietnamTime(time);
    return DateTime.utc(local.year, local.month, local.day);
  }

  return day(now).difference(day(value)).inDays;
}

/// Nhịp hỏi lại máy chủ khi đang xem một hoá đơn: bot đang làm thì đổi từng
/// giây; chờ người trả lời có thể cả ngày nên hỏi thưa hơn.
Duration invoiceDetailInterval(InvoiceDetail detail) => Duration(
  seconds: detail.item.isWorking
      ? 4
      : detail.question != null
      ? 15
      : 60,
);

/// Phép cộng như trên giấy. Thiếu tiền hàng hoặc thuế thì không tự cộng.
final class InvoiceSum {
  const InvoiceSum._(this.computed, this.gap);

  factory InvoiceSum.of(InvoiceFigures figures) {
    final subtotal = figures.subtotal;
    final tax = figures.tax;
    final total = figures.total;
    if (subtotal == null || tax == null) return const InvoiceSum._(null, 0);
    final computed = subtotal + tax + (figures.fees ?? 0);
    if (total == null) return const InvoiceSum._(null, 0);
    final currency = figures.currency.toUpperCase();
    // Như máy chủ: mỗi dòng hàng được làm tròn tối đa 1 đồng (ngoại tệ 0,01).
    final step = currency.isEmpty || currency == 'VND' ? 1.0 : 0.01;
    final lines = figures.items.isEmpty ? 1 : figures.items.length;
    final gap = computed - total;
    return gap.abs() > lines * step + 0.0001
        ? InvoiceSum._(computed, gap.abs())
        : const InvoiceSum._(null, 0);
  }

  /// Tổng cộng lại, chỉ có khi lệch với tổng trên hoá đơn.
  final num? computed;
  final num gap;

  bool get mismatch => computed != null;
}

/// Các ô số liệu kế toán sửa được, theo thứ tự trên hoá đơn.
const invoiceCorrectionFields = [
  'number',
  'serial',
  'issue_date',
  'seller_tax_id',
  'buyer_tax_id',
  'subtotal',
  'tax',
  'total',
];

/// Giá trị đang có của một ô, dạng người gõ.
String invoiceFieldValue(InvoiceFigures figures, String field) {
  String money(num? value) => value == null ? '' : formatInvoiceNumber(value);

  return switch (field) {
    'number' => figures.number,
    'serial' => figures.serial,
    'issue_date' => formatInvoiceDate(figures.issueDate),
    'seller_tax_id' => figures.seller.taxId,
    'buyer_tax_id' => figures.buyer.taxId,
    'subtotal' => money(figures.subtotal),
    'tax' => money(figures.tax),
    'total' => money(figures.total),
    _ => '',
  };
}

/// Chỉ gửi ô đã đổi so với số liệu đang có. Ô để trống thì bỏ qua.
Map<String, String> changedCorrections(
  InvoiceFigures figures,
  Map<String, String> typed,
) => {
  for (final entry in typed.entries)
    if (entry.value.trim().isNotEmpty &&
        entry.value.trim() != invoiceFieldValue(figures, entry.key))
      entry.key: entry.value.trim(),
};

/// `problems[]` của chi tiết và của lỗi 409 `INVOICE_PROBLEMS`; phần tử sai
/// dạng bị bỏ.
List<InvoiceProblem> invoiceProblemsFrom(Object? value) {
  final result = <InvoiceProblem>[];
  if (value is! List) return result;
  for (final item in value) {
    if (item is! Map) continue;
    final code = item['code'];
    if (code is! String || code.isEmpty) continue;
    final fields = item['fields'];
    final message = item['message'];
    result.add(
      InvoiceProblem(
        code: code,
        fields: fields is List ? fields.whereType<String>().toList() : const [],
        message: message is String ? message : '',
        confirmable: item['confirmable'] == true,
      ),
    );
  }
  return result;
}
