import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/scheduled_items/domain/entities/scheduled_items.dart';
import 'package:webtui_chat/features/scheduled_items/domain/repositories/scheduled_items_repository.dart';
import 'package:webtui_chat/features/scheduled_items/presentation/controllers/scheduled_items_controller.dart';
import 'package:webtui_chat/features/scheduled_items/presentation/screens/scheduled_items_screen.dart';

const _offline = Failure(kind: FailureKind.network, message: 'Không có mạng.');
const _notFound = Failure(kind: FailureKind.notFound, message: 'Không có.');
const _longTitle =
    'Nhóm dự án chuyển đổi số toàn công ty giai đoạn hai kèm rất nhiều thành viên';

ScheduledMessageItem _msg(
  String id, {
  String status = 'pending',
  bool encrypted = false,
  String body = 'Chúc mừng sinh nhật',
}) => ScheduledMessageItem(
  id: id,
  channelId: 'c1',
  body: body,
  scheduledFor: DateTime.utc(2026, 12, 20, 8),
  status: status,
  encrypted: encrypted,
);

MessageReminderItem _rem(String id, {String status = 'pending'}) =>
    MessageReminderItem(
      id: id,
      channelId: 'c1',
      messageId: 'm-$id',
      remindAt: DateTime.utc(2026, 12, 21, 9),
      status: status,
      note: 'Gọi lại khách',
    );

final class _Repo implements ScheduledItemsRepository {
  Result<List<ScheduledMessageItem>> scheduled = const Success([]);
  Result<List<MessageReminderItem>> reminders = const Success([]);
  Failure? cancelFailure;
  Completer<void>? gate;
  Completer<void>? listGate;
  final cancelled = <String>[];
  final deleted = <String>[];
  int listCalls = 0;

  @override
  Future<Result<List<ScheduledMessageItem>>> listScheduled({
    required String workspaceId,
  }) async {
    listCalls++;
    final result = scheduled;
    await listGate?.future;
    return result;
  }

  @override
  Future<Result<List<MessageReminderItem>>> listReminders({
    required String workspaceId,
  }) async => reminders;

  @override
  Future<Result<void>> cancelScheduled({
    required String workspaceId,
    required String id,
  }) async {
    cancelled.add(id);
    await gate?.future;
    final fail = cancelFailure;
    return fail == null ? const Success(null) : FailureResult(fail);
  }

  @override
  Future<Result<void>> deleteReminder({
    required String workspaceId,
    required String id,
  }) async {
    deleted.add(id);
    await gate?.future;
    return const Success(null);
  }
}

ScheduledItemsController _controller(_Repo repo) =>
    ScheduledItemsController(repository: repo, workspaceId: 'ws');

void main() {
  group('controller', () {
    test('chỉ giữ tin đang chờ / gửi lỗi và lời nhắc đang chờ', () async {
      final repo = _Repo()
        ..scheduled = Success([
          _msg('a'),
          _msg('b', status: 'sent'),
          _msg('c', status: 'cancelled'),
          _msg('d', status: 'failed'),
        ])
        ..reminders = Success([_rem('r1'), _rem('r2', status: 'sent')]);
      final c = _controller(repo);
      addTearDown(c.dispose);
      await c.load();
      expect(c.state.scheduled.items.map((e) => e.id), ['a', 'd']);
      expect(c.state.reminders.items.map((e) => e.id), ['r1']);
      expect(c.state.scheduled.phase, ScheduledSectionPhase.loaded);
    });

    test('404 là máy chủ chưa hỗ trợ; lỗi mạng giữ danh sách cũ', () async {
      final repo = _Repo()
        ..scheduled = const FailureResult(_notFound)
        ..reminders = Success([_rem('r1')]);
      final c = _controller(repo);
      addTearDown(c.dispose);
      await c.load();
      expect(c.state.scheduled.phase, ScheduledSectionPhase.unsupported);

      repo
        ..scheduled = Success([_msg('a')])
        ..reminders = const FailureResult(_offline);
      await c.load();
      expect(c.state.scheduled.items, hasLength(1));
      expect(c.state.reminders.phase, ScheduledSectionPhase.error);
      expect(c.state.reminders.items.single.id, 'r1');
    });

    test('huỷ thành công thì bỏ khỏi danh sách', () async {
      final repo = _Repo()..scheduled = Success([_msg('a'), _msg('b')]);
      final c = _controller(repo);
      addTearDown(c.dispose);
      await c.load();
      expect(await c.cancelScheduled('a'), isNull);
      expect(repo.cancelled, ['a']);
      expect(c.state.scheduled.items.map((e) => e.id), ['b']);
      expect(c.state.busyIds, isEmpty);
    });

    test('bấm hai lần khi đang huỷ: chỉ gọi máy chủ một lần', () async {
      final repo = _Repo()
        ..scheduled = Success([_msg('a')])
        ..gate = Completer<void>();
      final c = _controller(repo);
      addTearDown(c.dispose);
      await c.load();
      final first = c.cancelScheduled('a');
      final second = c.cancelScheduled('a');
      expect(c.state.busyIds, {'a'});
      repo.gate!.complete();
      expect(await first, isNull);
      expect(await second, isNull);
      expect(repo.cancelled, ['a']);
    });

    test('huỷ lỗi: báo lỗi, giữ mục, tải lại danh sách', () async {
      final repo = _Repo()
        ..scheduled = Success([_msg('a')])
        ..cancelFailure = _offline;
      final c = _controller(repo);
      addTearDown(c.dispose);
      await c.load();
      final calls = repo.listCalls;
      final error = await c.cancelScheduled('a');
      expect(error, contains('Không có mạng'));
      expect(c.state.scheduled.items, hasLength(1));
      await Future<void>.delayed(Duration.zero);
      expect(repo.listCalls, greaterThan(calls));
      expect(c.state.busyIds, isEmpty);
    });

    test(
      'danh sách tải trước khi huỷ về muộn: mục đã huỷ không hiện lại',
      () async {
        final repo = _Repo()..scheduled = Success([_msg('a'), _msg('b')]);
        final c = _controller(repo);
        addTearDown(c.dispose);
        await c.load();

        repo.listGate = Completer<void>();
        final reload = c.load(silent: true);
        expect(await c.cancelScheduled('a'), isNull);
        repo.listGate!.complete();
        await reload;
        expect(c.state.scheduled.items.map((e) => e.id), ['b']);
      },
    );

    test('xoá lời nhắc', () async {
      final repo = _Repo()..reminders = Success([_rem('r1'), _rem('r2')]);
      final c = _controller(repo);
      addTearDown(c.dispose);
      await c.load();
      expect(await c.deleteReminder('r1'), isNull);
      expect(c.state.reminders.items.map((e) => e.id), ['r2']);
    });
  });

  group('màn hình', () {
    Future<void> pump(
      WidgetTester tester,
      _Repo repo, {
      Size size = const Size(390, 800),
      double textScale = 1,
      void Function(String, String, String?)? onOpen,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            scheduledItemsRepositoryProvider.overrideWithValue(repo),
            scheduledChannelTitlesProvider.overrideWith(
              (ref, workspaceId) => {'c1': _longTitle},
            ),
          ],
          child: MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(textScale),
              ),
              child: ScheduledItemsScreen(
                workspaceId: 'ws',
                onOpen: (channelId, title, {messageId}) =>
                    onOpen?.call(channelId, title, messageId),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('hai phần; tin mã hoá chỉ ghi "Tin mã hoá"', (tester) async {
      final repo = _Repo()
        ..scheduled = Success([
          _msg('a'),
          _msg('b', encrypted: true, body: 'bản mã không được lộ'),
        ])
        ..reminders = Success([_rem('r1')]);
      await pump(tester, repo);
      expect(find.text('Tin hẹn giờ'), findsOneWidget);
      expect(find.text('Lời nhắc'), findsOneWidget);
      expect(find.text('Chúc mừng sinh nhật'), findsOneWidget);
      expect(find.text('Tin mã hoá'), findsOneWidget);
      expect(find.textContaining('bản mã'), findsNothing);
      expect(find.text('Gọi lại khách'), findsOneWidget);
    });

    testWidgets('tin chờ / tin lỗi ghi "Hẹn lúc", lời nhắc ghi "Nhắc lúc"', (
      tester,
    ) async {
      final repo = _Repo()
        ..scheduled = Success([_msg('a'), _msg('d', status: 'failed')])
        ..reminders = Success([_rem('r1')]);
      await pump(tester, repo);
      for (final key in ['scheduled_a', 'scheduled_d']) {
        expect(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.textContaining('Hẹn lúc '),
          ),
          findsOneWidget,
          reason: key,
        );
      }
      expect(
        find.descendant(
          of: find.byKey(const Key('reminder_r1')),
          matching: find.textContaining('Nhắc lúc '),
        ),
        findsOneWidget,
      );
    });

    testWidgets('rỗng: nói cách tạo', (tester) async {
      await pump(tester, _Repo());
      expect(find.byKey(const Key('scheduled_empty')), findsOneWidget);
      expect(find.textContaining('Hẹn giờ gửi'), findsOneWidget);
      expect(find.byKey(const Key('reminder_empty')), findsOneWidget);
      expect(find.textContaining('Nhắc sau 1 giờ'), findsOneWidget);
    });

    testWidgets('lỗi: có Thử lại và tải lại được', (tester) async {
      final repo = _Repo()..scheduled = const FailureResult(_offline);
      await pump(tester, repo);
      expect(find.byKey(const Key('scheduled_error')), findsOneWidget);
      repo.scheduled = Success([_msg('a')]);
      await tester.tap(find.text('Thử lại').first);
      await tester.pumpAndSettle();
      expect(find.text('Chúc mừng sinh nhật'), findsOneWidget);
    });

    testWidgets('máy chủ cũ: báo chưa hỗ trợ', (tester) async {
      final repo = _Repo()
        ..scheduled = const FailureResult(_notFound)
        ..reminders = const FailureResult(_notFound);
      await pump(tester, repo);
      expect(find.byKey(const Key('scheduled_unsupported')), findsOneWidget);
      expect(find.byKey(const Key('reminder_unsupported')), findsOneWidget);
    });

    testWidgets('huỷ có hỏi lại: Giữ lại thì không gọi máy chủ', (
      tester,
    ) async {
      final repo = _Repo()..scheduled = Success([_msg('a')]);
      await pump(tester, repo);
      await tester.tap(find.byKey(const Key('scheduled_cancel_a')));
      await tester.pumpAndSettle();
      expect(find.text('Huỷ tin hẹn giờ?'), findsOneWidget);
      await tester.tap(find.text('Giữ lại'));
      await tester.pumpAndSettle();
      expect(repo.cancelled, isEmpty);
      expect(find.byKey(const Key('scheduled_a')), findsOneWidget);

      await tester.tap(find.byKey(const Key('scheduled_cancel_a')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Huỷ tin'));
      await tester.pumpAndSettle();
      expect(repo.cancelled, ['a']);
      expect(find.byKey(const Key('scheduled_a')), findsNothing);
      expect(find.text('Đã huỷ tin hẹn giờ.'), findsOneWidget);
    });

    testWidgets('xoá lời nhắc có hỏi lại', (tester) async {
      final repo = _Repo()..reminders = Success([_rem('r1')]);
      await pump(tester, repo);
      await tester.tap(find.byKey(const Key('reminder_delete_r1')));
      await tester.pumpAndSettle();
      expect(find.text('Xoá lời nhắc?'), findsOneWidget);
      await tester.tap(find.text('Xoá').last);
      await tester.pumpAndSettle();
      expect(repo.deleted, ['r1']);
      expect(find.byKey(const Key('reminder_r1')), findsNothing);
    });

    testWidgets('mở tin gốc: lời nhắc kèm mã tin, tin hẹn giờ mở phòng', (
      tester,
    ) async {
      final opened = <String>[];
      final repo = _Repo()
        ..scheduled = Success([_msg('a')])
        ..reminders = Success([_rem('r1')]);
      await pump(
        tester,
        repo,
        onOpen: (channelId, title, messageId) =>
            opened.add('$channelId|$messageId'),
      );
      await tester.tap(find.byKey(const Key('reminder_r1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('scheduled_a')));
      await tester.pump();
      expect(opened, ['c1|m-r1', 'c1|null']);
    });

    testWidgets('màn 320 px, chữ lớn, tên nhóm rất dài: không tràn', (
      tester,
    ) async {
      final repo = _Repo()
        ..scheduled = Success([_msg('a', body: _longTitle * 3)])
        ..reminders = Success([_rem('r1')]);
      await pump(tester, repo, size: const Size(320, 640), textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('scheduled_a')), findsOneWidget);
    });
  });
}
