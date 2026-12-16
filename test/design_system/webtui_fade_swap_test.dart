import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/design_system/components/webtui_components.dart';

void main() {
  late int composerTaps;

  Future<void> pump(
    WidgetTester tester, {
    required bool restricted,
    bool reduceMotion = false,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Scaffold(
            body: WebTuiFadeSwap<bool>(
              value: restricted,
              builder: (context, shown) => shown
                  ? const Text('thanh báo')
                  : TextButton(
                      onPressed: () => composerTaps++,
                      child: const Text('ô soạn'),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  double opacity(WidgetTester tester) => tester
      .widget<FadeTransition>(
        find.descendant(
          of: find.byType(WebTuiFadeSwap<bool>),
          matching: find.byType(FadeTransition),
        ),
      )
      .opacity
      .value;

  setUp(() => composerTaps = 0);

  testWidgets('mở màn lần đầu không chạy chuyển cảnh', (tester) async {
    await pump(tester, restricted: true);
    expect(find.text('thanh báo'), findsOneWidget);
    expect(opacity(tester), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('đổi: cái cũ mờ đi rồi cái mới hiện dần, không chồng nhau', (
    tester,
  ) async {
    await pump(tester, restricted: false);
    await pump(tester, restricted: true);

    await tester.pump(const Duration(milliseconds: 90));
    expect(find.text('ô soạn'), findsOneWidget);
    expect(find.text('thanh báo'), findsNothing);
    expect(opacity(tester), inExclusiveRange(0, 1));
    // Đang mờ đi thì bấm không ăn nữa.
    await tester.tap(find.text('ô soạn'), warnIfMissed: false);
    expect(composerTaps, 0);

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 90));
    expect(find.text('ô soạn'), findsNothing);
    expect(find.text('thanh báo'), findsOneWidget);
    expect(opacity(tester), inExclusiveRange(0, 1));

    await tester.pumpAndSettle();
    expect(find.text('thanh báo'), findsOneWidget);
    expect(opacity(tester), 1);

    // Chiều ngược lại cũng vậy.
    await pump(tester, restricted: false);
    await tester.pump(const Duration(milliseconds: 90));
    expect(find.text('thanh báo'), findsOneWidget);
    expect(opacity(tester), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ô soạn'));
    expect(composerTaps, 1);
  });

  testWidgets('đổi lại khi đang mờ dở: cái cũ hiện lại, không thay', (
    tester,
  ) async {
    await pump(tester, restricted: false);
    await pump(tester, restricted: true);
    await tester.pump(const Duration(milliseconds: 90));
    await pump(tester, restricted: false);
    final dim = opacity(tester);
    expect(dim, lessThan(1));
    await tester.pump(const Duration(milliseconds: 40));
    expect(opacity(tester), greaterThan(dim));
    expect(find.text('thanh báo'), findsNothing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ô soạn'));
    expect(composerTaps, 1);
    expect(opacity(tester), 1);
  });

  testWidgets('đổi đi đổi lại liên tiếp vẫn dừng ở giá trị cuối', (
    tester,
  ) async {
    await pump(tester, restricted: false);
    for (final restricted in [true, false, true, false, true]) {
      await pump(tester, restricted: restricted);
      await tester.pump(const Duration(milliseconds: 70));
    }
    await tester.pumpAndSettle();
    expect(find.text('thanh báo'), findsOneWidget);
    expect(opacity(tester), 1);
  });

  testWidgets('máy bật giảm chuyển động: đổi ngay', (tester) async {
    await pump(tester, restricted: false, reduceMotion: true);
    await pump(tester, restricted: true, reduceMotion: true);
    expect(find.text('thanh báo'), findsOneWidget);
    expect(find.text('ô soạn'), findsNothing);
    expect(opacity(tester), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
