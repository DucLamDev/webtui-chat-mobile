import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/features/announcements/presentation/controllers/announcement_providers.dart';
import 'package:webtui_chat/features/work_hub/presentation/controllers/work_hub_providers.dart';
import 'package:webtui_chat/features/work_hub/presentation/widgets/work_apps_grid.dart';

import '../work_hub/work_hub_fakes.dart';
import 'invoice_app.dart';
import 'invoice_fakes.dart';

Future<void> _pumpGrid(
  WidgetTester tester,
  FakeInvoiceRepository repository, {
  bool enabled = true,
}) => pumpInvoices(
  tester,
  repository,
  enabled: enabled,
  home: const Scaffold(body: WorkAppsSection(workspaceId: 'ws')),
  overrides: [
    announcementsEnabledProvider.overrideWithValue(false),
    workHubEnabledProvider.overrideWithValue(false),
    workHubRepositoryProvider.overrideWithValue(FakeWorkHubRepository()),
  ],
);

void main() {
  final tile = find.byKey(const Key('app_invoices'));

  testWidgets('hiện ô khi có cờ và có quyền, kèm số chờ kế toán', (
    tester,
  ) async {
    await _pumpGrid(tester, FakeInvoiceRepository());
    expect(tile, findsOneWidget);
    expect(find.text('Sổ hoá đơn'), findsOneWidget);
    expect(
      find.descendant(of: tile, matching: find.text('10')),
      findsOneWidget,
    );
  });

  testWidgets('người không quản lý: không có số', (tester) async {
    final repository = FakeInvoiceRepository(
      options: sampleOptions(use: true, viewAll: false, manage: false),
    );
    await _pumpGrid(tester, repository);
    expect(tile, findsOneWidget);
    expect(find.descendant(of: tile, matching: find.text('10')), findsNothing);
    expect(repository.calls, isNot(contains('summary')));
  });

  testWidgets('thiếu cờ: ẩn và không gọi API', (tester) async {
    final repository = FakeInvoiceRepository();
    await _pumpGrid(tester, repository, enabled: false);
    expect(tile, findsNothing);
    expect(repository.calls, isEmpty);
  });

  testWidgets('không quyền nào hoặc máy chủ từ chối: ẩn', (tester) async {
    await _pumpGrid(
      tester,
      FakeInvoiceRepository(
        options: sampleOptions(viewAll: false, manage: false),
      ),
    );
    expect(tile, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await _pumpGrid(
      tester,
      FakeInvoiceRepository(optionsFailure: fakeFailure(FailureKind.forbidden)),
    );
    expect(tile, findsNothing);
  });
}
