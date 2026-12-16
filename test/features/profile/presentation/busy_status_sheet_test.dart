import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/features/profile/data/datasources/user_status_remote_data_source.dart';
import 'package:webtui_chat/features/profile/domain/entities/user_busy_state.dart';
import 'package:webtui_chat/features/profile/presentation/widgets/busy_status_sheet.dart';

import '../data/user_status_remote_data_source_test.dart' show RecordingApi;

void main() {
  final fixedNow = DateTime(2026, 12, 16, 10, 0);

  Future<RecordingApi> open(
    WidgetTester tester, {
    Map<String, Object?>? initial,
  }) async {
    final api = RecordingApi();
    if (initial != null) api.response = {'data': initial};
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userStatusRemoteDataSourceProvider.overrideWithValue(
            UserStatusRemoteDataSource(api),
          ),
        ],
        child: MaterialApp(
          theme: WebTuiTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showBusyStatusSheet(context, now: () => fixedNow),
                child: const Text('mở'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('mở'));
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('mỗi lựa chọn gửi đúng expires_at và ghi chú', (tester) async {
    final expected = <String, Object?>{
      'busy_option_thirtyMinutes': DateTime(2026, 12, 16, 10, 30).toUtc(),
      'busy_option_oneHour': DateTime(2026, 12, 16, 11, 0).toUtc(),
      'busy_option_endOfDay': DateTime(2026, 12, 16, 23, 59, 59).toUtc(),
      'busy_option_untilTurnedOff': null,
    };
    for (final entry in expected.entries) {
      final api = await open(tester, initial: {'busy': false, 'note': ''});
      await tester.ensureVisible(find.byKey(ValueKey(entry.key)));
      await tester.tap(find.byKey(ValueKey(entry.key)));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('busy_note_field')), 'Họp');
      await tester.ensureVisible(find.byKey(const Key('busy_confirm')));
      await tester.tap(find.byKey(const Key('busy_confirm')));
      await tester.pumpAndSettle();
      final body = api.lastData! as Map;
      expect(body['status'], 'busy', reason: entry.key);
      expect(body['note'], 'Họp');
      final want = entry.value as DateTime?;
      expect(body['expires_at'], want?.toIso8601String(), reason: entry.key);
      expect(body.containsKey('expires_at'), want != null);
    }
  });

  testWidgets('đang bận: có nút Tắt, bấm thì gọi DELETE', (tester) async {
    final api = await open(
      tester,
      initial: {
        'busy': true,
        'note': 'Họp',
        'expires_at': '2099-01-01T00:00:00Z',
      },
    );
    expect(find.byKey(const Key('busy_turn_off')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('busy_turn_off')));
    api.response = {
      'data': {'busy': false, 'note': ''},
    };
    await tester.tap(find.byKey(const Key('busy_turn_off')));
    await tester.pumpAndSettle();
    expect(api.calls.last, 'DELETE /api/v1/users/me/status');
  });

  testWidgets('không bận thì không có nút Tắt; ô ghi chú giới hạn 80', (
    tester,
  ) async {
    await open(tester, initial: {'busy': false, 'note': ''});
    expect(find.byKey(const Key('busy_turn_off')), findsNothing);
    await tester.enterText(find.byKey(const Key('busy_note_field')), 'a' * 120);
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text.length, 80);
  });

  testWidgets(
    'ghi chú đếm theo ký tự Unicode như máy chủ (emoji ghép, chữ tổ hợp)',
    (tester) async {
      await open(tester, initial: {'busy': false, 'note': ''});
      final field = find.byKey(const Key('busy_note_field'));
      String text() =>
          tester.widget<TextField>(find.byType(TextField)).controller!.text;
      // 👍🏽 = 2 ký tự, 👨‍👩‍👧 = 5 ký tự, ế tổ hợp = 3 ký tự.
      for (final sample in ['👍🏽', '👨‍👩‍👧', 'e\u0302\u0301']) {
        await tester.enterText(field, sample * 40);
        await tester.pump();
        expect(text().runes.length, lessThanOrEqualTo(80), reason: sample);
        expect(busyNoteLength(text()), text().runes.length);
        expect(
          tester.widget<Text>(find.byKey(const Key('busy_note_counter'))).data,
          '${text().runes.length}/80',
        );
      }
      // 40 cụm 👍🏽 = 80 ký tự: vừa đủ, Flutter (đếm cụm) sẽ cho gõ thêm nhưng ta chặn.
      await tester.enterText(field, '👍🏽' * 40);
      await tester.pump();
      expect(text().runes.length, 80);
      expect(
        tester.widget<Text>(find.byKey(const Key('busy_note_counter'))).data,
        '80/80',
      );
      await tester.enterText(field, '${'👍🏽' * 40}x');
      await tester.pump();
      expect(text().runes.length, 80);
    },
  );

  test('clampBusyNote và setBusy cắt đúng 80 ký tự Unicode', () {
    final long = 'e\u0302\u0301' * 50;
    expect(clampBusyNote(long).runes.length, 80);
    expect(clampBusyNote('abc'), 'abc');
  });
}
