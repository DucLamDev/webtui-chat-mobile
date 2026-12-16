import '../../../../core/result/result.dart';
import '../../../../core/result/result_guard.dart';
import '../../domain/entities/announcement.dart';
import '../../domain/repositories/announcement_repository.dart';
import '../datasources/announcement_remote_data_source.dart';

final class AnnouncementRepositoryImpl implements AnnouncementRepository {
  const AnnouncementRepositoryImpl(this._remote);

  final AnnouncementRemoteDataSource _remote;

  @override
  Future<Result<AnnouncementPage>> list({
    required String workspaceId,
    required AnnouncementFilter filter,
    int limit = 20,
    String? cursor,
  }) => guardResult(
    () => _remote.list(
      workspaceId: workspaceId,
      filter: filter,
      limit: limit,
      cursor: cursor,
    ),
  );

  @override
  Future<Result<AnnouncementSummary>> summary({required String workspaceId}) =>
      guardResult(() => _remote.summary(workspaceId: workspaceId));

  @override
  Future<Result<Announcement>> get({
    required String workspaceId,
    required String announcementId,
  }) => guardResult(
    () => _remote.get(workspaceId: workspaceId, announcementId: announcementId),
  );

  @override
  Future<Result<AnnouncementReceipt>> markRead({
    required String workspaceId,
    required String announcementId,
  }) => guardResult(
    () => _remote.markRead(
      workspaceId: workspaceId,
      announcementId: announcementId,
    ),
  );

  @override
  Future<Result<AnnouncementReceipt>> acknowledge({
    required String workspaceId,
    required String announcementId,
  }) => guardResult(
    () => _remote.acknowledge(
      workspaceId: workspaceId,
      announcementId: announcementId,
    ),
  );

  @override
  Future<Result<AnnouncementRecipientPage>> recipients({
    required String workspaceId,
    required String announcementId,
    required AnnouncementRecipientFilter status,
    int limit = 30,
    String? cursor,
  }) => guardResult(
    () => _remote.recipients(
      workspaceId: workspaceId,
      announcementId: announcementId,
      status: status,
      limit: limit,
      cursor: cursor,
    ),
  );

  @override
  Future<Result<AnnouncementRemindResult>> remind({
    required String workspaceId,
    required String announcementId,
  }) => guardResult(
    () => _remote.remind(
      workspaceId: workspaceId,
      announcementId: announcementId,
    ),
  );

  @override
  Future<Result<void>> withdraw({
    required String workspaceId,
    required String announcementId,
  }) => guardResult(
    () => _remote.withdraw(
      workspaceId: workspaceId,
      announcementId: announcementId,
    ),
  );
}
