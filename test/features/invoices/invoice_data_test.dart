import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/router/notification_locations.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_card.dart';
import 'package:webtui_chat/features/invoices/application/invoice_text.dart';
import 'package:webtui_chat/features/invoices/data/datasources/invoice_remote_data_source.dart';
import 'package:webtui_chat/features/invoices/data/repositories/invoice_repository_impl.dart';
import 'package:webtui_chat/features/invoices/domain/entities/invoice.dart';
import 'package:webtui_chat/features/invoices/domain/invoice_rules.dart';

import '../../support/scripted_api_transport.dart';
import 'invoice_app.dart';
import 'invoice_fakes.dart';
import 'invoice_samples.dart';

InvoiceRepositoryImpl _repository(ScriptedApiTransport api) =>
    InvoiceRepositoryImpl(InvoiceRemoteDataSource(api));

Map<String, Object?> _envelope(Object? data) => {'success': true, 'data': data};

void main() {
  group('đọc JSON của máy chủ', () {
    test('chi tiết số tiền lệch', () {
      final detail = sampleDetail(detailHD4Json);
      expect(detail.item.code, 'HD-4');
      expect(detail.item.status, 'need_check');
      expect(detail.version, 3);
      expect(detail.invoice!.total, 5400000);
      expect(detail.problems.single.code, 'total_mismatch');
      expect(detail.problems.single.confirmable, isTrue);
      expect(detail.actions, contains('accept'));
      expect(detail.files.single.available, isTrue);
      expect(detail.steps, isNotEmpty);
    });

    test('biên lai nước ngoài và hoá đơn đang chờ trả lời', () {
      final digital = sampleDetail(detailHD5Json);
      expect(digital.item.kind, 'digital');
      expect(digital.digital!.amount, '20.00');
      expect(digital.digital!.folderMonth, '2026-12');
      final asking = sampleDetail(employeeHD6Json);
      expect(asking.invoice, isNull);
      expect(asking.question!.channelId, isNotEmpty);
      expect(asking.question!.messageId, isNotEmpty);
      expect(sampleDetail(detailHD6Json).question!.channelId, isEmpty);
    });

    test('danh sách, số đếm, lựa chọn', () {
      final items = sampleItems();
      expect(items.map((item) => item.code), contains('HD-13'));
      expect(items.first.total, isNull);
      final summary = invoiceSummaryFromMap(sample(summaryJson));
      expect(summary.total, 30);
      expect(summary.groups, hasLength(5));
      expect(summary.waitingForAccountant, 10);
      final options = sampleOptions();
      expect(options.digitalProviders, isNotEmpty);
      expect(options.companies.first.isMain, isTrue);
      expect(options.botEmail, 'bot@example.com');
    });

    test('thư: ai gửi, các yêu cầu đang chờ, hoá đơn khác cùng thư', () {
      final detail = sampleDetail(detailHD21Json);
      expect(detail.item.senderName, isEmpty);
      expect(detail.item.mailFrom, 'Mực in Mẫu');
      expect(detail.mail!.from, 'hoadon@mucin.example');
      expect(detail.mail!.verified, isTrue);
      expect(detail.mail!.receivedAt, isNotNull);
      expect(detail.mail!.sibling, isNull);
      expect(
        [for (final item in detail.waiting) (item.code, item.suggested)],
        [('HD-20', true), ('HD-19', true), ('HD-29', false)],
      );
      expect(detail.waiting.first.senderName, 'Nhân viên An');

      expect(sampleDetail(detailHD28Json).mail!.sibling!.code, 'HD-26');
      expect(sampleDetail(detailHD4Json).mail, isNull);
    });

    test('chỉ còn việc ghép thì vẫn có khối xử lý', () {
      InvoiceDetail only(List<String> actions) =>
          sampleDetail(detailHD21Json, {'actions': actions});
      expect(only(['note', 'attach']).canResolve, isTrue);
      expect(only(['note']).waiting, isEmpty);
      expect(only(['note']).canResolve, isFalse);
      expect(
        sampleDetail(detailHD21Json, {
          'actions': ['attach'],
          'waiting': <Object?>[],
        }).canResolve,
        isFalse,
      );
    });

    test('thiếu trường, sai kiểu, mã lạ vẫn đọc được', () {
      expect(invoiceItemFromMap(const {}), isNull);
      final detail = invoiceDetailFromMap(const {
        'id': 'x',
        'status': 'teleporting',
        'total': 'abc',
        'steps': 'sai',
        'files': [1, {}],
        'problems': [
          null,
          {'code': 3},
        ],
        'actions': {'a': 1},
        'invoice': 'sai',
        'question': 7,
      })!;
      expect(detail.item.total, isNull);
      expect(detail.steps, isEmpty);
      expect(detail.files, isEmpty);
      expect(detail.problems, isEmpty);
      expect(detail.actions, isEmpty);
      expect(detail.invoice, isNull);
      expect(invoiceStatusText('teleporting', 'Đang bay'), 'Đang bay');
    });

    test('nút trên thẻ của bot mở hoá đơn', () {
      const id = 'b416b70d-9bcd-45f9-bbd3-94d4e888356a';
      final action =
          messageCardFromMetadata(sample(botCardJson))!.actions.single
              as MessageCardOpenAction;
      expect(action.target.type, MessageCardOpenTargetType.invoice);
      expect(action.target.invoiceId, id);
      expect(
        locationForCardOpenTarget(action.target, fallbackWorkspaceId: 'ws'),
        '/invoices/$id?workspaceId=ws',
      );
    });
  });

  test('bộ lọc thành tham số; số đếm không lọc theo nhóm', () {
    const filter = InvoiceFilter(
      search: ' điện ',
      group: 'person',
      month: '2026-12',
      companyId: 'c1',
      senderId: 'u1',
      mine: true,
      attention: true,
    );
    expect(filter.toQuery(), {
      'q': 'điện',
      'group': 'person',
      'attention': '1',
      'month': '2026-12',
      'company_id': 'c1',
      'user_id': 'u1',
      'scope': 'mine',
    });
    expect(filter.toQuery(forSummary: true).keys, [
      'q',
      'month',
      'company_id',
      'user_id',
      'scope',
    ]);
    expect(const InvoiceFilter().toQuery(), isEmpty);
    expect(filter.extraCount, 4);
  });

  group('quy tắc số liệu', () {
    test('phép cộng lệch / khớp / thiếu', () {
      final mismatch = InvoiceSum.of(sampleDetail(detailHD4Json).invoice!);
      expect(mismatch.computed, 5500000);
      expect(mismatch.gap, 100000);
      expect(
        InvoiceSum.of(sampleDetail(detailHD2Json).invoice!).mismatch,
        isFalse,
      );
      const missing = InvoiceFigures(subtotal: 10, total: 99);
      expect(InvoiceSum.of(missing).mismatch, isFalse);
    });

    test('chỉ gửi ô đã đổi', () {
      final figures = sampleDetail(detailHD4Json).invoice!;
      expect(
        changedCorrections(figures, {
          'subtotal': '5.000.000',
          'total': '5.500.000',
          'number': ' 00009921 ',
          'serial': '',
        }),
        {'total': '5.500.000'},
      );
    });

    test('tiền, ngày, giờ Việt Nam', () {
      expect(formatInvoiceMoney(5400000), '5.400.000 đ');
      expect(formatInvoiceMoney(20, 'usd'), '20,00 USD');
      expect(formatInvoiceMoney(1234.5, 'USD'), '1.234,50 USD');
      expect(formatInvoiceMoney(null), '');
      expect(formatInvoiceDate('2026-12-20'), '20/12/2026');
      final at = DateTime.utc(2026, 12, 20, 18, 30);
      expect(formatInvoiceDateTime(at), '01:30 21/12/2026');
      expect(formatInvoiceDateTime(null), '');
      expect(invoiceDaysAgo(at, DateTime.utc(2026, 12, 21, 2)), 0);
    });

    test('số lẻ giữ đúng như trên hoá đơn, không làm tròn thành số khác', () {
      expect(formatInvoiceMoney(1984.5), '1.984,5 đ');
      expect(formatInvoiceNumber(0.125, maxDecimals: 3), '0,125');
      expect(formatInvoiceNumber(100, maxDecimals: 3), '100');
      const figures = InvoiceFigures(subtotal: 1984.5, currency: 'VND');
      expect(invoiceFieldValue(figures, 'subtotal'), '1.984,5');
      expect(changedCorrections(figures, {'subtotal': '1.984,5'}), isEmpty);
    });

    test('nhịp hỏi lại: bot đang làm, chờ trả lời, còn lại', () {
      int seconds(InvoiceDetail detail) =>
          invoiceDetailInterval(detail).inSeconds;
      expect(seconds(sampleDetail(detailHD2Json, {'group': 'working'})), 4);
      expect(seconds(sampleDetail(detailHD6Json)), 15);
      expect(seconds(sampleDetail(detailHD2Json)), 60);
    });
  });

  group('chữ', () {
    test('hoá đơn của ai: người gửi, không thì người gửi thư', () {
      const mail = InvoiceItem(id: 'x', title: 'Nhà hàng', mailFrom: 'Mai');
      expect(
        invoiceSenderText(const InvoiceItem(id: 'x', senderName: 'An')),
        'An',
      );
      expect(invoiceSenderText(mail), 'thư từ Mai');
      expect(
        invoiceSenderText(
          const InvoiceItem(id: 'x', title: 'Thư từ Mai', mailFrom: 'mai'),
        ),
        isEmpty,
      );
      expect(invoiceSenderText(const InvoiceItem(id: 'x')), isEmpty);
      useEnglish();
      expect(invoiceSenderText(mail), 'email from Mai');
    });

    test('ô tích nói đúng điều đang xác nhận', () {
      expect(
        ['conflict', 'domestic', 'unknown_sender', 'x'].map(invoiceConfirmText),
        [
          'Dùng số liệu của tệp này',
          'Đây là hoá đơn trong nước',
          'Đây là hoá đơn của công ty',
          'Tôi đã xem, đúng như vậy',
        ],
      );
    });

    test('bản tiếng Anh phân biệt thư đã ghép với hoá đơn trùng', () {
      expect(invoiceStatusText('duplicate', 'Đã ghép'), 'Đã ghép');
      useEnglish();
      expect(invoiceStatusText('duplicate', 'Đã ghép'), 'Matched to a request');
      expect(
        invoiceStatusText('duplicate', 'Đã có hoá đơn này'),
        'Already received',
      );
    });
  });

  group('gọi API', () {
    test('resolve gửi version, ô sửa, chỗ xác nhận', () async {
      final api = ScriptedApiTransport(
        (_) async => _envelope(sample(detailHD4Json)),
      );
      await _repository(api).resolve(
        workspaceId: 'ws',
        invoiceId: 'i1',
        decision: const InvoiceDecision(
          action: 'accept',
          version: 3,
          corrections: {'total': '5.500.000'},
          confirm: ['total_mismatch'],
        ),
      );
      expect(
        api.calls.single.path,
        '/api/v1/workspaces/ws/invoices/i1/resolve',
      );
      expect(api.calls.single.data, {
        'action': 'accept',
        'version': 3,
        'corrections': {'total': '5.500.000'},
        'confirm': ['total_mismatch'],
      });
    });

    test('ghép: gửi mã yêu cầu được chọn', () async {
      final api = ScriptedApiTransport(
        (_) async => _envelope(sample(detailHD15Json)),
      );
      final result = await _repository(api).resolve(
        workspaceId: 'ws',
        invoiceId: 'i1',
        decision: const InvoiceDecision(
          action: 'attach',
          version: 2,
          targetId: 't1',
        ),
      );
      expect(api.calls.single.data, {
        'action': 'attach',
        'version': 2,
        'target_id': 't1',
      });
      expect(result.valueOrNull!.item.message, 'Đã ghép vào HD-14.');
    });

    test('409 giữ mã và danh sách chỗ lệch', () async {
      final options = RequestOptions(path: '/x');
      final api = ScriptedApiTransport(
        (_) async => throw DioException(
          requestOptions: options,
          type: DioExceptionType.badResponse,
          response: Response<Object?>(
            requestOptions: options,
            statusCode: 409,
            data: {
              'success': false,
              'error': {
                'code': 'INVOICE_PROBLEMS',
                'message': 'Còn chỗ lệch',
                'details': {
                  'problems': [
                    {'code': 'missing', 'message': 'Thiếu số'},
                  ],
                },
              },
            },
          ),
        ),
      );
      final result = await _repository(
        api,
      ).rerun(workspaceId: 'ws', invoiceId: 'i1');
      final failure = result.failureOrNull!;
      expect(failure.hasCode('INVOICE_PROBLEMS'), isTrue);
      expect(
        invoiceProblemsFrom(failure.details['problems']).single.message,
        'Thiếu số',
      );
    });

    test('lỗi khi tải tệp (thân dạng byte) vẫn đọc được mã và câu', () async {
      final api = ScriptedApiTransport((_) async {
        final error = scriptedHttpError(404, code: 'x', message: 'x');
        error.response!.data = utf8.encode(
          jsonEncode({
            'success': false,
            'error': {
              'code': 'INVOICE_EXPORT_EMPTY',
              'message': 'Không có gì để tải',
            },
          }),
        );
        throw error;
      });
      final result = await _repository(
        api,
      ).export(workspaceId: 'ws', month: '2026-12', companyId: '');
      final Failure failure = result.failureOrNull!;
      expect(failure.hasCode('INVOICE_EXPORT_EMPTY'), isTrue);
      expect(invoiceFailureText(failure), 'Không có gì để tải');
      expect(api.calls.single.query, {'month': '2026-12'});
    });
  });
}
