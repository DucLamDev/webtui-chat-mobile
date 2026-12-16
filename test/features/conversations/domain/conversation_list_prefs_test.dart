import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_list_prefs.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';

void main() {
  final at = DateTime.utc(2026, 11, 17, 9);

  test('ghim lấy từ máy chủ, đánh dấu chưa đọc không làm mất ghim', () {
    final pinned = _item('a', pinnedAt: at);
    final prefs = ConversationListPrefs.empty.withMarkedUnread('a', true);
    expect(prefs.apply(pinned).favorite, isTrue);
    expect(prefs.apply(pinned).pinnedAt, at);
  });

  test('đánh dấu chưa đọc: hiện số 1 khi đã đọc hết, giữ số thật nếu có', () {
    final prefs = ConversationListPrefs.empty
        .withMarkedUnread('a', true)
        .withMarkedUnread('b', true);
    expect(prefs.apply(_item('a')).unreadCount, 1);
    expect(prefs.apply(_item('b', unread: 5)).unreadCount, 5);
    expect(prefs.withMarkedUnread('a', false).apply(_item('a')).unreadCount, 0);
  });

  test('ẩn theo máy chủ: tới khi có tin mới hơn lúc ẩn thì tự hiện lại', () {
    const prefs = ConversationListPrefs.empty;
    final hidden = _item('a', lastMessageAt: at, hiddenAt: at);
    expect(prefs.isHidden(hidden), isTrue);
    expect(
      prefs.isHidden(
        _item(
          'a',
          lastMessageAt: at.add(const Duration(seconds: 1)),
          hiddenAt: at,
        ),
      ),
      isFalse,
    );
    expect(prefs.isHidden(_item('a', lastMessageAt: at)), isFalse);
  });

  test('chỉ mốc ẩn quyết định ẩn, giống web (mốc xoá phía mình thì không)', () {
    const prefs = ConversationListPrefs.empty;
    // Xoá phía mình đặt cả mốc ẩn: ẩn tới khi có tin mới hơn.
    expect(
      prefs.isHidden(
        _item('a', lastMessageAt: at, clearedAt: at, hiddenAt: at),
      ),
      isTrue,
    );
    // Đã bỏ ẩn (mốc ẩn = null) dù từng xoá phía mình: hiện lại.
    expect(
      prefs.isHidden(_item('a', lastMessageAt: at, clearedAt: at)),
      isFalse,
    );
  });

  test('máy chủ cũ: ghim / ẩn trên máy vẫn áp lên danh sách', () {
    final prefs = ConversationListPrefs.empty
        .withPinned('a', true)
        .withHidden('b', at);
    expect(prefs.apply(_item('a', lastMessageAt: at)).favorite, isTrue);
    expect(prefs.isHidden(_item('b', lastMessageAt: at)), isTrue);
    expect(
      prefs.isHidden(
        _item('b', lastMessageAt: at.add(const Duration(minutes: 1))),
      ),
      isFalse,
    );
    final cleared = prefs.withPinned('a', false).withHidden('b', null);
    expect(cleared.apply(_item('a', lastMessageAt: at)).favorite, isFalse);
    expect(cleared.isHidden(_item('b', lastMessageAt: at)), isFalse);
  });

  test('ghim / ẩn cũ trên máy: nhận ra và xoá sau khi đã đẩy lên máy chủ', () {
    final legacy = ConversationListPrefs(
      pinned: const {'a'},
      unpinned: const {'b'},
      markedUnread: const {'c'},
      hiddenAt: {'d': at},
    );
    expect(legacy.hasLegacyState, isTrue);
    final done = legacy.withoutLegacyState();
    expect(done.hasLegacyState, isFalse);
    expect(done.markedUnread, {'c'});
    expect(done.pinned, isEmpty);
    expect(done.hiddenAt, isEmpty);
    expect(
      const ConversationListPrefs(unpinned: {'b'}).hasLegacyState,
      isFalse,
    );
  });

  test('lưu rồi đọc lại giữ nguyên; dữ liệu hỏng thì về rỗng', () {
    final prefs = ConversationListPrefs(
      pinned: const {'a'},
      unpinned: const {'b'},
      markedUnread: const {'c'},
      hiddenAt: {'d': at},
    );
    final back = ConversationListPrefs.decode(prefs.encode());
    expect(back.pinned, {'a'});
    expect(back.unpinned, {'b'});
    expect(back.markedUnread, {'c'});
    expect(back.hiddenAt, {'d': at});

    for (final raw in [null, '', '{', '[]', '{"pinned": 3, "hidden": []}']) {
      expect(ConversationListPrefs.decode(raw).isEmpty, isTrue, reason: raw);
    }
    final mixed = ConversationListPrefs.decode(
      '{"pinned": ["x", 1, " ", " y "], "hidden": {"z": "khong-phai-ngay"}}',
    );
    expect(mixed.pinned, {'x', 'y'});
    expect(mixed.hiddenAt, isEmpty);
  });
}

ConversationSummary _item(
  String id, {
  bool favorite = false,
  int unread = 0,
  DateTime? lastMessageAt,
  DateTime? pinnedAt,
  DateTime? hiddenAt,
  DateTime? clearedAt,
}) {
  return ConversationSummary(
    id: id,
    workspaceId: 'ws',
    channelId: id,
    kind: ConversationKind.direct,
    title: id,
    preview: '',
    updatedAt: DateTime.utc(2026, 11, 1),
    channelVisibility: ChannelVisibility.direct,
    favorite: favorite || pinnedAt != null,
    unreadCount: unread,
    lastMessageAt: lastMessageAt,
    pinnedAt: pinnedAt,
    hiddenAt: hiddenAt,
    clearedAt: clearedAt,
  );
}
