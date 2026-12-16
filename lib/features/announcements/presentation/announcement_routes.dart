import '../domain/announcement_id.dart';

/// Danh sách thông báo công ty: `/announcements?workspaceId=`.
const announcementsPath = '/announcements';

/// Đường dẫn mở một thông báo; `null` khi [announcementId] hoặc [workspaceId]
/// không hợp lệ.
String? announcementDetailLocation({
  required String workspaceId,
  required String? announcementId,
}) {
  final id = announcementId?.trim();
  if (!isValidAnnouncementId(id) || workspaceId.trim().isEmpty) return null;
  return Uri(
    path: '$announcementsPath/$id',
    queryParameters: <String, String>{'workspaceId': workspaceId.trim()},
  ).toString();
}

/// Đường dẫn danh sách thông báo của workspace.
String announcementsListLocation(String workspaceId) => Uri(
  path: announcementsPath,
  queryParameters: <String, String>{'workspaceId': workspaceId},
).toString();
