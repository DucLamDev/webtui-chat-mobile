import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/platform/external_url_launcher.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/design_system/tokens/webtui_colors.dart';
import 'package:webtui_chat/features/invoices/presentation/controllers/invoice_providers.dart';
import 'package:webtui_chat/features/invoices/presentation/invoice_routes.dart';
import 'package:webtui_chat/features/invoices/presentation/screens/invoice_companies_screen.dart';
import 'package:webtui_chat/features/invoices/presentation/screens/invoice_detail_screen.dart';
import 'package:webtui_chat/features/invoices/presentation/screens/invoice_sites_screen.dart';
import 'package:webtui_chat/features/invoices/presentation/screens/invoices_screen.dart';
import 'package:webtui_chat/l10n/app_strings.dart';

import 'invoice_fakes.dart';

final class _Launcher implements ExternalUrlLauncher {
  @override
  Future<bool> open(String url) async => true;
}

void useEnglish() {
  AppStrings.current = const AppStringsEn();
  addTearDown(() => AppStrings.current = const AppStringsVi());
}

/// Giờ "hiện tại" của dữ liệu mẫu (22/12/2026 giờ Việt Nam).
DateTime sampleNow() => DateTime.utc(2026, 12, 22, 11);

/// Dựng app nhỏ có đủ đường dẫn của Sổ hoá đơn trên kho giả.
Future<void> pumpInvoices(
  WidgetTester tester,
  FakeInvoiceRepository repository, {
  Widget? home,
  bool enabled = true,
  bool dark = false,
  double textScale = 1,
  Size size = const Size(390, 844),
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  WebTuiColors.apply(dark ? Brightness.dark : Brightness.light);
  addTearDown(() => WebTuiColors.apply(Brightness.light));
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) =>
            home ?? InvoicesScreen(workspaceId: 'ws', now: sampleNow),
      ),
      GoRoute(
        path: '$invoicesPath/:id',
        builder: (_, state) => InvoiceDetailScreen(
          workspaceId: 'ws',
          invoiceId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: invoiceCompaniesPath,
        builder: (_, _) => const InvoiceCompaniesScreen(workspaceId: 'ws'),
      ),
      GoRoute(
        path: invoiceSitesPath,
        builder: (_, _) => const InvoiceSitesScreen(workspaceId: 'ws'),
      ),
      GoRoute(
        path: '/conversations/:id',
        builder: (_, state) =>
            Text('chat ${state.pathParameters['id']} ${state.uri.query}'),
      ),
    ],
  );
  addTearDown(router.dispose);
  final app = ProviderScope(
    overrides: [
      invoiceRepositoryProvider.overrideWithValue(repository),
      invoicesEnabledProvider.overrideWithValue(enabled),
      externalUrlLauncherProvider.overrideWithValue(_Launcher()),
      ...overrides,
    ],
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: dark ? WebTuiTheme.dark() : WebTuiTheme.light(),
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ),
  );
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

/// Mở chi tiết một hoá đơn mẫu.
Future<FakeInvoiceRepository> openInvoice(
  WidgetTester tester,
  String json, {
  Map<String, Object?> change = const {},
  Failure? actionFailure,
}) async {
  final repository = FakeInvoiceRepository(
    detail: sampleDetail(json, change),
    actionFailure: actionFailure,
  );
  await tester.pumpWidget(const SizedBox());
  await pumpInvoices(
    tester,
    repository,
    home: const InvoiceDetailScreen(workspaceId: 'ws', invoiceId: 'i1'),
  );
  return repository;
}

Future<void> tapKey(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}
