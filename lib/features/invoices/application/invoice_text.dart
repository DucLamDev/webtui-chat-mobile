import '../../../core/error/error_mapper.dart';
import '../../../core/error/failure.dart';
import '../../../l10n/app_strings.dart';
import '../domain/entities/invoice.dart';

/// Tên trạng thái: tiếng Việt dùng đúng chữ máy chủ gửi (máy chủ đã đổi theo
/// người xem); tiếng Anh dịch theo mã, mã lạ thì giữ chữ máy chủ.
String invoiceStatusText(String status, String serverLabel) {
  final fallback = serverLabel.isEmpty ? status : serverLabel;
  if (!AppStrings.current.isEnglish) return fallback;
  return switch (status) {
    'need_company' => 'Company needed',
    'asking' => 'Waiting for a reply',
    'need_file' => 'File needed',
    'need_check' => 'Figures to check',
    'need_accountant' => 'Waiting for accounting',
    'failed' => 'Could not fetch',
    'queued' => 'Queued',
    'fetching' => 'Fetching',
    'sending' => 'Sending to be read',
    'reading' => 'Reading',
    'recording' => 'Recording',
    'waiting_mail' => 'Waiting for the invoice email',
    'waiting_portal' => 'Waiting for the tax portal',
    'recorded' => 'Recorded in the books',
    'kept' => 'Filed',
    // Thư đã ghép vào một yêu cầu cũng mang mã này, chỉ khác chữ.
    'duplicate' =>
      serverLabel == 'Đã ghép' ? 'Matched to a request' : 'Already received',
    'not_invoice' => 'Not an invoice',
    'cancelled' => 'Cancelled',
    _ => fallback,
  };
}

String invoiceGroupText(String group, String serverLabel) {
  final fallback = serverLabel.isEmpty ? group : serverLabel;
  if (!AppStrings.current.isEnglish) return fallback;
  return switch (group) {
    'person' => 'Needs a person',
    'working' => 'Bot working',
    'outside' => 'Waiting elsewhere',
    'done' => 'Done',
    'closed' => 'Stopped',
    _ => fallback,
  };
}

String invoiceFieldText(String field) => switch (field) {
  'number' => tr('Số hoá đơn', 'Invoice number'),
  'serial' => tr('Ký hiệu', 'Serial'),
  'issue_date' => tr('Ngày hoá đơn', 'Invoice date'),
  'seller_tax_id' => tr('Mã số thuế bên bán', 'Seller tax ID'),
  'buyer_tax_id' => tr('Mã số thuế bên mua', 'Buyer tax ID'),
  'subtotal' => tr('Tiền hàng', 'Subtotal'),
  'tax' => tr('Thuế', 'Tax'),
  'total' => tr('Tổng trên hoá đơn', 'Total on the invoice'),
  _ => field,
};

/// Hoá đơn của ai: người gửi, hoặc người gửi thư khi thư chưa thuộc về ai. Tên
/// dòng đã ghi thư từ ai thì không lặp lại.
String invoiceSenderText(InvoiceItem item) {
  if (item.senderName.isNotEmpty) return item.senderName;
  final from = item.mailFrom;
  if (from.isEmpty) return '';
  return item.title.toLowerCase() == 'thư từ $from'.toLowerCase()
      ? ''
      : tr('thư từ $from', 'email from $from');
}

/// Câu cạnh ô tích: nói đúng điều người tích đang xác nhận.
String invoiceConfirmText(String problemCode) => switch (problemCode) {
  'conflict' => tr('Dùng số liệu của tệp này', 'Use the figures in this file'),
  'domestic' => tr('Đây là hoá đơn trong nước', 'This is a domestic invoice'),
  'unknown_sender' => tr(
    'Đây là hoá đơn của công ty',
    'This is our company\'s invoice',
  ),
  _ => tr('Tôi đã xem, đúng như vậy', 'I checked it, this is correct'),
};

/// Việc nên làm tiếp khi chưa có quyền dùng Sổ hoá đơn.
String get invoiceAskAccessText => tr(
  'Hãy nhờ quản trị tổ chức cấp quyền.',
  'Ask an organization administrator for access.',
);

/// Việc nên làm tiếp khi tổ chức chưa bật bot.
String get invoiceAskBotText => tr(
  'Hãy nhờ quản trị máy chủ bật bot.',
  'Ask a server administrator to turn it on.',
);

/// Câu báo lỗi dễ hiểu. Câu của máy chủ đã viết cho người dùng nên giữ nguyên
/// khi đang dùng tiếng Việt.
String invoiceFailureText(Object error) {
  final failure = error is FailureException ? error.failure : error;
  if (failure is Failure) {
    if (failure.hasCode('INVOICE_BOT_OFF')) {
      return tr(
        'Tổ chức này chưa bật Bot Kế toán.',
        'The accounting bot is not turned on for this organization.',
      );
    }
    final english = AppStrings.current.isEnglish;
    final translated = switch (failure.code) {
      'INVOICE_ACTION_CLOSED' =>
        'This invoice has just changed. Check it and try again.',
      'INVOICE_NOT_WAITING' =>
        'That request is no longer waiting for an invoice. Pick another one.',
      'INVOICE_BUSY' =>
        'The other request is being recorded. Try again in a few minutes.',
      'INVOICE_DECIDED' => 'Accounting has already decided on this invoice.',
      'INVOICE_DUPLICATE' => 'This invoice is already in another request.',
      'INVOICE_EXPORT_EMPTY' => 'No finished invoices match your selection.',
      'INVOICE_EXPORT_TOO_LARGE' =>
        'Too many files to download at once. Pick one month or one company.',
      'INVOICE_EXPORT_BUSY' =>
        'Someone else is downloading invoices. Try again in a few minutes.',
      'INVOICE_FILE_REMOVED' => 'This file is no longer stored.',
      'INVOICE_SITE_NOT_FOUND' => 'This site has already been removed.',
      _ => null,
    };
    if (english && translated != null) return translated;
    if (failure.kind == FailureKind.forbidden) {
      return tr(
        'Bạn chưa được cấp quyền làm việc này.',
        'You don\'t have permission to do this.',
      );
    }
    if (failure.kind == FailureKind.notFound && failure.code == null) {
      return tr('Không tìm thấy dữ liệu.', 'Data not found.');
    }
  }
  return userFacingErrorMessage(error);
}
