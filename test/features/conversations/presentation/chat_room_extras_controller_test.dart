import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/flavor/app_config.dart';
import 'package:webtui_chat/app/flavor/app_flavor.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/auth/application/legal_acceptance_access_policy.dart';
import 'package:webtui_chat/features/auth/application/use_cases/current_user_id_use_case.dart';
import 'package:webtui_chat/features/auth/domain/repositories/auth_token_repository.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/message_media_uploader.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/message_outbox_use_cases.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_realtime_event.dart';
import 'package:webtui_chat/features/conversations/domain/entities/link_preview.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_extras.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_outbox_item.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/call_repository.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/conversation_repository.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/message_attachment_repository.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/message_extras_repository.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/message_outbox_repository.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/rich_message_repository.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/chat_room_controller.dart';
import 'package:webtui_chat/features/profile/domain/repositories/profile_repository.dart';

const _scope = ChatRoomScope(
  workspaceId: 'ws-1',
  channelId: 'ch-1',
  title: 'Nhóm thử',
);

ChatMessage _msg(String id, int minute, {String sender = 'u-2'}) => ChatMessage(
  id: id,
  workspaceId: 'ws-1',
  channelId: 'ch-1',
  kind: 'text',
  body: 'tin $id',
  createdAt: DateTime.utc(2026, 12, 5, 8, minute),
  senderId: sender,
);

void main() {
  late _Repo repo;
  late _Extras extras;
  late _Realtime realtime;

  Future<ProviderContainer> open() async {
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig(
            flavor: AppFlavor.dev,
            apiBaseUri: Uri.parse('http://localhost:8080'),
            wsBaseUri: Uri.parse('ws://localhost:8080/ws'),
          ),
        ),
        legalAcceptanceAccessPolicyProvider.overrideWithValue(
          LegalAcceptanceAccessPolicy()..markComplete(),
        ),
        resolveCurrentUserIdUseCaseProvider.overrideWithValue(
          ResolveCurrentUserIdUseCase(
            readAccessToken: () async => null,
            loadProfileUserId: () async => 'me',
          ),
        ),
        conversationRepositoryProvider.overrideWithValue(repo),
        messageExtrasRepositoryProvider.overrideWithValue(extras),
        conversationRealtimeRepositoryProvider.overrideWithValue(realtime),
        conversationDraftRepositoryProvider.overrideWithValue(_Drafts()),
        messageOutboxRepositoryProvider.overrideWithValue(_Outbox()),
        enqueueMessageOutboxUseCaseProvider.overrideWithValue(
          EnqueueMessageOutboxUseCase(
            repository: _Outbox(),
            instanceScopeId: 'test',
          ),
        ),
        messageMediaUploaderProvider.overrideWithValue(_Stub()),
        messageAttachmentRepositoryProvider.overrideWithValue(_Stub()),
        messageAttachmentPickerRepositoryProvider.overrideWithValue(_Stub()),
        messageVoiceRecorderRepositoryProvider.overrideWithValue(_Stub()),
        callRepositoryProvider.overrideWithValue(_Stub()),
        richMessageRepositoryProvider.overrideWithValue(_Stub()),
        authTokenRepositoryProvider.overrideWithValue(_Stub()),
        profileRepositoryProvider.overrideWithValue(_Stub()),
      ],
    );
    addTearDown(container.dispose);
    container.listen(chatRoomControllerProvider(_scope), (_, _) {});
    await container.read(chatRoomControllerProvider(_scope).notifier).load();
    return container;
  }

  ChatRoomState read(ProviderContainer c) =>
      c.read(chatRoomControllerProvider(_scope));
  ChatRoomController ctrl(ProviderContainer c) =>
      c.read(chatRoomControllerProvider(_scope).notifier);

  setUp(() {
    repo = _Repo();
    extras = _Extras(repo.events);
    realtime = _Realtime();
  });

  group('vạch tin chưa đọc', () {
    test(
      'mốc nằm trong trang mới nhất: vạch trước tin đầu của người khác',
      () async {
        repo.latest = [
          _msg('m-4', 4),
          _msg('m-3', 3, sender: 'me'),
          _msg('m-2', 2),
          _msg('m-1', 1),
        ];
        extras.marker = const ChannelReadMarker(lastReadMessageId: 'm-2');
        final c = await open();
        expect(read(c).unreadAnchorId, 'm-4');
        expect(read(c).hasNewer, isFalse);
        expect(extras.afterCalls, isEmpty);
      },
    );

    test('đã đọc hết: không có vạch, mở ở cuối', () async {
      repo.latest = [_msg('m-2', 2), _msg('m-1', 1)];
      extras.marker = const ChannelReadMarker(lastReadMessageId: 'm-2');
      final c = await open();
      expect(read(c).unreadAnchorId, isNull);
    });

    test(
      'tin chưa đọc ngoài trang mới nhất: tải after_id, rồi tải tiếp / về cuối',
      () async {
        repo.latest = [_msg('m-90', 50), _msg('m-89', 49)];
        repo.latestHasMore = true;
        extras.marker = const ChannelReadMarker(lastReadMessageId: 'm-10');
        extras.afterPages['m-10'] = MessagePage(
          messages: [_msg('m-12', 12), _msg('m-11', 11)],
          hasMore: true,
        );
        final c = await open();
        expect(extras.afterCalls, ['m-10']);
        expect(read(c).messages.map((m) => m.id), ['m-11', 'm-12']);
        expect(read(c).unreadAnchorId, 'm-11');
        expect(read(c).hasNewer, isTrue);
        expect(read(c).nextCursor, 'm-11');
        expect(read(c).hasMore, isTrue);

        extras.afterPages['m-12'] = MessagePage(
          messages: [_msg('m-13', 13)],
          hasMore: false,
        );
        await ctrl(c).loadNewer();
        expect(read(c).messages.map((m) => m.id), ['m-11', 'm-12', 'm-13']);
        expect(read(c).hasNewer, isFalse);
      },
    );

    test('nút ↓ ở đoạn giữa: tải lại trang mới nhất', () async {
      repo.latest = [_msg('m-90', 50)];
      repo.latestHasMore = true;
      extras.marker = const ChannelReadMarker(lastReadMessageId: 'm-10');
      extras.afterPages['m-10'] = MessagePage(
        messages: [_msg('m-11', 11)],
        hasMore: true,
      );
      final c = await open();
      expect(await ctrl(c).jumpToLatest(), isTrue);
      expect(read(c).messages.map((m) => m.id), ['m-90']);
      expect(read(c).hasNewer, isFalse);
      // Vạch giữ tới khi rời phòng.
      expect(read(c).unreadAnchorId, 'm-11');
    });
  });

  group('nút @', () {
    test(
      'lấy tin nhắc tên trước khi đánh dấu đã đọc, bấm thì nhảy và tô sáng',
      () async {
        repo.latest = [_msg('m-3', 3), _msg('m-2', 2), _msg('m-1', 1)];
        extras.marker = const ChannelReadMarker(lastReadMessageId: 'm-1');
        extras.mentions = [
          UnreadMention(id: 'm-2', createdAt: DateTime.utc(2026, 12, 5, 8, 2)),
          UnreadMention(id: 'm-3', createdAt: DateTime.utc(2026, 12, 5, 8, 3)),
        ];
        final c = await open();
        expect(repo.events, containsAllInOrder(['mentions', 'markRead']));
        expect(read(c).unreadMentions, hasLength(2));

        await ctrl(c).jumpToNextMention();
        expect(read(c).highlightedMessageId, 'm-2');
        expect(read(c).unreadMentions.map((m) => m.id), ['m-3']);
        final request = read(c).focusRequest;

        await ctrl(c).jumpToNextMention();
        expect(read(c).highlightedMessageId, 'm-3');
        expect(read(c).focusRequest, request + 1);
        expect(read(c).unreadMentions, isEmpty);
      },
    );

    test('tin nhắc tên cũ hơn trang đang có: tải thêm tin cũ', () async {
      repo.latest = [_msg('m-9', 9)];
      repo.latestHasMore = true;
      repo.latestCursor = 'm-9';
      repo.older['m-9'] = [_msg('m-5', 5)];
      extras.marker = const ChannelReadMarker(lastReadMessageId: 'm-9');
      extras.mentions = [
        UnreadMention(id: 'm-5', createdAt: DateTime.utc(2026, 12, 5, 8, 5)),
      ];
      final c = await open();
      await ctrl(c).jumpToNextMention();
      expect(read(c).messages.map((m) => m.id), contains('m-5'));
      expect(read(c).highlightedMessageId, 'm-5');
    });
  });

  test('can_mention_all lấy từ máy chủ', () async {
    repo.latest = [_msg('m-1', 1)];
    extras.marker = const ChannelReadMarker(canMentionAll: true);
    final c = await open();
    expect(read(c).canMentionAll, isTrue);
  });

  group('xoá ở phía mình', () {
    test('ẩn rồi hoàn tác hiện lại đúng chỗ', () async {
      repo.latest = [_msg('m-2', 2), _msg('m-1', 1)];
      final c = await open();
      final hidden = await ctrl(c).hideMessages(['m-1']);
      expect(hidden, ['m-1']);
      expect(extras.hideCalls.single, ['m-1']);
      expect(read(c).messages.map((m) => m.id), ['m-2']);

      expect(await ctrl(c).unhideMessages(hidden!), isTrue);
      expect(extras.unhideCalls.single, ['m-1']);
      expect(read(c).messages.map((m) => m.id), ['m-1', 'm-2']);
    });

    test('lỗi máy chủ: giữ tin, báo lỗi', () async {
      repo.latest = [_msg('m-1', 1)];
      extras.hideFails = true;
      final c = await open();
      expect(await ctrl(c).hideMessages(['m-1']), isNull);
      expect(read(c).messages, hasLength(1));
      expect(read(c).errorMessage, 'Không ẩn được');
    });

    test(
      'MessagesHidden / MessagesUnhidden từ thiết bị khác; bỏ qua sửa tin đã ẩn',
      () async {
        repo.latest = [_msg('m-2', 2), _msg('m-1', 1)];
        final c = await open();
        realtime.add(
          const ConversationRealtimeEvent(
            type: ConversationRealtimeEventType.messagesHidden,
            workspaceId: 'ws-1',
            channelId: 'ch-1',
            payload: {
              'channel_id': 'ch-1',
              'message_ids': ['m-1'],
            },
          ),
        );
        await pumpEventQueue();
        expect(read(c).messages.map((m) => m.id), ['m-2']);

        realtime.add(
          ConversationRealtimeEvent(
            type: ConversationRealtimeEventType.messageUpdated,
            workspaceId: 'ws-1',
            channelId: 'ch-1',
            message: _msg('m-1', 1),
            messageId: 'm-1',
          ),
        );
        await pumpEventQueue();
        expect(read(c).messages.map((m) => m.id), ['m-2']);

        realtime.add(
          const ConversationRealtimeEvent(
            type: ConversationRealtimeEventType.messagesUnhidden,
            workspaceId: 'ws-1',
            channelId: 'ch-1',
            payload: {
              'channel_id': 'ch-1',
              'message_ids': ['m-1'],
            },
          ),
        );
        await pumpEventQueue();
        expect(read(c).messages.map((m) => m.id), ['m-1', 'm-2']);
      },
    );
  });

  group('đoạn giữa (mở tại tin chưa đọc)', () {
    Future<ProviderContainer> openWindow() async {
      repo.latest = [_msg('m-90', 50)];
      repo.latestHasMore = true;
      extras.marker = const ChannelReadMarker(lastReadMessageId: 'm-10');
      extras.afterPages['m-10'] = MessagePage(
        messages: [_msg('m-12', 12), _msg('m-11', 11)],
        hasMore: true,
      );
      final c = await open();
      expect(read(c).hasNewer, isTrue);
      return c;
    }

    test(
      'tải lại (về từ nền / gác máy) không chèn trang mới nhất vào đoạn',
      () async {
        final c = await openWindow();
        repo.readIds.clear();
        await ctrl(c).load();
        expect(read(c).messages.map((m) => m.id), ['m-11', 'm-12']);
        expect(read(c).hasNewer, isTrue);
        expect(read(c).nextCursor, 'm-11');
        expect(repo.readIds, isNot(contains('m-90')));
      },
    );

    test(
      'tin realtime khi ở đoạn giữa: không nối, không đánh dấu đọc, chỉ đếm',
      () async {
        final c = await openWindow();
        repo.readIds.clear();
        realtime.add(
          ConversationRealtimeEvent(
            type: ConversationRealtimeEventType.messageCreated,
            workspaceId: 'ws-1',
            channelId: 'ch-1',
            message: _msg('m-91', 51),
            messageId: 'm-91',
          ),
        );
        await pumpEventQueue();
        expect(read(c).messages.map((m) => m.id), ['m-11', 'm-12']);
        expect(read(c).newerArrivals, 1);
        expect(repo.readIds, isEmpty);

        expect(await ctrl(c).jumpToLatest(), isTrue);
        expect(read(c).newerArrivals, 0);
      },
    );

    test(
      'tin nhắc tên mới hơn chưa tải tới: giữ tin nhắc để bấm lại',
      () async {
        extras.mentions = [
          UnreadMention(
            id: 'm-40',
            createdAt: DateTime.utc(2026, 12, 5, 8, 40),
          ),
        ];
        final c = await openWindow();
        // Trang sau m-12 rỗng (chưa tải được): không xoá tin nhắc.
        await ctrl(c).jumpToNextMention();
        expect(read(c).unreadMentions.map((m) => m.id), ['m-40']);
        expect(read(c).highlightedMessageId, isNull);
      },
    );
  });

  test(
    'tin nhắc tên cũ hơn mà không còn tin cũ hơn: bỏ, không tải tin mới hơn',
    () async {
      repo.latest = [_msg('m-9', 9)];
      extras.marker = const ChannelReadMarker(lastReadMessageId: 'm-9');
      extras.mentions = [
        UnreadMention(id: 'm-1', createdAt: DateTime.utc(2026, 12, 5, 8, 1)),
      ];
      final c = await open();
      await ctrl(c).jumpToNextMention();
      expect(extras.afterCalls, isEmpty);
      expect(read(c).unreadMentions, isEmpty);
    },
  );

  test(
    'bấm Hoàn tác sau khi đã rời phòng: chỉ gọi hiện lại, không lỗi',
    () async {
      repo.latest = [_msg('m-1', 1)];
      final c = await open();
      final controller = ctrl(c);
      final hidden = await controller.hideMessages(['m-1']);
      c.dispose();
      expect(controller.mounted, isFalse);
      expect(await controller.unhideMessages(hidden!), isTrue);
      expect(extras.unhideCalls.single, ['m-1']);
    },
  );

  group('chọn nhiều', () {
    test('tối đa 50 tin', () async {
      repo.latest = [for (var i = 0; i < 52; i++) _msg('m-$i', i)];
      final c = await open();
      final messages = read(c).messages;
      ctrl(c).startSelection(messages.first);
      for (final message in messages.skip(1).take(49)) {
        expect(ctrl(c).toggleSelection(message), isTrue);
      }
      expect(read(c).selectedMessageIds, hasLength(50));
      expect(ctrl(c).toggleSelection(messages[50]), isFalse);
      expect(read(c).selectedMessageIds, hasLength(50));
      // Bỏ chọn vẫn được.
      expect(ctrl(c).toggleSelection(messages.first), isTrue);
      expect(read(c).selectedMessageIds, hasLength(49));
    });

    test(
      'chuyển tiếp gọi API nhiều tin theo thứ tự thời gian rồi thoát chọn',
      () async {
        repo.latest = [_msg('m-3', 3), _msg('m-2', 2), _msg('m-1', 1)];
        final c = await open();
        final byId = {for (final m in read(c).messages) m.id: m};
        ctrl(c)
          ..startSelection(byId['m-3']!)
          ..toggleSelection(byId['m-1']!);
        final count = await ctrl(c).forwardSelected(['ch-9']);
        expect(count, 2);
        expect(extras.forwardCalls.single.$1, ['m-1', 'm-3']);
        expect(extras.forwardCalls.single.$2, ['ch-9']);
        expect(read(c).selectionMode, isFalse);
      },
    );

    test('xoá ở phía tôi các tin chọn', () async {
      repo.latest = [_msg('m-2', 2), _msg('m-1', 1)];
      final c = await open();
      final first = read(c).messages.first;
      ctrl(c).startSelection(first);
      final hidden = await ctrl(c).hideSelected();
      expect(hidden, ['m-1']);
      expect(read(c).messages.map((m) => m.id), ['m-2']);
      expect(read(c).selectionMode, isFalse);
    });

    test('thu hồi chỉ chạy khi mọi tin là của mình', () async {
      repo.latest = [_msg('m-2', 2, sender: 'me'), _msg('m-1', 1)];
      final c = await open();
      final byId = {for (final m in read(c).messages) m.id: m};
      ctrl(c)
        ..startSelection(byId['m-2']!)
        ..toggleSelection(byId['m-1']!);
      expect(await ctrl(c).recallSelected(), 0);
      expect(repo.deleted, isEmpty);

      ctrl(c).toggleSelection(byId['m-1']!);
      expect(await ctrl(c).recallSelected(), 1);
      expect(repo.deleted, ['m-2']);
      expect(read(c).selectionMode, isFalse);
    });
  });
}

final class _Repo implements ConversationRepository {
  List<ChatMessage> latest = const [];
  bool latestHasMore = false;
  String? latestCursor;
  final Map<String, List<ChatMessage>> older = {};
  final List<String> events = [];
  final List<String> deleted = [];
  final List<String> readIds = [];

  @override
  Future<Result<MessagePage>> listMessagePage({
    required String workspaceId,
    required String channelId,
    int limit = 50,
    String? beforeId,
  }) async {
    if (beforeId != null) {
      return Success(MessagePage(messages: older[beforeId] ?? const []));
    }
    return Success(
      MessagePage(
        messages: latest,
        hasMore: latestHasMore,
        nextCursor: latestCursor,
      ),
    );
  }

  @override
  Future<Result<List<ChatMessage>>> listPins({
    required String workspaceId,
    required String channelId,
  }) async => const Success([]);

  @override
  Future<Result<void>> markRead({
    required String workspaceId,
    required String channelId,
    required String lastReadMessageId,
  }) async {
    events.add('markRead');
    readIds.add(lastReadMessageId);
    return const Success(null);
  }

  @override
  Future<Result<void>> deleteMessage({
    required String workspaceId,
    required String channelId,
    required String messageId,
  }) async {
    deleted.add(messageId);
    return const Success(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('chưa giả lập: ${invocation.memberName}');
}

final class _Extras implements MessageExtrasRepository {
  _Extras(this.events);

  /// Dùng chung với kho tin: ghi thứ tự "mentions" trước "markRead".
  final List<String> events;
  ChannelReadMarker? marker;
  List<UnreadMention> mentions = const [];
  final Map<String, MessagePage> afterPages = {};
  final List<String> afterCalls = [];
  final List<List<String>> hideCalls = [];
  final List<List<String>> unhideCalls = [];
  final List<(List<String>, List<String>)> forwardCalls = [];
  bool hideFails = false;

  @override
  Future<Result<ChannelReadMarker>> loadReadMarker({
    required String workspaceId,
    required String channelId,
    String? currentUserId,
  }) async => Success(marker ?? const ChannelReadMarker());

  @override
  Future<Result<MessagePage>> listMessagesAfter({
    required String workspaceId,
    required String channelId,
    required String afterId,
    int limit = 50,
  }) async {
    afterCalls.add(afterId);
    return Success(afterPages[afterId] ?? const MessagePage(messages: []));
  }

  @override
  Future<Result<List<UnreadMention>>> listUnreadMentions({
    required String workspaceId,
    required String channelId,
  }) async {
    events.add('mentions');
    return Success(mentions);
  }

  @override
  Future<Result<List<String>>> hideMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
  }) async {
    if (hideFails) {
      return const FailureResult(
        Failure(kind: FailureKind.server, message: 'Không ẩn được'),
      );
    }
    hideCalls.add(messageIds);
    return Success(messageIds);
  }

  @override
  Future<Result<List<String>>> unhideMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
  }) async {
    unhideCalls.add(messageIds);
    return Success(messageIds);
  }

  @override
  Future<Result<List<ForwardedBatch>>> forwardMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
    required List<String> targetChannelIds,
  }) async {
    forwardCalls.add((messageIds, targetChannelIds));
    return const Success([]);
  }

  @override
  Future<Result<LinkPreview?>> fetchLinkPreview({
    required String workspaceId,
    required String url,
  }) async => const Success(null);

  @override
  Future<Uint8List?> loadLinkPreviewImage({
    required String workspaceId,
    required String previewId,
  }) async => null;
}

final class _Realtime implements ConversationRealtimeRepository {
  final _controller = StreamController<ConversationRealtimeEvent>.broadcast();

  void add(ConversationRealtimeEvent event) => _controller.add(event);

  @override
  Stream<ConversationRealtimeEvent> subscribeToChannel({
    required String workspaceId,
    required String channelId,
  }) => _controller.stream;

  @override
  Future<void> sendTyping({
    required String workspaceId,
    required String channelId,
    required bool isTyping,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _Drafts implements ConversationDraftRepository {
  @override
  Future<String> readDraft({
    required String workspaceId,
    required String channelId,
  }) async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _Outbox implements MessageOutboxRepository {
  @override
  Future<List<MessageOutboxItem>> list({
    required String workspaceId,
    required String channelId,
  }) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _Stub
    implements
        MessageMediaUploader,
        MessageAttachmentRepository,
        MessageAttachmentPickerRepository,
        MessageVoiceRecorderRepository,
        CallRepository,
        RichMessageRepository,
        AuthTokenRepository,
        ProfileRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
