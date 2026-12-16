import '../../../../core/result/result.dart';
import '../entities/announcement.dart';

abstract interface class AnnouncementRepository {
  Future<Result<AnnouncementPage>> list({
    required String workspaceId,
    required AnnouncementFilter filter,
    int limit = 20,
    String? cursor,
  });

  Future<Result<AnnouncementSummary>> summary({required String workspaceId});

  Future<Result<Announcement>> get({
    required String workspaceId,
    required String announcementId,
  });

  Future<Result<AnnouncementReceipt>> markRead({
    required String workspaceId,
    required String announcementId,
  });

  Future<Result<AnnouncementReceipt>> acknowledge({
    required String workspaceId,
    required String announcementId,
  });

  Future<Result<AnnouncementRecipientPage>> recipients({
    required String workspaceId,
    required String announcementId,
    required AnnouncementRecipientFilter status,
    int limit = 30,
    String? cursor,
  });

  Future<Result<AnnouncementRemindResult>> remind({
    required String workspaceId,
    required String announcementId,
  });

  Future<Result<void>> withdraw({
    required String workspaceId,
    required String announcementId,
  });
}
