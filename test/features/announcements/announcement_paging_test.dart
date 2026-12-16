import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/announcements/presentation/controllers/announcement_providers.dart';

import 'announcement_fakes.dart';

typedef _Page = Result<({List<String> items, String? nextCursor})>;

/// Máy chủ giả: mỗi lời gọi chờ tới khi test trả lời, để dựng được cảnh hai
/// lượt tải chồng nhau.
final class _Server {
  final calls = <({String cursor, Completer<_Page> answer})>[];

  Future<_Page> fetch(String? cursor) {
    final answer = Completer<_Page>();
    calls.add((cursor: cursor ?? '', answer: answer));
    return answer.future;
  }

  List<String> get cursors => [for (final call in calls) call.cursor];

  Future<void> reply(int index, List<String> items, [String? next]) async {
    calls[index].answer.complete(Success((items: items, nextCursor: next)));
    await pumpEventQueue();
  }

  Future<void> fail(int index) async {
    calls[index].answer.complete(
      FailureResult(fakeFailure(FailureKind.network)),
    );
    await pumpEventQueue();
  }
}

void main() {
  late _Server server;
  late PagedController<String> controller;

  setUp(() {
    server = _Server();
    controller = PagedController<String>(server.fetch, (item) => item);
  });
  tearDown(() => controller.dispose());

  /// Đã xem tới trang 2: a b | c d, còn trang 3.
  Future<void> twoPages() async {
    await server.reply(0, ['a', 'b'], 'p2');
    unawaited(controller.loadMore());
    await server.reply(1, ['c', 'd'], 'p3');
    expect(controller.state.items, ['a', 'b', 'c', 'd']);
  }

  test('tải lại khi đang xem trang sau: giữ đủ số dòng đang có', () async {
    await twoPages();
    final reloading = controller.reload();
    // Trong lúc tải vẫn hiện danh sách cũ.
    expect(controller.state.items, hasLength(4));
    expect(controller.state.loading, isFalse);
    await server.reply(2, ['moi', 'a'], 'q2');
    expect(controller.state.items, hasLength(4));
    await server.reply(3, ['b', 'c'], 'q3');
    expect(await reloading, isTrue);
    expect(server.cursors, ['', 'p2', '', 'q2']);
    expect(controller.state.items, ['moi', 'a', 'b', 'c']);
    expect(controller.state.nextCursor, 'q3');
  });

  test('danh sách ngắn đi: dừng ở trang cuối, không gọi thừa', () async {
    await twoPages();
    final reloading = controller.reload();
    await server.reply(2, ['a'], null);
    expect(await reloading, isTrue);
    expect(controller.state.items, ['a']);
    expect(controller.state.hasMore, isFalse);
    expect(server.calls, hasLength(3));
  });

  test('con trỏ lặp không có gì mới: không gọi mãi', () async {
    await twoPages();
    final reloading = controller.reload();
    await server.reply(2, ['a', 'b'], 'q2');
    await server.reply(3, ['a', 'b'], 'q2');
    expect(await reloading, isTrue);
    expect(server.calls, hasLength(4));
    expect(controller.state.items, ['a', 'b']);
  });

  test('tải lại lỗi giữa chừng: giữ nguyên danh sách cũ', () async {
    await twoPages();
    final reloading = controller.reload();
    await server.reply(2, ['moi', 'a'], 'q2');
    await server.fail(3);
    expect(await reloading, isFalse);
    expect(controller.state.items, ['a', 'b', 'c', 'd']);
    expect(controller.state.nextCursor, 'p3');
    expect(controller.state.error, isNull);
  });

  test('tải lại lỗi lúc đang tải thêm: vòng xoay không treo lại', () async {
    await server.reply(0, ['a', 'b'], 'p2');
    unawaited(controller.loadMore());
    expect(controller.state.loadingMore, isTrue);
    final reloading = controller.reload();
    expect(controller.state.loadingMore, isFalse);
    // Trả lời của lượt tải thêm cũ về muộn: bỏ.
    await server.reply(1, ['c'], 'p3');
    expect(controller.state.items, ['a', 'b']);
    await server.fail(2);
    expect(await reloading, isFalse);
    expect(controller.state.loadingMore, isFalse);
    // Cuộn tiếp vẫn tải thêm được.
    unawaited(controller.loadMore());
    expect(server.cursors.last, 'p2');
    await server.reply(3, ['c'], null);
    expect(controller.state.items, ['a', 'b', 'c']);
  });

  test('cuộn tới cuối lúc đang tải lại: chờ xong mới nối trang, không hụt '
      'đoạn giữa', () async {
    await server.reply(0, ['a', 'b'], 'p2');
    final reloading = controller.reload();
    unawaited(controller.loadMore());
    // Chưa gọi trang kế bằng con trỏ cũ.
    expect(server.cursors, ['', '']);
    await server.reply(1, ['moi', 'a'], 'q2');
    expect(await reloading, isTrue);
    expect(server.cursors, ['', '', 'q2']);
    await server.reply(2, ['b', 'c'], null);
    expect(controller.state.items, ['moi', 'a', 'b', 'c']);
  });

  test('lần tải đầu lỗi: báo lỗi, tải lại được thì hiện danh sách', () async {
    await server.fail(0);
    expect(controller.state.error, isNotNull);
    final reloading = controller.reload();
    expect(controller.state.loading, isTrue);
    await server.reply(1, ['a'], null);
    expect(await reloading, isTrue);
    expect(controller.state.items, ['a']);
    expect(controller.state.error, isNull);
  });

  test('danh sách rỗng tải lại ngầm: giữ màn rỗng, không nháy vòng xoay, '
      'lỗi cũng không thay màn rỗng bằng màn lỗi', () async {
    await server.reply(0, [], null);
    expect(controller.state.loading, isFalse);
    expect(controller.state.items, isEmpty);
    final reloading = controller.reload();
    expect(controller.state.loading, isFalse);
    expect(controller.state.error, isNull);
    await server.fail(1);
    expect(await reloading, isFalse);
    expect(controller.state.loading, isFalse);
    expect(controller.state.error, isNull);
    final again = controller.reload();
    expect(controller.state.loading, isFalse);
    await server.reply(2, ['moi'], null);
    expect(await again, isTrue);
    expect(controller.state.items, ['moi']);
  });
}
