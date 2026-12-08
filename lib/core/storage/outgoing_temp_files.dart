import 'dart:io';

import 'package:path/path.dart' as path;

/// Tệp tạm bản rõ của tệp GỬI ĐI mà app tự tạo trong thư mục tạm, không có
/// hàng chờ gửi nào giữ đường dẫn tới (xoá được an toàn):
/// - ảnh đại diện đã cắt vuông (`avatar_<số>.png`, xem
///   `ImagePickerAvatarRepository`): xoá ngay sau khi tải lên;
/// - video đã nén chờ tải lên (`webtui-video-upload`, xem
///   `CompressedVideoFileStore`): lượt gửi lại luôn nén lại từ tệp gốc.
///
/// KHÔNG đụng ghi âm vừa thu (`voice_*.m4a`): hàng chờ gửi giữ đường dẫn tới
/// tệp đó để gửi lại sau khi mở lại app.
const compressedVideoFolderName = 'webtui-video-upload';

final RegExp _pickedAvatarName = RegExp(r'^avatar_\d+\.png$');

/// [filePath] là ảnh đại diện đã cắt do app tạo (không phải tệp của người
/// dùng).
bool isPickedAvatarTempFile(String filePath) =>
    _pickedAvatarName.hasMatch(path.basename(filePath));

/// Xoá ảnh đại diện đã cắt sau khi tải lên (thành công hay lỗi: lần sau
/// chọn lại ảnh). Tệp không phải ảnh do app tạo thì để nguyên.
Future<void> discardPickedAvatarFile(String filePath) async {
  if (!isPickedAvatarTempFile(filePath)) return;
  try {
    await File(filePath).delete();
  } on FileSystemException {
    // Đã bị xoá / không xoá được: lần mở app sau dọn lại.
  }
}

/// Dọn tệp gửi đi còn sót trong [temporaryDirectory] (gọi khi mở app): ảnh
/// đại diện đã cắt và video đã nén từ lần chạy trước.
Future<void> clearOutgoingTempFiles(Directory temporaryDirectory) async {
  try {
    if (!await temporaryDirectory.exists()) return;
    await for (final entity in temporaryDirectory.list(followLinks: false)) {
      if (entity is File && isPickedAvatarTempFile(entity.path)) {
        try {
          await entity.delete();
        } on FileSystemException {
          // Bỏ qua tệp không xoá được.
        }
      }
    }
    final videos = Directory(
      path.join(temporaryDirectory.path, compressedVideoFolderName),
    );
    if (await videos.exists()) await videos.delete(recursive: true);
  } on FileSystemException {
    // Lần mở sau dọn lại.
  }
}
