import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/channel_use_cases.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/load_conversation_home_use_case.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/open_direct_conversation_use_case.dart';
import 'package:webtui_chat/features/conversations/domain/entities/channel_file.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_list_prefs.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_realtime_event.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_state.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/conversation_list_prefs_repository.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/conversation_repository.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/conversation_state_repository.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/conversation_home_controller.dart';
import 'package:webtui_chat/features/workspace/domain/repositories/workspace_session_repository.dart';

void main() {
  test('markConversationOpened clears unread badge in channel list', () async {
    final repository = _FakeConversationRepository(
      conversations: [_summary(id: 'dm-1', channelId: 'dm-channel', unread: 4)],
      channels: [
        _summary(
          id: 'channel-1',
          channelId: 'channel-1',
          kind: ConversationKind.channel,
          unread: 7,
        ),
      ],
    );
    final controller = _controller(repository);
    addTearDown(controller.dispose);

    await controller.load();
    controller.markConversationOpened(controller.state.channels.single);

    expect(controller.state.conversations.single.unreadCount, 4);
    expect(controller.state.channels.single.unreadCount, 0);
  });

  test('removeChannel bỏ nhóm khỏi danh sách và bỏ chọn nhóm đó', () async {
    final repository = _FakeConversationRepository(
      conversations: [_summary(id: 'dm-1', channelId: 'dm-channel')],
      channels: [
        _summary(
          id: 'group-1',
          channelId: 'group-1',
          kind: ConversationKind.channel,
        ),
        _summary(
          id: 'group-2',
          channelId: 'group-2',
          kind: ConversationKind.channel,
        ),
      ],
    );
    final controller = _controller(repository);
    addTearDown(controller.dispose);

    await controller.load();
    controller.selectConversation(controller.state.channels.first);
    controller.removeChannel('group-1');

    expect(controller.state.channels.map((item) => item.channelId), [
      'group-2',
    ]);
    expect(controller.state.conversations.map((item) => item.channelId), [
      'dm-channel',
    ]);
    expect(controller.state.selectedConversation, isNull);

    // Nhóm khác đang chọn thì giữ nguyên lựa chọn.
    controller.selectConversation(controller.state.channels.single);
    controller.removeChannel('khong-co');
    expect(controller.state.selectedConversation?.channelId, 'group-2');
  });

  test('selectConversation clears unread badge in conversation list', () async {
    final repository = _FakeConversationRepository(
      conversations: [_summary(id: 'dm-1', channelId: 'dm-channel', unread: 3)],
    );
    final controller = _controller(repository);
    addTearDown(controller.dispose);

    await controller.load();
    controller.selectConversation(controller.state.conversations.single);

    expect(controller.state.conversations.single.unreadCount, 0);
    expect(controller.state.selectedConversation?.unreadCount, 0);
  });

  test('bot chats are hidden from Messages when disabled', () async {
    final repository = _FakeConversationRepository(
      conversations: [
        _summary(id: 'dm-1', channelId: 'dm-channel'),
        _summary(
          id: 'bot-session',
          channelId: 'bot-session',
          isAutomation: true,
          slug: 'orders',
        ),
      ],
    );
    final disabled = _controller(repository);
    addTearDown(disabled.dispose);
    await disabled.load();
    expect(disabled.state.filteredConversations.map((item) => item.id), [
      'dm-1',
    ]);

    final enabled = _controller(repository, automationEnabled: true);
    addTearDown(enabled.dispose);
    await enabled.load();
    expect(enabled.state.filteredConversations.map((item) => item.id), [
      'dm-1',
      'bot-session',
    ]);
  });

  test('automation channels are hidden when automation is disabled', () async {
    final repository = _FakeConversationRepository(
      channels: [
        _summary(
          id: 'channel-1',
          channelId: 'channel-1',
          kind: ConversationKind.channel,
        ),
        _summary(
          id: 'orders',
          channelId: 'orders',
          kind: ConversationKind.channel,
          isAutomation: true,
          slug: 'orders',
        ),
      ],
    );
    final controller = _controller(repository);
    addTearDown(controller.dispose);

    await controller.load();

    expect(controller.state.automationEnabled, isFalse);
    expect(controller.state.channelTabCount, 3);
    // Tab "Tất cả": chỉ còn kênh thường, kênh automation bị ẩn.
    expect(controller.state.filteredChannels.map((channel) => channel.id), [
      'channel-1',
    ]);
  });

  test(
    'automation channels only appear on the Automation tab when enabled',
    () async {
      final repository = _FakeConversationRepository(
        channels: [
          _summary(
            id: 'channel-1',
            channelId: 'channel-1',
            kind: ConversationKind.channel,
          ),
          _summary(
            id: 'orders',
            channelId: 'orders',
            kind: ConversationKind.channel,
            isAutomation: true,
            slug: 'orders',
          ),
        ],
      );
      final controller = _controller(repository, automationEnabled: true);
      addTearDown(controller.dispose);

      await controller.load();

      expect(controller.state.channelTabCount, 4);
      // Tab 0 "Tất cả" chỉ có kênh thường.
      expect(controller.state.filteredChannels.map((channel) => channel.id), [
        'channel-1',
      ]);
      // Tab Automation chỉ có kênh automation.
      controller.setChannelTab(controller.state.automationChannelTab);
      expect(controller.state.filteredChannels.map((channel) => channel.id), [
        'orders',
      ]);
    },
  );

  test(
    'tin mới ở phòng chưa mở: cộng chưa đọc tại chỗ, không gọi lại máy chủ',
    () async {
      final repository = _FakeConversationRepository(
        conversations: [
          _summary(id: 'dm-1', channelId: 'dm-channel'),
          _summary(id: 'dm-2', channelId: 'dm-other'),
        ],
        channels: [
          _summary(
            id: 'group-1',
            channelId: 'group-1',
            kind: ConversationKind.channel,
          ),
          _summary(
            id: 'public-not-joined',
            channelId: 'public-not-joined',
            kind: ConversationKind.channel,
            membership: MembershipStatus.none,
          ),
        ],
      );
      final realtime = _FakeRealtimeRepository();
      final controller = _controller(repository, realtime: realtime);
      addTearDown(controller.dispose);

      await controller.load();
      expect(realtime.watched.last, {'dm-channel', 'dm-other', 'group-1'});
      final channelLoads = repository.channelLoads;
      final contactLoads = repository.contactLoads;

      // Tin tới hai lần (cùng mã): chỉ cộng một.
      realtime.emitMessage('group-1', id: 'm-1');
      realtime.emitMessage('group-1', id: 'm-1');
      realtime.emitMessage('group-1', id: 'm-2');
      // Tin của chính mình (máy khác): không cộng chưa đọc.
      realtime.emitMessage('group-1', id: 'm-3', senderId: 'me');
      // Sự kiện khác / nhóm chưa tham gia: bỏ qua.
      realtime.emit(ConversationRealtimeEventType.typingStarted, 'group-1');
      realtime.emitMessage('public-not-joined', id: 'm-4');
      // Chat 1-1: dòng phụ là tin cuối, hội thoại lên đầu danh sách.
      realtime.emitMessage('dm-other', id: 'm-5', body: 'Hẹn 3 giờ nhé');
      await Future<void>.delayed(Duration.zero);

      final group = controller.state.channels.firstWhere(
        (item) => item.channelId == 'group-1',
      );
      expect(group.unreadCount, 2);
      // Nhóm: dòng phụ là tin mới nhất; chưa biết tên người gửi (chưa tải
      // thành viên) thì chỉ nội dung.
      expect(group.preview, 'Chào');
      expect(
        controller.state.channels
            .firstWhere((item) => item.channelId == 'public-not-joined')
            .unreadCount,
        0,
      );
      final first = controller.state.conversations.first;
      expect(first.channelId, 'dm-other');
      expect(first.unreadCount, 1);
      expect(first.preview, 'Hẹn 3 giờ nhé');
      // Không tải lại gì từ máy chủ.
      expect(repository.channelLoads, channelLoads);
      expect(repository.contactLoads, contactLoads);
    },
  );

  test(
    'tin mới ở nhóm: dòng phụ "Tên: nội dung", tin mình "Bạn: ..."',
    () async {
      final repository = _FakeConversationRepository(
        channels: [
          _summary(id: 'g', channelId: 'g', kind: ConversationKind.channel),
        ],
        members: const [
          ContactSummary(
            userId: 'u-2',
            displayName: 'Bình',
            username: 'binh',
            email: 'binh@example.com',
            status: 'active',
          ),
        ],
      );
      final realtime = _FakeRealtimeRepository();
      final controller = _controller(repository, realtime: realtime);
      addTearDown(controller.dispose);
      await controller.load();

      String preview() => controller.state.channels
          .firstWhere((item) => item.channelId == 'g')
          .preview;

      realtime.emitMessage(
        'g',
        id: 'a',
        body: 'Họp lúc 3 giờ',
        at: DateTime.utc(2026, 11, 16, 9),
      );
      await Future<void>.delayed(Duration.zero);
      expect(preview(), 'Bình: Họp lúc 3 giờ');

      realtime.emitMessage(
        'g',
        id: 'b',
        senderId: 'me',
        body: 'Ok',
        at: DateTime.utc(2026, 11, 16, 9, 1),
      );
      await Future<void>.delayed(Duration.zero);
      expect(preview(), 'Bạn: Ok');

      realtime.emitMessage(
        'g',
        id: 'c',
        body: 'bí mật',
        isSecret: true,
        at: DateTime.utc(2026, 11, 16, 9, 2),
      );
      await Future<void>.delayed(Duration.zero);
      expect(preview(), 'Tin nhắn bí mật');
    },
  );

  test('đang mở hội thoại (máy tính bảng): không cộng chưa đọc', () async {
    final dm = _summary(id: 'dm-1', channelId: 'dm-channel');
    final repository = _FakeConversationRepository(conversations: [dm]);
    final realtime = _FakeRealtimeRepository();
    final controller = _controller(repository, realtime: realtime);
    addTearDown(controller.dispose);
    await controller.load();
    controller.reportSplitView(true);
    controller.selectConversation(dm);

    realtime.emitMessage('dm-channel', id: 'm-1');
    await Future<void>.delayed(Duration.zero);

    expect(controller.state.conversations.single.unreadCount, 0);
  });

  test(
    'điện thoại: hội thoại chọn lần trước (đã rời phòng) vẫn được cộng',
    () async {
      final dm = _summary(id: 'dm-1', channelId: 'dm-channel');
      final repository = _FakeConversationRepository(conversations: [dm]);
      final realtime = _FakeRealtimeRepository();
      final controller = _controller(repository, realtime: realtime);
      addTearDown(controller.dispose);
      await controller.load();
      controller.reportSplitView(false);
      controller.selectConversation(dm);

      realtime.emitMessage('dm-channel', id: 'm-1');
      await Future<void>.delayed(Duration.zero);

      expect(controller.state.conversations.single.unreadCount, 1);
    },
  );

  test('tin vừa cộng bị thu hồi / hết hạn: trừ lại', () async {
    final repository = _FakeConversationRepository(
      channels: [
        _summary(id: 'g', channelId: 'g', kind: ConversationKind.channel),
      ],
    );
    final realtime = _FakeRealtimeRepository();
    final controller = _controller(repository, realtime: realtime);
    addTearDown(controller.dispose);
    await controller.load();

    realtime.emitMessage('g', id: 'm-1');
    realtime.emitMessage('g', id: 'm-2');
    realtime.emitDeleted('g', 'm-1');
    // Xoá lại lần nữa / tin không được cộng: không trừ thêm.
    realtime.emitDeleted('g', 'm-1');
    realtime.emitDeleted('g', 'm-cu');
    await Future<void>.delayed(Duration.zero);

    expect(controller.state.channels.single.unreadCount, 1);
  });

  test('kênh gốc phiên riêng: tin realtime không cộng chưa đọc', () async {
    // Bấm kênh này là mở phiên riêng (kênh khác): tin trong kênh gốc không
    // đánh dấu đã đọc được nên không được cộng vào số đỏ tab Tin nhắn.
    final repository = _FakeConversationRepository(
      channels: [
        _summary(
          id: 'orders',
          channelId: 'orders',
          kind: ConversationKind.channel,
          isAutomation: true,
          privateSessionMode: true,
          slug: 'orders',
        ),
        _summary(id: 'g', channelId: 'g', kind: ConversationKind.channel),
      ],
    );
    final realtime = _FakeRealtimeRepository();
    final controller = _controller(
      repository,
      realtime: realtime,
      automationEnabled: true,
    );
    addTearDown(controller.dispose);
    await controller.load();

    realtime.emitMessage('orders', id: 'm-1');
    realtime.emitMessage('orders', id: 'm-2');
    realtime.emitMessage('g', id: 'm-3');
    await Future<void>.delayed(Duration.zero);

    int unread(String channelId) => controller.state.channels
        .firstWhere((item) => item.channelId == channelId)
        .unreadCount;
    expect(unread('orders'), 0);
    expect(unread('g'), 1);
    expect(controller.state.unreadBadgeCount(), 1);
  });

  test('kênh có phòng riêng (Bot Kế toán): tin trong phòng cộng lên dòng kênh, '
      'mở phòng là hết', () async {
    final repository = _FakeConversationRepository(
      channels: [
        _summary(
          id: 'bot',
          channelId: 'bot',
          kind: ConversationKind.channel,
          isAutomation: true,
          privateSessionMode: true,
          sessionChannelId: 'room',
          slug: 'bot-ke-toan',
          unread: 1,
        ),
      ],
    );
    final realtime = _FakeRealtimeRepository();
    final controller = _controller(
      repository,
      realtime: realtime,
      automationEnabled: true,
    );
    addTearDown(controller.dispose);
    await controller.load();
    expect(realtime.watched.last, contains('room'));

    realtime.emitMessage('room', id: 'm-1', body: 'Đã vào sổ');
    await Future<void>.delayed(Duration.zero);

    final row = controller.state.channels.single;
    expect(row.unreadCount, 2);
    expect(row.preview, 'Đã vào sổ');

    controller.markConversationOpened(row);
    expect(controller.state.channels.single.unreadCount, 0);
  });

  test(
    'dòng phụ chat 1-1: tin bí mật không lộ nội dung, tin rỗng giữ dòng cũ',
    () async {
      final repository = _FakeConversationRepository(
        conversations: [
          _summary(id: 'dm-1', channelId: 'dm-a'),
          _summary(id: 'dm-2', channelId: 'dm-b'),
        ],
      );
      final realtime = _FakeRealtimeRepository();
      final controller = _controller(repository, realtime: realtime);
      addTearDown(controller.dispose);
      await controller.load();

      realtime.emitMessage('dm-a', id: 'm-1', body: 'mật', isSecret: true);
      realtime.emitMessage('dm-b', id: 'm-2', body: '  ');
      await Future<void>.delayed(Duration.zero);

      String preview(String channelId) => controller.state.conversations
          .firstWhere((item) => item.channelId == channelId)
          .preview;
      expect(preview('dm-a'), 'Tin nhắn bí mật');
      expect(preview('dm-b'), 'Tin nhắn mới');
    },
  );

  test('chưa biết mình là ai: không cộng chưa đọc, vẫn đưa lên đầu', () async {
    final repository = _FakeConversationRepository(
      conversations: [
        _summary(id: 'dm-1', channelId: 'dm-a'),
        _summary(id: 'dm-2', channelId: 'dm-b'),
      ],
    );
    final realtime = _FakeRealtimeRepository();
    final controller = _controller(
      repository,
      realtime: realtime,
      currentUserId: () => null,
    );
    addTearDown(controller.dispose);
    await controller.load();

    realtime.emitMessage('dm-b', id: 'm-1');
    await Future<void>.delayed(Duration.zero);

    final first = controller.state.conversations.first;
    expect(first.channelId, 'dm-b');
    expect(first.unreadCount, 0);
  });

  test('rời / xoá nhóm: rời phòng realtime của nhóm ngay', () async {
    final repository = _FakeConversationRepository(
      channels: [
        _summary(id: 'g1', channelId: 'g1', kind: ConversationKind.channel),
        _summary(id: 'g2', channelId: 'g2', kind: ConversationKind.channel),
      ],
    );
    final realtime = _FakeRealtimeRepository();
    final controller = _controller(repository, realtime: realtime);
    addTearDown(controller.dispose);
    await controller.load();
    expect(realtime.watched.last, {'g1', 'g2'});

    controller.removeChannel('g1');

    expect(realtime.watched.last, {'g2'});
  });

  test('số chưa đọc dừng ở 100 như máy chủ', () async {
    final repository = _FakeConversationRepository(
      channels: [
        _summary(
          id: 'g',
          channelId: 'g',
          kind: ConversationKind.channel,
          unread: 99,
        ),
      ],
    );
    final realtime = _FakeRealtimeRepository();
    final controller = _controller(repository, realtime: realtime);
    addTearDown(controller.dispose);
    await controller.load();

    realtime.emitMessage('g', id: 'm-1');
    realtime.emitMessage('g', id: 'm-2');
    await Future<void>.delayed(Duration.zero);

    expect(controller.state.channels.single.unreadCount, 100);
  });

  test('kết nối nền chưa mở: không theo dõi, lần tải sau thử lại', () async {
    final repository = _FakeConversationRepository(
      conversations: [_summary(id: 'dm-1', channelId: 'dm-channel')],
    );
    final realtime = _FakeRealtimeRepository()..ready = false;
    final controller = _controller(repository, realtime: realtime);
    addTearDown(controller.dispose);

    await controller.load();
    expect(realtime.watchedOk, isEmpty);

    realtime.ready = true;
    await controller.syncSilently();
    expect(realtime.watchedOk.single, {'dm-channel'});
  });

  test('đóng danh sách: rời các phòng đã theo dõi', () async {
    final repository = _FakeConversationRepository(
      conversations: [_summary(id: 'dm-1', channelId: 'dm-channel')],
    );
    final realtime = _FakeRealtimeRepository();
    final controller = _controller(repository, realtime: realtime);

    await controller.load();
    controller.dispose();
    expect(realtime.watched.last, isEmpty);
  });

  group('menu ấn giữ: ghim / chưa đọc / ẩn', () {
    List<String> inboxIds(ConversationHomeController controller) => [
      for (final item in controller.state.inbox) item.channelId,
    ];

    _FakeConversationRepository twoChats() => _FakeConversationRepository(
      conversations: [
        _summary(
          id: 'dm-new',
          channelId: 'dm-new',
          updatedAt: DateTime.utc(2026, 11, 2),
        ),
        _summary(
          id: 'dm-old',
          channelId: 'dm-old',
          updatedAt: DateTime.utc(2026, 11, 1),
        ),
      ],
    );

    test('ghim đưa lên đầu và lưu ở máy chủ', () async {
      final stateRepo = _FakeStateRepository();
      final controller = _controller(twoChats(), conversationState: stateRepo);
      addTearDown(controller.dispose);
      await controller.load();
      expect(inboxIds(controller), ['dm-new', 'dm-old']);

      final error = await controller.setPinned(
        controller.state.inbox.last,
        true,
      );
      expect(error, isNull);
      expect(inboxIds(controller), ['dm-old', 'dm-new']);
      expect(controller.state.inbox.first.favorite, isTrue);
      expect(stateRepo.calls.single.channelId, 'dm-old');
      expect(stateRepo.calls.single.pinned, isTrue);
      expect(controller.state.inbox.first.pinnedAt, isNotNull);

      await controller.setPinned(controller.state.inbox.first, false);
      expect(inboxIds(controller), ['dm-new', 'dm-old']);
    });

    test(
      'mở lại app: ghim lấy từ máy chủ, không cần dữ liệu trên máy',
      () async {
        final repository = _FakeConversationRepository(
          conversations: [
            _summary(
              id: 'dm-new',
              channelId: 'dm-new',
              updatedAt: DateTime.utc(2026, 11, 2),
            ),
            _summary(
              id: 'dm-old',
              channelId: 'dm-old',
              updatedAt: DateTime.utc(2026, 11, 1),
              pinnedAt: DateTime.utc(2026, 11, 20),
            ),
          ],
        );
        final controller = _controller(
          repository,
          listPrefs: _FakeListPrefsRepository(),
          conversationState: _FakeStateRepository(),
        );
        addTearDown(controller.dispose);
        await controller.load();
        expect(inboxIds(controller), ['dm-old', 'dm-new']);
      },
    );

    test('đánh dấu chưa đọc: hiện số 1, mở hội thoại thì hết', () async {
      final controller = _controller(
        twoChats(),
        listPrefs: _FakeListPrefsRepository(),
      );
      addTearDown(controller.dispose);
      await controller.load();

      controller.setMarkedUnread(controller.state.inbox.first, true);
      expect(controller.state.inbox.first.unreadCount, 1);
      expect(controller.state.unreadBadgeCount(), 1);

      controller.selectConversation(controller.state.inbox.first);
      expect(controller.state.listPrefs.markedUnread, isEmpty);
      expect(controller.state.inbox.first.unreadCount, 0);
    });

    test('đánh dấu đã đọc xoá số chưa đọc trên danh sách', () async {
      final repository = _FakeConversationRepository(
        conversations: [_summary(id: 'dm', channelId: 'dm', unread: 4)],
      );
      final controller = _controller(repository);
      addTearDown(controller.dispose);
      await controller.load();

      controller.setMarkedUnread(controller.state.inbox.single, false);
      expect(controller.state.inbox.single.unreadCount, 0);
      expect(controller.state.unreadBadgeCount(), 0);
    });

    test(
      'ẩn: mất khỏi danh sách, tìm vẫn thấy, tin mới thì hiện lại',
      () async {
        final repository = twoChats();
        final stateRepo = _FakeStateRepository();
        final controller = _controller(
          repository,
          listPrefs: _FakeListPrefsRepository(),
          conversationState: stateRepo,
        );
        addTearDown(controller.dispose);
        await controller.load();

        final target = controller.state.inbox.first;
        expect(await controller.setHidden(target, true), isNull);
        expect(stateRepo.calls.single.hidden, isTrue);
        expect(inboxIds(controller), ['dm-old']);
        expect(
          controller.state.isHiddenOnDevice(
            controller.state.conversations.firstWhere(
              (c) => c.channelId == target.channelId,
            ),
          ),
          isTrue,
        );

        controller.setSearchQuery('Lam');
        expect(inboxIds(controller), contains('dm-new'));
        controller.setSearchQuery('');

        // Có tin mới (hoạt động sau mốc ẩn): tải lại thì hiện.
        final hiddenAt = stateRepo.server['dm-new']!.hiddenAt;
        repository.conversations = [
          _summary(
            id: 'dm-new',
            channelId: 'dm-new',
            updatedAt: hiddenAt!.add(const Duration(minutes: 5)),
            hiddenAt: hiddenAt,
          ),
          repository.conversations.last,
        ];
        await controller.load();
        expect(inboxIds(controller), ['dm-new', 'dm-old']);
      },
    );

    test('gỡ khỏi danh sách: bỏ ghim, bỏ chọn hội thoại đang mở', () async {
      final stateRepo = _FakeStateRepository();
      final controller = _controller(twoChats(), conversationState: stateRepo);
      addTearDown(controller.dispose);
      await controller.load();
      await controller.setPinned(controller.state.inbox.last, true);
      final target = controller.state.inbox.first;
      controller.selectConversation(target);

      expect(await controller.removeFromList(target), isNull);
      expect(inboxIds(controller), ['dm-new']);
      expect(controller.state.selectedConversation, isNull);
      expect(stateRepo.calls.last.pinned, isFalse);
      expect(stateRepo.calls.last.hidden, isTrue);
    });

    test('tắt tiếng cập nhật ngay trên danh sách', () async {
      final controller = _controller(twoChats());
      addTearDown(controller.dispose);
      await controller.load();

      controller.setMutedLocally('dm-old', true);
      expect(
        controller.state.inbox.firstWhere((c) => c.channelId == 'dm-old').muted,
        isTrue,
      );
      expect(
        controller.state.inbox.firstWhere((c) => c.channelId == 'dm-new').muted,
        isFalse,
      );
    });

    test('đọc tuỳ chọn lỗi: danh sách vẫn tải bình thường', () async {
      final controller = _controller(
        twoChats(),
        listPrefs: _FakeListPrefsRepository(failRead: true),
      );
      addTearDown(controller.dispose);
      await controller.load();
      expect(inboxIds(controller), ['dm-new', 'dm-old']);
    });
  });

  group('ghim / ẩn đồng bộ với máy chủ', () {
    _FakeConversationRepository twoChats() => _FakeConversationRepository(
      conversations: [
        _summary(
          id: 'dm-new',
          channelId: 'dm-new',
          updatedAt: DateTime.utc(2026, 11, 2),
        ),
        _summary(
          id: 'dm-old',
          channelId: 'dm-old',
          updatedAt: DateTime.utc(2026, 11, 1),
        ),
      ],
    );
    List<String> ids(ConversationHomeController c) => [
      for (final item in c.state.inbox) item.channelId,
    ];

    test('lỗi mạng: trả ghim về như cũ và báo lỗi', () async {
      final stateRepo = _FakeStateRepository()..failWith = _offline;
      final controller = _controller(twoChats(), conversationState: stateRepo);
      addTearDown(controller.dispose);
      await controller.load();

      final pending = controller.setPinned(controller.state.inbox.last, true);
      // Hiện ngay, chưa chờ máy chủ.
      expect(ids(controller), ['dm-old', 'dm-new']);
      final error = await pending;
      expect(error, contains('kết nối'));
      expect(ids(controller), ['dm-new', 'dm-old']);
      expect(controller.state.inbox.every((c) => !c.favorite), isTrue);
    });

    test('quá 5 ghim: không đổi gì, báo giới hạn', () async {
      final repository = _FakeConversationRepository(
        conversations: [
          for (var i = 0; i < 6; i++)
            _summary(
              id: 'dm-$i',
              channelId: 'dm-$i',
              updatedAt: DateTime.utc(2026, 11, 1, i),
              pinnedAt: i < 5 ? DateTime.utc(2026, 11, 20, i) : null,
            ),
        ],
      );
      final stateRepo = _FakeStateRepository();
      final controller = _controller(repository, conversationState: stateRepo);
      addTearDown(controller.dispose);
      await controller.load();
      final sixth = controller.state.inbox.firstWhere(
        (c) => c.channelId == 'dm-5',
      );
      final error = await controller.setPinned(sixth, true);
      expect(error, contains('tối đa 5'));
      expect(stateRepo.calls, isEmpty);
      expect(controller.state.inbox.where((c) => c.favorite), hasLength(5));
    });

    test(
      'đổi nhanh hai lần: gọi lần lượt, kết quả cuối theo máy chủ',
      () async {
        final stateRepo = _FakeStateRepository()..gate = Completer<void>();
        final controller = _controller(
          twoChats(),
          conversationState: stateRepo,
        );
        addTearDown(controller.dispose);
        await controller.load();
        final target = controller.state.inbox.last;

        final first = controller.setPinned(target, true);
        final second = controller.setPinned(
          controller.state.inbox.first,
          false,
        );
        // Giữa chừng vẫn hiện giá trị người dùng chọn sau cùng.
        expect(controller.state.inbox.every((c) => !c.favorite), isTrue);
        stateRepo.gate!.complete();
        expect(await first, isNull);
        expect(await second, isNull);
        expect(stateRepo.calls.map((c) => c.pinned), [
          true,
          false,
        ], reason: 'hai lệnh gửi đúng thứ tự');
        expect(stateRepo.server['dm-old']!.pinnedAt, isNull);
        expect(controller.state.inbox.every((c) => !c.favorite), isTrue);
      },
    );

    test('đổi nhanh hai lần, lần đầu lỗi: kết quả cuối khớp máy chủ', () async {
      final stateRepo = _FakeStateRepository();
      final controller = _controller(twoChats(), conversationState: stateRepo);
      addTearDown(controller.dispose);
      await controller.load();
      final target = controller.state.inbox.last;

      stateRepo.failWith = _offline;
      stateRepo.gate = Completer<void>();
      final first = controller.setPinned(target, true);
      final second = controller.setPinned(target, false);
      stateRepo.gate!.complete();
      expect(await first, isNotNull);
      expect(await second, isNotNull);
      // Máy chủ chưa từng ghim: danh sách phải không ghim.
      expect(controller.state.inbox.every((c) => !c.favorite), isTrue);
    });

    test('tải lại danh sách khi đang chờ máy chủ: không nhấp nháy', () async {
      final repository = twoChats();
      final stateRepo = _FakeStateRepository()..gate = Completer<void>();
      final controller = _controller(repository, conversationState: stateRepo);
      addTearDown(controller.dispose);
      await controller.load();

      final pending = controller.setPinned(controller.state.inbox.last, true);
      await controller.syncSilently();
      expect(ids(controller), ['dm-old', 'dm-new']);
      stateRepo.gate!.complete();
      await pending;
      expect(ids(controller), ['dm-old', 'dm-new']);
    });

    test('hai thiết bị: ghim / ẩn ở máy khác hiện sau lần đồng bộ', () async {
      final repository = twoChats();
      final controller = _controller(
        repository,
        conversationState: _FakeStateRepository(),
      );
      addTearDown(controller.dispose);
      await controller.load();
      expect(ids(controller), ['dm-new', 'dm-old']);

      // Máy khác (web) vừa ghim dm-old và ẩn dm-new.
      repository.conversations = [
        _summary(
          id: 'dm-new',
          channelId: 'dm-new',
          updatedAt: DateTime.utc(2026, 11, 2),
          hiddenAt: DateTime.utc(2026, 11, 25),
        ),
        _summary(
          id: 'dm-old',
          channelId: 'dm-old',
          updatedAt: DateTime.utc(2026, 11, 1),
          pinnedAt: DateTime.utc(2026, 11, 25),
        ),
      ];
      expect(await controller.syncSilently(), isTrue);
      expect(ids(controller), ['dm-old']);
      expect(controller.state.inbox.single.favorite, isTrue);

      // Bỏ ghim ở web: app thấy mất ghim.
      repository.conversations = [
        _summary(
          id: 'dm-old',
          channelId: 'dm-old',
          updatedAt: DateTime.utc(2026, 11, 1),
        ),
      ];
      await controller.syncSilently();
      expect(controller.state.inbox.single.favorite, isFalse);
    });

    test('xoá phía mình ở máy khác: hội thoại ẩn khỏi danh sách', () async {
      final repository = twoChats();
      repository.conversations = [
        // Máy chủ đặt cả mốc xoá lẫn mốc ẩn khi xoá phía mình.
        _summary(
          id: 'dm-new',
          channelId: 'dm-new',
          updatedAt: DateTime.utc(2026, 11, 2),
          clearedAt: DateTime.utc(2026, 11, 3),
          hiddenAt: DateTime.utc(2026, 11, 3),
        ),
        repository.conversations.last,
      ];
      final controller = _controller(
        repository,
        conversationState: _FakeStateRepository(),
      );
      addTearDown(controller.dispose);
      await controller.load();
      expect(ids(controller), ['dm-old']);
    });

    test('đã xoá phía mình rồi bỏ ẩn: hiện lại như web', () async {
      final repository = twoChats();
      repository.conversations = [
        _summary(
          id: 'dm-new',
          channelId: 'dm-new',
          updatedAt: DateTime.utc(2026, 11, 2),
          clearedAt: DateTime.utc(2026, 11, 3),
          hiddenAt: DateTime.utc(2026, 11, 3),
        ),
        repository.conversations.last,
      ];
      final controller = _controller(
        repository,
        conversationState: _FakeStateRepository(),
      );
      addTearDown(controller.dispose);
      await controller.load();
      final hidden = controller.state.conversations.first;
      expect(controller.state.isHiddenOnDevice(hidden), isTrue);

      expect(await controller.setHidden(hidden, false), isNull);
      expect(ids(controller), ['dm-new', 'dm-old']);
      expect(
        controller.state.isHiddenOnDevice(controller.state.conversations.first),
        isFalse,
      );
    });

    test('lỗi khi ghim: giữ mốc xoá phía mình của hội thoại', () async {
      final cleared = DateTime.utc(2026, 10, 1);
      final repository = twoChats();
      repository.conversations = [
        _summary(
          id: 'dm-new',
          channelId: 'dm-new',
          updatedAt: DateTime.utc(2026, 11, 2),
          clearedAt: cleared,
        ),
        repository.conversations.last,
      ];
      final stateRepo = _FakeStateRepository()..failWith = _offline;
      final controller = _controller(repository, conversationState: stateRepo);
      addTearDown(controller.dispose);
      await controller.load();

      expect(
        await controller.setPinned(controller.state.conversations.first, true),
        isNotNull,
      );
      final item = controller.state.conversations.firstWhere(
        (c) => c.channelId == 'dm-new',
      );
      expect(item.pinnedAt, isNull);
      expect(item.clearedAt, cleared);
    });

    test('máy chủ cũ chưa có API (404 không mã): ghim / ẩn lưu trên máy, '
        'không báo lỗi, không gọi lại máy chủ', () async {
      final prefsRepo = _FakeListPrefsRepository();
      final stateRepo = _FakeStateRepository()..failWith = _missingApi;
      final controller = _controller(
        twoChats(),
        listPrefs: prefsRepo,
        conversationState: stateRepo,
      );
      addTearDown(controller.dispose);
      await controller.load();

      expect(
        await controller.setPinned(controller.state.inbox.last, true),
        isNull,
      );
      expect(ids(controller), ['dm-old', 'dm-new']);
      expect(controller.state.inbox.first.favorite, isTrue);
      expect(prefsRepo.saved['me:workspace-1']!.pinned, {'dm-old'});
      expect(stateRepo.calls, hasLength(1));

      expect(
        await controller.setHidden(controller.state.inbox.last, true),
        isNull,
      );
      expect(ids(controller), ['dm-old']);
      expect(stateRepo.calls, hasLength(1));

      // Tải lại danh sách: ghim / ẩn trên máy vẫn còn.
      await controller.syncSilently();
      expect(ids(controller), ['dm-old']);
      expect(controller.state.inbox.single.favorite, isTrue);
    });

    test('máy chủ cũ: ghim / ẩn cũ trên máy được giữ, không bị xoá', () async {
      final prefsRepo = _FakeListPrefsRepository()
        ..saved['me:workspace-1'] = ConversationListPrefs(
          pinned: const {'dm-old'},
          hiddenAt: {'dm-new': DateTime.utc(2026, 11, 2)},
        );
      final stateRepo = _FakeStateRepository()..failWith = _missingApi;
      final controller = _controller(
        twoChats(),
        listPrefs: prefsRepo,
        conversationState: stateRepo,
      );
      addTearDown(controller.dispose);
      await controller.load();
      await Future<void>.delayed(Duration.zero);

      expect(prefsRepo.saved['me:workspace-1']!.pinned, {'dm-old'});
      expect(controller.state.listPrefs.hasLegacyState, isTrue);
      expect(ids(controller), ['dm-old']);
      expect(controller.state.inbox.single.favorite, isTrue);

      // Lần tải sau không thử đẩy lại trong phiên này.
      await controller.syncSilently();
      await Future<void>.delayed(Duration.zero);
      expect(stateRepo.calls, hasLength(1));
    });

    test('chuyển ghim cũ: chỉ CHANNEL_NOT_FOUND mới bỏ mục đó', () async {
      final prefsRepo = _FakeListPrefsRepository()
        ..saved['me:workspace-1'] = const ConversationListPrefs(
          pinned: {'dm-old'},
        );
      final stateRepo = _FakeStateRepository()
        ..failWith = const Failure(
          kind: FailureKind.notFound,
          message: 'Không tìm thấy kênh.',
          code: 'CHANNEL_NOT_FOUND',
        );
      final controller = _controller(
        twoChats(),
        listPrefs: prefsRepo,
        conversationState: stateRepo,
      );
      addTearDown(controller.dispose);
      await controller.load();
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.listPrefs.hasLegacyState, isFalse);
    });

    test(
      'đổi tài khoản mà đọc tuỳ chọn lỗi: không giữ của tài khoản trước',
      () async {
        var userId = 'me';
        final prefsRepo = _FakeListPrefsRepository()
          ..saved['me:workspace-1'] = const ConversationListPrefs(
            pinned: {'dm-old'},
            markedUnread: {'dm-new'},
          );
        final controller = _controller(
          twoChats(),
          listPrefs: prefsRepo,
          currentUserId: () => userId,
        );
        addTearDown(controller.dispose);
        await controller.load();
        expect(controller.state.inbox.first.channelId, 'dm-old');
        expect(controller.state.inbox.first.favorite, isTrue);

        userId = 'other';
        prefsRepo.failRead = true;
        await controller.syncSilently();
        expect(controller.state.listPrefs.isEmpty, isTrue);
        expect(ids(controller), ['dm-new', 'dm-old']);
        expect(controller.state.inbox.any((c) => c.favorite), isFalse);
        expect(controller.state.unreadBadgeCount(), 0);
      },
    );

    test('ghim cũ trên máy được đẩy lên máy chủ đúng một lần', () async {
      final prefsRepo = _FakeListPrefsRepository()
        ..saved['me:workspace-1'] = ConversationListPrefs(
          pinned: const {'dm-old', 'da-xoa'},
          hiddenAt: {'dm-new': DateTime.utc(2026, 11, 2)},
          markedUnread: const {'dm-old'},
        );
      final stateRepo = _FakeStateRepository();
      final controller = _controller(
        twoChats(),
        listPrefs: prefsRepo,
        conversationState: stateRepo,
      );
      addTearDown(controller.dispose);
      await controller.load();
      await Future<void>.delayed(Duration.zero);

      expect(
        stateRepo.calls.map((c) => '${c.channelId}:${c.pinned}:${c.hidden}'),
        ['dm-old:true:null', 'dm-new:null:true'],
      );
      final saved = prefsRepo.saved['me:workspace-1']!;
      expect(saved.hasLegacyState, isFalse);
      expect(saved.markedUnread, {'dm-old'});

      // Lần tải sau (và mở app lại) không đẩy nữa.
      await controller.syncSilently();
      final again = _controller(
        twoChats(),
        listPrefs: prefsRepo,
        conversationState: stateRepo,
      );
      addTearDown(again.dispose);
      await again.load();
      await Future<void>.delayed(Duration.zero);
      expect(stateRepo.calls, hasLength(2));
    });

    test('chuyển ghim cũ khi mất mạng: giữ nguyên, thử lại lần sau', () async {
      final prefsRepo = _FakeListPrefsRepository()
        ..saved['me:workspace-1'] = const ConversationListPrefs(
          pinned: {'dm-old'},
        );
      final stateRepo = _FakeStateRepository()..failWith = _offline;
      final controller = _controller(
        twoChats(),
        listPrefs: prefsRepo,
        conversationState: stateRepo,
      );
      addTearDown(controller.dispose);
      await controller.load();
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.listPrefs.pinned, {'dm-old'});
      expect(prefsRepo.saved['me:workspace-1']!.pinned, {'dm-old'});

      stateRepo.failWith = null;
      await controller.syncSilently();
      await Future<void>.delayed(Duration.zero);
      expect(stateRepo.server['dm-old']!.pinnedAt, isNotNull);
      expect(controller.state.listPrefs.hasLegacyState, isFalse);
      expect(ids(controller).first, 'dm-old');
    });

    test('chuyển ghim cũ không đè ghim đã có ở máy chủ', () async {
      final serverPin = DateTime.utc(2026, 11, 20);
      final repository = _FakeConversationRepository(
        conversations: [
          _summary(
            id: 'dm-old',
            channelId: 'dm-old',
            updatedAt: DateTime.utc(2026, 11, 1),
            pinnedAt: serverPin,
          ),
        ],
      );
      final prefsRepo = _FakeListPrefsRepository()
        ..saved['me:workspace-1'] = const ConversationListPrefs(
          pinned: {'dm-old'},
        );
      final stateRepo = _FakeStateRepository();
      final controller = _controller(
        repository,
        listPrefs: prefsRepo,
        conversationState: stateRepo,
      );
      addTearDown(controller.dispose);
      await controller.load();
      await Future<void>.delayed(Duration.zero);
      expect(stateRepo.calls, isEmpty);
      expect(controller.state.inbox.single.pinnedAt, serverPin);
      expect(controller.state.listPrefs.hasLegacyState, isFalse);
    });

    test(
      'chuyển ghim cũ vượt giới hạn: bỏ phần dư, vẫn xong một lần',
      () async {
        final repository = _FakeConversationRepository(
          conversations: [
            for (var i = 0; i < 2; i++)
              _summary(
                id: 'dm-$i',
                channelId: 'dm-$i',
                updatedAt: DateTime.utc(2026, 11, 1, i),
              ),
          ],
        );
        final prefsRepo = _FakeListPrefsRepository()
          ..saved['me:workspace-1'] = const ConversationListPrefs(
            pinned: {'dm-0', 'dm-1'},
          );
        final stateRepo = _FakeStateRepository()
          ..failWith = const Failure(
            kind: FailureKind.conflict,
            message: 'Chỉ ghim được tối đa 5 hội thoại.',
            code: 'CONVERSATION_PIN_LIMIT',
          );
        final controller = _controller(
          repository,
          listPrefs: prefsRepo,
          conversationState: stateRepo,
        );
        addTearDown(controller.dispose);
        await controller.load();
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.listPrefs.hasLegacyState, isFalse);
      },
    );

    // Để các lệnh chuyển chạy ngầm chạy hết.
    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('chuyển dở: mục đã lên máy chủ không bị đẩy lại ở lần sau', () async {
      final prefsRepo = _FakeListPrefsRepository()
        ..saved['me:workspace-1'] = ConversationListPrefs(
          pinned: const {'dm-old'},
          hiddenAt: {'dm-new': DateTime.utc(2026, 11, 2)},
        );
      final stateRepo = _FakeStateRepository()..failFor['dm-new'] = _offline;
      final controller = _controller(
        twoChats(),
        listPrefs: prefsRepo,
        conversationState: stateRepo,
      );
      addTearDown(controller.dispose);
      await controller.load();
      await settle();
      expect(stateRepo.server['dm-old']!.pinnedAt, isNotNull);
      final saved = prefsRepo.saved['me:workspace-1']!;
      expect(saved.pinned, isEmpty, reason: 'mục xong thì ghi ngay');
      expect(saved.hiddenAt.keys, ['dm-new']);

      // Bỏ ghim trên web (danh sách trả về không còn ghim) rồi đồng bộ lại.
      stateRepo.server.remove('dm-old');
      stateRepo.calls.clear();
      await controller.syncSilently();
      await settle();
      expect(stateRepo.calls.map((c) => c.channelId), ['dm-new']);
      expect(stateRepo.server['dm-old'], isNull);
    });

    test('mục máy chủ đã ghim sẵn: bỏ bản cũ ngay dù mục khác lỗi', () async {
      final repository = twoChats();
      repository.conversations = [
        repository.conversations.first,
        _summary(
          id: 'dm-old',
          channelId: 'dm-old',
          updatedAt: DateTime.utc(2026, 11, 1),
          pinnedAt: DateTime.utc(2026, 11, 20),
        ),
      ];
      final prefsRepo = _FakeListPrefsRepository()
        ..saved['me:workspace-1'] = const ConversationListPrefs(
          pinned: {'dm-old', 'dm-new'},
        );
      final stateRepo = _FakeStateRepository()..failFor['dm-new'] = _offline;
      final controller = _controller(
        repository,
        listPrefs: prefsRepo,
        conversationState: stateRepo,
      );
      addTearDown(controller.dispose);
      await controller.load();
      await settle();
      expect(prefsRepo.saved['me:workspace-1']!.pinned, {'dm-new'});
    });

    test('đóng danh sách giữa lúc chuyển: mục đã xong vẫn được ghi', () async {
      final prefsRepo = _FakeListPrefsRepository()
        ..saved['me:workspace-1'] = const ConversationListPrefs(
          pinned: {'dm-old', 'dm-new'},
        );
      final stateRepo = _FakeStateRepository()
        ..gateFor['dm-old'] = Completer<void>();
      final controller = _controller(
        twoChats(),
        listPrefs: prefsRepo,
        conversationState: stateRepo,
      );
      await controller.load();
      controller.dispose();
      stateRepo.gateFor['dm-old']!.complete();
      await settle();
      expect(stateRepo.calls, hasLength(1));
      expect(prefsRepo.saved['me:workspace-1']!.pinned, {'dm-new'});
    });

    test('bỏ ghim mục chưa tới lượt chuyển: không bị ghim lại', () async {
      final prefsRepo = _FakeListPrefsRepository()
        ..saved['me:workspace-1'] = const ConversationListPrefs(
          pinned: {'dm-new', 'dm-old'},
        );
      final stateRepo = _FakeStateRepository()
        ..gateFor['dm-new'] = Completer<void>();
      final controller = _controller(
        twoChats(),
        listPrefs: prefsRepo,
        conversationState: stateRepo,
      );
      addTearDown(controller.dispose);
      await controller.load();
      expect(stateRepo.calls.single.channelId, 'dm-new');

      // Đang chờ lệnh của dm-new thì người dùng bỏ ghim dm-old.
      final old = controller.state.conversations.firstWhere(
        (c) => c.channelId == 'dm-old',
      );
      expect(await controller.setPinned(old, false), isNull);
      stateRepo.gateFor['dm-new']!.complete();
      await settle();

      expect(
        stateRepo.calls.where((c) => c.channelId == 'dm-old').single.pinned,
        isFalse,
      );
      expect(stateRepo.server['dm-old']!.pinnedAt, isNull);
      expect(controller.state.listPrefs.hasLegacyState, isFalse);
    });

    test(
      'bỏ ghim đúng mục đang chuyển: lệnh chạy sau, không ghim lại',
      () async {
        final prefsRepo = _FakeListPrefsRepository()
          ..saved['me:workspace-1'] = const ConversationListPrefs(
            pinned: {'dm-old'},
          );
        final stateRepo = _FakeStateRepository()
          ..gateFor['dm-old'] = Completer<void>();
        final controller = _controller(
          twoChats(),
          listPrefs: prefsRepo,
          conversationState: stateRepo,
        );
        addTearDown(controller.dispose);
        await controller.load();

        final pending = controller.setPinned(
          controller.state.inbox.first,
          false,
        );
        await settle();
        expect(stateRepo.calls, hasLength(1), reason: 'phải chờ lệnh chuyển');
        expect(ids(controller), ['dm-new', 'dm-old']);
        stateRepo.gateFor['dm-old']!.complete();
        expect(await pending, isNull);
        expect(stateRepo.calls.map((c) => c.pinned), [true, false]);
        expect(controller.state.inbox.any((c) => c.favorite), isFalse);
      },
    );

    test('ẩn mục có ghim cũ chưa chuyển: không bị ghim lại', () async {
      final prefsRepo = _FakeListPrefsRepository()
        ..saved['me:workspace-1'] = const ConversationListPrefs(
          pinned: {'dm-new', 'dm-old'},
        );
      final stateRepo = _FakeStateRepository()
        ..gateFor['dm-new'] = Completer<void>();
      final controller = _controller(
        twoChats(),
        listPrefs: prefsRepo,
        conversationState: stateRepo,
      );
      addTearDown(controller.dispose);
      await controller.load();
      final old = controller.state.conversations.firstWhere(
        (c) => c.channelId == 'dm-old',
      );
      expect(await controller.setHidden(old, true), isNull);
      stateRepo.gateFor['dm-new']!.complete();
      await settle();
      expect(stateRepo.server['dm-old']!.pinnedAt, isNull);
      expect(ids(controller), ['dm-new']);
    });

    test(
      'máy chủ có mốc ẩn hết hiệu lực: lần ẩn cũ trên máy vẫn được đẩy',
      () async {
        final repository = twoChats();
        repository.conversations = [
          _summary(
            id: 'dm-new',
            channelId: 'dm-new',
            updatedAt: DateTime.utc(2026, 11, 2),
            hiddenAt: DateTime.utc(2026, 10, 1),
          ),
          repository.conversations.last,
        ];
        final stateRepo = _FakeStateRepository();
        final controller = _controller(
          repository,
          listPrefs: _FakeListPrefsRepository()
            ..saved['me:workspace-1'] = ConversationListPrefs(
              hiddenAt: {'dm-new': DateTime.utc(2026, 11, 2)},
            ),
          conversationState: stateRepo,
        );
        addTearDown(controller.dispose);
        await controller.load();
        await settle();
        expect(stateRepo.calls.single.hidden, isTrue);
        expect(controller.state.listPrefs.hasLegacyState, isFalse);
        expect(ids(controller), ['dm-old']);
      },
    );

    test(
      'hội thoại từng ẩn rồi hiện lại: ẩn lần nữa mất ngay, ghim thì không',
      () async {
        final repository = twoChats();
        repository.conversations = [
          _summary(
            id: 'dm-new',
            channelId: 'dm-new',
            updatedAt: DateTime.utc(2026, 11, 2),
            hiddenAt: DateTime.utc(2026, 10, 1),
          ),
          repository.conversations.last,
        ];
        final stateRepo = _FakeStateRepository()..gate = Completer<void>();
        final controller = _controller(
          repository,
          conversationState: stateRepo,
        );
        addTearDown(controller.dispose);
        await controller.load();

        final pin = controller.setPinned(controller.state.inbox.first, true);
        expect(ids(controller), ['dm-new', 'dm-old']);
        final hide = controller.setHidden(controller.state.inbox.first, true);
        expect(ids(controller), ['dm-old'], reason: 'chưa chờ máy chủ');
        stateRepo.gate!.complete();
        expect(await pin, isNull);
        expect(await hide, isNull);
        expect(ids(controller), ['dm-old']);
      },
    );

    test(
      'danh sách tải trước khi ghim về sau khi ghim xong: giữ ghim',
      () async {
        final repository = twoChats();
        final stateRepo = _FakeStateRepository();
        final controller = _controller(
          repository,
          conversationState: stateRepo,
        );
        addTearDown(controller.dispose);
        await controller.load();

        repository.listGate = Completer<void>();
        final sync = controller.syncSilently();
        await settle();
        expect(
          await controller.setPinned(controller.state.inbox.last, true),
          isNull,
        );
        repository.listGate!.complete();
        await sync;
        expect(ids(controller), ['dm-old', 'dm-new']);
        expect(
          controller.state.inbox.first.pinnedAt,
          stateRepo.server['dm-old']!.pinnedAt,
        );

        // Lần tải bắt đầu sau đó thì theo máy chủ (đã bỏ ghim ở web).
        repository.listGate = null;
        await controller.syncSilently();
        expect(ids(controller), ['dm-new', 'dm-old']);
      },
    );

    test('biết ghim / ẩn lưu ở máy chủ hay chỉ trên máy', () async {
      final stateRepo = _FakeStateRepository();
      final controller = _controller(twoChats(), conversationState: stateRepo);
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.savesStateOnServer, isNull);
      await controller.setPinned(controller.state.inbox.last, true);
      expect(controller.savesStateOnServer, isTrue);

      final old = _controller(
        twoChats(),
        conversationState: _FakeStateRepository()..failWith = _missingApi,
      );
      addTearDown(old.dispose);
      await old.load();
      await old.setPinned(old.state.inbox.last, true);
      expect(old.savesStateOnServer, isFalse);
    });
  });
}

final class _FakeListPrefsRepository
    implements ConversationListPrefsRepository {
  _FakeListPrefsRepository({this.failRead = false});

  bool failRead;
  final Map<String, ConversationListPrefs> saved = {};

  @override
  Future<ConversationListPrefs> read({
    required String userId,
    required String workspaceId,
  }) async {
    if (failRead) throw StateError('hỏng bộ nhớ');
    return saved['$userId:$workspaceId'] ?? ConversationListPrefs.empty;
  }

  @override
  Future<void> save({
    required String userId,
    required String workspaceId,
    required ConversationListPrefs prefs,
  }) async {
    saved['$userId:$workspaceId'] = prefs;
  }
}

/// Máy chủ giả: giữ ghim / ẩn từng kênh, ghi lại mọi lệnh gọi; có thể báo lỗi
/// hoặc chặn lệnh gọi cho tới khi test cho chạy tiếp.
final class _FakeStateRepository implements ConversationStateRepository {
  final Map<String, ConversationUserState> server = {};
  final List<({String channelId, bool? pinned, bool? hidden})> calls = [];
  Failure? failWith;
  Completer<void>? gate;

  /// Lỗi / cổng chặn riêng cho từng kênh (ưu tiên hơn [failWith] / [gate]).
  final Map<String, Failure> failFor = {};
  final Map<String, Completer<void>> gateFor = {};
  DateTime clock = DateTime.utc(2026, 12, 1, 8);

  @override
  Future<Result<ConversationUserState>> update({
    required String workspaceId,
    required String channelId,
    bool? pinned,
    bool? hidden,
  }) async {
    calls.add((channelId: channelId, pinned: pinned, hidden: hidden));
    final hold = gateFor[channelId] ?? gate;
    if (hold != null) await hold.future;
    final fail = failFor[channelId] ?? failWith;
    if (fail != null) return FailureResult(fail);
    clock = clock.add(const Duration(minutes: 1));
    final old = server[channelId];
    final next = ConversationUserState(
      channelId: channelId,
      // Như máy chủ: ẩn thì bỏ ghim, mốc ẩn là lúc ẩn gần nhất.
      pinnedAt: hidden == true
          ? null
          : pinned == null
          ? old?.pinnedAt
          : (pinned ? old?.pinnedAt ?? clock : null),
      hiddenAt: hidden == null ? old?.hiddenAt : (hidden ? clock : null),
      clearedAt: old?.clearedAt,
    );
    server[channelId] = next;
    return Success(next);
  }
}

const _offline = Failure(kind: FailureKind.network, message: 'Không có mạng.');

/// Máy chủ cũ chưa có đường dẫn: 404 không kèm mã lỗi.
const _missingApi = Failure(
  kind: FailureKind.notFound,
  message: 'Không tìm thấy dữ liệu.',
);

final class _FakeRealtimeRepository implements ConversationRealtimeRepository {
  final _events = StreamController<ConversationRealtimeEvent>.broadcast();
  final watched = <Set<String>>[];
  final watchedOk = <Set<String>>[];
  bool ready = true;

  void emitMessage(
    String channelId, {
    required String id,
    String senderId = 'u-2',
    String body = 'Chào',
    bool isSecret = false,
    DateTime? at,
  }) {
    _events.add(
      ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.messageCreated,
        workspaceId: 'workspace-1',
        channelId: channelId,
        message: ChatMessage(
          id: id,
          workspaceId: 'workspace-1',
          channelId: channelId,
          kind: 'text',
          body: body,
          createdAt: at ?? DateTime.utc(2026, 11, 16, 9),
          senderId: senderId,
          isSecret: isSecret,
        ),
      ),
    );
  }

  void emitDeleted(String channelId, String messageId) {
    _events.add(
      ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.messageDeleted,
        workspaceId: 'workspace-1',
        channelId: channelId,
        messageId: messageId,
      ),
    );
  }

  void emit(ConversationRealtimeEventType type, String channelId) {
    _events.add(
      ConversationRealtimeEvent(
        type: type,
        workspaceId: 'workspace-1',
        channelId: channelId,
      ),
    );
  }

  @override
  Stream<ConversationRealtimeEvent>? watchChannels({
    required String workspaceId,
    required Iterable<String> channelIds,
  }) {
    watched.add(channelIds.toSet());
    if (!ready) return null;
    watchedOk.add(channelIds.toSet());
    return _events.stream;
  }

  @override
  Stream<ConversationRealtimeEvent> subscribeToUser({
    required String workspaceId,
  }) => _events.stream;

  @override
  Stream<ConversationRealtimeEvent> subscribeToChannel({
    required String workspaceId,
    required String channelId,
  }) => _events.stream;

  @override
  Future<void> sendTyping({
    required String workspaceId,
    required String channelId,
    required bool isTyping,
  }) async {}

  @override
  Future<bool> ensureConnected({
    required String workspaceId,
    Duration timeout = const Duration(seconds: 5),
  }) async => true;

  @override
  Future<void> disconnect() async {}
}

ConversationHomeController _controller(
  _FakeConversationRepository repository, {
  bool automationEnabled = false,
  ConversationRealtimeRepository? realtime,
  String? Function()? currentUserId,
  ConversationListPrefsRepository? listPrefs,
  ConversationStateRepository? conversationState,
}) {
  return ConversationHomeController(
    listPrefs: listPrefs,
    conversationState: conversationState,
    workspaceId: 'workspace-1',
    loadConversationHomeUseCase: LoadConversationHomeUseCase(
      conversationRepository: repository,
      workspaceSessionRepository: const _FakeWorkspaceSessionRepository(),
    ),
    openDirectConversationUseCase: OpenDirectConversationUseCase(repository),
    openPrivateChannelSessionUseCase: OpenPrivateChannelSessionUseCase(
      repository,
    ),
    automationEnabled: automationEnabled,
    realtime: realtime,
    currentUserId: currentUserId ?? () => 'me',
  );
}

ConversationSummary _summary({
  required String id,
  required String channelId,
  ConversationKind kind = ConversationKind.direct,
  MembershipStatus membership = MembershipStatus.active,
  int unread = 0,
  bool isAutomation = false,
  bool privateSessionMode = false,
  String? sessionChannelId,
  String? slug,
  DateTime? updatedAt,
  DateTime? pinnedAt,
  DateTime? hiddenAt,
  DateTime? clearedAt,
}) {
  return ConversationSummary(
    id: id,
    workspaceId: 'workspace-1',
    channelId: channelId,
    kind: kind,
    title: kind == ConversationKind.direct ? 'Lam Đức' : 'Thông báo chung',
    preview: 'Tin nhắn mới',
    updatedAt: updatedAt ?? DateTime.utc(2026, 7, 16),
    unreadCount: unread,
    channelVisibility: kind == ConversationKind.direct
        ? ChannelVisibility.direct
        : ChannelVisibility.public,
    membershipStatus: membership,
    isAutomation: isAutomation,
    privateSessionMode: privateSessionMode,
    sessionChannelId: sessionChannelId,
    slug: slug,
    favorite: pinnedAt != null,
    pinnedAt: pinnedAt,
    hiddenAt: hiddenAt,
    clearedAt: clearedAt,
  );
}

final class _FakeWorkspaceSessionRepository
    implements WorkspaceSessionRepository {
  const _FakeWorkspaceSessionRepository();

  @override
  Future<String?> readActiveWorkspaceId() async => 'workspace-1';

  @override
  Future<void> resetRuntimeForSwitch({
    required String? previousWorkspaceId,
    required String nextWorkspaceId,
  }) async {}

  @override
  Future<void> saveActiveWorkspaceId(String workspaceId) async {}
}

final class _FakeConversationRepository implements ConversationRepository {
  _FakeConversationRepository({
    this.conversations = const [],
    this.channels = const [],
    this.members = const [],
  });

  List<ConversationSummary> conversations;
  List<ConversationSummary> channels;
  List<ContactSummary> members;
  int channelLoads = 0;
  int contactLoads = 0;

  /// Chặn lần tải danh sách: dữ liệu đã chụp nhưng về muộn.
  Completer<void>? listGate;

  @override
  Future<Result<List<ConversationSummary>>> listDirectConversations({
    required String workspaceId,
  }) async {
    final snapshot = conversations;
    await listGate?.future;
    return Success(snapshot);
  }

  @override
  Future<Result<List<ConversationSummary>>> listChannels({
    required String workspaceId,
  }) async {
    channelLoads++;
    return Success(channels);
  }

  @override
  Future<Result<List<ContactSummary>>> listContacts() async {
    contactLoads++;
    return const Success([]);
  }

  @override
  Future<Result<List<ContactSummary>>> listContactRequests({
    String status = 'all',
  }) async {
    return const Success([]);
  }

  @override
  Future<Result<List<ContactSummary>>> listWorkspaceMembers({
    required String workspaceId,
  }) async {
    return Success(members);
  }

  @override
  Future<Result<List<PresenceSummary>>> listPresence({
    required String workspaceId,
  }) async {
    return const Success([]);
  }

  @override
  Future<Result<ChannelMember>> addMember({
    required String workspaceId,
    required String channelId,
    required String userId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<ChannelMember>> approveJoinRequest({
    required String workspaceId,
    required String channelId,
    required String userId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<ConversationSummary>> createChannel({
    required String workspaceId,
    required String slug,
    required String name,
    required String description,
    required ChannelVisibility visibility,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<ConversationSummary>> createDirectConversation({
    required String workspaceId,
    required List<String> participantIds,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<ConversationSummary>> getChannel({
    required String workspaceId,
    required String channelId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<List<ChannelFile>>> listFiles({
    required String workspaceId,
    int limit = 40,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<List<ChannelMember>>> listJoinRequests({
    required String workspaceId,
    required String channelId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<List<ChannelMember>>> listMembers({
    required String workspaceId,
    required String channelId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<List<ChatMessage>>> listMessages({
    required String workspaceId,
    required String channelId,
    int limit = 50,
    String? beforeId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<List<ChatMessage>>> listPins({
    required String workspaceId,
    required String channelId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<void>> markRead({
    required String workspaceId,
    required String channelId,
    required String lastReadMessageId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<ConversationSummary>> openPrivateSession({
    required String workspaceId,
    required String channelId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<ChannelMember>> requestJoinChannel({
    required String workspaceId,
    required String channelId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<void>> rejectJoinRequest({
    required String workspaceId,
    required String channelId,
    required String userId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<List<ChatMessage>>> searchMessages({
    required String workspaceId,
    required String query,
    String? channelId,
    String? senderId,
    String? kind,
    DateTime? dateFrom,
    DateTime? dateTo,
    int limit = 30,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<MessagePage>> searchMessagePage({
    required String workspaceId,
    required String query,
    String? channelId,
    String? senderId,
    String? kind,
    DateTime? dateFrom,
    DateTime? dateTo,
    int limit = 30,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<MessagePage>> listMessagePage({
    required String workspaceId,
    required String channelId,
    int limit = 50,
    String? beforeId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<MessagePage>> listThread({
    required String workspaceId,
    required String channelId,
    required String messageId,
    int limit = 50,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<ChatMessage>> sendMessage({
    required String workspaceId,
    required String channelId,
    required String body,
    String? clientMessageId,
    String? parentId,
    bool silent = false,
    Map<String, Object?> metadata = const {},
    List<String> mentionedUserIds = const [],
    bool noLinkPreview = false,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<ChatMessage>> editMessage({
    required String workspaceId,
    required String channelId,
    required String messageId,
    required String body,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<void>> deleteMessage({
    required String workspaceId,
    required String channelId,
    required String messageId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<ChatMessage>> addReaction({
    required String workspaceId,
    required String channelId,
    required String messageId,
    required String emoji,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<ChatMessage>> removeReaction({
    required String workspaceId,
    required String channelId,
    required String messageId,
    required String emoji,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<ChatMessage>> pinMessage({
    required String workspaceId,
    required String channelId,
    required String messageId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<void>> unpinMessage({
    required String workspaceId,
    required String channelId,
    required String messageId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<ChatMessage>> forwardMessage({
    required String workspaceId,
    required String channelId,
    required String messageId,
    required String targetChannelId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Result<void>> updatePresence({
    required String workspaceId,
    required String deviceId,
    required ConversationPresence status,
    required String platform,
  }) {
    throw UnimplementedError();
  }
}
