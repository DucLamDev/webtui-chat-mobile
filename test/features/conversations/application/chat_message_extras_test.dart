import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/conversations/application/chat_message_extras.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/link_preview.dart';

ChatMessage _m(
  String id, {
  String sender = 'peer',
  int minute = 0,
  String body = 'xin chào',
  String kind = 'text',
  bool secret = false,
  bool deleted = false,
  Map<String, Object?> metadata = const {},
  List<MessageAttachment> attachments = const [],
}) => ChatMessage(
  id: id,
  workspaceId: 'ws',
  channelId: 'ch',
  kind: kind,
  body: body,
  createdAt: DateTime(2026, 12, 5, 9, minute),
  senderId: sender,
  isMine: sender == 'me',
  isSecret: secret,
  deletedAt: deleted ? DateTime(2026, 12, 5, 10) : null,
  metadata: metadata,
  attachments: attachments,
);

void main() {
  group('vạch tin chưa đọc', () {
    final page = [
      _m('m1', minute: 1),
      _m('m2', minute: 2),
      _m('m3', sender: 'me', minute: 3),
      _m('m4', minute: 4),
    ];

    test('tin đầu tiên sau mốc đã đọc, bỏ tin của mình', () {
      expect(
        firstUnreadMessageId(
          page,
          lastReadMessageId: 'm2',
          currentUserId: 'me',
        ),
        'm4',
      );
      expect(
        firstUnreadMessageId(
          page,
          lastReadMessageId: 'm1',
          currentUserId: 'me',
        ),
        'm2',
      );
    });

    test(
      'đọc tới tin cuối / không có mốc / mốc ngoài trang: không có vạch',
      () {
        expect(
          firstUnreadMessageId(
            page,
            lastReadMessageId: 'm4',
            currentUserId: 'me',
          ),
          isNull,
        );
        expect(
          firstUnreadMessageId(
            page,
            lastReadMessageId: null,
            currentUserId: 'me',
          ),
          isNull,
        );
        expect(
          firstUnreadMessageId(
            page,
            lastReadMessageId: 'x',
            currentUserId: 'me',
          ),
          isNull,
        );
      },
    );

    test('đoạn tải bằng after_id: tin đầu tiên của người khác', () {
      final window = [_m('a1', sender: 'me', minute: 1), _m('a2', minute: 2)];
      expect(
        firstUnreadMessageId(
          window,
          lastReadMessageId: 'old',
          currentUserId: 'me',
          windowStartsAfterMarker: true,
        ),
        'a2',
      );
    });

    test('mốc nằm ngoài trang mới nhất và còn tin cũ hơn thì tải after_id', () {
      expect(
        unreadStartsBeforePage(page, lastReadMessageId: 'old', hasOlder: true),
        isTrue,
      );
      expect(
        unreadStartsBeforePage(page, lastReadMessageId: 'm2', hasOlder: true),
        isFalse,
      );
      expect(
        unreadStartsBeforePage(page, lastReadMessageId: 'old', hasOlder: false),
        isFalse,
      );
    });
  });

  group('gợi ý nhắc tên', () {
    const members = [
      MentionCandidate(userId: 'me', name: 'Tôi'),
      MentionCandidate(userId: 'u1', name: 'Nguyễn Lan'),
      MentionCandidate(userId: 'u2', name: 'Trần Minh'),
    ];

    test('đoạn @ đang gõ ngay trước con trỏ', () {
      final token = activeMentionToken('chào @la', 8);
      expect(token?.start, 5);
      expect(token?.query, 'la');
      expect(activeMentionToken('email a@b', 9), isNull);
      expect(activeMentionToken('@', 1)?.query, '');
    });

    test('có quyền: "Nhắc cả nhóm" đứng đầu, bỏ chính mình', () {
      final result = buildMentionSuggestions(
        members: members,
        query: '',
        canMentionAll: true,
        currentUserId: 'me',
      );
      expect(result.first.isAll, isTrue);
      expect(result.skip(1).map((c) => c.userId), ['u1', 'u2']);
    });

    test('không có quyền (hoặc chat 1-1): không có mục nhắc cả nhóm', () {
      final result = buildMentionSuggestions(
        members: members,
        query: '',
        canMentionAll: false,
        currentUserId: 'me',
      );
      expect(result.any((c) => c.isAll), isFalse);
    });

    test('lọc theo chữ gõ, không phân biệt dấu', () {
      final result = buildMentionSuggestions(
        members: members,
        query: 'lan',
        canMentionAll: true,
        currentUserId: 'me',
      );
      expect(result.map((c) => c.userId), ['u1']);
      final all = buildMentionSuggestions(
        members: members,
        query: 'al',
        canMentionAll: true,
      );
      expect(all.first.isAll, isTrue);
    });

    test('chọn mục chèn @All / @Tên vào đúng chỗ', () {
      const text = 'Mọi người @a ơi';
      final token = activeMentionToken(text, 12)!;
      final applied = applyMentionCandidate(
        text,
        token,
        const MentionCandidate.all(),
      );
      expect(applied.text, 'Mọi người @All ơi');
      expect(applied.cursor, 15);
    });

    test('mã người được nhắc theo @Tên trong nội dung', () {
      expect(collectMentionedUserIds('Chào @Nguyễn Lan và @All', members), [
        'u1',
      ]);
      expect(collectMentionedUserIds('@Nguyễn Lanh', members), isEmpty);
    });
  });

  group('liên kết', () {
    test('URL đầu tiên, bỏ dấu câu cuối', () {
      expect(
        firstHttpUrl('xem https://vidu.vn/a?b=1. và http://x.vn'),
        'https://vidu.vn/a?b=1',
      );
      expect(firstHttpUrl('không có link'), isNull);
    });

    test('đọc metadata.link_preview của tin', () {
      final message = _m(
        'm1',
        metadata: {
          'link_preview': {
            'id': 'p1',
            'url': 'https://www.vidu.vn/bai',
            'title': 'Tiêu đề',
            'has_image': true,
          },
        },
      );
      final preview = message.linkPreview!;
      expect(preview.title, 'Tiêu đề');
      expect(preview.domain, 'vidu.vn');
      expect(preview.hasImage, isTrue);
      expect(
        _m('m2', secret: true, metadata: message.metadata).linkPreview,
        isNull,
      );
      expect(
        LinkPreview.fromJson({'id': 'x', 'url': 'javascript:alert(1)'}),
        isNull,
      );
    });
  });

  group('chọn nhiều', () {
    test('Thu hồi chỉ bật khi mọi tin chọn là của mình', () {
      expect(
        canRecallSelection([_m('a', sender: 'me'), _m('b', sender: 'me')]),
        isTrue,
      );
      expect(canRecallSelection([_m('a', sender: 'me'), _m('b')]), isFalse);
      expect(
        canRecallSelection([_m('a', sender: 'me', deleted: true)]),
        isFalse,
      );
      expect(canRecallSelection(const []), isFalse);
    });

    test('không chuyển tiếp tin đã thu hồi', () {
      expect(canForwardSelection([_m('a'), _m('b')]), isTrue);
      expect(canForwardSelection([_m('a', deleted: true)]), isFalse);
    });

    test('tin đang gửi / tin hệ thống / tin bí mật không chọn được', () {
      expect(isSelectableMessage(_m('local-1')), isFalse);
      expect(isSelectableMessage(_m('s', kind: 'system')), isFalse);
      expect(isSelectableMessage(_m('x', secret: true)), isFalse);
      expect(isSelectableMessage(_m('ok')), isTrue);
    });

    test('ghép chữ sao chép theo thứ tự thời gian, bỏ tệp / tin bí mật', () {
      final file = MessageAttachment(
        id: 'a',
        workspaceId: 'ws',
        messageId: 'f',
        fileId: 'f1',
        createdAt: DateTime(2026),
        file: UploadedMessageFile(
          id: 'f1',
          name: 'anh.png',
          mimeType: 'image/png',
          byteSize: 1,
          downloadPath: '/f',
          createdAt: DateTime(2026),
        ),
      );
      final text = buildSelectionCopyText([
        _m('b', sender: 'me', minute: 7, body: 'Ok'),
        _m('a', minute: 5, body: 'Họp lúc 9h'),
        _m('s', minute: 6, secret: true, body: 'bí mật'),
        _m('f', minute: 8, body: 'Đã gửi ảnh', attachments: [file]),
      ], senderName: (message) => message.isMine ? 'Lâm' : 'Lan');
      expect(text, 'Lan [09:05]: Họp lúc 9h\nLâm [09:07]: Ok');
    });
  });

  group('mentionNameRanges', () {
    String pick(String body, List<String> names) => [
      for (final r in mentionNameRanges(body, names))
        body.substring(r.start, r.end),
    ].join('|');

    test('tô tên có dấu, có khoảng trắng; ưu tiên tên dài', () {
      expect(
        pick('Chào @Đức Lâm và @lan anh, cả @Lan nữa', [
          'Đức Lâm',
          'Lan',
          'Lan Anh',
        ]),
        '@Đức Lâm|@lan anh|@Lan',
      );
    });

    test('không dính chữ trước / sau; @All luôn được tô', () {
      expect(pick('mail@Lan.vn @Lanh @All', ['Lan']), '@All');
      expect(pick('Không nhắc ai', ['Lan']), '');
      expect(pick('@Đức', ['Đức Lâm']), '');
    });
  });
}
