import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/features/invoices/presentation/widgets/invoice_widgets.dart';

import '../../support/system_font.dart';
import 'invoice_app.dart';
import 'invoice_fakes.dart';
import 'invoice_samples.dart';

const _attach = Key('invoice_submit_attach');
const _attachBelow = Key('invoice_action_attach');
const _waiting = Key('invoice_waiting');

Finder _inside(Key key, String text) =>
    find.descendant(of: find.byKey(key), matching: find.textContaining(text));

/// Thứ tự từ trên xuống của các khoá trên màn.
bool _above(WidgetTester tester, Key first, Key second) =>
    tester.getTopLeft(find.byKey(first)).dy <
    tester.getTopLeft(find.byKey(second)).dy;

void main() {
  setUpAll(loadSystemRobotoForTests);

  group('danh sách', () {
    testWidgets('thư chưa thuộc về ai ghi tên người gửi thư, không lặp lại', (
      tester,
    ) async {
      final items = sampleItems();
      await pumpInvoices(tester, FakeInvoiceRepository(items: items));
      Finder row(String code) => find.byKey(
        ValueKey('invoice_${items.firstWhere((i) => i.code == code).id}'),
      );
      await tester.scrollUntilVisible(
        row('HD-23'),
        200,
        scrollable: find.descendant(
          of: find.byKey(const Key('invoice_list')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(
        find.descendant(
          of: row('HD-32'),
          matching: find.textContaining('thư từ Điện lực'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: row('HD-23'),
          matching: find.textContaining(
            RegExp('thư từ Bảo trì Mẫu', caseSensitive: false),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('chưa có hoá đơn: chỉ luôn địa chỉ chuyển tiếp thư', (
      tester,
    ) async {
      final repository = FakeInvoiceRepository(items: const []);
      await pumpInvoices(tester, repository);
      expect(
        find.textContaining('chuyển tiếp thư hoá đơn tới bot@example.com'),
        findsOneWidget,
      );
    });
  });

  group('phần thư', () {
    testWidgets('ai gửi, địa chỉ chưa xác nhận, hoá đơn khác cùng thư', (
      tester,
    ) async {
      final repository = await openInvoice(tester, detailHD28Json);
      expect(
        find.text('Kế toán Sửa chữa Mẫu\nketoan@suachua-vp.example.net'),
        findsOneWidget,
      );
      expect(
        find.text('Địa chỉ gửi chưa được xác nhận, có thể là giả.'),
        findsOneWidget,
      );
      expect(find.text('Hoá đơn sửa chữa tháng 12'), findsWidgets);
      final mail = repository.detail!.mail!;
      await tapKey(tester, const Key('invoice_mail_sibling'));
      expect(repository.calls, contains('get ${mail.sibling!.id}'));
    });

    testWidgets('hoá đơn tách ra dẫn về yêu cầu gốc', (tester) async {
      final repository = await openInvoice(tester, detailHD28Json);
      expect(find.text('Tách từ HD-27'), findsOneWidget);
      await tapKey(tester, const Key('invoice_parent'));
      expect(
        repository.calls,
        contains('get ${repository.detail!.parent!.id}'),
      );
    });

    testWidgets('địa chỉ đã xác nhận thì không cảnh báo; không phải thư thì '
        'không có phần này', (tester) async {
      await openInvoice(tester, detailHD21Json);
      expect(find.text('Người gửi thư'), findsOneWidget);
      expect(find.textContaining('chưa được xác nhận'), findsNothing);
      await openInvoice(tester, detailHD4Json);
      expect(find.text('Người gửi thư'), findsNothing);
    });

    testWidgets('đã đóng: nói vì sao và mở được hoá đơn kia', (tester) async {
      final repository = await openInvoice(
        tester,
        detailHD15Json,
        change: {'steps': <Object?>[]},
      );
      expect(find.byKey(const Key('invoice_blocker')), findsNothing);
      expect(find.text('Đã ghép vào HD-14.'), findsOneWidget);
      expect(find.text('Xem HD-14'), findsOneWidget);
      await tapKey(tester, const Key('invoice_duplicate_of'));
      expect(
        repository.calls,
        contains('get ${repository.detail!.duplicateOf!.id}'),
      );

      await openInvoice(tester, detailHD15Json, change: {'message': ''});
      expect(find.text('Cùng hoá đơn với HD-14'), findsOneWidget);
    });
  });

  group('ghép vào yêu cầu đang chờ', () {
    testWidgets('bot thấy hợp một yêu cầu: chọn sẵn, bấm một lần là ghép', (
      tester,
    ) async {
      final repository = await openInvoice(tester, detailHD30Json);
      final target = repository.detail!.waiting.first;
      expect(_inside(_waiting, 'HD-29 · Hoá đơn từ inan'), findsOneWidget);
      expect(_inside(_waiting, 'Nhân viên Bình'), findsOneWidget);
      // Nhận vào sổ chỉ còn là việc phụ, ô điền gập lại.
      expect(find.byKey(const Key('invoice_submit_accept')), findsNothing);
      expect(
        find.byKey(const ValueKey('invoice_confirm_unknown_sender')),
        findsNothing,
      );
      await tapKey(tester, const Key('invoice_open_waiting'));
      expect(repository.calls, contains('get ${target.id}'));
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Ghép vào HD-29'), findsOneWidget);
      await tapKey(tester, _attach);
      final decision = repository.decisions.single;
      expect(decision.action, 'attach');
      expect(decision.version, 2);
      expect(decision.targetId, target.id);
      expect(find.text('Đã ghép vào HD-29.'), findsOneWidget);
    });

    testWidgets('hợp hai yêu cầu: bot không chọn thay, phải tự chọn', (
      tester,
    ) async {
      final repository = await openInvoice(tester, detailHD21Json);
      await tapKey(tester, _attach);
      expect(repository.decisions, isEmpty);
      expect(_inside(_waiting, 'Bạn chọn một yêu cầu'), findsOneWidget);

      await tapKey(tester, _waiting);
      expect(find.text('Bot thấy hợp'), findsOneWidget);
      expect(find.text('Các yêu cầu khác'), findsOneWidget);
      final waiting = repository.detail!.waiting;
      await tapKey(tester, ValueKey('invoice_waiting_${waiting[1].id}'));
      expect(_inside(_waiting, 'Bạn chọn một yêu cầu'), findsNothing);
      expect(_inside(_waiting, 'Mực in tầng 2'), findsOneWidget);
      await tapKey(tester, _attach);
      expect(repository.decisions.single.targetId, waiting[1].id);
    });

    testWidgets('đóng tấm chọn mà không chọn thì giữ nguyên', (tester) async {
      final repository = await openInvoice(tester, detailHD30Json);
      await tapKey(tester, _waiting);
      expect(find.byType(InvoiceSheetBody), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(InvoiceSheetBody), findsNothing);
      await tapKey(tester, _attach);
      expect(
        repository.decisions.single.targetId,
        repository.detail!.waiting.first.id,
      );
    });

    testWidgets('yêu cầu không còn chờ: báo ngay dưới ô chọn và tải lại', (
      tester,
    ) async {
      final repository = await openInvoice(
        tester,
        detailHD30Json,
        actionFailure: const Failure(
          kind: FailureKind.conflict,
          code: 'INVOICE_NOT_WAITING',
          message: 'Yêu cầu này không còn chờ hoá đơn, bạn chọn yêu cầu khác.',
        ),
      );
      final target = repository.detail!.waiting.first;
      // Lần tải lại không còn yêu cầu đó.
      final waiting =
          (sample(detailHD30Json)['invoice']! as Map)['waiting'] as List;
      repository.detail = sampleDetail(detailHD30Json, {
        'waiting': [
          for (final item in waiting)
            if ((item as Map)['id'] != target.id) item,
        ],
      });
      int reads() => repository.calls.where((call) => call == 'get i1').length;
      final before = reads();
      await tapKey(tester, _attach);
      expect(reads(), before + 1);
      expect(_inside(_waiting, 'không còn chờ hoá đơn'), findsOneWidget);
      expect(_inside(_waiting, 'HD-29'), findsNothing);
      expect(find.text('Ghép'), findsOneWidget);
    });

    testWidgets(
      'bot không thấy cái nào hợp: nhận vào sổ là chính, ghép ở dưới',
      (tester) async {
        final repository = await openInvoice(tester, detailHD28Json);
        const accept = Key('invoice_submit_accept');
        expect(find.byKey(_attach), findsNothing);
        expect(_above(tester, accept, _attachBelow), isTrue);
        await tapKey(tester, _attachBelow);
        expect(repository.decisions, isEmpty);
        expect(_inside(_waiting, 'Bạn chọn một yêu cầu'), findsOneWidget);
        await tapKey(tester, _waiting);
        expect(find.text('Bot thấy hợp'), findsNothing);
        final waiting = repository.detail!.waiting;
        await tapKey(tester, ValueKey('invoice_waiting_${waiting.last.id}'));
        await tapKey(tester, _attachBelow);
        expect(repository.decisions.single.targetId, waiting.last.id);
      },
    );

    testWidgets('đang ghép là chính vẫn mở ra nhận vào sổ được', (
      tester,
    ) async {
      final repository = await openInvoice(tester, detailHD30Json);
      const accept = Key('invoice_action_accept');
      await tapKey(tester, accept);
      expect(repository.decisions, isEmpty);
      await tapKey(tester, const ValueKey('invoice_confirm_unknown_sender'));
      await tapKey(tester, accept);
      final decision = repository.decisions.single;
      expect(decision.action, 'accept');
      expect(decision.confirm, ['unknown_sender']);
      expect(find.text('Đã nhận hoá đơn.'), findsOneWidget);
    });
  });

  group('xử lý', () {
    testWidgets('hai bản của một hoá đơn khác số: xác nhận cả hai điều', (
      tester,
    ) async {
      final repository = await openInvoice(tester, detailHD32Json);
      expect(find.text('Đây là hoá đơn của công ty'), findsOneWidget);
      expect(find.text('Dùng số liệu của tệp này'), findsOneWidget);
      expect(
        find.text('Muốn giữ như cũ thì bấm Bỏ hoá đơn ở cuối trang.'),
        findsOneWidget,
      );
      expect(find.text('Tệp XML là bản gốc nên không sửa.'), findsOneWidget);
      await tapKey(tester, const ValueKey('invoice_confirm_unknown_sender'));
      await tapKey(tester, const ValueKey('invoice_confirm_conflict'));
      await tapKey(tester, const Key('invoice_submit_accept'));
      final decision = repository.decisions.single;
      expect(decision.confirm, ['unknown_sender', 'conflict']);
      expect(decision.corrections, isEmpty);
    });

    testWidgets('lỗi chung nằm ngay dưới nút vừa bấm, không mất ô đang mở', (
      tester,
    ) async {
      await openInvoice(
        tester,
        detailHD28Json,
        actionFailure: const Failure(
          kind: FailureKind.conflict,
          code: 'INVOICE_BUSY',
          message: 'Hoá đơn đang được ghi, bạn thử lại sau vài phút.',
        ),
      );
      const accept = Key('invoice_submit_accept');
      const error = Key('invoice_resolve_error');
      await tapKey(tester, accept);
      expect(
        find.text('Hoá đơn đang được ghi, bạn thử lại sau vài phút.'),
        findsOneWidget,
      );
      expect(_above(tester, accept, error), isTrue);
      expect(_above(tester, error, _attachBelow), isTrue);
    });

    testWidgets('người khác vừa làm trước: báo rồi tải lại', (tester) async {
      final repository = await openInvoice(
        tester,
        detailHD28Json,
        actionFailure: const Failure(
          kind: FailureKind.conflict,
          code: 'INVOICE_ACTION_CLOSED',
          message: 'Hoá đơn vừa thay đổi, bạn xem lại rồi làm tiếp.',
        ),
      );
      repository.detail = sampleDetail(detailHD15Json, {'steps': <Object?>[]});
      await tapKey(tester, const Key('invoice_submit_accept'));
      expect(
        find.text('Hoá đơn vừa thay đổi, bạn xem lại rồi làm tiếp.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('invoice_resolve_panel')), findsNothing);
      expect(find.text('Đã ghép vào HD-14.'), findsOneWidget);
    });

    testWidgets('giữ trong sổ: chọn được công ty khác; xong thì báo', (
      tester,
    ) async {
      final repository = await openInvoice(tester, detailHD28Json);
      final other = repository.optionsValue.companies.firstWhere(
        (company) =>
            company.active && company.id != repository.detail!.companyId,
      );
      await tapKey(tester, const Key('invoice_action_keep'));
      final dropdown = tester.widget<InvoiceDropdown>(
        find.descendant(
          of: find.byType(InvoiceSheetBody),
          matching: find.byType(InvoiceDropdown),
        ),
      );
      dropdown.onChanged(other.id);
      await tester.pumpAndSettle();
      await tapKey(tester, const Key('invoice_keep_confirm'));
      final decision = repository.decisions.single;
      expect(decision.action, 'keep');
      expect(decision.companyId, other.id);
      expect(find.text('Đã giữ trong Sổ hoá đơn.'), findsOneWidget);
    });

    testWidgets('hoá đơn không vướng gì: chỉ có nút, không bày ô điền', (
      tester,
    ) async {
      await openInvoice(
        tester,
        detailHD28Json,
        change: {'group': 'done', 'status': 'kept', 'waiting': <Object?>[]},
      );
      expect(find.byKey(const Key('invoice_blocker')), findsNothing);
      expect(find.text('Kế toán xử lý'), findsOneWidget);
      expect(find.byKey(const Key('invoice_submit_accept')), findsNothing);
      expect(find.byKey(const Key('invoice_action_accept')), findsOneWidget);
    });
  });

  testWidgets('bản tiếng Anh', (tester) async {
    useEnglish();
    final repository = await openInvoice(
      tester,
      detailHD30Json,
      actionFailure: const Failure(
        kind: FailureKind.conflict,
        code: 'INVOICE_NOT_WAITING',
        message: 'Yêu cầu này không còn chờ hoá đơn, bạn chọn yêu cầu khác.',
      ),
    );
    expect(find.text('Match to a waiting request'), findsOneWidget);
    expect(find.text('Match to HD-29'), findsOneWidget);
    expect(
      find.text('The sender\'s address isn\'t verified and may be fake.'),
      findsOneWidget,
    );
    await tapKey(tester, _attach);
    expect(_inside(_waiting, 'no longer waiting'), findsOneWidget);
    repository.actionFailure = null;
    await tapKey(tester, _attach);
    expect(find.text('Matched to HD-29.'), findsOneWidget);
  });
}
