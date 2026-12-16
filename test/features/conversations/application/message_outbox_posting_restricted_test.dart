import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/message_outbox_dispatcher.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_outbox_item.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/message_outbox_repository.dart';

const _restricted = Failure(
  kind: FailureKind.forbidden,
  message: 'Chỉ trưởng nhóm, phó nhóm được nhắn trong nhóm này.',
  code: 'CHANNEL_POSTING_RESTRICTED',
);

void main() {
  late _Repo repo;
  late int attempts;
  late bool restricted;
  late MessageOutboxDispatcher dispatcher;

  setUp(() {
    repo = _Repo([
      MessageOutboxItem(
        id: '1',
        instanceScopeId: 'i',
        workspaceId: 'ws',
        channelId: 'a',
        clientMessageId: 'client-1',
        body: 'Tin 1',
        createdAt: DateTime.utc(2026, 12, 10),
        updatedAt: DateTime.utc(2026, 12, 10),
      ),
    ]);
    attempts = 0;
    restricted = true;
    dispatcher = MessageOutboxDispatcher(
      repository: repo,
      sendMessage: (item) async {
        attempts++;
        if (restricted) return const FailureResult(_restricted);
        return Success(
          ChatMessage(
            id: 's1',
            workspaceId: 'ws',
            channelId: item.channelId,
            kind: 'text',
            body: item.body,
            createdAt: item.createdAt,
          ),
        );
      },
      attachFile: (item, message, attachment) async => throw StateError('x'),
      autoRetryDelays: const [],
    );
    addTearDown(dispatcher.dispose);
  });

  test(
    '403 bị chặn nhắn: giữ tin lỗi kèm câu máy chủ, không tự gửi lại',
    () async {
      await dispatcher.drainChannel(workspaceId: 'ws', channelId: 'a');
      expect(attempts, 1);
      expect(repo.items.single.isFailed, isTrue);
      expect(repo.items.single.postingRestricted, isTrue);
      expect(
        repo.items.single.lastError,
        'Chỉ trưởng nhóm, phó nhóm được nhắn trong nhóm này.',
      );

      // Nối lại mạng / mở lại phòng (lượt tự động): không gửi lại.
      await dispatcher.drainWorkspace('ws');
      await dispatcher.drainChannel(
        workspaceId: 'ws',
        channelId: 'a',
        retryRejected: false,
      );
      expect(attempts, 1);
    },
  );

  test(
    'người dùng tự bấm gửi lại thì thử lại, thành công thì xoá khỏi hàng',
    () async {
      await dispatcher.drainChannel(workspaceId: 'ws', channelId: 'a');
      restricted = false;
      await dispatcher.drainChannel(workspaceId: 'ws', channelId: 'a');
      expect(attempts, 2);
      expect(repo.items, isEmpty);
    },
  );

  test('lỗi 403 khác không bị đánh dấu chế độ nhắn', () async {
    restricted = true;
    final other = MessageOutboxDispatcher(
      repository: repo,
      sendMessage: (item) async => const FailureResult(
        Failure(kind: FailureKind.forbidden, message: 'Không có quyền.'),
      ),
      attachFile: (item, message, attachment) async => throw StateError('x'),
      autoRetryDelays: const [],
    );
    addTearDown(other.dispose);
    await other.drainChannel(workspaceId: 'ws', channelId: 'a');
    expect(repo.items.single.postingRestricted, isFalse);
  });
}

final class _Repo implements MessageOutboxRepository {
  _Repo(this.items);
  final List<MessageOutboxItem> items;

  @override
  Future<bool> canDispatch(MessageOutboxItem item) async => true;
  @override
  Future<List<MessageOutboxItem>> list({
    required String workspaceId,
    required String channelId,
  }) async => items
      .where((i) => i.workspaceId == workspaceId && i.channelId == channelId)
      .toList();
  @override
  Future<List<MessageOutboxItem>> listWorkspace({
    required String workspaceId,
  }) async => items.where((i) => i.workspaceId == workspaceId).toList();
  @override
  Future<void> upsert(MessageOutboxItem item) async {
    final index = items.indexWhere((i) => i.id == item.id);
    index < 0 ? items.add(item) : items[index] = item;
  }

  @override
  Future<void> delete({
    required String workspaceId,
    required String channelId,
    required String itemId,
  }) async => items.removeWhere((i) => i.id == itemId);
  @override
  Future<void> clearWorkspace({required String workspaceId}) async =>
      items.clear();
}
