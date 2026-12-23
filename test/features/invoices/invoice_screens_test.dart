import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/design_system/components/webtui_dialogs.dart';
import 'package:webtui_chat/features/invoices/domain/entities/invoice.dart';
import 'package:webtui_chat/features/invoices/presentation/screens/invoice_companies_screen.dart';
import 'package:webtui_chat/features/invoices/presentation/screens/invoice_detail_screen.dart';
import 'package:webtui_chat/features/invoices/presentation/screens/invoice_sites_screen.dart';

import '../../support/system_font.dart';
import 'invoice_app.dart';
import 'invoice_fakes.dart';
import 'invoice_samples.dart';

const _detail = InvoiceDetailScreen(workspaceId: 'ws', invoiceId: 'i1');

Future<void> _type(WidgetTester tester, String field, String value) async {
  final finder = find.byKey(ValueKey('invoice_input_$field'));
  await tester.ensureVisible(finder);
  await tester.enterText(finder, value);
  await tester.pump();
}

void main() {
  setUpAll(loadSystemRobotoForTests);

  group('danh sách', () {
    testWidgets('chia theo ngày, nhóm kèm số, bấm mở chi tiết', (tester) async {
      final repository = FakeInvoiceRepository(
        detail: sampleDetail(detailHD2Json),
      );
      await pumpInvoices(tester, repository);

      expect(find.text('Sổ hoá đơn'), findsOneWidget);
      expect(find.text('Hôm nay'), findsOneWidget);
      expect(find.byKey(const Key('invoice_group_person')), findsOneWidget);
      expect(find.text('Cần người xem'), findsOneWidget);
      final row = find.byKey(ValueKey('invoice_${repository.items.first.id}'));
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('invoice_detail')), findsOneWidget);
    });

    testWidgets('tìm sau 300 ms và lọc theo nhóm thì gọi đúng bộ lọc', (
      tester,
    ) async {
      final repository = FakeInvoiceRepository();
      await pumpInvoices(tester, repository);
      await tester.enterText(find.byKey(const Key('invoice_search')), 'điện');
      await tester.pump(const Duration(milliseconds: 200));
      expect(repository.filters.last.search, '');
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      expect(repository.filters.last.search, 'điện');
      await tapKey(tester, const Key('invoice_group_person'));
      expect(repository.filters.last.group, 'person');
      await tapKey(tester, const Key('invoice_clear_filter'));
      expect(repository.filters.last.isActive, isFalse);
    });

    testWidgets('lọc nhóm và lọc cần xem lại không chồng lên nhau', (
      tester,
    ) async {
      final repository = FakeInvoiceRepository()..attention = 2;
      await pumpInvoices(tester, repository);
      await tapKey(tester, const Key('invoice_group_person'));
      await tapKey(tester, const Key('invoice_attention'));
      expect(repository.filters.last.attention, isTrue);
      expect(repository.filters.last.group, '');
      await tapKey(tester, const Key('invoice_group_person'));
      expect(repository.filters.last.attention, isFalse);
      expect(repository.filters.last.group, 'person');
    });

    testWidgets('tải quyền lỗi thì lần làm mới sau hiện lại các nút', (
      tester,
    ) async {
      final repository = FakeInvoiceRepository(
        optionsFailure: fakeFailure(FailureKind.network),
      );
      await pumpInvoices(tester, repository);
      expect(find.byKey(const Key('invoice_menu_button')), findsNothing);
      repository.optionsFailure = null;
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('invoice_menu_button')), findsOneWidget);
    });

    testWidgets('làm mới 15 giây khi bot đang làm; nền thì ngừng', (
      tester,
    ) async {
      final repository = FakeInvoiceRepository();
      await pumpInvoices(tester, repository);
      int lists() => repository.calls.where((call) => call == 'list').length;
      final first = lists();
      await tester.pump(const Duration(seconds: 16));
      expect(lists(), first + 1);
      void lifecycle(List<AppLifecycleState> states) {
        for (final state in states) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
      }

      lifecycle(const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]);
      await tester.pump(const Duration(seconds: 60));
      expect(lists(), first + 1);
      lifecycle(const [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      await tester.pumpAndSettle();
    });

    testWidgets('rỗng, lỗi mạng có Thử lại, không quyền, bot tắt', (
      tester,
    ) async {
      final repository = FakeInvoiceRepository(
        items: const [],
        options: sampleOptions(use: true),
      );
      await pumpInvoices(tester, repository);
      expect(find.text('Chưa có hoá đơn nào'), findsOneWidget);
      expect(find.text('Mở Bot Kế toán'), findsOneWidget);

      repository.listFailure = fakeFailure(FailureKind.network);
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpWidget(const SizedBox());
      await pumpInvoices(tester, repository);
      expect(find.byKey(const Key('invoice_error')), findsOneWidget);
      repository.listFailure = null;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('invoice_empty')), findsOneWidget);

      for (final (failure, key, next) in [
        (
          fakeFailure(FailureKind.forbidden),
          'invoice_forbidden',
          'Hãy nhờ quản trị tổ chức cấp quyền.',
        ),
        (
          fakeFailure(FailureKind.notFound, code: 'INVOICE_BOT_OFF'),
          'invoice_bot_off',
          'Hãy nhờ quản trị máy chủ bật bot.',
        ),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await pumpInvoices(tester, FakeInvoiceRepository(listFailure: failure));
        expect(find.byKey(Key(key)), findsOneWidget);
        expect(find.text(next), findsOneWidget);
        expect(find.byKey(const Key('invoice_search')), findsNothing);
      }
    });

    testWidgets('việc khác theo quyền', (tester) async {
      await pumpInvoices(
        tester,
        FakeInvoiceRepository(
          options: sampleOptions(use: true, viewAll: false, manage: false),
        ),
      );
      await tapKey(tester, const Key('invoice_menu_button'));
      expect(find.byKey(const Key('invoice_menu_mine')), findsOneWidget);
      expect(find.byKey(const Key('invoice_menu_export')), findsNothing);
      expect(find.byKey(const Key('invoice_menu_companies')), findsNothing);
    });

    testWidgets('bản tiếng Anh', (tester) async {
      useEnglish();
      await pumpInvoices(tester, FakeInvoiceRepository());
      expect(find.text('Invoices'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Needs a person'), findsOneWidget);
      expect(find.text('Filters'), findsOneWidget);
    });
  });

  group('chi tiết', () {
    testWidgets('số lệch: phép cộng, chỉ gửi ô đã đổi và chỗ đã xác nhận', (
      tester,
    ) async {
      final repository = await openInvoice(tester, detailHD4Json);
      expect(find.byKey(const Key('invoice_sum_gap')), findsOneWidget);
      expect(find.textContaining('100.000 đ'), findsWidgets);
      await _type(tester, 'total', '5.500.000');
      await _type(tester, 'tax', '500.000');
      await tapKey(tester, const ValueKey('invoice_confirm_total_mismatch'));
      await tapKey(tester, const Key('invoice_submit_accept'));

      final decision = repository.decisions.single;
      expect(decision.action, 'accept');
      expect(decision.version, 3);
      expect(decision.corrections, {'total': '5.500.000'});
      expect(decision.confirm, ['total_mismatch']);
    });

    testWidgets('400: lỗi dưới ô, giữ chữ đã gõ', (tester) async {
      await openInvoice(
        tester,
        detailHD4Json,
        actionFailure: fakeFailure(
          FailureKind.validation,
          code: 'INVALID_FORM_SUBMISSION',
          details: {
            'fields': {'total': 'Số tiền không đọc được'},
          },
        ),
      );
      await _type(tester, 'total', 'abc');
      await tapKey(tester, const Key('invoice_submit_accept'));
      expect(find.text('Số tiền không đọc được'), findsOneWidget);
      expect(find.text('abc'), findsOneWidget);
    });

    testWidgets('409: thay danh sách chỗ lệch, giữ chữ đã gõ', (tester) async {
      await openInvoice(
        tester,
        detailHD4Json,
        actionFailure: fakeFailure(
          FailureKind.conflict,
          code: 'INVOICE_PROBLEMS',
          details: {
            'problems': [
              {'code': 'missing', 'message': 'Còn thiếu ký hiệu'},
            ],
          },
        ),
      );
      await _type(tester, 'total', '5.500.000');
      await tapKey(tester, const Key('invoice_submit_accept'));
      expect(find.text('Còn thiếu ký hiệu'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('invoice_confirm_total_mismatch')),
        findsNothing,
      );
    });

    testWidgets('bấm hai lần chỉ gửi một lượt, nút ghi Đang gửi…', (
      tester,
    ) async {
      final repository = await openInvoice(tester, detailHD4Json);
      repository.actionGate = Completer<void>();
      final button = find.byKey(const Key('invoice_submit_accept'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      expect(find.text('Đang gửi…'), findsOneWidget);
      await tester.tap(button, warnIfMissed: false);
      repository.actionGate!.complete();
      await tester.pumpAndSettle();
      expect(repository.decisions, hasLength(1));
    });

    testWidgets('biên lai nước ngoài: ghi dịch vụ số là việc chính', (
      tester,
    ) async {
      final repository = await openInvoice(tester, detailHD5Json);
      expect(find.text('Claude (Anthropic)'), findsWidgets);
      expect(find.byKey(const Key('invoice_sum')), findsNothing);
      await tapKey(tester, const Key('invoice_submit_digital'));
      final digital = repository.decisions.single.digital!;
      expect(digital.provider, 'claude');
      expect(digital.folderMonth, '2026-12');
      expect(digital.amount, '20.00');
      expect(digital.currency, 'USD');
    });

    testWidgets('đang hỏi trong chat: người gửi trả lời, người khác chờ', (
      tester,
    ) async {
      final question = sampleDetail(employeeHD6Json).question!;
      await openInvoice(tester, employeeHD6Json);
      await tapKey(tester, const Key('invoice_answer_in_chat'));
      expect(find.textContaining('chat ${question.channelId}'), findsOneWidget);
      expect(
        find.textContaining('messageId=${question.messageId}'),
        findsOneWidget,
      );

      await openInvoice(tester, detailHD6Json);
      expect(find.byKey(const Key('invoice_answer_in_chat')), findsNothing);
      expect(
        find.text('Bot đang chờ Nhân viên An trả lời trong chat.'),
        findsOneWidget,
      );

      // Kế toán làm thay được thì nói luôn.
      await openInvoice(tester, detailHD4Json);
      expect(
        find.text(
          'Bot đang chờ Nhân viên An trả lời trong chat. '
          'Bạn có thể xử lý ngay ở dưới.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('chỉ hiện việc có trong actions; tệp và ảnh trang', (
      tester,
    ) async {
      final repository = await openInvoice(tester, detailHD2Json);
      expect(find.byKey(const Key('invoice_rerun')), findsNothing);
      expect(find.byKey(const Key('invoice_cancel')), findsNothing);
      expect(find.byKey(const Key('invoice_resolve_panel')), findsNothing);
      expect(find.text('net-12.xml'), findsOneWidget);
      expect(find.text('Ảnh chụp trang'), findsOneWidget);
      expect(repository.calls.where((c) => c.startsWith('file ')), isNotEmpty);
    });

    testWidgets('bỏ hoá đơn hỏi lại, gửi lý do', (tester) async {
      final repository = await openInvoice(tester, detailHD4Json);
      await tapKey(tester, const Key('invoice_cancel'));
      await tester.enterText(
        find.byKey(const Key('invoice_cancel_reason')),
        'Gửi nhầm',
      );
      await tapKey(tester, const Key('invoice_cancel_confirm'));
      expect(repository.calls, contains('cancel Gửi nhầm'));
    });

    testWidgets('rời màn lúc đang gửi: xong thì danh sách tải lại', (
      tester,
    ) async {
      final gate = Completer<void>();
      final repository = FakeInvoiceRepository(
        detail: sampleDetail(detailHD4Json, {
          'actions': ['rerun'],
        }),
      )..actionGate = gate;
      await pumpInvoices(tester, repository);
      await tapKey(tester, ValueKey('invoice_${repository.items.first.id}'));
      await tapKey(tester, const Key('invoice_rerun'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('invoice_detail')), findsNothing);
      int lists() => repository.calls.where((call) => call == 'list').length;
      final before = lists();
      gate.complete();
      await tester.pumpAndSettle();
      expect(repository.calls, contains('rerun'));
      expect(lists(), before + 1);
    });

    testWidgets('tải quyền lỗi: kéo làm mới thì hiện khối kế toán', (
      tester,
    ) async {
      final repository = FakeInvoiceRepository(
        detail: sampleDetail(detailHD4Json),
        optionsFailure: fakeFailure(FailureKind.network),
      );
      await pumpInvoices(tester, repository, home: _detail);
      expect(find.byKey(const Key('invoice_resolve_panel')), findsNothing);
      repository.optionsFailure = null;
      await tester.fling(
        find.byKey(const Key('invoice_detail')),
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('invoice_resolve_panel')), findsOneWidget);
    });

    testWidgets('không được xem hoá đơn: báo rõ, không đứng im', (
      tester,
    ) async {
      await pumpInvoices(
        tester,
        FakeInvoiceRepository(
          detailFailure: fakeFailure(FailureKind.forbidden),
        ),
        home: _detail,
      );
      expect(
        find.text('Bạn chưa được cấp quyền dùng Sổ hoá đơn'),
        findsOneWidget,
      );
      expect(find.text('Hãy nhờ quản trị tổ chức cấp quyền.'), findsOneWidget);
    });
  });

  testWidgets('sửa công ty chỉ gửi ô đã đổi', (tester) async {
    final repository = FakeInvoiceRepository();
    await pumpInvoices(
      tester,
      repository,
      home: const InvoiceCompaniesScreen(workspaceId: 'ws'),
    );
    expect(find.textContaining('Hệ thống kế toán giữ sổ'), findsOneWidget);
    final company = repository.optionsValue.companies.first;
    await tapKey(tester, ValueKey('invoice_company_${company.id}'));
    await tester.enterText(
      find.byKey(const ValueKey('invoice_company_phone')),
      '0900000000',
    );
    await tapKey(tester, const Key('invoice_company_save'));
    expect(repository.calls, contains('saveCompany ${company.id}'));
    expect(repository.savedCompany, {'phone': '0900000000'});
  });

  testWidgets('gỡ trang đã tin: hỏi lại rồi gỡ', (tester) async {
    final repository = FakeInvoiceRepository(
      siteList: const [InvoiceSite(id: 's1', host: 'taxi.example.com')],
    );
    await pumpInvoices(
      tester,
      repository,
      home: const InvoiceSitesScreen(workspaceId: 'ws'),
    );
    await tapKey(tester, const ValueKey('invoice_site_remove_s1'));
    expect(find.text('Lần sau bot sẽ hỏi trước khi gửi.'), findsOneWidget);
    await tester.tap(
      find.descendant(of: find.byType(Dialog), matching: find.text('Gỡ')),
    );
    await tester.pumpAndSettle();
    expect(repository.calls, contains('removeSite s1'));
    expect(find.text('Chưa có trang đã tin'), findsOneWidget);
  });

  group('chữ rất dài, danh sách lớn, chữ to, máy nhỏ', () {
    final long = 'Công ty Trách nhiệm Hữu hạn Phần mềm Mẫu ' * 3;
    final error = 'Trang lấy hoá đơn báo lỗi không xác định. ' * 8;

    for (final (name, dark, english, size, scale) in [
      ('sáng, Việt, 360×640, chữ 1.3', false, false, const Size(360, 640), 1.3),
      ('tối, Anh, 360×640, chữ 1.3', true, true, const Size(360, 640), 1.3),
      ('tối, Việt, 390×844', true, false, const Size(390, 844), 1.0),
    ]) {
      testWidgets(name, (tester) async {
        if (english) useEnglish();
        final semantics = tester.ensureSemantics();
        final repository = FakeInvoiceRepository(
          options: sampleOptions(use: true),
          items: [
            for (var i = 0; i < 100; i++)
              InvoiceItem(
                id: 'r$i',
                code: 'HD-$i',
                status: 'failed',
                statusLabel: 'Chưa lấy được',
                group: 'person',
                title: long,
                number: '00009921',
                total: 999999999999,
                companyName: long,
                senderName: long,
                message: error,
                createdAt: sampleNow(),
              ),
          ],
        );
        await pumpInvoices(
          tester,
          repository,
          dark: dark,
          size: size,
          textScale: scale,
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tester.fling(
          find.byKey(const Key('invoice_list')),
          const Offset(0, -4000),
          4000,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final json in [
          detailHD4Json,
          detailHD5Json,
          detailHD6Json,
          detailHD2Json,
          detailHD21Json,
          detailHD30Json,
          detailHD32Json,
        ]) {
          await tester.pumpWidget(const SizedBox());
          await pumpInvoices(
            tester,
            FakeInvoiceRepository(
              detail: sampleDetail(json, {
                'title': long,
                'attention': error,
                'total': 999999999999,
                'steps': [
                  for (var i = 0; i < 40; i++)
                    {
                      'attempt': i < 20 ? 1 : 2,
                      'state': const [
                        'ok',
                        'info',
                        'wait',
                        'warn',
                        'error',
                      ][i % 5],
                      'message': error,
                      'actor': long,
                      'url': 'https://${'hoadon.' * 12}example.com/x',
                      'created_at': '2026-12-22T10:00:00+07:00',
                    },
                ],
              }),
            ),
            home: _detail,
            dark: dark,
            size: size,
            textScale: scale,
          );
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await tester.drag(
            find.byKey(const Key('invoice_detail')),
            const Offset(0, -900),
          );
          await tester.pumpAndSettle();
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          expect(tester.takeException(), isNull);
        }

        for (final home in const [
          InvoiceCompaniesScreen(workspaceId: 'ws'),
          InvoiceSitesScreen(workspaceId: 'ws'),
        ]) {
          await tester.pumpWidget(const SizedBox());
          await pumpInvoices(
            tester,
            FakeInvoiceRepository(
              siteList: [
                InvoiceSite(
                  id: 's1',
                  host: '${'hoadon.' * 12}example.com',
                  title: long,
                  confirmedBy: long,
                ),
              ],
            ),
            home: home,
            dark: dark,
            size: size,
            textScale: scale,
          );
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          expect(tester.takeException(), isNull);
        }
        semantics.dispose();
      });
    }

    testWidgets('các tấm lọc, tải gộp, công ty của tôi', (tester) async {
      await pumpInvoices(
        tester,
        FakeInvoiceRepository(options: sampleOptions(use: true)),
        size: const Size(360, 640),
        textScale: 1.3,
      );
      for (final entry in [
        'invoice_filter_button',
        'invoice_menu_export',
        'invoice_menu_mine',
      ]) {
        if (entry.startsWith('invoice_menu_')) {
          await tapKey(tester, const Key('invoice_menu_button'));
        }
        await tapKey(tester, Key(entry));
        expect(tester.takeException(), isNull);
        expect(find.byType(WebTuiSheetHeader), findsOneWidget);
        Navigator.of(tester.element(find.byType(WebTuiSheetHeader))).pop();
        await tester.pumpAndSettle();
      }
    });
  });
}
