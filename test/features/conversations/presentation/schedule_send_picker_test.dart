import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/conversations/presentation/widgets/schedule_send_picker.dart';

void main() {
  final now = DateTime(2026, 12, 16, 10);

  group('scheduleTimeError', () {
    test('quá khứ và quá gần bị từ chối', () {
      expect(
        scheduleTimeError(now.subtract(const Duration(hours: 1)), now),
        isNotNull,
      );
      expect(scheduleTimeError(now, now), isNotNull);
      expect(
        scheduleTimeError(now.add(const Duration(seconds: 30)), now),
        isNotNull,
      );
    });

    test('từ 1 phút tới 365 ngày (đúng giới hạn máy chủ) là hợp lệ', () {
      expect(
        scheduleTimeError(now.add(const Duration(minutes: 2)), now),
        isNull,
      );
      expect(
        scheduleTimeError(now.add(const Duration(days: 365)), now),
        isNull,
      );
      final tooFar = scheduleTimeError(
        now.add(const Duration(days: 365, minutes: 1)),
        now,
      );
      expect(tooFar, isNotNull);
      // Số trong câu báo khớp giới hạn thật.
      expect(tooFar, contains('365'));
    });
  });

  testWidgets('thanh báo đã hẹn giờ: có nút Xem và tự mất', (tester) async {
    var viewed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ScaffoldMessenger.of(
                context,
              ).showSnackBar(messageScheduledSnackBar(onView: () => viewed++)),
              child: const Text('hẹn'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('hẹn'));
    await tester.pumpAndSettle();
    expect(find.text('Đã lên lịch gửi tin nhắn.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Đã lên lịch gửi tin nhắn.'), findsNothing);

    await tester.tap(find.text('hẹn'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xem'));
    await tester.pumpAndSettle();
    expect(viewed, 1);
  });

  group('hộp chọn giờ gửi', () {
    DateTime? result;
    var done = false;

    Future<void> open(WidgetTester tester, {DateTime Function()? clock}) async {
      result = null;
      done = false;
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await pickScheduleSendTime(
                    context,
                    clock: clock ?? () => now,
                  );
                  done = true;
                },
                child: const Text('mở'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('mở'));
      await tester.pumpAndSettle();
    }

    testWidgets('các mốc nhanh trả giờ tuyệt đối', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('schedule_15m')));
      await tester.pumpAndSettle();
      expect(result, now.add(const Duration(minutes: 15)));

      await open(tester);
      await tester.tap(find.byKey(const Key('schedule_tomorrow')));
      await tester.pumpAndSettle();
      expect(result, DateTime(2026, 12, 17, 8));
    });

    testWidgets('có mục Chọn ngày giờ…, chọn xong trả đúng giờ', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Chọn ngày giờ…'), findsOneWidget);
      await tester.tap(find.byKey(const Key('schedule_custom')));
      await tester.pumpAndSettle();
      // Ngày mở sẵn là 1 giờ sau bây giờ; bấm OK ở cả hai hộp chọn.
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(result, DateTime(2026, 12, 16, 11));
    });

    testWidgets('đóng hộp: không hẹn, không báo lỗi', (tester) async {
      await open(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(done, isTrue);
      expect(result, isNull);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('chọn rồi chần chừ tới khi giờ đã qua: báo lỗi, không hẹn', (
      tester,
    ) async {
      var calls = 0;
      // Hai lần đầu (mở hộp, đặt giờ gợi ý) còn 10:00; lúc kiểm đã 12:00.
      DateTime clock() =>
          ++calls <= 2 ? now : now.add(const Duration(hours: 2));
      await open(tester, clock: clock);
      await tester.tap(find.byKey(const Key('schedule_custom')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(done, isTrue);
      expect(result, isNull);
      expect(find.textContaining('ít nhất 1 phút'), findsOneWidget);
    });
  });
}
