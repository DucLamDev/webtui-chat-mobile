import '../../../../core/result/result.dart';
import '../entities/invoice.dart';

abstract interface class InvoiceRepository {
  Future<Result<InvoiceOptions>> options(String workspaceId);

  Future<Result<InvoicePage>> list({
    required String workspaceId,
    required InvoiceFilter filter,
    String? cursor,
  });

  Future<Result<InvoiceSummary>> summary({
    required String workspaceId,
    required InvoiceFilter filter,
  });

  Future<Result<InvoiceDetail>> get({
    required String workspaceId,
    required String invoiceId,
  });

  Future<Result<InvoiceDetail>> setNote({
    required String workspaceId,
    required String invoiceId,
    required String note,
  });

  Future<Result<InvoiceDetail>> rerun({
    required String workspaceId,
    required String invoiceId,
  });

  Future<Result<InvoiceDetail>> cancel({
    required String workspaceId,
    required String invoiceId,
    required String reason,
  });

  Future<Result<InvoiceDetail>> resolve({
    required String workspaceId,
    required String invoiceId,
    required InvoiceDecision decision,
  });

  Future<Result<List<int>>> file({
    required String workspaceId,
    required String invoiceId,
    required String fileId,
  });

  Future<Result<InvoiceDownload>> export({
    required String workspaceId,
    required String month,
    required String companyId,
  });

  Future<Result<void>> chooseCompany({
    required String workspaceId,
    required String companyId,
  });

  Future<Result<List<InvoiceCompany>>> companies(String workspaceId);

  /// [companyId] `null` là khai công ty mới. [fields] chỉ gồm ô cần ghi.
  Future<Result<void>> saveCompany({
    required String workspaceId,
    required String? companyId,
    required Map<String, Object> fields,
  });

  Future<Result<List<InvoiceSite>>> sites(String workspaceId);

  Future<Result<void>> removeSite({
    required String workspaceId,
    required String siteId,
  });
}
