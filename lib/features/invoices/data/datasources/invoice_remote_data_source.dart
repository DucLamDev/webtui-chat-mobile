import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../../core/network/api_response.dart';
import '../../../../core/network/api_transport.dart';
import '../../domain/entities/invoice.dart';
import '../../domain/invoice_rules.dart';

/// API Sổ hoá đơn. Đọc JSON kiểu "thiếu trường vẫn chạy": bản ghi không có
/// `id` bị bỏ, trường lạ hay sai kiểu coi như trống.
final class InvoiceRemoteDataSource {
  const InvoiceRemoteDataSource(this._api);

  final ApiTransport _api;

  String _workspace(String workspaceId) =>
      '/api/v1/workspaces/${Uri.encodeComponent(workspaceId)}';

  String _base(String workspaceId) => '${_workspace(workspaceId)}/invoices';

  String _one(String workspaceId, String invoiceId) =>
      '${_base(workspaceId)}/${Uri.encodeComponent(invoiceId)}';

  Future<InvoiceOptions> options(String workspaceId) async {
    final response = await _api.get<Object>('${_base(workspaceId)}/options');
    return invoiceOptionsFromMap(jsonMap(envelopeData(response.data)));
  }

  Future<InvoicePage> list({
    required String workspaceId,
    required InvoiceFilter filter,
    String? cursor,
  }) async {
    final response = await _api.get<Object>(
      _base(workspaceId),
      queryParameters: {
        ...filter.toQuery(),
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    final data = jsonMap(envelopeData(response.data));
    return InvoicePage(
      items: [
        for (final map in envelopeList(response.data, 'items'))
          ?invoiceItemFromMap(map),
      ],
      nextCursor: nullableStringField(data, const ['next_cursor']),
    );
  }

  Future<InvoiceSummary> summary({
    required String workspaceId,
    required InvoiceFilter filter,
  }) async {
    final response = await _api.get<Object>(
      '${_base(workspaceId)}/summary',
      queryParameters: filter.toQuery(forSummary: true),
    );
    return invoiceSummaryFromMap(jsonMap(envelopeData(response.data)));
  }

  Future<InvoiceDetail> get(String workspaceId, String invoiceId) async =>
      _detail(await _api.get<Object>(_one(workspaceId, invoiceId)));

  Future<InvoiceDetail> setNote(
    String workspaceId,
    String invoiceId,
    String note,
  ) async => _detail(
    await _api.patch<Object>(
      _one(workspaceId, invoiceId),
      data: {'note': note},
    ),
  );

  Future<InvoiceDetail> rerun(String workspaceId, String invoiceId) async =>
      _detail(await _api.post<Object>('${_one(workspaceId, invoiceId)}/rerun'));

  Future<InvoiceDetail> cancel(
    String workspaceId,
    String invoiceId,
    String reason,
  ) async => _detail(
    await _api.post<Object>(
      '${_one(workspaceId, invoiceId)}/cancel',
      data: {'reason': reason},
    ),
  );

  Future<InvoiceDetail> resolve(
    String workspaceId,
    String invoiceId,
    InvoiceDecision decision,
  ) async {
    final digital = decision.digital;
    return _detail(
      await _api.post<Object>(
        '${_one(workspaceId, invoiceId)}/resolve',
        data: {
          'action': decision.action,
          'version': decision.version,
          if (decision.corrections.isNotEmpty)
            'corrections': decision.corrections,
          if (decision.confirm.isNotEmpty) 'confirm': decision.confirm,
          if (digital != null)
            'digital': {
              'provider': digital.provider,
              'folder_month': digital.folderMonth,
              'invoice_date': digital.invoiceDate,
              'amount': digital.amount,
              'currency': digital.currency,
              'invoice_number': digital.invoiceNumber,
              'billing_period': digital.billingPeriod,
            },
          if (decision.companyId.isNotEmpty) 'company_id': decision.companyId,
          if (decision.targetId.isNotEmpty) 'target_id': decision.targetId,
        },
      ),
    );
  }

  Future<List<int>> file(
    String workspaceId,
    String invoiceId,
    String fileId,
  ) async {
    final response = await _bytes(
      '${_one(workspaceId, invoiceId)}/files/${Uri.encodeComponent(fileId)}',
    );
    return response.data ?? const [];
  }

  Future<InvoiceDownload> export({
    required String workspaceId,
    required String month,
    required String companyId,
  }) async {
    final response = await _bytes(
      '${_base(workspaceId)}/export',
      query: {
        if (month.isNotEmpty) 'month': month,
        if (companyId.isNotEmpty) 'company_id': companyId,
      },
    );
    return InvoiceDownload(
      month.isEmpty ? 'hoa-don.zip' : 'hoa-don-$month.zip',
      response.data ?? const [],
    );
  }

  /// Tải nhị phân. Lỗi cũng về dạng byte nên phải giải mã lại để giữ câu báo
  /// và mã lỗi của máy chủ.
  Future<Response<List<int>>> _bytes(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    try {
      return await _api.get<List<int>>(
        path,
        queryParameters: query,
        options: Options(
          responseType: ResponseType.bytes,
          headers: {'Accept': '*/*'},
        ),
      );
    } on DioException catch (error) {
      final data = error.response?.data;
      if (data is List<int>) {
        try {
          error.response!.data = jsonDecode(utf8.decode(data));
        } on FormatException {
          // Thân lỗi không phải JSON: dùng câu chung theo mã HTTP.
          error.response!.data = null;
        }
      }
      rethrow;
    }
  }

  Future<void> chooseCompany(String workspaceId, String companyId) async {
    await _api.put<Object>(
      '${_base(workspaceId)}/my-company',
      data: {'company_id': companyId},
    );
  }

  Future<List<InvoiceCompany>> companies(String workspaceId) async {
    final response = await _api.get<Object>(
      '${_workspace(workspaceId)}/invoice-companies',
    );
    return [
      for (final map in envelopeList(response.data, 'companies'))
        ?_companyFromMap(map),
    ];
  }

  Future<void> saveCompany(
    String workspaceId,
    String? companyId,
    Map<String, Object> fields,
  ) async {
    final base = '${_workspace(workspaceId)}/invoice-companies';
    if (companyId == null) {
      await _api.post<Object>(base, data: fields);
    } else {
      await _api.patch<Object>(
        '$base/${Uri.encodeComponent(companyId)}',
        data: fields,
      );
    }
  }

  Future<List<InvoiceSite>> sites(String workspaceId) async {
    final response = await _api.get<Object>(
      '${_workspace(workspaceId)}/invoice-sites',
    );
    return [
      for (final map in envelopeList(response.data, 'sites'))
        if (_text(map['id']).isNotEmpty)
          InvoiceSite(
            id: _text(map['id']),
            host: _text(map['host']),
            title: _text(map['title']),
            confirmedBy: _text(map['confirmed_by']),
            uses: intField(map, const ['uses']),
            lastUsedAt: nullableDateTimeField(map, const ['last_used_at']),
          ),
    ];
  }

  Future<void> removeSite(String workspaceId, String siteId) async {
    await _api.delete<Object>(
      '${_workspace(workspaceId)}/invoice-sites/${Uri.encodeComponent(siteId)}',
    );
  }

  InvoiceDetail _detail(Response<Object> response) {
    final detail = invoiceDetailFromMap(envelopeItem(response.data, 'invoice'));
    if (detail == null) {
      throw const FormatException('Hoá đơn thiếu mã định danh.');
    }
    return detail;
  }
}

String _text(Object? value) => value is String || value is num ? '$value' : '';

num? _number(Object? value) => switch (value) {
  num() => value,
  String() => num.tryParse(value),
  _ => null,
};

List<String> _strings(Object? value) => value is List
    ? [
        for (final item in value)
          if (_text(item).isNotEmpty) _text(item),
      ]
    : const [];

InvoiceCompany? _companyFromMap(JsonMap map) {
  final id = _text(map['id']);
  if (id.isEmpty) return null;
  return InvoiceCompany(
    id: id,
    name: _text(map['name']),
    shortName: _text(map['short_name']),
    taxId: _text(map['tax_id']),
    address: _text(map['address']),
    phone: _text(map['phone']),
    buyerName: _text(map['buyer_name']),
    active: map['active'] != false,
    isMain: map['is_main'] == true,
  );
}

/// Đọc `GET /invoices/options`. Công khai để test.
InvoiceOptions invoiceOptionsFromMap(JsonMap map) {
  final access = jsonMap(map['access']);
  return InvoiceOptions(
    access: InvoiceAccess(
      use: access['use'] == true,
      viewAll: access['view_all'] == true,
      manage: access['manage'] == true,
    ),
    companies: [
      for (final item in jsonMapList(map['companies'])) ?_companyFromMap(item),
    ],
    myCompanyId: _text(map['my_company_id']),
    senders: [
      for (final item in jsonMapList(map['senders']))
        if (_text(item['id']).isNotEmpty)
          InvoicePerson(
            id: _text(item['id']),
            displayName: _text(item['display_name']),
          ),
    ],
    digitalProviders: [
      for (final item in jsonMapList(map['digital_providers']))
        if (_text(item['value']).isNotEmpty)
          InvoiceOption(
            value: _text(item['value']),
            label: _text(item['label']),
          ),
    ],
    currencies: _strings(map['currencies']),
    botEmail: _text(map['bot_email']),
  );
}

/// Đọc một dòng của sổ; thiếu `id` thì `null`. Công khai để test.
InvoiceItem? invoiceItemFromMap(JsonMap map) {
  final id = _text(map['id']);
  if (id.isEmpty) return null;
  return InvoiceItem(
    id: id,
    code: _text(map['code']),
    status: _text(map['status']),
    statusLabel: _text(map['status_label']),
    group: _text(map['group']),
    source: _text(map['source']),
    kind: _text(map['kind']),
    title: _text(map['title']),
    serial: _text(map['serial']),
    number: _text(map['number']),
    issueDate: _text(map['issue_date']),
    total: _number(map['total']),
    currency: _text(map['currency']),
    companyName: _text(jsonMap(map['company'])['name']),
    senderName: _text(jsonMap(map['sender'])['display_name']),
    mailFrom: _text(map['mail_from']),
    note: _text(map['note']),
    attention: _text(map['attention']),
    message: _text(map['message']),
    portalMatched: map['portal_matched'] == true,
    createdAt: nullableDateTimeField(map, const ['created_at']),
  );
}

InvoiceSummary invoiceSummaryFromMap(JsonMap map) {
  var needAccountant = 0;
  for (final status in jsonMapList(map['statuses'])) {
    if (status['status'] == 'need_accountant') {
      needAccountant = intField(status, const ['count']);
    }
  }
  return InvoiceSummary(
    total: intField(map, const ['total']),
    attention: intField(map, const ['attention']),
    needAccountant: needAccountant,
    groups: [
      for (final group in jsonMapList(map['groups']))
        if (_text(group['group']).isNotEmpty)
          InvoiceGroupCount(
            _text(group['group']),
            _text(group['label']),
            intField(group, const ['count']),
          ),
    ],
  );
}

InvoiceFigures? _figuresFromMap(Object? value) {
  final map = jsonMapOrNull(value);
  if (map == null) return null;
  InvoiceParty party(Object? raw) {
    final data = jsonMap(raw);
    return InvoiceParty(
      name: _text(data['name']),
      taxId: _text(data['tax_id']),
    );
  }

  return InvoiceFigures(
    source: _text(map['source']),
    number: _text(map['number']),
    serial: _text(map['serial']),
    issueDate: _text(map['issue_date']),
    seller: party(map['seller']),
    buyer: party(map['buyer']),
    currency: _text(map['currency']),
    subtotal: _number(map['subtotal']),
    tax: _number(map['tax']),
    fees: _number(map['fees']),
    total: _number(map['total']),
    items: [
      for (final line in jsonMapList(map['items']))
        InvoiceLine(
          description: _text(line['description']),
          unit: _text(line['unit']),
          quantity: _number(line['quantity']),
          unitPrice: _number(line['unit_price']),
          amount: _number(line['amount']),
          taxRate: _text(line['tax_rate']),
        ),
    ],
  );
}

InvoiceDigital? _digitalFromMap(Object? value) {
  final map = jsonMapOrNull(value);
  if (map == null) return null;
  return InvoiceDigital(
    provider: _text(map['provider']),
    folderMonth: _text(map['folder_month']),
    invoiceDate: _text(map['invoice_date']),
    amount: _text(map['amount']),
    currency: _text(map['currency']),
    invoiceNumber: _text(map['invoice_number']),
    billingPeriod: _text(map['billing_period']),
  );
}

InvoiceRef? _refFromMap(Object? value) {
  final map = jsonMap(value);
  final id = _text(map['id']);
  return id.isEmpty ? null : InvoiceRef(id, _text(map['code']));
}

InvoiceMail? _mailFromMap(Object? value) {
  final map = jsonMapOrNull(value);
  if (map == null) return null;
  return InvoiceMail(
    from: _text(map['from']),
    fromName: _text(map['from_name']),
    subject: _text(map['subject']),
    receivedAt: nullableDateTimeField(map, const ['received_at']),
    verified: map['verified'] == true,
    sibling: _refFromMap(map['sibling']),
  );
}

/// Đọc `GET /invoices/{id}`. Công khai để test.
InvoiceDetail? invoiceDetailFromMap(JsonMap map) {
  final item = invoiceItemFromMap(map);
  if (item == null) return null;
  final question = jsonMapOrNull(map['question']);
  final actions = _strings(map['actions']).toSet();
  return InvoiceDetail(
    item: item,
    version: intField(map, const ['version']),
    invoice: _figuresFromMap(map['invoice']),
    corrected: _strings(map['corrected']),
    portalStatusLabel: _text(map['portal_status_label']),
    digital: _digitalFromMap(map['digital']),
    problems: invoiceProblemsFrom(map['problems']),
    duplicateOf: _refFromMap(map['duplicate_of']),
    parent: _refFromMap(map['parent']),
    steps: [
      for (final step in jsonMapList(map['steps']))
        InvoiceStep(
          attempt: intField(step, const ['attempt'], fallback: 1),
          state: _text(step['state']),
          message: _text(step['message']),
          url: _text(step['url']),
          fileId: _text(step['file_id']),
          actor: _text(step['actor']),
          createdAt: nullableDateTimeField(step, const ['created_at']),
        ),
    ],
    files: [
      for (final file in jsonMapList(map['files']))
        if (_text(file['id']).isNotEmpty)
          InvoiceFile(
            id: _text(file['id']),
            kind: _text(file['kind']),
            name: _text(file['name']),
            mimeType: _text(file['mime_type']),
            size: intField(file, const ['size']),
            available: file['available'] == true,
          ),
    ],
    question: question == null
        ? null
        : InvoiceQuestion(
            channelId: _text(question['channel_id']),
            messageId: _text(question['message_id']),
          ),
    mail: _mailFromMap(map['mail']),
    waiting: [
      if (actions.contains('attach'))
        for (final waiting in jsonMapList(map['waiting']))
          if (_text(waiting['id']).isNotEmpty)
            InvoiceWaiting(
              id: _text(waiting['id']),
              code: _text(waiting['code']),
              title: _text(waiting['title']),
              note: _text(waiting['note']),
              senderName: _text(jsonMap(waiting['sender'])['display_name']),
              createdAt: nullableDateTimeField(waiting, const ['created_at']),
              suggested: waiting['suggested'] == true,
            ),
    ],
    actions: actions,
    companyId: _text(jsonMap(map['company'])['id']),
    channelId: _text(map['channel_id']),
    cardMessageId: _text(map['card_message_id']),
  );
}
