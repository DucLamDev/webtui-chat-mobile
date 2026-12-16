import 'dart:async';

import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/announcements/domain/entities/announcement.dart';
import 'package:webtui_chat/features/announcements/domain/repositories/announcement_repository.dart';

Announcement fakeAnnouncement(
  String id, {
  String title = 'Lịch nghỉ lễ',
  String body = 'Nội dung thông báo',
  bool requireAck = false,
  bool isRecipient = true,
  bool canManage = false,
  DateTime? withdrawnAt,
  DateTime? myReadAt,
  DateTime? myAcknowledgedAt,
  int? recipientCount,
  int? readCount,
  int? acknowledgedCount,
}) {
  return Announcement(
    id: id,
    title: title,
    body: body,
    requireAck: requireAck,
    author: const AnnouncementAuthor(userId: 'u1', displayName: 'Chị Hoa'),
    createdAt: DateTime.utc(2026, 12, 15, 3, 30),
    withdrawnAt: withdrawnAt,
    myReadAt: myReadAt,
    myAcknowledgedAt: myAcknowledgedAt,
    isRecipient: isRecipient,
    canManage: canManage,
    recipientCount: recipientCount,
    readCount: readCount,
    acknowledgedCount: acknowledgedCount,
  );
}

Failure fakeFailure(FailureKind kind, {String? code, String? message}) =>
    Failure(kind: kind, message: message ?? 'Có lỗi xảy ra.', code: code);

/// Kho giả: danh sách theo trang, ghi lại lời gọi.
final class FakeAnnouncementRepository implements AnnouncementRepository {
  FakeAnnouncementRepository({
    this.pages = const {},
    this.detail,
    this.summaryValue = const AnnouncementSummary(),
    this.recipientPages = const {},
    this.listFailure,
    this.detailFailure,
    this.ackFailure,
    this.readFailure,
    this.remindFailure,
    this.withdrawFailure,
    this.remindedCount = 2,
  });

  /// Khoá = con trỏ (`''` là trang đầu), mỗi bộ lọc dùng chung.
  Map<String, AnnouncementPage> pages;
  Announcement? detail;
  AnnouncementSummary summaryValue;
  Map<String, AnnouncementRecipientPage> recipientPages;
  Failure? listFailure;
  Failure? detailFailure;
  Failure? ackFailure;
  Failure? readFailure;
  Failure? remindFailure;
  Failure? withdrawFailure;
  int remindedCount;

  /// Con trỏ trang tải thêm bị lỗi mạng.
  final failingCursors = <String>{};

  /// Đặt thì trả lời "đã đọc" chỉ về khi hoàn thành (mạng chậm).
  Completer<void>? readGate;

  final calls = <String>[];

  @override
  Future<Result<AnnouncementPage>> list({
    required String workspaceId,
    required AnnouncementFilter filter,
    int limit = 20,
    String? cursor,
  }) async {
    calls.add('list ${filter.wire} ${cursor ?? ''}');
    final failure = listFailure;
    if (failure != null) return FailureResult(failure);
    if (failingCursors.contains(cursor)) {
      return FailureResult(fakeFailure(FailureKind.network));
    }
    return Success(pages[cursor ?? ''] ?? const AnnouncementPage(items: []));
  }

  @override
  Future<Result<AnnouncementSummary>> summary({
    required String workspaceId,
  }) async {
    calls.add('summary');
    return Success(summaryValue);
  }

  @override
  Future<Result<Announcement>> get({
    required String workspaceId,
    required String announcementId,
  }) async {
    calls.add('get $announcementId');
    final failure = detailFailure;
    if (failure != null) return FailureResult(failure);
    return Success(detail!);
  }

  @override
  Future<Result<AnnouncementReceipt>> markRead({
    required String workspaceId,
    required String announcementId,
  }) async {
    calls.add('read $announcementId');
    await readGate?.future;
    final failure = readFailure;
    if (failure != null) return FailureResult(failure);
    return Success(AnnouncementReceipt(myReadAt: DateTime.utc(2026, 12, 16)));
  }

  @override
  Future<Result<AnnouncementReceipt>> acknowledge({
    required String workspaceId,
    required String announcementId,
  }) async {
    calls.add('ack $announcementId');
    final failure = ackFailure;
    if (failure != null) return FailureResult(failure);
    return Success(
      AnnouncementReceipt(
        myReadAt: DateTime.utc(2026, 12, 16, 1),
        myAcknowledgedAt: DateTime.utc(2026, 12, 16, 1, 5),
      ),
    );
  }

  @override
  Future<Result<AnnouncementRecipientPage>> recipients({
    required String workspaceId,
    required String announcementId,
    required AnnouncementRecipientFilter status,
    int limit = 30,
    String? cursor,
  }) async {
    calls.add('recipients ${status.wire} ${cursor ?? ''}');
    return Success(
      recipientPages['${status.wire}|${cursor ?? ''}'] ??
          const AnnouncementRecipientPage(items: []),
    );
  }

  @override
  Future<Result<AnnouncementRemindResult>> remind({
    required String workspaceId,
    required String announcementId,
  }) async {
    calls.add('remind $announcementId');
    final failure = remindFailure;
    if (failure != null) return FailureResult(failure);
    return Success(AnnouncementRemindResult(remindedCount: remindedCount));
  }

  @override
  Future<Result<void>> withdraw({
    required String workspaceId,
    required String announcementId,
  }) async {
    calls.add('withdraw $announcementId');
    final failure = withdrawFailure;
    if (failure != null) return FailureResult(failure);
    return const Success(null);
  }
}
