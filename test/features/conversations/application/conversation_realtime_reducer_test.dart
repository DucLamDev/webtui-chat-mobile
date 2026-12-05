import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/conversation_realtime_reducer.dart';
import 'package:webtui_chat/features/conversations/data/repositories/web_socket_conversation_realtime_repository.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_realtime_event.dart';

void main() {
  test('merges message events by id without duplicates', () {
    const reducer = ConversationRealtimeReducer();
    final created = _message(id: 'm1', body: 'Xin chào');
    final edited = _message(
      id: 'm1',
      body: 'Xin chào team',
      editedAt: DateTime.utc(2026, 7, 17, 8, 1),
    );

    final afterCreate = reducer.reduce(
      const ConversationRealtimeState(messages: []),
      ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.messageCreated,
        workspaceId: 'w1',
        channelId: 'c1',
        message: created,
      ),
      currentUserId: 'u1',
    );
    final afterDuplicate = reducer.reduce(
      afterCreate,
      ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.messageCreated,
        workspaceId: 'w1',
        channelId: 'c1',
        message: created,
      ),
      currentUserId: 'u1',
    );
    final afterEdit = reducer.reduce(
      afterDuplicate,
      ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.messageUpdated,
        workspaceId: 'w1',
        channelId: 'c1',
        message: edited,
      ),
      currentUserId: 'u1',
    );

    expect(afterEdit.messages, hasLength(1));
    expect(afterEdit.messages.single.body, 'Xin chào team');
    expect(afterEdit.messages.single.isMine, isTrue);
  });

  test('replaces an optimistic message by client message id', () {
    const reducer = ConversationRealtimeReducer();
    final optimistic = ChatMessage(
      id: 'local-client-1',
      workspaceId: 'w1',
      channelId: 'c1',
      kind: 'text',
      body: 'Xin chào',
      senderId: 'u1',
      createdAt: DateTime.utc(2026, 8, 3, 8),
      metadata: const {
        'client_message_id': 'client-1',
        'delivery_status': 'sending',
      },
      isMine: true,
    );
    final confirmed = ChatMessage(
      id: 'message-1',
      workspaceId: 'w1',
      channelId: 'c1',
      kind: 'text',
      body: 'Xin chào',
      senderId: 'u1',
      createdAt: DateTime.utc(2026, 8, 3, 8),
      metadata: const {'client_message_id': 'client-1'},
    );

    final state = reducer.reduce(
      ConversationRealtimeState(messages: [optimistic]),
      ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.messageCreated,
        workspaceId: 'w1',
        channelId: 'c1',
        message: confirmed,
      ),
      currentUserId: 'u1',
    );

    expect(state.messages, hasLength(1));
    expect(state.messages.single.id, 'message-1');
    expect(state.messages.single.isMine, isTrue);
  });

  test('marks deleted and toggles typing users', () {
    const reducer = ConversationRealtimeReducer();
    final initial = ConversationRealtimeState(messages: [_message(id: 'm1')]);

    final deleted = reducer.reduce(
      initial,
      const ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.messageDeleted,
        workspaceId: 'w1',
        channelId: 'c1',
        messageId: 'm1',
      ),
      currentUserId: 'u1',
    );
    final typing = reducer.reduce(
      deleted,
      const ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.typingStarted,
        workspaceId: 'w1',
        channelId: 'c1',
        userId: 'u2',
      ),
      currentUserId: 'u1',
    );
    final stopped = reducer.reduce(
      typing,
      const ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.typingStopped,
        workspaceId: 'w1',
        channelId: 'c1',
        userId: 'u2',
      ),
      currentUserId: 'u1',
    );

    expect(deleted.messages.single.isDeleted, isTrue);
    expect(typing.typingUserIds, {'u2'});
    expect(stopped.typingUserIds, isEmpty);
  });

  test('ChannelUpdated: ánh xạ kênh và giữ avatar_url trong payload', () {
    final event = ConversationRealtimeEventMapper.fromSocketData(
      jsonEncode({
        'type': 'ChannelUpdated',
        'room': 'workspace:w1:channel:c1',
        'payload': {
          'workspace_id': 'w1',
          'channel_id': 'c1',
          'actor_user_id': 'u2',
          'avatar_url':
              '/api/v1/channels/avatars/z/c1/avatar-0123456789abcdef.jpg',
        },
      }),
      fallbackWorkspaceId: 'w1',
      fallbackChannelId: '',
    );

    expect(event?.type, ConversationRealtimeEventType.channelUpdated);
    expect(event?.channelId, 'c1');
    expect(event?.workspaceId, 'w1');
    expect(
      event?.payload['avatar_url'],
      '/api/v1/channels/avatars/z/c1/avatar-0123456789abcdef.jpg',
    );
  });

  test('maps websocket payload to domain event', () {
    final event = ConversationRealtimeEventMapper.fromSocketData(
      jsonEncode({
        'type': 'ReactionChanged',
        'room': 'workspace:w1:channel:c1',
        'payload': {
          'message': {
            'id': 'm1',
            'workspace_id': 'w1',
            'channel_id': 'c1',
            'sender_id': 'u2',
            'kind': 'text',
            'body': 'Ok',
            'created_at': '2026-07-17T08:00:00Z',
            'reactions': [
              {'emoji': '👍', 'count': 2, 'reacted_by_me': true},
            ],
          },
        },
      }),
      fallbackWorkspaceId: 'w1',
      fallbackChannelId: 'c1',
    );

    expect(event?.type, ConversationRealtimeEventType.reactionChanged);
    expect(event?.message?.reactions.single.count, 2);
    expect(event?.message?.reactions.single.reactedByMe, isTrue);
  });

  test('giải mã ChannelReadUpdated: người đọc, mốc đọc, giữ payload', () {
    final event = ConversationRealtimeEventMapper.fromSocketData(
      jsonEncode({
        'type': 'ChannelReadUpdated',
        'room': 'workspace:w1:channel:c1',
        'payload': {
          'workspace_id': 'w1',
          'channel_id': 'c1',
          'user_id': 'u2',
          'last_read_message_id': 'm9',
          'last_read_at': '2026-07-17T08:05:00Z',
        },
      }),
      fallbackWorkspaceId: 'w1',
      fallbackChannelId: 'c1',
    );

    expect(event?.type, ConversationRealtimeEventType.channelReadUpdated);
    expect(event?.channelId, 'c1');
    expect(event?.userId, 'u2');
    expect(event?.payload['last_read_at'], '2026-07-17T08:05:00Z');
    expect(event?.payload['last_read_message_id'], 'm9');
  });

  test('reducer bỏ qua ChannelReadUpdated, không đổi danh sách tin', () {
    const reducer = ConversationRealtimeReducer();
    final before = ConversationRealtimeState(
      messages: [_message(id: 'm1', body: 'Xin chào')],
    );
    final after = reducer.reduce(
      before,
      const ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.channelReadUpdated,
        workspaceId: 'w1',
        channelId: 'c1',
        userId: 'u2',
      ),
      currentUserId: 'u1',
    );

    expect(after.messages, before.messages);
  });

  test('maps attachment created event with message id', () {
    final event = ConversationRealtimeEventMapper.fromSocketData(
      jsonEncode({
        'type': 'AttachmentCreated',
        'room': 'workspace:w1:channel:c1',
        'payload': {'channel_id': 'c1', 'message_id': 'm-image'},
      }),
      fallbackWorkspaceId: 'w1',
      fallbackChannelId: 'c1',
    );

    expect(event?.type, ConversationRealtimeEventType.attachmentCreated);
    expect(event?.messageId, 'm-image');
  });

  test('maps room channel when realtime payload omits channel id', () {
    final event = ConversationRealtimeEventMapper.fromSocketData(
      jsonEncode({
        'type': 'TypingStarted',
        'room': 'workspace:w1:channel:c1',
        'user_id': 'u2',
        'payload': {'user_id': 'u2'},
      }),
      fallbackWorkspaceId: 'w1',
      fallbackChannelId: '',
    );

    expect(event?.type, ConversationRealtimeEventType.typingStarted);
    expect(event?.channelId, 'c1');
    expect(event?.userId, 'u2');
  });

  test('keeps event id, stream delta and payload of every core event', () {
    ConversationRealtimeEvent? map(String type, Map<String, Object?> payload) {
      return ConversationRealtimeEventMapper.fromSocketData(
        jsonEncode({
          'type': type,
          'event_id': 'ev-$type',
          'room': 'workspace:w1:channel:c1',
          'payload': payload,
        }),
        fallbackWorkspaceId: 'w1',
        fallbackChannelId: '',
      );
    }

    final delta = map('MessageDelta', {
      'message_id': 'm1',
      'seq': 2,
      'append': 'xin chào',
    });
    expect(delta?.eventId, 'ev-MessageDelta');
    expect(delta?.delta?.messageId, 'm1');
    expect(delta?.delta?.seq, 2);
    expect(delta?.delta?.append, 'xin chào');

    final transcript = map('TranscriptUpdated', {'message_id': 'm2'});
    expect(transcript?.eventId, 'ev-TranscriptUpdated');
    expect(transcript?.payload['message_id'], 'm2');

    final revoked = map('SessionRevoked', {'session_id': 's1'});
    expect(revoked?.type, ConversationRealtimeEventType.sessionRevoked);
    expect(revoked?.payload['session_id'], 's1');

    // Chat bot thông báo vừa tạo (room cá nhân): màn chính dựa vào loại này để
    // tải lại danh sách hội thoại.
    final noticeChannel = map('NoticeChannelCreated', {
      'workspace_id': 'w1',
      'channel_id': 'c9',
      'notice_bot': true,
    });
    expect(
      noticeChannel?.type,
      ConversationRealtimeEventType.noticeChannelCreated,
    );
    expect(noticeChannel?.workspaceId, 'w1');

    // Vừa được thêm vào nhóm (room cá nhân): màn chính tải lại danh sách để
    // nhóm hiện ngay.
    final memberAdded = map('ChannelMemberAdded', {
      'workspace_id': 'w1',
      'channel_id': 'c7',
      'user_id': 'u2',
      'actor_user_id': 'u1',
    });
    expect(memberAdded?.type, ConversationRealtimeEventType.channelMemberAdded);
    expect(memberAdded?.channelId, 'c7');

    final typing = map('TypingStarted', {'user_id': 'u2'});
    expect(typing?.payload, isEmpty);
    expect(typing?.delta, isNull);
  });

  test('maps validated call signaling payloads from the backend', () {
    final offer = ConversationRealtimeEventMapper.fromSocketData(
      jsonEncode({
        'type': 'CallOffer',
        'user_id': 'u1',
        'payload': {
          'call_id': 'call-1',
          'workspace_id': 'w1',
          'channel_id': 'c1',
          'signal': {
            'sdp': {'type': 'offer', 'sdp': 'v=0'},
          },
        },
      }),
      fallbackWorkspaceId: 'w1',
      fallbackChannelId: 'c1',
    );
    final ready = ConversationRealtimeEventMapper.fromSocketData(
      jsonEncode({
        'type': 'CallReady',
        'user_id': 'u2',
        'payload': {
          'call_id': 'call-1',
          'workspace_id': 'w1',
          'channel_id': 'c1',
          'signal': {},
        },
      }),
      fallbackWorkspaceId: 'w1',
      fallbackChannelId: 'c1',
    );

    expect(offer?.type, ConversationRealtimeEventType.callOffer);
    expect(offer?.callSdp, {'type': 'offer', 'sdp': 'v=0'});
    expect(ready?.type, ConversationRealtimeEventType.callReady);
    expect(ready?.callId, 'call-1');
  });

  test('maps CallRenegotiate and busy CallRejected from the backend', () {
    final renegotiate = ConversationRealtimeEventMapper.fromSocketData(
      jsonEncode({
        'type': 'CallRenegotiate',
        'user_id': 'u2',
        'payload': {
          'call_id': 'call-1',
          'workspace_id': 'w1',
          'channel_id': 'c1',
          'target_device_id': 'dev-1',
          'signal': {'reason': 'video'},
        },
      }),
      fallbackWorkspaceId: 'w1',
      fallbackChannelId: 'c1',
    );
    final busy = ConversationRealtimeEventMapper.fromSocketData(
      jsonEncode({
        'type': 'CallRejected',
        'user_id': 'u2',
        'payload': {
          'call_id': 'call-2',
          'workspace_id': 'w1',
          'channel_id': 'c1',
          'reason': 'busy',
        },
      }),
      fallbackWorkspaceId: 'w1',
      fallbackChannelId: 'c1',
    );

    expect(renegotiate?.type, ConversationRealtimeEventType.callRenegotiate);
    expect(renegotiate?.callId, 'call-1');
    expect(renegotiate?.targetDeviceId, 'dev-1');
    expect(renegotiate?.isCallEvent, isTrue);
    expect(busy?.type, ConversationRealtimeEventType.callRejected);
    expect(busy?.reason, 'busy');
  });

  test('builds websocket URL from public realtime endpoint', () {
    final base = defaultConversationRealtimeWsUri(
      Uri.parse('https://chat.vpsttt.com'),
    );
    final uri = conversationRealtimeWebSocketUri(base);

    expect(base.toString(), 'wss://chat.vpsttt.com/ws');
    expect(uri.toString(), 'wss://chat.vpsttt.com/ws');
  });

  test('preserves configured websocket endpoint query params', () {
    final uri = conversationRealtimeWebSocketUri(
      Uri.parse('wss://example.com/custom/ws?workspace_id=w1'),
    );

    expect(uri.toString(), 'wss://example.com/custom/ws?workspace_id=w1');
  });

  test('keeps attachments when a reaction update omits them', () {
    const reducer = ConversationRealtimeReducer();
    final now = DateTime.utc(2026, 7, 17, 8);
    final attachment = MessageAttachment(
      id: 'a1',
      workspaceId: 'w1',
      messageId: 'm1',
      fileId: 'f1',
      file: UploadedMessageFile(
        id: 'f1',
        name: 'anh.jpg',
        mimeType: 'image/jpeg',
        byteSize: 42,
        downloadPath: '/api/v1/files/f1/download',
        createdAt: now,
      ),
      createdAt: now,
    );
    final withFile = _message(id: 'm1').copyWith(attachments: [attachment]);

    final updated = reducer.reduce(
      ConversationRealtimeState(messages: [withFile]),
      ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.reactionChanged,
        workspaceId: 'w1',
        channelId: 'c1',
        message: _message(id: 'm1'),
      ),
      currentUserId: 'u1',
    );

    expect(updated.messages.single.attachments.single.id, 'a1');
  });

  test('open thread receives its own replies and edits only', () {
    const reducer = ConversationRealtimeReducer();
    final thread = [_message(id: 'root'), _message(id: 'r1', parentId: 'root')];
    ConversationRealtimeEvent event(
      ConversationRealtimeEventType type,
      ChatMessage message,
    ) {
      return ConversationRealtimeEvent(
        type: type,
        workspaceId: 'w1',
        channelId: 'c1',
        message: message,
      );
    }

    final withReply = reducer.reduceThread(
      rootId: 'root',
      messages: thread,
      event: event(
        ConversationRealtimeEventType.messageCreated,
        _message(id: 'r2', body: 'Trả lời mới', parentId: 'root'),
      ),
      currentUserId: 'u1',
    );
    expect(
      withReply?.map((message) => message.id),
      unorderedEquals(['root', 'r1', 'r2']),
    );

    final edited = reducer.reduceThread(
      rootId: 'root',
      messages: thread,
      event: event(
        ConversationRealtimeEventType.messageUpdated,
        _message(id: 'r1', body: 'Đã sửa', parentId: 'root'),
      ),
      currentUserId: 'u1',
    );
    expect(edited?.firstWhere((message) => message.id == 'r1').body, 'Đã sửa');

    final unrelated = reducer.reduceThread(
      rootId: 'root',
      messages: thread,
      event: event(
        ConversationRealtimeEventType.messageCreated,
        _message(id: 'other'),
      ),
      currentUserId: 'u1',
    );
    expect(unrelated, isNull);
  });

  test('sửa / cảm xúc / ghim tin chưa nạp không chèn tin đó vào danh sách', () {
    const reducer = ConversationRealtimeReducer();
    final state = ConversationRealtimeState(messages: [_message(id: 'm1')]);
    for (final type in [
      ConversationRealtimeEventType.messageUpdated,
      ConversationRealtimeEventType.reactionChanged,
      ConversationRealtimeEventType.messagePinned,
    ]) {
      final next = reducer.reduce(
        state,
        ConversationRealtimeEvent(
          type: type,
          workspaceId: 'w1',
          channelId: 'c1',
          message: _message(id: 'old-unloaded', body: 'Tin cũ'),
        ),
        currentUserId: 'u1',
      );
      expect(next.messages.map((m) => m.id), ['m1'], reason: '$type');
    }
    final pinned = reducer.reduce(
      state,
      ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.messagePinned,
        workspaceId: 'w1',
        channelId: 'c1',
        message: _message(id: 'm1'),
      ),
      currentUserId: 'u1',
    );
    expect(pinned.messages.single.isPinned, isTrue);
    final created = reducer.reduce(
      state,
      ConversationRealtimeEvent(
        type: ConversationRealtimeEventType.messageCreated,
        workspaceId: 'w1',
        channelId: 'c1',
        message: _message(id: 'm2'),
      ),
      currentUserId: 'u1',
    );
    expect(created.messages.map((m) => m.id), ['m1', 'm2']);
  });
}

ChatMessage _message({
  required String id,
  String body = 'Xin chào',
  DateTime? editedAt,
  String? parentId,
}) {
  return ChatMessage(
    id: id,
    workspaceId: 'w1',
    channelId: 'c1',
    kind: 'text',
    body: body,
    senderId: 'u1',
    createdAt: DateTime.utc(2026, 7, 17, 8),
    editedAt: editedAt,
    parentId: parentId,
  );
}
