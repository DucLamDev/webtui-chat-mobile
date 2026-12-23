import 'dart:async';
import 'dart:convert';

import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/invoices/data/datasources/invoice_remote_data_source.dart';
import 'package:webtui_chat/features/invoices/domain/entities/invoice.dart';
import 'package:webtui_chat/features/invoices/domain/repositories/invoice_repository.dart';

import 'invoice_samples.dart';

Map<String, Object?> sample(String json) =>
    jsonDecode(json) as Map<String, Object?>;

/// Chi tiết đọc từ mẫu, cho đổi vài trường trước khi đọc.
InvoiceDetail sampleDetail(
  String json, [
  Map<String, Object?> change = const {},
]) => invoiceDetailFromMap({
  ...sample(json)['invoice'] as Map<String, Object?>,
  ...change,
})!;

InvoiceOptions sampleOptions({
  bool use = false,
  bool viewAll = true,
  bool manage = true,
}) => invoiceOptionsFromMap({
  ...sample(optionsJson),
  'access': {'use': use, 'view_all': viewAll, 'manage': manage},
});

List<InvoiceItem> sampleItems() => [
  for (final map in sample(listJson)['items'] as List)
    invoiceItemFromMap(map as Map<String, Object?>)!,
];

List<InvoiceCompany> sampleCompanies() => sampleOptions().companies;

Failure fakeFailure(
  FailureKind kind, {
  String? code,
  Map<String, Object?> details = const {},
}) => Failure(
  kind: kind,
  message: 'Có lỗi xảy ra.',
  code: code,
  details: details,
);

/// Kho giả: trả dữ liệu đặt sẵn, ghi lại lời gọi và thân yêu cầu.
final class FakeInvoiceRepository implements InvoiceRepository {
  FakeInvoiceRepository({
    InvoiceOptions? options,
    List<InvoiceItem>? items,
    this.detail,
    this.optionsFailure,
    this.listFailure,
    this.detailFailure,
    this.actionFailure,
    this.siteList = const [],
  }) : optionsValue = options ?? sampleOptions(),
       items = items ?? sampleItems();

  InvoiceOptions optionsValue;
  List<InvoiceItem> items;
  InvoiceDetail? detail;
  Failure? optionsFailure;
  Failure? listFailure;
  Failure? detailFailure;
  Failure? actionFailure;
  List<InvoiceSite> siteList;

  /// Số hoá đơn đã xong nhưng cần xem lại.
  int attention = 0;

  final calls = <String>[];
  final decisions = <InvoiceDecision>[];
  final filters = <InvoiceFilter>[];
  Map<String, Object>? savedCompany;

  /// Chặn việc xử lý để thử bấm hai lần.
  Completer<void>? actionGate;

  Result<T> _reply<T>(T value, Failure? failure) =>
      failure == null ? Success(value) : FailureResult(failure);

  Future<Result<InvoiceDetail>> _action(String name) async {
    calls.add(name);
    await actionGate?.future;
    return _reply(detail!, actionFailure);
  }

  @override
  Future<Result<InvoiceOptions>> options(String workspaceId) async {
    calls.add('options');
    return _reply(optionsValue, optionsFailure);
  }

  @override
  Future<Result<InvoicePage>> list({
    required String workspaceId,
    required InvoiceFilter filter,
    String? cursor,
  }) async {
    calls.add('list');
    filters.add(filter);
    return _reply(InvoicePage(items: items), listFailure);
  }

  @override
  Future<Result<InvoiceSummary>> summary({
    required String workspaceId,
    required InvoiceFilter filter,
  }) async {
    calls.add('summary');
    return Success(
      invoiceSummaryFromMap({...sample(summaryJson), 'attention': attention}),
    );
  }

  @override
  Future<Result<InvoiceDetail>> get({
    required String workspaceId,
    required String invoiceId,
  }) async {
    calls.add('get $invoiceId');
    final failure = detailFailure;
    return failure == null ? Success(detail!) : FailureResult(failure);
  }

  @override
  Future<Result<InvoiceDetail>> setNote({
    required String workspaceId,
    required String invoiceId,
    required String note,
  }) => _action('note $note');

  @override
  Future<Result<InvoiceDetail>> rerun({
    required String workspaceId,
    required String invoiceId,
  }) => _action('rerun');

  @override
  Future<Result<InvoiceDetail>> cancel({
    required String workspaceId,
    required String invoiceId,
    required String reason,
  }) => _action('cancel $reason');

  @override
  Future<Result<InvoiceDetail>> resolve({
    required String workspaceId,
    required String invoiceId,
    required InvoiceDecision decision,
  }) {
    decisions.add(decision);
    return _action('resolve ${decision.action}');
  }

  @override
  Future<Result<List<int>>> file({
    required String workspaceId,
    required String invoiceId,
    required String fileId,
  }) async {
    calls.add('file $fileId');
    return Success(base64Decode(_onePixel));
  }

  @override
  Future<Result<InvoiceDownload>> export({
    required String workspaceId,
    required String month,
    required String companyId,
  }) async => const Success(InvoiceDownload('hoa-don.zip', [1, 2, 3]));

  @override
  Future<Result<void>> chooseCompany({
    required String workspaceId,
    required String companyId,
  }) async {
    calls.add('chooseCompany $companyId');
    return const Success(null);
  }

  @override
  Future<Result<List<InvoiceCompany>>> companies(String workspaceId) async =>
      Success(optionsValue.companies);

  @override
  Future<Result<void>> saveCompany({
    required String workspaceId,
    required String? companyId,
    required Map<String, Object> fields,
  }) async {
    calls.add('saveCompany ${companyId ?? 'new'}');
    savedCompany = fields;
    return _reply<void>(null, actionFailure);
  }

  @override
  Future<Result<List<InvoiceSite>>> sites(String workspaceId) async =>
      Success(siteList);

  @override
  Future<Result<void>> removeSite({
    required String workspaceId,
    required String siteId,
  }) async {
    calls.add('removeSite $siteId');
    siteList = [
      for (final site in siteList)
        if (site.id != siteId) site,
    ];
    return const Success(null);
  }
}

const _onePixel =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
