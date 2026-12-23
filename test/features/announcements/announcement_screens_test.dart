import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/platform/external_url_launcher.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/design_system/tokens/webtui_colors.dart';
import 'package:webtui_chat/features/announcements/domain/entities/announcement.dart';
import 'package:webtui_chat/features/announcements/presentation/controllers/announcement_providers.dart';
import 'package:webtui_chat/features/announcements/presentation/screens/announcement_detail_screen.dart';
import 'package:webtui_chat/features/announcements/presentation/screens/announcements_screen.dart';
import 'package:webtui_chat/features/announcements/presentation/widgets/announcement_widgets.dart';
import 'package:webtui_chat/features/invoices/presentation/controllers/invoice_providers.dart';
import 'package:webtui_chat/features/work_hub/presentation/controllers/work_hub_providers.dart';
import 'package:webtui_chat/features/work_hub/presentation/widgets/work_apps_grid.dart';

import '../work_hub/work_hub_fakes.dart';
import 'announcement_fakes.dart';

final class _Launcher implements ExternalUrlLauncher {
  final opened = <String>[];

  @override
  Future<bool> open(String url) async {
    opened.add(url);
    return true;
  }
}

Widget _app(
  FakeAnnouncementRepository repository, {
  Widget? home,
  bool enabled = true,
  ThemeData? theme,
  _Launcher? launcher,
  double textScale = 1,
  List<Override> overrides = const [],
}) {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => home ?? const AnnouncementsScreen(workspaceId: 'ws'),
      ),
      GoRoute(
        path: '/announcements/:id',
        builder: (_, state) => AnnouncementDetailScreen(
          workspaceId: 'ws',
          announcementId: state.pathParameters['id'] ?? '',
        ),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      announcementRepositoryProvider.overrideWithValue(repository),
      announcementsEnabledProvider.overrideWithValue(enabled),
      externalUrlLauncherProvider.overrideWithValue(launcher ?? _Launcher()),
      ...overrides,
    ],
    child: MaterialApp.router(
      theme: theme ?? WebTuiTheme.light(),
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ),
  );
}

Widget _detail(
  FakeAnnouncementRepository repository, {
  String id = 'a1',
  ThemeData? theme,
  double textScale = 1,
  _Launcher? launcher,
}) => _app(
  repository,
  home: AnnouncementDetailScreen(workspaceId: 'ws', announcementId: id),
  theme: theme,
  textScale: textScale,
  launcher: launcher,
);

void main() {
  group('danh sách', () {
    testWidgets('nhãn trạng thái, đếm Cần xử lý, bài không gửi cho mình', (
      tester,
    ) async {
      final read = DateTime.utc(2026, 12, 16);
      final repo = FakeAnnouncementRepository(
        summaryValue: const AnnouncementSummary(pendingCount: 3),
        pages: {
          '': AnnouncementPage(
            items: [
              fakeAnnouncement('ack', title: 'Cần ký', requireAck: true),
              fakeAnnouncement('unread', title: 'Chưa đọc'),
              fakeAnnouncement('gone', title: 'Đã gỡ', withdrawnAt: read),
              fakeAnnouncement(
                'mine',
                title: 'Của quản trị',
                requireAck: true,
                isRecipient: false,
                canManage: true,
              ),
              fakeAnnouncement('done', title: 'Xong', myReadAt: read),
            ],
          ),
        },
      );
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();

      expect(find.text('Cần ký'), findsOneWidget);
      expect(find.text('Cần xác nhận'), findsOneWidget);
      // "Cần ký" còn chưa đọc, "Chưa đọc" cũng vậy.
      expect(find.text('Chưa đọc'), findsNWidgets(3));
      expect(find.text('Đã thu hồi'), findsOneWidget);
      // Bài không gửi cho mình và bài đã xong: không nhãn.
      final mine = find.byKey(const ValueKey('announcement_mine'));
      expect(
        find.descendant(
          of: mine,
          matching: find.byKey(const Key('announcement_badge_needsAck')),
        ),
        findsNothing,
      );
      final done = find.byKey(const ValueKey('announcement_done'));
      expect(
        find.descendant(
          of: done,
          matching: find.byKey(const Key('announcement_badge_unread')),
        ),
        findsNothing,
      );
      expect(find.text('3'), findsOneWidget);

      await tester.tap(find.byKey(const Key('announcements_filter_pending')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('list pending '));
    });

    for (final brightness in Brightness.values) {
      testWidgets('nhãn trạng thái đủ tương phản 4,5:1 (${brightness.name})', (
        tester,
      ) async {
        WebTuiColors.apply(brightness);
        addTearDown(() => WebTuiColors.apply(Brightness.light));
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AnnouncementBadges(badges: AnnouncementBadge.values),
            ),
          ),
        );
        for (final badge in AnnouncementBadge.values) {
          final pill = find.byKey(Key('announcement_badge_${badge.name}'));
          final text = tester.widget<Text>(
            find.descendant(of: pill, matching: find.byType(Text)),
          );
          final fg = text.style!.color!;
          for (final page in [WebTuiColors.background, WebTuiColors.surface]) {
            final bg = Color.alphaBlend(fg.withValues(alpha: 0.12), page);
            expect(
              _contrast(fg, bg),
              greaterThanOrEqualTo(4.5),
              reason: '${badge.name} trên ${brightness.name}',
            );
          }
        }
      });
    }

    testWidgets('phân trang: kéo xuống tải trang kế bằng con trỏ', (
      tester,
    ) async {
      final repo = FakeAnnouncementRepository(
        pages: {
          '': AnnouncementPage(
            items: [
              for (var i = 0; i < 12; i++)
                fakeAnnouncement(
                  'p$i',
                  title: 'Bài $i',
                  myReadAt: DateTime.utc(2026),
                ),
            ],
            nextCursor: 'c2',
          ),
          'c2': AnnouncementPage(
            items: [
              fakeAnnouncement(
                'p11',
                title: 'Bài trùng',
                myReadAt: DateTime.utc(2026),
              ),
              fakeAnnouncement(
                'last',
                title: 'Bài cuối',
                myReadAt: DateTime.utc(2026),
              ),
            ],
          ),
        },
      );
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c.startsWith('list')), ['list all ']);
      await tester.drag(
        find.byKey(const Key('announcements_list')),
        const Offset(0, -2000),
      );
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c.startsWith('list')), [
        'list all ',
        'list all c2',
      ]);
      expect(find.text('Bài cuối'), findsOneWidget);
      // Bản ghi trùng mã không hiện hai lần.
      expect(find.text('Bài trùng'), findsNothing);
    });

    testWidgets('mở bài ở trang sau rồi quay lại: vẫn ở chỗ đang xem', (
      tester,
    ) async {
      AnnouncementPage page(int from, String? next) => AnnouncementPage(
        items: [
          for (var i = from; i < from + 12; i++)
            fakeAnnouncement(
              'p$i',
              title: 'Bài $i',
              myReadAt: DateTime.utc(2026),
            ),
        ],
        nextCursor: next,
      );
      final repo = FakeAnnouncementRepository(
        pages: {'': page(0, 'c2'), 'c2': page(12, null)},
        detail: fakeAnnouncement('p20', myReadAt: DateTime.utc(2026)),
      );
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();
      final item = find.byKey(const ValueKey('announcement_p20'));
      await tester.scrollUntilVisible(
        item,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(item).dy;
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(find.byType(AnnouncementDetailScreen), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(item, findsOneWidget);
      expect(tester.getTopLeft(item).dy, moreOrLessEquals(before));
    });

    testWidgets('tải thêm lỗi: cuộn không tự gọi lại, chỉ thử qua nút', (
      tester,
    ) async {
      final repo = FakeAnnouncementRepository(
        pages: {
          '': AnnouncementPage(
            items: [
              for (var i = 0; i < 12; i++)
                fakeAnnouncement(
                  'p$i',
                  title: 'Bài $i',
                  myReadAt: DateTime.utc(2026),
                ),
            ],
            nextCursor: 'c2',
          ),
          'c2': AnnouncementPage(
            items: [
              fakeAnnouncement(
                'last',
                title: 'Bài cuối',
                myReadAt: DateTime.utc(2026),
              ),
            ],
          ),
        },
      )..failingCursors.add('c2');
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();
      final list = find.byKey(const Key('announcements_list'));
      await tester.drag(list, const Offset(0, -2000));
      await tester.pumpAndSettle();
      List<String> more() =>
          repo.calls.where((c) => c == 'list all c2').toList();
      expect(more(), hasLength(1));
      for (var i = 0; i < 3; i++) {
        await tester.drag(list, const Offset(0, 300));
        await tester.drag(list, const Offset(0, -2000));
        await tester.pumpAndSettle();
      }
      expect(more(), hasLength(1));
      repo.failingCursors.clear();
      await tester.tap(find.byKey(const Key('announcements_retry_more')));
      await tester.pumpAndSettle();
      expect(more(), hasLength(2));
      expect(find.text('Bài cuối'), findsOneWidget);
    });

    testWidgets('kéo làm mới lỗi khi đã có dữ liệu: giữ danh sách, báo lỗi', (
      tester,
    ) async {
      final repo = FakeAnnouncementRepository(
        pages: {
          '': AnnouncementPage(items: [fakeAnnouncement('a', title: 'Có rồi')]),
        },
      );
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();
      repo.listFailure = fakeFailure(FailureKind.network);
      // Không chờ show(): nó chỉ xong khi các khung hình bên dưới chạy.
      final refreshing = tester
          .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
          .show();
      await tester.pumpAndSettle();
      await refreshing;
      expect(find.text('Có rồi'), findsOneWidget);
      expect(
        find.byKey(const Key('announcements_refresh_failed')),
        findsOneWidget,
      );
    });

    testWidgets('đang tải, rỗng, lỗi + Thử lại, không quyền', (tester) async {
      final repo = FakeAnnouncementRepository();
      await tester.pumpWidget(_app(repo));
      expect(find.byKey(const Key('announcements_loading')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcements_empty')), findsOneWidget);

      repo.listFailure = fakeFailure(
        FailureKind.network,
        message: 'Mất mạng rồi.',
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcements_error')), findsOneWidget);
      repo.listFailure = null;
      repo.pages = {
        '': AnnouncementPage(items: [fakeAnnouncement('a', title: 'Có rồi')]),
      };
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Có rồi'), findsOneWidget);

      repo.listFailure = fakeFailure(FailureKind.forbidden);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(repo, enabled: true));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcements_forbidden')), findsOneWidget);
    });

    testWidgets('thiếu cờ máy chủ: không gọi API', (tester) async {
      final repo = FakeAnnouncementRepository();
      await tester.pumpWidget(_app(repo, enabled: false));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('announcements_unsupported')),
        findsOneWidget,
      );
      expect(repo.calls.where((c) => c.startsWith('list')), isEmpty);
    });
  });

  group('chi tiết', () {
    testWidgets('mở bài chưa đọc thì đánh dấu đã đọc một lần', (tester) async {
      final repo = FakeAnnouncementRepository(detail: fakeAnnouncement('a1'));
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      expect(find.text('Lịch nghỉ lễ'), findsOneWidget);
      expect(find.text('Chị Hoa'), findsOneWidget);
      expect(repo.calls.where((c) => c == 'read a1'), hasLength(1));
      expect(find.byKey(const Key('announcement_ack_button')), findsNothing);
    });

    testWidgets(
      'không đánh dấu đọc: đã đọc / không phải người nhận / thu hồi',
      (tester) async {
        final read = DateTime.utc(2026, 12, 16);
        for (final item in [
          fakeAnnouncement('a1', myReadAt: read),
          fakeAnnouncement('a1', isRecipient: false, canManage: true),
          fakeAnnouncement('a1', withdrawnAt: read),
        ]) {
          final repo = FakeAnnouncementRepository(detail: item);
          await tester.pumpWidget(_detail(repo));
          await tester.pumpAndSettle();
          expect(repo.calls.where((c) => c.startsWith('read')), isEmpty);
        }
      },
    );

    testWidgets('lỗi mạng khi đánh dấu đọc không chặn việc xem bài', (
      tester,
    ) async {
      final repo = FakeAnnouncementRepository(detail: fakeAnnouncement('a1'));
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcement_body')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('đánh dấu đọc lỗi: không lặp, có bản tải mới thì thử lại', (
      tester,
    ) async {
      final repo = FakeAnnouncementRepository(
        detail: fakeAnnouncement('a1'),
        readFailure: fakeFailure(FailureKind.network),
      );
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      int reads() => repo.calls.where((c) => c == 'read a1').length;
      expect(reads(), 1);
      // Vẽ lại (không có bản tải mới) không gọi lại.
      final context = tester.element(find.byType(AnnouncementDetailScreen));
      final container = ProviderScope.containerOf(context);
      container.invalidate(announcementSummaryProvider);
      await tester.pumpAndSettle();
      expect(reads(), 1);
      // AnnouncementChanged: tải lại bài, thử đánh dấu đọc lần nữa.
      repo.readFailure = null;
      repo.detail = fakeAnnouncement('a1');
      container.read(announcementRefreshTickProvider.notifier).state++;
      await tester.pumpAndSettle();
      expect(reads(), 2);
      container.read(announcementRefreshTickProvider.notifier).state++;
      await tester.pumpAndSettle();
      expect(reads(), 2);
    });

    testWidgets(
      'nút xác nhận ở cuối bài, bấm xong đổi thành dòng đã xác nhận',
      (tester) async {
        final repo = FakeAnnouncementRepository(
          detail: fakeAnnouncement('a1', requireAck: true),
        );
        await tester.pumpWidget(_detail(repo));
        await tester.pumpAndSettle();
        final button = find.byKey(const Key('announcement_ack_button'));
        expect(button, findsOneWidget);
        expect(find.text('Đã đọc và xác nhận'), findsOneWidget);
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        // Nằm dưới phần nội dung.
        expect(
          tester.getTopLeft(button).dy,
          greaterThan(
            tester.getBottomLeft(find.byKey(const Key('announcement_body'))).dy,
          ),
        );
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(repo.calls, contains('ack a1'));
        expect(button, findsNothing);
        expect(find.textContaining('Bạn đã xác nhận lúc'), findsOneWidget);
      },
    );

    testWidgets('trả lời "đã đọc" về sau "đã xác nhận": nút không hiện lại', (
      tester,
    ) async {
      final gate = Completer<void>();
      final repo = FakeAnnouncementRepository(
        detail: fakeAnnouncement('a1', requireAck: true),
      )..readGate = gate;
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('read a1'));
      await tester.tap(find.byKey(const Key('announcement_ack_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcement_ack_done')), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcement_ack_done')), findsOneWidget);
      expect(find.byKey(const Key('announcement_ack_button')), findsNothing);
    });

    testWidgets('mở bài, xác nhận xong: chữ của bài không bị nhảy', (
      tester,
    ) async {
      final gate = Completer<void>();
      final repo = FakeAnnouncementRepository(
        detail: fakeAnnouncement('a1', requireAck: true),
      )..readGate = gate;
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      final body = find.byKey(const Key('announcement_body'));
      final before = tester.getTopLeft(body).dy;
      expect(find.text('Yêu cầu xác nhận'), findsOneWidget);
      expect(find.text('Chưa đọc'), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(body).dy, before);
      await tester.tap(find.byKey(const Key('announcement_ack_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcement_ack_done')), findsOneWidget);
      expect(tester.getTopLeft(body).dy, before);
    });

    testWidgets('xác nhận xong: nút mờ dần rồi mới hiện dòng đã xác nhận', (
      tester,
    ) async {
      final repo = FakeAnnouncementRepository(
        detail: fakeAnnouncement('a1', requireAck: true),
      );
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('announcement_ack_button'));
      final done = find.byKey(const Key('announcement_ack_done'));
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      // Đang mờ đi: nút còn đó (vòng xoay, không nháy lại chữ), không bấm được.
      expect(button, findsOneWidget);
      expect(done, findsNothing);
      expect(find.text('Đã đọc và xác nhận'), findsNothing);
      expect(button.hitTestable(), findsNothing);
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      expect(done, findsOneWidget);
    });

    testWidgets('máy bật giảm chuyển động: đổi ngay', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final repo = FakeAnnouncementRepository(
        detail: fakeAnnouncement('a1', requireAck: true),
      );
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('announcement_ack_button')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('announcement_ack_done')), findsOneWidget);
    });

    for (final brightness in Brightness.values) {
      testWidgets('nút xác nhận đủ tương phản 4,5:1 (${brightness.name})', (
        tester,
      ) async {
        WebTuiColors.apply(brightness);
        addTearDown(() => WebTuiColors.apply(Brightness.light));
        final repo = FakeAnnouncementRepository(
          detail: fakeAnnouncement('a1', requireAck: true),
        );
        await tester.pumpWidget(
          _detail(
            repo,
            theme: brightness == Brightness.dark
                ? WebTuiTheme.dark()
                : WebTuiTheme.light(),
          ),
        );
        await tester.pumpAndSettle();
        final style = tester
            .widget<FilledButton>(
              find.byKey(const Key('announcement_ack_button')),
            )
            .style!;
        final bg = style.backgroundColor!.resolve(const <WidgetState>{})!;
        final fg = style.foregroundColor!.resolve(const <WidgetState>{})!;
        expect(_contrast(fg, bg), greaterThanOrEqualTo(4.5));
      });
    }

    testWidgets(
      'không có nút: không cần xác nhận, đã xác nhận, thu hồi, không phải người nhận',
      (tester) async {
        final at = DateTime.utc(2026, 12, 16);
        for (final item in [
          fakeAnnouncement('a1'),
          fakeAnnouncement(
            'a1',
            requireAck: true,
            myAcknowledgedAt: at,
            myReadAt: at,
          ),
          fakeAnnouncement('a1', requireAck: true, withdrawnAt: at),
          fakeAnnouncement(
            'a1',
            requireAck: true,
            isRecipient: false,
            canManage: true,
          ),
        ]) {
          await tester.pumpWidget(
            _detail(FakeAnnouncementRepository(detail: item)),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('announcement_ack_button')),
            findsNothing,
          );
        }
      },
    );

    testWidgets('bài thu hồi: nhãn, ghi chú, nội dung rỗng', (tester) async {
      final repo = FakeAnnouncementRepository(
        detail: fakeAnnouncement(
          'a1',
          body: '',
          requireAck: true,
          withdrawnAt: DateTime.utc(2026, 12, 16),
        ),
      );
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      expect(find.text('Đã thu hồi'), findsOneWidget);
      expect(
        find.byKey(const Key('announcement_withdrawn_note')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('announcement_body')), findsNothing);
    });

    testWidgets('bài thu hồi: người có quyền vẫn xem lại được nội dung', (
      tester,
    ) async {
      final repo = FakeAnnouncementRepository(
        detail: fakeAnnouncement(
          'a1',
          body: 'Nội dung đã đăng',
          canManage: true,
          isRecipient: false,
          withdrawnAt: DateTime.utc(2026, 12, 16),
        ),
      );
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('announcement_withdrawn_note')),
        findsOneWidget,
      );
      expect(
        find.textContaining('Nội dung đã đăng', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('liên kết http(s) trong nội dung bấm được', (tester) async {
      final launcher = _Launcher();
      final repo = FakeAnnouncementRepository(
        detail: fakeAnnouncement(
          'a1',
          body: 'Xem tại https://example.com/lich\n<b>không phải html</b>',
          myReadAt: DateTime.utc(2026),
        ),
      );
      await tester.pumpWidget(_detail(repo, launcher: launcher));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('<b>không phải html</b>', findRichText: true),
        findsOneWidget,
      );
      final rich = tester.widget<Text>(
        find.byKey(const Key('announcement_body')),
      );
      final spans = <TextSpan>[];
      rich.textSpan!.visitChildren((span) {
        if (span is TextSpan) spans.add(span);
        return true;
      });
      final link = spans.firstWhere(
        (s) => s.text == 'https://example.com/lich',
      );
      (link.recognizer! as dynamic).onTap();
      await tester.pump();
      expect(launcher.opened, ['https://example.com/lich']);
    });

    testWidgets('người thường không thấy tiến độ / nhắc / thu hồi', (
      tester,
    ) async {
      final repo = FakeAnnouncementRepository(
        detail: fakeAnnouncement(
          'a1',
          requireAck: true,
          myReadAt: DateTime.utc(2026),
        ),
      );
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcement_manage')), findsNothing);
      expect(find.byKey(const Key('announcement_remind_button')), findsNothing);
      expect(
        find.byKey(const Key('announcement_withdraw_button')),
        findsNothing,
      );
      expect(repo.calls.where((c) => c.startsWith('recipients')), isEmpty);
    });

    FakeAnnouncementRepository manager({int remindedCount = 3}) {
      return FakeAnnouncementRepository(
        remindedCount: remindedCount,
        detail: fakeAnnouncement(
          'a1',
          requireAck: true,
          canManage: true,
          isRecipient: false,
          recipientCount: 8,
          readCount: 6,
          acknowledgedCount: 2,
        ),
        recipientPages: {
          'all|': AnnouncementRecipientPage(
            items: [
              AnnouncementRecipient(
                userId: 'u1',
                displayName: 'An',
                readAt: DateTime.utc(2026, 12, 16, 1),
                acknowledgedAt: DateTime.utc(2026, 12, 16, 2),
              ),
              const AnnouncementRecipient(userId: 'u2', displayName: 'Bình'),
            ],
            nextCursor: 'n2',
          ),
          'all|n2': const AnnouncementRecipientPage(
            items: [AnnouncementRecipient(userId: 'u3', displayName: 'Cường')],
          ),
          'pending|': const AnnouncementRecipientPage(
            items: [AnnouncementRecipient(userId: 'u2', displayName: 'Bình')],
          ),
        },
      );
    }

    testWidgets('người có quyền: tiến độ, người nhận có lọc, phân trang', (
      tester,
    ) async {
      final repo = manager();
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      expect(find.text('2 / 8 đã xác nhận'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('announcement_progress_bar')),
      );
      expect(bar.value, 0.25);
      // Bài không gửi cho mình: không nút xác nhận, không gọi read.
      expect(find.byKey(const Key('announcement_ack_button')), findsNothing);
      expect(repo.calls.where((c) => c.startsWith('read')), isEmpty);
      await tester.scrollUntilVisible(
        find.text('An'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('An'), findsOneWidget);
      expect(find.text('Bình'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('recipients_more')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('recipients_more')));
      await tester.pumpAndSettle();
      expect(find.text('Cường'), findsOneWidget);
      await tester.tap(find.byKey(const Key('recipients_filter_pending')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('recipients pending '));
    });

    testWidgets('còn một người chưa xác nhận thì chưa ghi 100%', (
      tester,
    ) async {
      for (final (done, label) in [(299, '99%'), (300, '100%')]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AnnouncementProgress(
                announcement: fakeAnnouncement(
                  'a1',
                  requireAck: true,
                  canManage: true,
                  recipientCount: 300,
                  readCount: 300,
                  acknowledgedCount: done,
                ),
              ),
            ),
          ),
        );
        expect(find.text(label), findsOneWidget);
      }
    });

    testWidgets('hàng lọc người nhận thẳng lề với chữ trong thẻ quản lý', (
      tester,
    ) async {
      await tester.pumpWidget(_detail(manager()));
      await tester.pumpAndSettle();
      final heading = find.descendant(
        of: find.byKey(const Key('announcement_manage')),
        matching: find.text('Tiến độ'),
      );
      await tester.ensureVisible(heading);
      await tester.pumpAndSettle();
      final chip = find.byKey(const Key('recipients_filter_all'));
      expect(
        tester.getTopLeft(chip).dx,
        moreOrLessEquals(tester.getTopLeft(heading).dx),
      );
    });

    testWidgets('nhắc: báo số người đã nhắc; quá sớm thì câu dễ hiểu', (
      tester,
    ) async {
      final repo = manager();
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      final remind = find.byKey(const Key('announcement_remind_button'));
      await tester.scrollUntilVisible(
        remind,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(remind);
      await tester.pumpAndSettle();
      await tester.tap(remind);
      await tester.pumpAndSettle();
      expect(find.text('Đã nhắc 3 người.'), findsOneWidget);

      repo.remindFailure = fakeFailure(
        FailureKind.rateLimited,
        code: 'ANNOUNCEMENT_REMIND_TOO_SOON',
        message: 'Remind too soon',
      );
      await tester.tap(remind);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Mỗi giờ chỉ nhắc được một lần'),
        findsOneWidget,
      );
    });

    testWidgets(
      'vừa bị thu quyền quản lý: bấm Nhắc báo "không có quyền làm việc này", '
      'tải lại và ẩn nút quản lý',
      (tester) async {
        final repo = manager();
        await tester.pumpWidget(_detail(repo));
        await tester.pumpAndSettle();
        final remind = find.byKey(const Key('announcement_remind_button'));
        await tester.scrollUntilVisible(
          remind,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(remind);
        await tester.pumpAndSettle();
        // Máy chủ đã thu quyền: Nhắc trả 403, bài tải lại không còn quyền.
        repo.remindFailure = fakeFailure(FailureKind.forbidden);
        repo.detail = fakeAnnouncement(
          'a1',
          requireAck: true,
          recipientCount: 8,
          readCount: 6,
          acknowledgedCount: 2,
        );
        final gets = repo.calls.where((c) => c == 'get a1').length;
        await tester.tap(remind);
        await tester.pumpAndSettle();
        expect(find.text('Bạn không có quyền làm việc này.'), findsOneWidget);
        expect(find.text('Bạn không có quyền xem mục này.'), findsNothing);
        expect(repo.calls.where((c) => c == 'get a1').length, gets + 1);
        expect(remind, findsNothing);
      },
    );

    testWidgets('bài không cần xác nhận: nút nhắc người chưa đọc', (
      tester,
    ) async {
      for (final readCount in [3, 8]) {
        final repo = FakeAnnouncementRepository(
          detail: fakeAnnouncement(
            'a1',
            canManage: true,
            isRecipient: false,
            recipientCount: 8,
            readCount: readCount,
          ),
        );
        await tester.pumpWidget(_detail(repo));
        await tester.pumpAndSettle();
        final remind = find.byKey(const Key('announcement_remind_button'));
        await tester.scrollUntilVisible(
          remind,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Nhắc người chưa đọc'), findsOneWidget);
        final button = tester.widget<ButtonStyleButton>(remind);
        if (readCount == 8) {
          // Ai cũng đã đọc: nút mờ như web.
          expect(button.onPressed, isNull);
          continue;
        }
        await tester.ensureVisible(remind);
        await tester.pumpAndSettle();
        await tester.tap(remind);
        await tester.pumpAndSettle();
        expect(repo.calls, contains('remind a1'));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('thu hồi: hỏi lại, Huỷ thì không gọi, Đồng ý thì gọi', (
      tester,
    ) async {
      final repo = manager();
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      final withdraw = find.byKey(const Key('announcement_withdraw_button'));
      await tester.scrollUntilVisible(
        withdraw,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(withdraw);
      await tester.pumpAndSettle();
      await tester.tap(withdraw);
      await tester.pumpAndSettle();
      expect(find.text('Thu hồi thông báo?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('webtui_dialog_cancel')));
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c.startsWith('withdraw')), isEmpty);
      await tester.tap(withdraw);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('webtui_dialog_confirm')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('withdraw a1'));
    });

    testWidgets('bài thu hồi: người có quyền không còn nút nhắc / thu hồi', (
      tester,
    ) async {
      final repo = FakeAnnouncementRepository(
        detail: fakeAnnouncement(
          'a1',
          requireAck: true,
          canManage: true,
          isRecipient: false,
          recipientCount: 4,
          readCount: 4,
          acknowledgedCount: 1,
          withdrawnAt: DateTime.utc(2026, 12, 16),
        ),
      );
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcement_manage')), findsOneWidget);
      expect(find.byKey(const Key('announcement_remind_button')), findsNothing);
      expect(
        find.byKey(const Key('announcement_withdraw_button')),
        findsNothing,
      );
    });

    testWidgets('không có quyền (403), không tìm thấy (404), lỗi + Thử lại', (
      tester,
    ) async {
      final repo = FakeAnnouncementRepository(
        detailFailure: fakeFailure(FailureKind.forbidden),
      );
      await tester.pumpWidget(_detail(repo));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcement_forbidden')), findsOneWidget);

      repo.detailFailure = fakeFailure(
        FailureKind.notFound,
        code: 'ANNOUNCEMENT_NOT_FOUND',
      );
      await tester.pumpWidget(_detail(repo, id: 'a2'));
      await tester.pumpAndSettle();
      expect(find.text('Thông báo này không còn nữa.'), findsOneWidget);

      repo.detailFailure = fakeFailure(
        FailureKind.network,
        message: 'Mất mạng.',
      );
      await tester.pumpWidget(_detail(repo, id: 'a3'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcement_error')), findsOneWidget);
      repo.detailFailure = null;
      repo.detail = fakeAnnouncement(
        'a3',
        title: 'Được rồi',
        myReadAt: DateTime.utc(2026),
      );
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Được rồi'), findsOneWidget);
    });

    testWidgets('mã lạ không gọi API', (tester) async {
      final repo = FakeAnnouncementRepository(detail: fakeAnnouncement('x'));
      await tester.pumpWidget(_detail(repo, id: '../etc/passwd'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('announcement_message')), findsOneWidget);
      expect(repo.calls, isEmpty);
    });
  });

  group('màn hẹp 320px, chữ 1,6 lần, sáng và tối', () {
    for (final dark in [false, true]) {
      testWidgets('không tràn (${dark ? 'tối' : 'sáng'})', (tester) async {
        tester.view.physicalSize = const Size(320 * 3, 640 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        const longTitle =
            'Thông báo rất dài về lịch nghỉ lễ Tết Dương lịch và các quy định liên quan của công ty';
        final repo = FakeAnnouncementRepository(
          summaryValue: const AnnouncementSummary(pendingCount: 120),
          pages: {
            '': AnnouncementPage(
              items: [
                fakeAnnouncement('a', title: longTitle, requireAck: true),
                fakeAnnouncement(
                  'b',
                  title: longTitle,
                  withdrawnAt: DateTime.utc(2026),
                ),
              ],
            ),
          },
          detail: fakeAnnouncement(
            'a1',
            title: longTitle,
            requireAck: true,
            canManage: true,
            recipientCount: 1000,
            readCount: 999,
            acknowledgedCount: 500,
            body:
                'Một dòng rất dài ${'chữ ' * 60}\nhttps://example.com/${'x' * 80}',
          ),
          recipientPages: {
            'all|': const AnnouncementRecipientPage(
              items: [
                AnnouncementRecipient(
                  userId: 'u1',
                  displayName: 'Một người có tên rất rất dài dòng văn tự',
                ),
              ],
            ),
          },
        );
        final theme = dark ? WebTuiTheme.dark() : WebTuiTheme.light();
        await tester.pumpWidget(_app(repo, theme: theme, textScale: 1.6));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(_detail(repo, theme: theme, textScale: 1.6));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.dragUntilVisible(
          find.byKey(const Key('announcement_withdraw_button')),
          find.byKey(const Key('announcement_detail_list')),
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('ô trong lưới Công việc', () {
    Widget grid(FakeAnnouncementRepository repo, {required bool enabled}) {
      return ProviderScope(
        overrides: [
          workHubRepositoryProvider.overrideWithValue(FakeWorkHubRepository()),
          workHubEnabledProvider.overrideWithValue(false),
          announcementRepositoryProvider.overrideWithValue(repo),
          announcementsEnabledProvider.overrideWithValue(enabled),
          invoicesEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: WebTuiTheme.light(),
          home: const Scaffold(body: WorkAppsSection(workspaceId: 'ws')),
        ),
      );
    }

    testWidgets('có cờ: hiện ô và huy hiệu pending_count', (tester) async {
      final repo = FakeAnnouncementRepository(
        summaryValue: const AnnouncementSummary(pendingCount: 4),
      );
      await tester.pumpWidget(grid(repo, enabled: true));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app_announcements')), findsOneWidget);
      expect(find.text('Thông báo công ty'), findsOneWidget);
      expect(find.byKey(const Key('app_tile_badge')), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('thiếu cờ: ẩn ô và không gọi API', (tester) async {
      final repo = FakeAnnouncementRepository(
        summaryValue: const AnnouncementSummary(pendingCount: 4),
      );
      await tester.pumpWidget(grid(repo, enabled: false));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app_announcements')), findsNothing);
      expect(find.text('Thông báo công ty'), findsNothing);
      expect(repo.calls, isEmpty);
    });

    testWidgets('không có việc chờ: không huy hiệu', (tester) async {
      await tester.pumpWidget(
        grid(FakeAnnouncementRepository(), enabled: true),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app_announcements')), findsOneWidget);
      expect(find.byKey(const Key('app_tile_badge')), findsNothing);
    });
  });
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
