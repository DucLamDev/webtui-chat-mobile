import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/flavor/app_config.dart';
import 'package:webtui_chat/app/flavor/app_flavor.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/network/self_hosted_server_discovery.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/features/auth/application/legal_acceptance_access_policy.dart';
import 'package:webtui_chat/features/auth/domain/repositories/auth_token_repository.dart';
import 'package:webtui_chat/features/conversations/application/sticker_location_policy.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/message_media_uploader.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/message_outbox_use_cases.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_realtime_event.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_location.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_outbox_item.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_sticker.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/call_repository.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/conversation_repository.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/message_attachment_repository.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/message_outbox_repository.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/rich_message_repository.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/chat_room_controller.dart';
import 'package:webtui_chat/features/conversations/presentation/screens/chat_room_screen.dart';
import 'package:webtui_chat/features/moderation/presentation/controllers/moderation_controller.dart';
import 'package:webtui_chat/features/profile/domain/entities/user_profile.dart';
import 'package:webtui_chat/features/profile/domain/repositories/profile_repository.dart';

const _scope = ChatRoomScope(
  workspaceId: 'ws-1',
  channelId: 'ch-1',
  title: 'Nhóm thử',
);

final _at = DateTime.utc(2026, 11, 19, 10);

ChatMessage _message(String id, {bool mine = false}) => ChatMessage(
  id: id,
  workspaceId: 'ws-1',
  channelId: 'ch-1',
  kind: 'text',
  body: 'nội dung',
  createdAt: _at,
  senderId: mine ? 'u-1' : 'u-2',
  isMine: mine,
);

const _location = MessageLocation(
  latitude: 21.0285,
  longitude: 105.8542,
  accuracyMeters: 12,
);

void main() {
  Future<(ProviderContainer, _Repo)> open(_Repo repo) async {
    final container = ProviderContainer(overrides: [..._baseOverrides(repo)]);
    addTearDown(container.dispose);
    container.listen(chatRoomControllerProvider(_scope), (_, _) {});
    await container.read(chatRoomControllerProvider(_scope).notifier).load();
    return (container, repo);
  }

  ChatRoomState read(ProviderContainer c) =>
      c.read(chatRoomControllerProvider(_scope));
  ChatRoomController ctl(ProviderContainer c) =>
      c.read(chatRoomControllerProvider(_scope).notifier);

  test(
    'sendSticker gửi đúng metadata + body, thành công thì xoá lỗi',
    () async {
      final (c, repo) = await open(_Repo());
      final ok = await ctl(c).sendSticker(findSticker('meo-cam', 'ok')!);
      expect(ok, isTrue);
      final call = repo.calls.single;
      expect(call.body, '[Nhãn dán] OK');
      expect(call.metadata, {
        'sticker': {'pack': 'meo-cam', 'id': 'ok'},
      });
      expect(call.parentId, isNull);
      expect(call.clientMessageId, isNotEmpty);
      expect(read(c).isSending, isFalse);
      expect(read(c).errorMessage, isNull);
    },
  );

  test(
    'sendLocation gửi metadata.location và kèm parentId khi đang trả lời',
    () async {
      final (c, repo) = await open(_Repo());
      ctl(c).startReply(_message('m-1'));
      expect(await ctl(c).sendLocation(_location), isTrue);
      final call = repo.calls.single;
      expect(call.parentId, 'm-1');
      final loc = call.metadata['location']! as Map;
      expect(loc['lat'], 21.0285);
      expect(loc['lng'], 105.8542);
      expect(loc['accuracy_m'], 12);
      expect(call.body, startsWith('Vị trí: https://www.google.com/maps?q='));
      expect(read(c).replyToMessage, isNull);
    },
  );

  test('máy chủ trả 400 thì báo lời chung, không thử lại', () async {
    final (c, repo) = await open(
      _Repo(
        results: [
          const FailureResult(
            Failure(
              kind: FailureKind.validation,
              message: 'VALIDATION_ERROR nội bộ',
            ),
          ),
        ],
      ),
    );
    expect(await ctl(c).sendSticker(findSticker('meo-cam', 'ok')!), isFalse);
    expect(repo.calls, hasLength(1));
    expect(
      read(c).errorMessage,
      richMessageSendFailureText(
        const Failure(kind: FailureKind.validation, message: ''),
      ),
    );
    expect(read(c).errorMessage, isNot(contains('VALIDATION')));
    expect(read(c).isSending, isFalse);
  });

  test('mất mạng: báo riêng, không xếp hàng gửi lại', () async {
    final (c, repo) = await open(
      _Repo(
        results: [
          const FailureResult(Failure(kind: FailureKind.network, message: 'x')),
        ],
      ),
    );
    expect(await ctl(c).sendLocation(_location), isFalse);
    expect(read(c).errorMessage, 'Không gửi được khi mất mạng.');
    expect(repo.calls, hasLength(1));
    expect(read(c).messages.where((m) => m.id.startsWith('local')), isEmpty);
  });

  test(
    'timeout: lời báo riêng, gửi lại đúng tin đó dùng lại cùng mã',
    () async {
      final (c, repo) = await open(
        _Repo(
          results: [
            const FailureResult(
              Failure(kind: FailureKind.timeout, message: 'x'),
            ),
            const FailureResult(
              Failure(kind: FailureKind.timeout, message: 'x'),
            ),
          ],
        ),
      );
      final sticker = findSticker('meo-cam', 'ok')!;
      await ctl(c).sendSticker(sticker);
      expect(
        read(c).errorMessage,
        startsWith('Chưa chắc tin đã gửi được. Kiểm tra lại'),
      );
      expect(read(c).errorMessage, isNot(contains('mất mạng')));
      await ctl(c).sendSticker(sticker);
      // Thành công lần ba (mặc định): vẫn cùng mã; tin khác thì mã mới.
      await ctl(c).sendSticker(sticker);
      await ctl(c).sendSticker(sticker);
      final ids = repo.calls.map((c) => c.clientMessageId).toList();
      expect(ids[1], ids[0]);
      expect(ids[2], ids[0]);
      expect(ids[3], isNot(ids[0]), reason: 'đã thành công thì mã mới');
      await ctl(c).sendLocation(_location);
      expect(repo.calls.last.clientMessageId, isNot(ids[0]));
    },
  );

  test('đang gửi tin khác thì báo ngắn, không gửi thêm', () async {
    final gate = Completer<Result<ChatMessage>>();
    final (c, repo) = await open(_Repo(gate: gate));
    final first = ctl(c).sendSticker(findSticker('meo-cam', 'ok')!);
    await Future<void>.delayed(Duration.zero);
    expect(read(c).isSending, isTrue);
    expect(await ctl(c).sendLocation(_location), isFalse);
    expect(read(c).errorMessage, richMessageBusyText());
    expect(repo.calls, hasLength(1));
    gate.complete(Success(_message('srv-1', mine: true)));
    expect(await first, isTrue);
  });

  test('đang sửa tin: gửi nhãn dán bỏ ngữ cảnh sửa và chữ đang sửa', () async {
    final (c, repo) = await open(_Repo());
    ctl(c).startEdit(_message('m-9', mine: true));
    expect(read(c).editingMessage, isNotNull);
    await ctl(c).sendSticker(findSticker('meo-cam', 'ok')!);
    expect(read(c).editingMessage, isNull);
    expect(read(c).draft, isEmpty);
    expect(repo.calls, hasLength(1));
  });

  group('kênh mã hoá đầu cuối (UI thật)', () {
    Future<void> pumpRoom(WidgetTester tester, {required bool e2ee}) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ..._baseOverrides(_Repo()),
            activeServerDiscoveryProvider.overrideWithValue(_discovery()),
            moderationControllerProvider('ws-1').overrideWith(
              (ref) => ModerationController.forTesting(
                workspaceId: 'ws-1',
                initialState: const ModerationState(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: WebTuiTheme.light(),
            home: ChatRoomScreen(
              workspaceId: 'ws-1',
              channelId: 'ch-1',
              title: 'Nhóm thử',
              conversation: _conversation(e2ee: e2ee),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('kênh thường có cờ: có nút nhãn dán', (tester) async {
      await pumpRoom(tester, e2ee: false);
      expect(find.byKey(const Key('chat_composer_sticker')), findsOneWidget);
    });

    testWidgets('kênh e2ee: ẩn nút nhãn dán dù máy chủ có cờ', (tester) async {
      await pumpRoom(tester, e2ee: true);
      expect(find.byKey(const Key('chat_composer_sticker')), findsNothing);
    });
  });

  group('ảnh gửi từ ô soạn tin (UI thật)', () {
    // Bấm nút ảnh rồi "Chụp ảnh"; trả các nguồn ảnh app đã mở.
    Future<List<MessageAttachmentPickSource>> pickIn(
      WidgetTester tester, {
      required String sessionChannelId,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final picker = _Picker();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ..._baseOverrides(
              _Repo(
                channels: [
                  ConversationSummary(
                    id: 'bot-1',
                    workspaceId: 'ws-1',
                    channelId: 'bot-1',
                    kind: ConversationKind.channel,
                    title: 'Bot Kế toán',
                    preview: '',
                    updatedAt: _at,
                    slug: 'bot-ke-toan',
                    privateSessionMode: true,
                    sessionChannelId: sessionChannelId,
                  ),
                ],
              ),
              picker: picker,
            ),
            activeServerDiscoveryProvider.overrideWithValue(_discovery()),
            moderationControllerProvider('ws-1').overrideWith(
              (ref) => ModerationController.forTesting(
                workspaceId: 'ws-1',
                initialState: const ModerationState(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: WebTuiTheme.light(),
            // Mở từ thông báo: phòng chỉ biết mã kênh.
            home: const ChatRoomScreen(
              workspaceId: 'ws-1',
              channelId: 'ch-1',
              title: 'Phòng thử',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat_composer_image')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat_composer_attach')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();
      return picker.sources;
    }

    testWidgets('phòng Bot Kế toán: ảnh hoá đơn gửi nét như quét tài liệu', (
      tester,
    ) async {
      expect(await pickIn(tester, sessionChannelId: 'ch-1'), [
        MessageAttachmentPickSource.documentGallery,
        MessageAttachmentPickSource.documentScan,
      ]);
    });

    testWidgets('phòng khác: ảnh gửi gọn như trước', (tester) async {
      expect(await pickIn(tester, sessionChannelId: 'phong-bot'), [
        MessageAttachmentPickSource.gallery,
        MessageAttachmentPickSource.camera,
      ]);
    });
  });
}

SelfHostedServerDiscovery _discovery() => SelfHostedServerDiscovery(
  instanceId: '11111111-1111-4111-8111-111111111111',
  discoveryVersion: '1',
  domain: 'localhost',
  name: 'Company Chat',
  apiBaseUri: Uri.parse('http://localhost:8080'),
  wsBaseUri: Uri.parse('ws://localhost:8080/ws'),
  registrationMode: 'open',
  appVersion: 'test',
  apiContractVersion: 1,
  serverVersion: 'test',
  minimumSupportedMobileVersion: '1.0.0',
  capabilities: const SelfHostedCapabilities(
    moderation: true,
    reporting: true,
    blocking: true,
    accountDeletion: true,
    legalAcceptance: true,
    stickers: true,
    locations: true,
  ),
);

ConversationSummary _conversation({required bool e2ee}) => ConversationSummary(
  id: 'ch-1',
  workspaceId: 'ws-1',
  channelId: 'ch-1',
  kind: ConversationKind.channel,
  title: 'Nhóm thử',
  preview: '',
  updatedAt: _at,
  e2ee: e2ee,
);

List<Override> _baseOverrides(_Repo repo, {_Picker? picker}) => [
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
  conversationRepositoryProvider.overrideWithValue(repo),
  conversationRealtimeRepositoryProvider.overrideWithValue(_Realtime()),
  conversationDraftRepositoryProvider.overrideWithValue(_Drafts()),
  messageOutboxRepositoryProvider.overrideWithValue(_Outbox()),
  enqueueMessageOutboxUseCaseProvider.overrideWithValue(
    EnqueueMessageOutboxUseCase(repository: _Outbox(), instanceScopeId: 'test'),
  ),
  messageMediaUploaderProvider.overrideWithValue(_Uploader()),
  messageAttachmentRepositoryProvider.overrideWithValue(_Attachments()),
  messageAttachmentPickerRepositoryProvider.overrideWithValue(
    picker ?? _Picker(),
  ),
  messageVoiceRecorderRepositoryProvider.overrideWithValue(_Recorder()),
  callRepositoryProvider.overrideWithValue(_Calls()),
  richMessageRepositoryProvider.overrideWithValue(_Rich()),
  authTokenRepositoryProvider.overrideWithValue(_Tokens()),
  profileRepositoryProvider.overrideWithValue(_Profile()),
];

typedef _Call = ({
  String body,
  String? clientMessageId,
  String? parentId,
  Map<String, Object?> metadata,
});

final class _Repo implements ConversationRepository {
  _Repo({this.results = const [], this.gate, this.channels = const []});

  /// Kết quả lần gửi thứ n; hết danh sách thì thành công.
  final List<Result<ChatMessage>> results;
  final Completer<Result<ChatMessage>>? gate;
  final List<ConversationSummary> channels;
  final List<_Call> calls = [];

  // Phòng chat đọc danh sách hội thoại (vai trò nhóm, chế độ nhắn).
  @override
  Future<Result<List<ConversationSummary>>> listDirectConversations({
    required String workspaceId,
  }) async => const Success([]);

  @override
  Future<Result<List<ConversationSummary>>> listChannels({
    required String workspaceId,
  }) async => Success(channels);

  @override
  Future<Result<List<ContactSummary>>> listContacts() async =>
      const Success([]);

  @override
  Future<Result<List<ContactSummary>>> listContactRequests({
    String status = 'all',
  }) async => const Success([]);

  @override
  Future<Result<List<ContactSummary>>> listWorkspaceMembers({
    required String workspaceId,
  }) async => const Success([]);

  @override
  Future<Result<List<PresenceSummary>>> listPresence({
    required String workspaceId,
  }) async => const Success([]);

  @override
  Future<Result<MessagePage>> listMessagePage({
    required String workspaceId,
    required String channelId,
    int limit = 50,
    String? beforeId,
  }) async => const Success(MessagePage(messages: []));

  @override
  Future<Result<List<ChatMessage>>> listPins({
    required String workspaceId,
    required String channelId,
  }) async => const Success([]);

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
    calls.add((
      body: body,
      clientMessageId: clientMessageId,
      parentId: parentId,
      metadata: metadata,
    ));
    if (gate != null) return gate!.future;
    if (calls.length <= results.length) {
      return Future.value(results[calls.length - 1]);
    }
    return Future.value(Success(_message('srv-${calls.length}', mine: true)));
  }

  @override
  Future<Result<void>> markRead({
    required String workspaceId,
    required String channelId,
    required String lastReadMessageId,
  }) async => const Success(null);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('chưa giả lập: ${invocation.memberName}');
}

final class _Realtime implements ConversationRealtimeRepository {
  @override
  Stream<ConversationRealtimeEvent> subscribeToChannel({
    required String workspaceId,
    required String channelId,
  }) => const Stream.empty();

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
  Future<void> saveDraft({
    required String workspaceId,
    required String channelId,
    required String body,
  }) async {}

  @override
  Future<void> clearDraft({
    required String workspaceId,
    required String channelId,
  }) async {}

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

final class _Tokens implements AuthTokenRepository {
  @override
  Future<String?> readAccessToken() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _Profile implements ProfileRepository {
  @override
  Future<Result<UserProfile>> me() async => const FailureResult(
    Failure(kind: FailureKind.network, message: 'không có hồ sơ'),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _Uploader implements MessageMediaUploader {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _Attachments implements MessageAttachmentRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _Picker implements MessageAttachmentPickerRepository {
  final List<MessageAttachmentPickSource> sources = [];

  @override
  Future<Result<PickedMessageAttachment?>> pick(
    MessageAttachmentPickSource source,
  ) async {
    sources.add(source);
    return const Success(null);
  }
}

final class _Recorder implements MessageVoiceRecorderRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _Calls implements CallRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _Rich implements RichMessageRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
