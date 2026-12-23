import '../domain/invoice_id.dart';

/// Sổ hoá đơn: `/invoices?workspaceId=`.
const invoicesPath = '/invoices';
const invoiceCompaniesPath = '/invoice-companies';
const invoiceSitesPath = '/invoice-sites';

String _location(String path, String workspaceId) => Uri(
  path: path,
  queryParameters: <String, String>{'workspaceId': workspaceId.trim()},
).toString();

String invoicesLocation(String workspaceId) =>
    _location(invoicesPath, workspaceId);

String invoiceCompaniesLocation(String workspaceId) =>
    _location(invoiceCompaniesPath, workspaceId);

String invoiceSitesLocation(String workspaceId) =>
    _location(invoiceSitesPath, workspaceId);

/// Đường dẫn mở một hoá đơn; `null` khi mã không hợp lệ.
String? invoiceDetailLocation({
  required String workspaceId,
  required String? invoiceId,
}) {
  if (!isValidInvoiceId(invoiceId) || workspaceId.trim().isEmpty) return null;
  return _location('$invoicesPath/$invoiceId', workspaceId);
}
