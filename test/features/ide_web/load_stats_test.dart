import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/design_system/tokens/webtui_colors.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_entry_log.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_load_stats.dart';
import 'package:webtui_chat/features/ide_web/presentation/widgets/ide_web_load_stats_sheet.dart';

import '../../support/system_font.dart';
import 'support/fakes.dart';

const _good =
    '{"n":40,"cached":10,"transfer":2048,"decoded":8192,"pageMs":1500}';

void main() {
  setUpAll(loadSystemRobotoForTests);

  group('parser', () {
    test('JSON hợp lệ', () {
      final r = parseIdeWebLoadReading(_good)!;
      expect(r.files, 40);
      expect(r.cached, 10);
      expect(r.network, 30);
      expect(r.transferBytes, 2048);
      expect(r.decodedBytes, 8192);
      expect(r.pageMs, 1500);
      expect(r.sizeKnown, isTrue);
    });

    test('chuỗi bọc nháy kiểu iOS / escape kiểu Android', () {
      expect(
        parseIdeWebLoadReading('"${_good.replaceAll('"', r'\"')}"'),
        isNotNull,
      );
      expect(
        parseIdeWebLoadReading('"\\"${_good.replaceAll('"', r'\\\"')}\\""'),
        isNotNull,
      );
    });

    test('null, rác, thiếu trường', () {
      expect(parseIdeWebLoadReading(null), isNull);
      expect(parseIdeWebLoadReading('null'), isNull);
      expect(parseIdeWebLoadReading('"null"'), isNull);
      expect(parseIdeWebLoadReading('không phải json'), isNull);
      expect(parseIdeWebLoadReading('{"n":1}'), isNull);
      expect(parseIdeWebLoadReading('[1,2]'), isNull);
    });

    test('số âm / không nguyên / quá giới hạn / cached > n', () {
      String json({
        Object n = 5,
        Object cached = 1,
        Object transfer = 10,
        Object decoded = 20,
        Object pageMs = 30,
      }) =>
          '{"n":$n,"cached":$cached,"transfer":$transfer,'
          '"decoded":$decoded,"pageMs":$pageMs}';
      expect(parseIdeWebLoadReading(json(n: -1)), isNull);
      expect(parseIdeWebLoadReading(json(transfer: -5)), isNull);
      expect(parseIdeWebLoadReading(json(pageMs: 1.5)), isNull);
      expect(parseIdeWebLoadReading(json(n: 10001)), isNull);
      expect(parseIdeWebLoadReading(json(decoded: (1 << 40) + 1)), isNull);
      expect(parseIdeWebLoadReading(json(pageMs: 600001)), isNull);
      expect(parseIdeWebLoadReading(json(n: '"5"')), isNull);
      expect(parseIdeWebLoadReading(json(n: 2, cached: 3)), isNull);
      expect(parseIdeWebLoadReading(json(n: 10000, pageMs: 600000)), isNotNull);
    });

    test('transfer và decoded đều 0 thì không biết dung lượng', () {
      final r = parseIdeWebLoadReading(
        '{"n":5,"cached":0,"transfer":0,"decoded":0,"pageMs":900}',
      )!;
      expect(r.sizeKnown, isFalse);
    });
  });

  group('notifier', () {
    test('none → measuring → ready / unavailable', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(ideWebLoadStatsProvider.notifier);
      expect(c.read(ideWebLoadStatsProvider), isA<IdeWebLoadNone>());
      n.begin();
      expect(c.read(ideWebLoadStatsProvider), isA<IdeWebLoadMeasuring>());
      n.finish(parseIdeWebLoadReading(_good), totalMs: 4200);
      final ready = c.read(ideWebLoadStatsProvider) as IdeWebLoadReady;
      expect(ready.stats.totalMs, 4200);

      n.begin();
      n.finish(null, totalMs: 100);
      final lost = c.read(ideWebLoadStatsProvider) as IdeWebLoadUnavailable;
      expect(lost.files, isNull);
      expect(lost.totalMs, 100);

      n.begin();
      n.finish(
        parseIdeWebLoadReading(
          '{"n":5,"cached":0,"transfer":0,"decoded":0,"pageMs":900}',
        ),
        totalMs: 2000,
      );
      final noSize = c.read(ideWebLoadStatsProvider) as IdeWebLoadUnavailable;
      expect((noSize.files, noSize.pageMs, noSize.totalMs), (5, 900, 2000));
    });

    test('abandon chỉ gỡ trạng thái đang đo', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(ideWebLoadStatsProvider.notifier);
      n.begin();
      n.abandon();
      expect(c.read(ideWebLoadStatsProvider), isA<IdeWebLoadNone>());
      n.finish(parseIdeWebLoadReading(_good), totalMs: 1);
      n.abandon();
      expect(c.read(ideWebLoadStatsProvider), isA<IdeWebLoadReady>());
    });
  });

  group('measureIdeWebLoad', () {
    test('đợi complete rồi đo một lần', () async {
      final view = FakeIdeWebView();
      var polls = 0;
      view.jsHandler = (js) {
        if (js == 'document.readyState') {
          return ++polls < 3 ? '"loading"' : '"complete"';
        }
        return _good;
      };
      final out = await measureIdeWebLoad(
        view,
        cancelled: () => false,
        settle: Duration.zero,
        poll: Duration.zero,
      );
      expect(out.reading, isNotNull);
      expect(polls, 3);
      expect(
        view.jsCalls.where((j) => j != 'document.readyState'),
        hasLength(1),
      );
    });

    test('lỗi JS hoặc bị huỷ thì không ném', () async {
      final view = FakeIdeWebView()..jsHandler = (_) => throw StateError('x');
      final out = await measureIdeWebLoad(
        view,
        cancelled: () => false,
        settle: Duration.zero,
        poll: Duration.zero,
      );
      expect(out.reading, isNull);
      final cancelled = await measureIdeWebLoad(
        FakeIdeWebView(),
        cancelled: () => true,
        settle: Duration.zero,
      );
      expect(cancelled.aborted, isTrue);
    });
  });

  group('định dạng', () {
    test('KB / MB, dấu phẩy khi tiếng Việt', () {
      expect(formatIdeWebBytes(2048), '2,0 KB');
      expect(formatIdeWebBytes(1572864), '1,5 MB');
      expect(formatIdeWebSeconds(1500), '1,5 giây');
    });
  });

  group('bảng số liệu', () {
    Future<ProviderContainer> show(
      WidgetTester tester, {
      bool dark = false,
      double textScale = 1,
    }) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      WebTuiColors.apply(dark ? Brightness.dark : Brightness.light);
      addTearDown(() => WebTuiColors.apply(Brightness.light));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: dark ? WebTuiTheme.dark() : WebTuiTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showIdeWebLoadStatsSheet(context),
                  child: const Text('mở bảng'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('mở bảng'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      return container;
    }

    testWidgets('chưa có số liệu', (tester) async {
      await show(tester);
      expect(find.text('Số liệu lần tải IDE'), findsOneWidget);
      expect(find.text('Chưa có số liệu, hãy mở IDE một lần'), findsOneWidget);
      expect(
        find.text('Chỉ lưu trên máy này tới khi tắt app hoặc đăng xuất.'),
        findsOneWidget,
      );
      expect(find.text('Đóng'), findsOneWidget);
    });

    testWidgets('đang đo rồi có số liệu khi provider đổi', (tester) async {
      final c = await show(tester);
      c.read(ideWebLoadStatsProvider.notifier).begin();
      await tester.pump();
      expect(find.text('Đang tải… số liệu hiện khi xong'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      c
          .read(ideWebLoadStatsProvider.notifier)
          .finish(parseIdeWebLoadReading(_good), totalMs: 4200);
      await tester.pump();
      expect(find.text('Đang tải… số liệu hiện khi xong'), findsNothing);
      expect(find.text('Tệp tải qua mạng'), findsOneWidget);
      expect(find.text('30'), findsOneWidget);
      expect(find.text('Tệp lấy từ bộ nhớ đệm'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      expect(find.text('2,0 KB'), findsOneWidget);
      expect(find.text('8,0 KB'), findsOneWidget);
      expect(find.text('1,5 giây'), findsOneWidget);
      expect(find.text('4,2 giây'), findsOneWidget);
    });

    testWidgets('không đo được dung lượng vẫn hiện số tệp / thời gian', (
      tester,
    ) async {
      final c = await show(tester);
      c
          .read(ideWebLoadStatsProvider.notifier)
          .finish(
            parseIdeWebLoadReading(
              '{"n":5,"cached":0,"transfer":0,"decoded":0,"pageMs":900}',
            ),
            totalMs: 2000,
          );
      await tester.pump();
      expect(find.text('Lần này không đo được dung lượng'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('0,9 giây'), findsOneWidget);
      expect(find.text('2,0 giây'), findsOneWidget);
    });

    testWidgets(
      'các lần vào gần đây: mỗi lần một dòng, chữ to tối không tràn',
      (tester) async {
        final container = await show(tester, dark: true, textScale: 1.6);
        expect(find.byKey(const Key('ide_web_entries_none')), findsOneWidget);
        final log = container.read(ideWebEntryLogProvider.notifier);
        final fresh = log.newId();
        log.add(
          fresh,
          IdeWebEntryKind.fresh,
          at: DateTime(2026, 12, 8, 9, 5, 7),
        );
        log.update(
          fresh,
          (r) => r.copyWith(
            launchMs: 48,
            viewMs: 120,
            shownMs: 2350,
            waitMs: 2400,
            network: 12,
            cached: 28,
          ),
        );
        log.add(log.newId(), IdeWebEntryKind.reused, waitMs: 0);
        await tester.pump();
        expect(find.byKey(const Key('ide_web_entries_none')), findsNothing);
        expect(find.byKey(Key('ide_web_entry_$fresh')), findsOneWidget);
        expect(find.textContaining('09:05:07'), findsOneWidget);
        expect(find.textContaining('12'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('chữ to, tối: không tràn; nút Đóng đóng bảng', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = await show(tester, dark: true, textScale: 2);
      c
          .read(ideWebLoadStatsProvider.notifier)
          .finish(parseIdeWebLoadReading(_good), totalMs: 4200);
      await tester.pump();
      expect(tester.takeException(), isNull);
      final close = tester.getRect(
        find.byKey(const Key('ide_web_stats_close')),
      );
      expect(close.height, greaterThanOrEqualTo(44));
      await tester.ensureVisible(find.byKey(const Key('ide_web_stats_close')));
      await tester.tap(find.byKey(const Key('ide_web_stats_close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Số liệu lần tải IDE'), findsNothing);
    });
  });
}
