import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/design_system/components/webtui_states.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_receipts.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/message_receipts_repository.dart';
import 'package:webtui_chat/features/conversations/presentation/widgets/message_receipts_sheet.dart';

const _longName =
    'Nguyễn Thị Phương Thảo Nguyên Hồng Ngọc Bảo Châu Trần Lê Hoàng Anh Tuấn Kiệt';

ReceiptPerson _p(String id, [String? name]) =>
    ReceiptPerson(userId: id, name: name ?? 'Người $id');

final class _Repo implements MessageReceiptsRepository {
  _Repo(this.results);

  final List<Future<Result<MessageReceipts>> Function()> results;
  int calls = 0;

  @override
  Future<Result<MessageReceipts>> load({
    required String workspaceId,
    required String channelId,
    required String messageId,
  }) {
    final index = calls < results.length ? calls : results.length - 1;
    calls++;
    return results[index]();
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Repo repo, {
  Size size = const Size(390, 800),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(
          body: MessageReceiptsSheet(
            repository: repo,
            workspaceId: 'ws',
            channelId: 'c',
            messageId: 'm',
            sentAt: DateTime.utc(2026, 12, 1, 8, 5),
          ),
        ),
      ),
    ),
  );
}

Failure _fail(FailureKind kind, {String? code}) =>
    Failure(kind: kind, message: 'Lỗi máy chủ.', code: code);

void main() {
  testWidgets('đang tải rồi hiện ba nhóm kèm số người', (tester) async {
    final gate = Completer<Result<MessageReceipts>>();
    final repo = _Repo([() => gate.future]);
    await _pump(tester, repo);
    expect(find.byType(WebTuiLoadingState), findsOneWidget);

    gate.complete(
      Success(
        MessageReceipts(
          messageId: 'm',
          seen: [_p('1'), _p('2')],
          delivered: [_p('3')],
          pending: [_p('4')],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Đã xem (2)'), findsOneWidget);
    expect(find.text('Đã nhận (1)'), findsOneWidget);
    expect(find.text('Chưa nhận (1)'), findsOneWidget);
    expect(find.text('Người 1'), findsOneWidget);
    expect(find.text('Người 4'), findsOneWidget);
  });

  testWidgets('nhóm rỗng có dòng giải thích, chưa nhận rỗng thì ẩn', (
    tester,
  ) async {
    final repo = _Repo([
      () async =>
          Success(MessageReceipts(messageId: 'm', delivered: [_p('1')])),
    ]);
    await _pump(tester, repo);
    await tester.pumpAndSettle();
    expect(find.text('Đã xem (0)'), findsOneWidget);
    expect(find.text('Chưa ai xem.'), findsOneWidget);
    expect(find.textContaining('Chưa nhận'), findsNothing);
  });

  testWidgets('không có ai khác thì báo rỗng', (tester) async {
    final repo = _Repo([
      () async => const Success(MessageReceipts(messageId: 'm')),
    ]);
    await _pump(tester, repo);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('receipts-empty')), findsOneWidget);
  });

  testWidgets('lỗi mạng: hiện lỗi và Thử lại tải lại được', (tester) async {
    final repo = _Repo([
      () async => FailureResult(_fail(FailureKind.network)),
      () async => Success(MessageReceipts(messageId: 'm', seen: [_p('1')])),
    ]);
    await _pump(tester, repo);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('receipts-error')), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(repo.calls, 2);
    expect(find.text('Đã xem (1)'), findsOneWidget);
  });

  testWidgets('máy chủ cũ trả 404: báo chưa hỗ trợ, không có Thử lại', (
    tester,
  ) async {
    final repo = _Repo([
      () async => FailureResult(_fail(FailureKind.notFound)),
    ]);
    await _pump(tester, repo);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('receipts-unsupported')), findsOneWidget);
    expect(find.text('Máy chủ chưa hỗ trợ'), findsOneWidget);
    expect(find.text('Thử lại'), findsNothing);
  });

  testWidgets('tin đã bị xoá (MESSAGE_NOT_FOUND): báo tin đã xoá', (
    tester,
  ) async {
    final repo = _Repo([
      () async =>
          FailureResult(_fail(FailureKind.notFound, code: 'MESSAGE_NOT_FOUND')),
    ]);
    await _pump(tester, repo);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('receipts-deleted')), findsOneWidget);
    expect(find.text('Tin này đã bị xoá.'), findsOneWidget);
    expect(find.text('Máy chủ chưa hỗ trợ'), findsNothing);
    expect(find.text('Thử lại'), findsNothing);
  });

  for (final failure in [
    _fail(FailureKind.notFound, code: 'CHANNEL_NOT_FOUND'),
    _fail(FailureKind.forbidden, code: 'FORBIDDEN'),
  ]) {
    testWidgets('${failure.code}: báo không còn trong cuộc trò chuyện', (
      tester,
    ) async {
      final repo = _Repo([() async => FailureResult(failure)]);
      await _pump(tester, repo);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('receipts-no-access')), findsOneWidget);
      expect(
        find.text('Bạn không còn trong cuộc trò chuyện này.'),
        findsOneWidget,
      );
      expect(find.text('Máy chủ chưa hỗ trợ'), findsNothing);
    });
  }

  testWidgets('503 chưa bật tính năng cũng là chưa hỗ trợ', (tester) async {
    final repo = _Repo([
      () async => FailureResult(
        _fail(FailureKind.server, code: 'MESSAGE_RECEIPTS_UNAVAILABLE'),
      ),
    ]);
    await _pump(tester, repo);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('receipts-unsupported')), findsOneWidget);
  });

  testWidgets('tên rất dài, màn 320 px, chữ lớn: không tràn', (tester) async {
    final repo = _Repo([
      () async => Success(
        MessageReceipts(
          messageId: 'm',
          seen: [_p('1', _longName)],
          delivered: [for (var i = 0; i < 20; i++) _p('d$i', _longName)],
          pending: [_p('2', _longName)],
        ),
      ),
    ]);
    await _pump(tester, repo, size: const Size(320, 640), textScale: 2);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('receipts-list')), findsOneWidget);
  });
}
