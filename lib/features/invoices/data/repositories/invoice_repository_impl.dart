import '../../../../core/result/result.dart';
import '../../../../core/result/result_guard.dart';
import '../../domain/entities/invoice.dart';
import '../../domain/repositories/invoice_repository.dart';
import '../datasources/invoice_remote_data_source.dart';

final class InvoiceRepositoryImpl implements InvoiceRepository {
  const InvoiceRepositoryImpl(this._remote);

  final InvoiceRemoteDataSource _remote;

  @override
  Future<Result<InvoiceOptions>> options(String workspaceId) =>
      guardResult(() => _remote.options(workspaceId));

  @override
  Future<Result<InvoicePage>> list({
    required String workspaceId,
    required InvoiceFilter filter,
    String? cursor,
  }) => guardResult(
    () =>
        _remote.list(workspaceId: workspaceId, filter: filter, cursor: cursor),
  );

  @override
  Future<Result<InvoiceSummary>> summary({
    required String workspaceId,
    required InvoiceFilter filter,
  }) => guardResult(
    () => _remote.summary(workspaceId: workspaceId, filter: filter),
  );

  @override
  Future<Result<InvoiceDetail>> get({
    required String workspaceId,
    required String invoiceId,
  }) => guardResult(() => _remote.get(workspaceId, invoiceId));

  @override
  Future<Result<InvoiceDetail>> setNote({
    required String workspaceId,
    required String invoiceId,
    required String note,
  }) => guardResult(() => _remote.setNote(workspaceId, invoiceId, note));

  @override
  Future<Result<InvoiceDetail>> rerun({
    required String workspaceId,
    required String invoiceId,
  }) => guardResult(() => _remote.rerun(workspaceId, invoiceId));

  @override
  Future<Result<InvoiceDetail>> cancel({
    required String workspaceId,
    required String invoiceId,
    required String reason,
  }) => guardResult(() => _remote.cancel(workspaceId, invoiceId, reason));

  @override
  Future<Result<InvoiceDetail>> resolve({
    required String workspaceId,
    required String invoiceId,
    required InvoiceDecision decision,
  }) => guardResult(() => _remote.resolve(workspaceId, invoiceId, decision));

  @override
  Future<Result<List<int>>> file({
    required String workspaceId,
    required String invoiceId,
    required String fileId,
  }) => guardResult(() => _remote.file(workspaceId, invoiceId, fileId));

  @override
  Future<Result<InvoiceDownload>> export({
    required String workspaceId,
    required String month,
    required String companyId,
  }) => guardResult(
    () => _remote.export(
      workspaceId: workspaceId,
      month: month,
      companyId: companyId,
    ),
  );

  @override
  Future<Result<void>> chooseCompany({
    required String workspaceId,
    required String companyId,
  }) => guardResult(() => _remote.chooseCompany(workspaceId, companyId));

  @override
  Future<Result<List<InvoiceCompany>>> companies(String workspaceId) =>
      guardResult(() => _remote.companies(workspaceId));

  @override
  Future<Result<void>> saveCompany({
    required String workspaceId,
    required String? companyId,
    required Map<String, Object> fields,
  }) => guardResult(() => _remote.saveCompany(workspaceId, companyId, fields));

  @override
  Future<Result<List<InvoiceSite>>> sites(String workspaceId) =>
      guardResult(() => _remote.sites(workspaceId));

  @override
  Future<Result<void>> removeSite({
    required String workspaceId,
    required String siteId,
  }) => guardResult(() => _remote.removeSite(workspaceId, siteId));
}
