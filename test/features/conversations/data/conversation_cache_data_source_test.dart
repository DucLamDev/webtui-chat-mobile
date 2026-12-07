import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/database/app_database.dart';
import 'package:webtui_chat/core/security/instance_scope.dart';
import 'package:webtui_chat/features/conversations/data/datasources/conversation_cache_data_source.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';

void main() {
  _noticeBotCacheTest();
  test('restores cached conversations and latest message page', () async {
    final database = AppDatabase(createInMemoryDriftConnection());
    addTearDown(database.close);
    final cache = ConversationCacheDataSource(database, _instanceA);
    final updatedAt = DateTime.utc(2026, 7, 17, 8);
    final createdAt = DateTime.utc(2026, 7, 17, 8, 30);

    await cache.saveDirectConversations(
      workspaceId: 'workspace-1',
      items: [
        ConversationSummary(
          id: 'conversation-1',
          workspaceId: 'workspace-1',
          channelId: 'channel-1',
          kind: ConversationKind.direct,
          title: 'Chi Kha',
          preview: 'Hen gap lai sau',
          updatedAt: updatedAt,
          peerUserId: 'user-2',
          unreadCount: 2,
          participantIds: const ['user-1', 'user-2'],
          membershipStatus: MembershipStatus.active,
        ),
      ],
    );

    await cache.saveLatestMessagePage(
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
      page: MessagePage(
        nextCursor: 'message-1',
        hasMore: true,
        messages: [
          ChatMessage(
            id: 'message-1',
            workspaceId: 'workspace-1',
            channelId: 'channel-1',
            kind: 'text',
            body: 'Xin chao',
            createdAt: createdAt,
            senderId: 'user-1',
            reactions: const [
              MessageReactionSummary(
                emoji: 'like',
                count: 1,
                reactedByMe: true,
              ),
            ],
            attachments: [
              MessageAttachment(
                id: 'attachment-1',
                workspaceId: 'workspace-1',
                messageId: 'message-1',
                fileId: 'file-1',
                file: UploadedMessageFile(
                  id: 'file-1',
                  name: 'photo.jpg',
                  mimeType: 'image/jpeg',
                  byteSize: 2048,
                  downloadPath: '/files/file-1',
                  createdAt: createdAt,
                  thumbnailUrl: '/files/file-1/thumbnail',
                  width: 640,
                  height: 480,
                  durationMs: 2500,
                ),
                createdAt: createdAt,
              ),
            ],
            isMine: true,
            isPinned: true,
          ),
        ],
      ),
    );

    final conversations = await cache.readDirectConversations(
      workspaceId: 'workspace-1',
    );
    final page = await cache.readLatestMessagePage(
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
    );

    expect(conversations, hasLength(1));
    expect(conversations!.single.title, 'Chi Kha');
    expect(conversations.single.unreadCount, 2);
    expect(conversations.single.participantIds, const ['user-1', 'user-2']);
    expect(page!.nextCursor, 'message-1');
    expect(page.hasMore, isTrue);
    expect(page.messages.single.body, 'Xin chao');
    expect(page.messages.single.reactions.single.reactedByMe, isTrue);
    expect(page.messages.single.attachments.single.file.name, 'photo.jpg');
    final cachedFile = page.messages.single.attachments.single.file;
    expect(cachedFile.thumbnailUrl, '/files/file-1/thumbnail');
    expect(cachedFile.width, 640);
    expect(cachedFile.height, 480);
    expect(cachedFile.durationMs, 2500);
    expect(page.messages.single.isPinned, isTrue);
    // Máy cũ chưa gửi kèm tệp: vẫn hỏi riêng như trước.
    expect(page.messages.single.attachmentsIncluded, isFalse);

    await cache.updateLatestMessagePin(
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
      messageId: 'message-1',
      isPinned: false,
    );

    final unpinnedPage = await cache.readLatestMessagePage(
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
    );
    expect(unpinnedPage!.messages.single.isPinned, isFalse);
  });

  test('giữ tệp đính kèm máy chủ gửi kèm (cả danh sách rỗng)', () async {
    final database = AppDatabase(createInMemoryDriftConnection());
    addTearDown(database.close);
    final cache = ConversationCacheDataSource(database, _instanceA);
    final createdAt = DateTime.utc(2026, 11, 19, 8);
    ChatMessage message(String id, List<MessageAttachment> attachments) =>
        ChatMessage(
          id: id,
          workspaceId: 'workspace-1',
          channelId: 'channel-1',
          kind: 'file',
          body: 'Đã gửi 1 ảnh',
          createdAt: createdAt,
          attachments: attachments,
          attachmentsIncluded: true,
        );
    await cache.saveLatestMessagePage(
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
      page: MessagePage(
        messages: [
          message('co-tep', [
            MessageAttachment(
              id: 'att-1',
              workspaceId: 'workspace-1',
              messageId: 'co-tep',
              fileId: 'file-1',
              file: UploadedMessageFile(
                id: 'file-1',
                name: 'anh.jpg',
                mimeType: 'image/jpeg',
                byteSize: 2048,
                downloadPath: '/files/file-1',
                createdAt: createdAt,
              ),
              createdAt: createdAt,
            ),
          ]),
          message('rong', const []),
        ],
      ),
    );

    final page = await cache.readLatestMessagePage(
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
    );
    final byId = {for (final item in page!.messages) item.id: item};
    expect(byId['co-tep']!.attachmentsIncluded, isTrue);
    expect(byId['co-tep']!.attachments.single.fileId, 'file-1');
    expect(byId['rong']!.attachmentsIncluded, isTrue);
    expect(byId['rong']!.attachments, isEmpty);
  });

  test('kênh nghiệp vụ giữ cờ bot và slug khi đọc lại từ bộ nhớ đệm', () async {
    final database = AppDatabase(createInMemoryDriftConnection());
    addTearDown(database.close);
    final cache = ConversationCacheDataSource(database, _instanceA);

    await cache.saveChannels(
      workspaceId: 'workspace-1',
      items: [
        ConversationSummary(
          id: 'channel-orders',
          workspaceId: 'workspace-1',
          channelId: 'channel-orders',
          kind: ConversationKind.channel,
          title: 'Đơn hàng',
          preview: '',
          updatedAt: DateTime.utc(2026, 11, 2),
          privateSessionMode: true,
          isAutomation: true,
          slug: 'orders',
        ),
      ],
    );

    final channels = await cache.readChannels(workspaceId: 'workspace-1');

    expect(channels!.single.isAutomation, isTrue);
    expect(channels.single.slug, 'orders');
    expect(channels.single.privateSessionMode, isTrue);
  });

  test(
    'bộ nhớ đệm cũ còn số chưa đọc của kênh gốc phiên riêng: đọc ra 0',
    () async {
      final database = AppDatabase(createInMemoryDriftConnection());
      addTearDown(database.close);
      final cache = ConversationCacheDataSource(database, _instanceA);

      ConversationSummary channel(String id, {required bool privateSession}) =>
          ConversationSummary(
            id: id,
            workspaceId: 'workspace-1',
            channelId: id,
            kind: ConversationKind.channel,
            title: id,
            preview: '',
            updatedAt: DateTime.utc(2026, 10, 18),
            unreadCount: 58,
            privateSessionMode: privateSession,
          );
      // Bản app cũ lưu nguyên số máy chủ trả (58 tin bot cũ ở Đơn hàng).
      await cache.saveChannels(
        workspaceId: 'workspace-1',
        items: [
          channel('orders', privateSession: true),
          channel('team', privateSession: false),
        ],
      );

      final channels = await cache.readChannels(workspaceId: 'workspace-1');
      final byId = {for (final item in channels!) item.id: item};

      expect(byId['orders']!.unreadCount, 0);
      expect(byId['team']!.unreadCount, 58);
    },
  );

  test('kênh giữ thời điểm tin cuối khi đọc lại từ bộ nhớ đệm', () async {
    final database = AppDatabase(createInMemoryDriftConnection());
    addTearDown(database.close);
    final cache = ConversationCacheDataSource(database, _instanceA);
    ConversationSummary channel(String id, DateTime? lastMessageAt) {
      return ConversationSummary(
        id: id,
        workspaceId: 'workspace-1',
        channelId: id,
        kind: ConversationKind.channel,
        title: id,
        preview: '',
        updatedAt: DateTime.utc(2026, 11, 2),
        membershipStatus: MembershipStatus.active,
        lastMessageAt: lastMessageAt,
      );
    }

    await cache.saveChannels(
      workspaceId: 'workspace-1',
      items: [
        channel('co-tin', DateTime.utc(2026, 11, 3, 9)),
        channel('chua-co-tin', null),
      ],
    );

    final channels = await cache.readChannels(workspaceId: 'workspace-1');
    final byId = {for (final item in channels!) item.id: item};

    expect(byId['co-tin']!.lastMessageAt, DateTime.utc(2026, 11, 3, 9));
    expect(byId['chua-co-tin']!.lastMessageAt, isNull);
  });

  test('bỏ các tin đã xoá ở phía mình khỏi trang tin đã lưu', () async {
    final database = AppDatabase(createInMemoryDriftConnection());
    addTearDown(database.close);
    final cache = ConversationCacheDataSource(database, _instanceA);
    ChatMessage message(String id, int minute) => ChatMessage(
      id: id,
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
      kind: 'text',
      body: 'Tin $id',
      createdAt: DateTime.utc(2026, 8, 3, 8, minute),
    );
    await cache.saveLatestMessagePage(
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
      page: MessagePage(
        messages: [message('a', 1), message('b', 2), message('c', 3)],
        nextCursor: 'a',
        hasMore: true,
      ),
    );

    await cache.removeLatestMessages(
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
      messageIds: {'a', 'c', 'khong-co'},
    );

    final page = await cache.readLatestMessagePage(
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
    );
    expect(page!.messages.map((m) => m.id), ['b']);
    expect(page.nextCursor, 'a');
    expect(page.hasMore, isTrue);
  });

  test('persists a sent message before a latest page exists', () async {
    final database = AppDatabase(createInMemoryDriftConnection());
    addTearDown(database.close);
    final cache = ConversationCacheDataSource(database, _instanceA);
    final message = ChatMessage(
      id: 'message-new',
      workspaceId: 'workspace-1',
      channelId: 'channel-new',
      kind: 'text',
      body: 'Tin nhan dau tien',
      createdAt: DateTime.utc(2026, 8, 3, 8),
      metadata: const {'client_message_id': 'mobile-send-1'},
      isMine: true,
    );

    await cache.upsertLatestMessage(
      workspaceId: 'workspace-1',
      channelId: 'channel-new',
      message: message,
    );

    final page = await cache.readLatestMessagePage(
      workspaceId: 'workspace-1',
      channelId: 'channel-new',
    );
    expect(page, isNotNull);
    expect(page!.messages.single.id, 'message-new');
    expect(page.messages.single.body, 'Tin nhan dau tien');
  });

  test(
    'keeps a recent accepted send when an older server page arrives',
    () async {
      final database = AppDatabase(createInMemoryDriftConnection());
      addTearDown(database.close);
      final cache = ConversationCacheDataSource(database, _instanceA);
      final now = DateTime.utc(2026, 8, 3, 8, 30);
      final justSent = ChatMessage(
        id: 'message-new',
        workspaceId: 'workspace-1',
        channelId: 'channel-1',
        kind: 'text',
        body: 'Khong duoc bien mat',
        createdAt: now.subtract(const Duration(seconds: 3)),
        metadata: const {'client_message_id': 'mobile-send-2'},
        isMine: true,
      );
      await cache.saveLatestMessagePage(
        workspaceId: 'workspace-1',
        channelId: 'channel-1',
        page: MessagePage(messages: [justSent]),
      );

      final reconciled = await cache.reconcileLatestMessagePage(
        workspaceId: 'workspace-1',
        channelId: 'channel-1',
        remotePage: const MessagePage(messages: []),
        now: now,
      );

      expect(reconciled.messages.single.id, 'message-new');
    },
  );

  test('does not keep an expired local send over the server page', () async {
    final database = AppDatabase(createInMemoryDriftConnection());
    addTearDown(database.close);
    final cache = ConversationCacheDataSource(database, _instanceA);
    final now = DateTime.utc(2026, 8, 3, 8, 30);
    final oldLocalMessage = ChatMessage(
      id: 'message-old',
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
      kind: 'text',
      body: 'Old cached message',
      createdAt: now.subtract(const Duration(minutes: 6)),
      metadata: const {'client_message_id': 'mobile-send-old'},
    );
    await cache.saveLatestMessagePage(
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
      page: MessagePage(messages: [oldLocalMessage]),
    );

    final reconciled = await cache.reconcileLatestMessagePage(
      workspaceId: 'workspace-1',
      channelId: 'channel-1',
      remotePage: const MessagePage(messages: []),
      now: now,
    );

    expect(reconciled.messages, isEmpty);
  });

  test('same workspace and channel IDs never leak across servers', () async {
    final database = AppDatabase(createInMemoryDriftConnection());
    addTearDown(database.close);
    final serverA = ConversationCacheDataSource(database, _instanceA);
    final serverB = ConversationCacheDataSource(database, _instanceB);
    final createdAt = DateTime.utc(2026, 8, 10);

    await serverA.saveLatestMessagePage(
      workspaceId: 'shared-workspace-id',
      channelId: 'shared-channel-id',
      page: MessagePage(
        messages: [
          ChatMessage(
            id: 'shared-message-id',
            workspaceId: 'shared-workspace-id',
            channelId: 'shared-channel-id',
            kind: 'text',
            body: 'server-a-secret',
            createdAt: createdAt,
          ),
        ],
      ),
    );

    expect(
      await serverB.readLatestMessagePage(
        workspaceId: 'shared-workspace-id',
        channelId: 'shared-channel-id',
      ),
      isNull,
    );
  });
}

void _noticeBotCacheTest() {
  test('cache giữ cờ kênh bot thông báo', () async {
    final database = AppDatabase(createInMemoryDriftConnection());
    addTearDown(database.close);
    final cache = ConversationCacheDataSource(database, _instanceA);
    await cache.saveDirectConversations(
      workspaceId: 'workspace-1',
      items: [
        ConversationSummary(
          id: 'bot',
          workspaceId: 'workspace-1',
          channelId: 'bot',
          kind: ConversationKind.direct,
          title: 'Bot',
          preview: '',
          updatedAt: DateTime.utc(2026, 11),
          noticeBot: true,
        ),
        ConversationSummary(
          id: 'dm',
          workspaceId: 'workspace-1',
          channelId: 'dm',
          kind: ConversationKind.direct,
          title: 'Chi Kha',
          preview: '',
          updatedAt: DateTime.utc(2026, 11),
        ),
      ],
    );
    final items = await cache.readDirectConversations(
      workspaceId: 'workspace-1',
    );
    expect(items!.firstWhere((item) => item.id == 'bot').noticeBot, isTrue);
    expect(items.firstWhere((item) => item.id == 'dm').noticeBot, isFalse);
  });
}

final _instanceA = InstanceScope(
  instanceId: '11111111-1111-4111-8111-111111111111',
  serverOrigin: Uri.parse('https://one.example'),
);

final _instanceB = InstanceScope(
  instanceId: '22222222-2222-4222-8222-222222222222',
  serverOrigin: Uri.parse('https://two.example'),
);
