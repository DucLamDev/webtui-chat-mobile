import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/features/call_history/application/use_cases/load_call_history_use_case.dart';
import 'package:webtui_chat/features/call_history/data/datasources/call_history_remote_data_source.dart';
import 'package:webtui_chat/features/call_history/data/repositories/call_history_repository_impl.dart';
import 'package:webtui_chat/features/call_history/domain/entities/call_history_item.dart';
import 'package:webtui_chat/features/call_history/domain/repositories/call_history_repository.dart';
import 'package:webtui_chat/features/call_history/presentation/controllers/call_history_controller.dart';
import 'package:webtui_chat/features/call_history/presentation/models/call_history_display.dart';
import 'package:webtui_chat/features/call_history/presentation/models/call_history_navigation.dart';
import 'package:webtui_chat/features/call_history/presentation/widgets/call_history_sliver.dart';
import 'package:webtui_chat/features/call_history/presentation/widgets/call_history_tile.dart';

import '../../support/scripted_api_transport.dart';

CallHistoryItem _item(
  String id, {
  CallHistoryResult result = CallHistoryResult.answered,
  CallHistoryDirection direction = CallHistoryDirection.outgoing,
  String title = 'Lan',
  int seconds = 0,
  DateTime? at,
}) => CallHistoryItem(
  id: id,
  kind: CallHistoryKind.direct,
  mode: CallHistoryMode.audio,
  direction: direction,
  result: result,
  channelId: 'ch-$id',
  title: title,
  createdAt: at,
  durationSeconds: seconds,
  peer: const CallHistoryPeer(userId: 'u1', displayName: 'Lan'),
);

/// Kho giả: mỗi lời gọi chờ một [Completer] để test điều khiển thứ tự về.
final class _FakeRepo implements CallHistoryRepository {
  final requests = <({CallHistoryFilter filter, String? cursor})>[];
  final pending = <Completer<Result<CallHistoryPage>>>[];

  @override
  Future<Result<CallHistoryPage>> load({
    required String workspaceId,
    required CallHistoryFilter filter,
    String? cursor,
    int limit = callHistoryPageSize,
  }) {
    requests.add((filter: filter, cursor: cursor));
    final completer = Completer<Result<CallHistoryPage>>();
    pending.add(completer);
    return completer.future;
  }
}

Result<CallHistoryPage> _page(List<CallHistoryItem> items, {String? next}) =>
    Success(CallHistoryPage(calls: items, nextCursor: next));

void main() {
  group('đọc JSON', () {
    test('thiếu trường / sai kiểu dùng giá trị an toàn, thiếu id thì bỏ', () {
      final page = CallHistoryPage.fromJson({
        'calls': [
          {'id': 'a'},
          {'kind': 'group'},
          'rác',
          {
            'id': 'b',
            'kind': 'group',
            'mode': 'video',
            'direction': 'incoming',
            'result': 'giá_trị_mới',
            'channel_id': 'c1',
            'title': '  Nhóm  ',
            'created_at': 'không phải ngày',
            'duration_seconds': -5,
            'peer': {'user_id': 'u9', 'username': 'lan.nt'},
          },
        ],
        'next_cursor': '',
      });
      expect(page.calls.map((e) => e.id), ['a', 'b']);
      expect(page.nextCursor, isNull);
      final a = page.calls.first;
      expect(a.kind, CallHistoryKind.direct);
      expect(a.result, CallHistoryResult.unknown);
      expect(a.createdAt, isNull);
      expect(a.canCallBack, isFalse);
      final b = page.calls.last;
      expect(b.title, 'Nhóm');
      expect(b.isVideo, isTrue);
      expect(b.durationSeconds, 0);
      expect(b.peer?.displayName, 'lan.nt');
      expect(b.canCallBack, isFalse, reason: 'gọi nhóm không gọi lại 1-1');
    });

    test('đủ trường: tiêu đề lấy từ người kia khi thiếu, nhận gọi nhỡ đến', () {
      final item = CallHistoryItem.fromJson({
        'id': 'x',
        'kind': 'direct',
        'mode': 'audio',
        'direction': 'incoming',
        'result': 'missed',
        'channel_id': 'c',
        'created_at': '2026-12-10T08:00:00Z',
        'peer': {'user_id': 'u', 'display_name': 'Mai', 'avatar_url': '/a.png'},
      })!;
      expect(item.title, 'Mai');
      expect(item.avatarUrl, '/a.png');
      expect(item.isMissedIncoming, isTrue);
      expect(item.canCallBack, isTrue);
      expect(item.createdAt, DateTime.utc(2026, 12, 10, 8));
    });

    test('người kia đã xoá tài khoản (peer.deleted): không gọi lại được', () {
      Map<String, Object?> json({Object? deleted}) => {
        'id': 'x',
        'kind': 'direct',
        'channel_id': 'c',
        'title': 'Tài khoản đã xoá',
        'peer': {'user_id': 'u', 'display_name': 'Mai', 'deleted': ?deleted},
      };
      final gone = CallHistoryItem.fromJson(json(deleted: true))!;
      expect(gone.peer?.deleted, isTrue);
      expect(gone.canCallBack, isFalse);
      // Máy chủ cũ không có trường (hoặc false): vẫn gọi lại được, kể cả khi
      // tên trùng chữ "Tài khoản đã xoá".
      expect(CallHistoryItem.fromJson(json())!.canCallBack, isTrue);
      expect(
        CallHistoryItem.fromJson(json(deleted: false))!.canCallBack,
        isTrue,
      );
    });

    test('gọi nhóm không ảnh nhóm: không lấy ảnh người bắt đầu gọi', () {
      final group = CallHistoryItem.fromJson({
        'id': 'g',
        'kind': 'group',
        'direction': 'incoming',
        'channel_id': 'c-g',
        'title': 'Nhóm dự án',
        'peer': {'user_id': 'u', 'display_name': 'Mai', 'avatar_url': '/m.png'},
      })!;
      expect(group.avatarUrl, isNull);
      final opened = conversationForCall(item: group, workspaceId: 'ws');
      expect(
        opened.avatarUrl,
        isNull,
        reason: 'đầu phòng dùng ảnh mặc định nhóm',
      );
      // Nhóm có ảnh thì vẫn dùng ảnh nhóm.
      final withAvatar = CallHistoryItem.fromJson({
        'id': 'g2',
        'kind': 'group',
        'channel_id': 'c-g',
        'title': 'Nhóm dự án',
        'avatar_url': '/g.png',
        'peer': {'user_id': 'u', 'avatar_url': '/m.png'},
      })!;
      expect(withAvatar.avatarUrl, '/g.png');
    });

    test('nguồn dữ liệu gửi bộ lọc, giới hạn và con trỏ', () async {
      final transport = ScriptedApiTransport(
        (_) async => {
          'data': {
            'calls': [
              {'id': 'a'},
            ],
            'next_cursor': 'tiep',
          },
        },
      );
      final repo = CallHistoryRepositoryImpl(
        CallHistoryRemoteDataSource(transport),
      );
      final result = await repo.load(
        workspaceId: 'ws 1',
        filter: CallHistoryFilter.missed,
        cursor: 'c0',
      );
      expect((result as Success<CallHistoryPage>).value.nextCursor, 'tiep');
      final call = transport.calls.single;
      expect(call.path, contains('/workspaces/ws%201/calls/history'));
      expect(call.query, {'filter': 'missed', 'limit': 30, 'cursor': 'c0'});
    });

    test('lỗi máy chủ thành Failure, không ném', () async {
      final transport = ScriptedApiTransport(
        (_) async => throw scriptedHttpError(
          500,
          code: 'INTERNAL',
          message: 'Máy chủ đang bận.',
        ),
      );
      final repo = CallHistoryRepositoryImpl(
        CallHistoryRemoteDataSource(transport),
      );
      final result = await repo.load(
        workspaceId: 'ws',
        filter: CallHistoryFilter.all,
      );
      expect(result, isA<FailureResult<CallHistoryPage>>());
    });
  });

  group('nhãn hiển thị', () {
    test('câu kết quả theo chiều gọi', () {
      expect(
        callResultLabel(
          _item(
            'a',
            result: CallHistoryResult.missed,
            direction: CallHistoryDirection.incoming,
          ),
        ),
        'Gọi nhỡ',
      );
      expect(
        callResultLabel(_item('a', result: CallHistoryResult.missed)),
        'Không trả lời',
      );
      expect(
        callResultLabel(
          _item(
            'a',
            result: CallHistoryResult.declined,
            direction: CallHistoryDirection.incoming,
          ),
        ),
        'Bạn đã từ chối',
      );
      expect(
        callResultLabel(_item('a', result: CallHistoryResult.failed)),
        'Không kết nối được',
      );
      expect(
        callResultLabel(_item('a', result: CallHistoryResult.unknown)),
        'Cuộc gọi thoại',
      );
      expect(
        callResultLabel(_item('a', seconds: 0)),
        'Đã kết nối',
        reason: 'nghe máy nhưng chưa có thời lượng',
      );
    });

    test('giờ: hôm nay, hôm qua, cùng năm, khác năm, không có', () {
      final now = DateTime(2026, 12, 16, 15, 0);
      expect(callTimeLabel(DateTime(2026, 12, 16, 9, 5), now), 'Hôm nay 09:05');
      expect(
        callTimeLabel(DateTime(2026, 12, 15, 23, 59), now),
        'Hôm qua 23:59',
      );
      expect(callTimeLabel(DateTime(2026, 3, 2, 7, 0), now), '02/03 07:00');
      expect(
        callTimeLabel(DateTime(2025, 12, 31, 7, 0), now),
        '31/12/2025 07:00',
      );
      expect(callTimeLabel(null, now), '');
    });
  });

  group('bộ điều khiển', () {
    late _FakeRepo repo;
    late CallHistoryController controller;
    var clock = DateTime(2026, 12, 16, 10);

    setUp(() {
      repo = _FakeRepo();
      clock = DateTime(2026, 12, 16, 10);
      controller = CallHistoryController(
        workspaceId: 'ws',
        loadUseCase: LoadCallHistoryUseCase(repo),
        now: () => clock,
      );
    });
    tearDown(() => controller.dispose());

    test('trang đầu, phân trang, bỏ dòng trùng, hết trang', () async {
      final first = controller.onShown();
      expect(controller.state.isLoading, isTrue);
      repo.pending[0].complete(_page([_item('1'), _item('2')], next: 'p2'));
      await first;
      expect(controller.state.hasLoaded, isTrue);
      expect(controller.state.hasMore, isTrue);

      final more = controller.loadMore();
      expect(controller.state.isLoadingMore, isTrue);
      expect(repo.requests.last.cursor, 'p2');
      repo.pending[1].complete(_page([_item('2'), _item('3')]));
      await more;
      expect(controller.state.items.map((e) => e.id), ['1', '2', '3']);
      expect(controller.state.hasMore, isFalse);
      await controller.loadMore();
      expect(repo.requests, hasLength(2), reason: 'hết trang không hỏi nữa');
    });

    test('lỗi trang sau giữ danh sách, thử lại được', () async {
      final first = controller.onShown();
      repo.pending[0].complete(_page([_item('1')], next: 'p2'));
      await first;

      final more = controller.loadMore();
      repo.pending[1].complete(
        const FailureResult(
          Failure(kind: FailureKind.network, message: 'Mất mạng'),
        ),
      );
      await more;
      expect(controller.state.items, hasLength(1));
      expect(controller.state.moreErrorMessage, 'Mất mạng');
      expect(controller.state.errorMessage, isNull);

      final retry = controller.loadMore();
      expect(controller.state.moreErrorMessage, isNull);
      repo.pending[2].complete(_page([_item('2')]));
      await retry;
      expect(controller.state.items, hasLength(2));
    });

    test('lỗi trang đầu rồi thử lại thành công', () async {
      final first = controller.onShown();
      repo.pending[0].complete(
        const FailureResult(Failure(kind: FailureKind.network, message: 'Lỗi')),
      );
      await first;
      expect(controller.state.errorMessage, 'Lỗi');
      expect(controller.state.hasLoaded, isFalse);
      final retry = controller.retry();
      expect(controller.state.errorMessage, isNull);
      repo.pending[1].complete(_page([_item('1')]));
      await retry;
      expect(controller.state.items, hasLength(1));
    });

    test('đổi bộ lọc khi trang cũ chưa về: kết quả cũ không đè', () async {
      final old = controller.onShown();
      final changed = controller.setFilter(CallHistoryFilter.missed);
      expect(repo.requests.last.filter, CallHistoryFilter.missed);
      repo.pending[1].complete(_page([_item('nho')]));
      await changed;
      repo.pending[0].complete(_page([_item('cu1'), _item('cu2')], next: 'x'));
      await old;
      expect(controller.state.filter, CallHistoryFilter.missed);
      expect(controller.state.items.map((e) => e.id), ['nho']);
      expect(controller.state.hasMore, isFalse);
    });

    test('trang sau của bộ lọc cũ về muộn không lẫn vào bộ lọc mới', () async {
      final first = controller.onShown();
      repo.pending[0].complete(_page([_item('1')], next: 'p2'));
      await first;
      final more = controller.loadMore();
      final changed = controller.setFilter(CallHistoryFilter.missed);
      repo.pending[2].complete(_page([_item('nho')]));
      await changed;
      repo.pending[1].complete(_page([_item('cu')]));
      await more;
      expect(controller.state.items.map((e) => e.id), ['nho']);
    });

    test(
      'mở lại tab: còn mới thì không hỏi, quá 20 giây hoặc có cuộc gọi mới thì làm mới ngầm',
      () async {
        final first = controller.onShown();
        repo.pending[0].complete(_page([_item('1')]));
        await first;

        await controller.onShown();
        expect(repo.requests, hasLength(1));

        clock = clock.add(const Duration(seconds: 25));
        final again = controller.onShown();
        expect(controller.state.isLoading, isFalse, reason: 'giữ danh sách cũ');
        expect(controller.state.items, hasLength(1));
        repo.pending[1].complete(_page([_item('2'), _item('1')]));
        await again;
        expect(controller.state.items.map((e) => e.id), ['2', '1']);

        controller.invalidate();
        expect(repo.requests, hasLength(3));
        repo.pending[2].complete(_page([_item('3')]));
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.items.single.id, '3');
      },
    );
  });

  group('giao diện', () {
    Future<void> pumpTile(
      WidgetTester tester,
      CallHistoryItem item, {
      Size size = const Size(320, 640),
      double scale = 1.6,
      ThemeData? theme,
      VoidCallback? onCallBack,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme ?? WebTuiTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
            ),
            child: Scaffold(
              body: CallHistoryTile(
                item: item,
                now: DateTime(2026, 12, 16, 15),
                onOpen: () {},
                onCallBack: onCallBack,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('tên và câu kết quả dài ở 320 px, chữ 1,6 lần không tràn', (
      tester,
    ) async {
      final item = _item(
        'a',
        title: 'Một cái tên rất dài của người nhận cuộc gọi ${'x' * 40}',
        result: CallHistoryResult.failed,
        at: DateTime(2025, 1, 2, 3, 4),
      );
      await pumpTile(tester, item, onCallBack: () {});
      expect(tester.takeException(), isNull);
    });

    testWidgets('nền tối, cuộc gọi nhỡ đến, không nút gọi lại', (tester) async {
      await pumpTile(
        tester,
        _item(
          'a',
          result: CallHistoryResult.missed,
          direction: CallHistoryDirection.incoming,
        ),
        theme: WebTuiTheme.dark(),
        scale: 1,
        size: const Size(390, 640),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Gọi nhỡ'), findsOneWidget);
    });

    Future<_FakeRepo> pumpSliver(
      WidgetTester tester, {
      String query = '',
    }) async {
      final repo = _FakeRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            // Bỏ qua phần theo dõi tài khoản / cuộc gọi của provider thật:
            // test chỉ cần bộ điều khiển chạy trên kho giả.
            callHistoryControllerProvider.overrideWith(
              (ref, workspaceId) => CallHistoryController(
                workspaceId: workspaceId,
                loadUseCase: LoadCallHistoryUseCase(repo),
              ),
            ),
          ],
          child: MaterialApp(
            theme: WebTuiTheme.light(),
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  CallHistorySliver(
                    workspaceId: 'ws',
                    query: query,
                    onOpenChat: (_) {},
                    onCallBack: (_, _) {},
                    now: () => DateTime(2026, 12, 16, 15),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return repo;
    }

    testWidgets('đang tải, rỗng, lỗi + Thử lại', (tester) async {
      final repo = await pumpSliver(tester);
      expect(find.text('Đang tải cuộc gọi...'), findsOneWidget);

      repo.pending[0].complete(_page(const []));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Chưa có cuộc gọi nào'), findsOneWidget);

      await tester.tap(find.text('Gọi nhỡ'));
      await tester.pump(const Duration(milliseconds: 50));
      repo.pending[1].complete(
        const FailureResult(
          Failure(kind: FailureKind.network, message: 'Mất mạng'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Không tải được cuộc gọi'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);

      await tester.tap(find.text('Thử lại'));
      await tester.pump(const Duration(milliseconds: 50));
      repo.pending[2].complete(_page(const []));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Không có cuộc gọi nhỡ'), findsOneWidget);
    });

    testWidgets('có dữ liệu: hiện dòng cuộc gọi', (tester) async {
      final repo = await pumpSliver(tester);
      repo.pending[0].complete(
        _page([_item('1', title: 'Lan', at: DateTime(2026, 12, 16, 9, 5))]),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Lan'), findsOneWidget);
      expect(find.byType(CallHistoryTile), findsOneWidget);
    });
    testWidgets('đang tìm: không tự tải trang sau, chỉ khi bấm "Tải thêm"', (
      tester,
    ) async {
      final repo = await pumpSliver(tester, query: 'lan');
      repo.pending[0].complete(
        _page([
          _item('1', title: 'Lan'),
          _item('2', title: 'Mai'),
          _item('3', title: 'Hùng'),
        ], next: 'c2'),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(CallHistoryTile), findsOneWidget);
      expect(repo.requests, hasLength(1), reason: 'không tự kéo trang sau');

      await tester.tap(find.byKey(const ValueKey('call-history-load-more')));
      await tester.pump();
      expect(repo.requests, hasLength(2));
      expect(repo.requests.last.cursor, 'c2');
    });

    testWidgets('không tìm: danh sách ngắn hơn ngưỡng thì tự tải trang sau', (
      tester,
    ) async {
      final repo = await pumpSliver(tester);
      repo.pending[0].complete(_page([_item('1')], next: 'c2'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(repo.requests, hasLength(2));
      expect(repo.requests.last.cursor, 'c2');
      expect(
        find.byKey(const ValueKey('call-history-load-more')),
        findsNothing,
      );
    });
  });
}
