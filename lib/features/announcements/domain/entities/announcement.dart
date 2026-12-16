/// Bộ lọc danh sách thông báo công ty.
enum AnnouncementFilter {
  all('all'),

  /// Cần xử lý: bài chưa đọc hoặc cần xác nhận mà mình chưa xác nhận.
  pending('pending');

  const AnnouncementFilter(this.wire);
  final String wire;
}

/// Bộ lọc danh sách người nhận (chỉ người có quyền quản lý xem được).
enum AnnouncementRecipientFilter {
  all('all'),
  pending('pending'),
  acknowledged('acknowledged'),
  unread('unread');

  const AnnouncementRecipientFilter(this.wire);
  final String wire;
}

/// Nhãn trạng thái trên một dòng thông báo. [requiresAck] chỉ dùng ở màn chi
/// tiết: nói loại bài, không nói mình còn phải làm gì.
enum AnnouncementBadge { needsAck, unread, withdrawn, requiresAck }

final class AnnouncementAuthor {
  const AnnouncementAuthor({
    this.userId = '',
    this.displayName = '',
    this.avatarUrl,
  });

  final String userId;
  final String displayName;
  final String? avatarUrl;
}

/// Một thông báo công ty. `body` là chữ thường (giữ xuống dòng), không phải
/// HTML / markdown. Bài đã thu hồi chỉ còn tiêu đề, `body` rỗng.
final class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    this.body = '',
    this.requireAck = false,
    this.audience = 'all',
    this.departmentIds = const [],
    this.author = const AnnouncementAuthor(),
    this.createdAt,
    this.withdrawnAt,
    this.myReadAt,
    this.myAcknowledgedAt,
    this.isRecipient = false,
    this.canManage = false,
    this.recipientCount,
    this.readCount,
    this.acknowledgedCount,
  });

  final String id;
  final String title;
  final String body;
  final bool requireAck;
  final String audience;
  final List<String> departmentIds;
  final AnnouncementAuthor author;
  final DateTime? createdAt;
  final DateTime? withdrawnAt;
  final DateTime? myReadAt;
  final DateTime? myAcknowledgedAt;

  /// Bài có gửi tới mình không. Người có quyền quản lý xem được cả bài không
  /// gửi cho mình: các bài đó không gắn nhãn "phải làm".
  final bool isRecipient;
  final bool canManage;

  /// Ba số đếm chỉ có khi [canManage].
  final int? recipientCount;
  final int? readCount;
  final int? acknowledgedCount;

  bool get isWithdrawn => withdrawnAt != null;

  /// Mình là người nhận, bài còn hiệu lực và mình chưa xác nhận.
  bool get needsAck =>
      isRecipient && requireAck && !isWithdrawn && myAcknowledgedAt == null;

  /// Mình là người nhận, bài còn hiệu lực và mình chưa mở đọc.
  bool get isUnread => isRecipient && !isWithdrawn && myReadAt == null;

  /// Còn việc phải làm với bài này (khớp bộ lọc "Cần xử lý").
  bool get isPending => needsAck || isUnread;

  /// Nút "Đã đọc và xác nhận" chỉ hiện khi bài cần xác nhận mà mình chưa xác nhận.
  bool get canAcknowledge => needsAck;

  /// Đã xác nhận (hiện dòng "Bạn đã xác nhận lúc ...").
  bool get hasAcknowledged =>
      isRecipient && requireAck && !isWithdrawn && myAcknowledgedAt != null;

  List<AnnouncementBadge> get badges => [
    if (isWithdrawn) AnnouncementBadge.withdrawn,
    if (needsAck) AnnouncementBadge.needsAck,
    if (isUnread) AnnouncementBadge.unread,
  ];

  /// Nhãn ở màn chi tiết: chỉ loại không đổi trong lúc đang đọc. "Chưa đọc" và
  /// "Cần xác nhận" của danh sách mất ngay khi mở / xác nhận xong, để ở đây thì
  /// chữ của bài bị nhảy lên.
  List<AnnouncementBadge> get detailBadges => [
    if (isWithdrawn)
      AnnouncementBadge.withdrawn
    else if (requireAck)
      AnnouncementBadge.requiresAck,
  ];

  Announcement withReceipt(AnnouncementReceipt receipt) => Announcement(
    id: id,
    title: title,
    body: body,
    requireAck: requireAck,
    audience: audience,
    departmentIds: departmentIds,
    author: author,
    createdAt: createdAt,
    withdrawnAt: withdrawnAt,
    myReadAt: receipt.myReadAt ?? myReadAt,
    myAcknowledgedAt: receipt.myAcknowledgedAt ?? myAcknowledgedAt,
    isRecipient: isRecipient,
    canManage: canManage,
    recipientCount: recipientCount,
    readCount: readCount,
    acknowledgedCount: acknowledgedCount,
  );
}

final class AnnouncementPage {
  const AnnouncementPage({required this.items, this.nextCursor});

  final List<Announcement> items;

  /// Vắng = hết danh sách.
  final String? nextCursor;
}

/// `GET /summary`: huy hiệu trên ô Thông báo công ty dùng [pendingCount].
final class AnnouncementSummary {
  const AnnouncementSummary({
    this.unreadCount = 0,
    this.pendingAckCount = 0,
    this.pendingCount = 0,
    this.canManage = false,
  });

  final int unreadCount;
  final int pendingAckCount;
  final int pendingCount;
  final bool canManage;
}

/// Kết quả `read` / `acknowledge`: mốc của riêng mình.
final class AnnouncementReceipt {
  const AnnouncementReceipt({this.myReadAt, this.myAcknowledgedAt});

  final DateTime? myReadAt;
  final DateTime? myAcknowledgedAt;
}

final class AnnouncementRecipient {
  const AnnouncementRecipient({
    required this.userId,
    this.displayName = '',
    this.avatarUrl,
    this.readAt,
    this.acknowledgedAt,
  });

  final String userId;
  final String displayName;
  final String? avatarUrl;
  final DateTime? readAt;
  final DateTime? acknowledgedAt;
}

final class AnnouncementRecipientPage {
  const AnnouncementRecipientPage({required this.items, this.nextCursor});

  final List<AnnouncementRecipient> items;
  final String? nextCursor;
}

final class AnnouncementRemindResult {
  const AnnouncementRemindResult({this.remindedCount = 0, this.remindedAt});

  final int remindedCount;
  final DateTime? remindedAt;
}
