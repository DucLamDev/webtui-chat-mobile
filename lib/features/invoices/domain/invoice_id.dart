final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// Mã hoá đơn là UUID; chuỗi khác không được ghép vào đường dẫn.
bool isValidInvoiceId(String? value) => _uuid.hasMatch(value ?? '');
