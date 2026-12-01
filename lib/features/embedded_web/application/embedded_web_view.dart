import 'package:flutter/widgets.dart';

/// Sự kiện từ WebView của trang nhúng.
sealed class EmbeddedWebEvent {
  const EmbeddedWebEvent();
}

/// Tiến độ tải trang chính (0–100).
final class EmbeddedWebProgress extends EmbeddedWebEvent {
  const EmbeddedWebProgress(this.percent);

  final int percent;
}

/// Trang chính tải xong.
final class EmbeddedWebLoaded extends EmbeddedWebEvent {
  const EmbeddedWebLoaded();
}

/// Không tải được trang chính (mất mạng, máy chủ không trả lời, chứng chỉ sai).
final class EmbeddedWebLoadFailed extends EmbeddedWebEvent {
  const EmbeddedWebLoadFailed({required this.offline});

  /// Lỗi tra tên / kết nối / hết giờ: nhiều khả năng do mạng của máy.
  final bool offline;
}

/// Liên kết ra ngoài trang: app mở bằng trình duyệt / ứng dụng của hệ thống.
final class EmbeddedWebOpenExternal extends EmbeddedWebEvent {
  const EmbeddedWebOpenExternal(this.uri);

  final Uri uri;
}

/// Trang xin về app (`webtui://chat`): đóng màn.
final class EmbeddedWebCloseRequested extends EmbeddedWebEvent {
  const EmbeddedWebCloseRequested();
}

/// Trang vừa tự chuyển sang địa chỉ ngoài phạm vi (vd. gửi form sang trang
/// khác, Android không hỏi trước): app đã dừng trang.
final class EmbeddedWebLeftScope extends EmbeddedWebEvent {
  const EmbeddedWebLeftScope(this.uri);

  final Uri uri;
}

/// Tiến trình dựng trang đã chết: phải tạo WebView mới.
final class EmbeddedWebRendererGone extends EmbeddedWebEvent {
  const EmbeddedWebRendererGone();
}

/// Trang muốn tải tệp xuống: chưa hỗ trợ trong app.
final class EmbeddedWebDownloadBlocked extends EmbeddedWebEvent {
  const EmbeddedWebDownloadBlocked();
}

/// Hộp `alert` / `confirm` của trang, do app vẽ (hộp hệ thống vẽ đè cả lớp
/// khoá app và giả được hộp của app).
abstract interface class EmbeddedWebDialogs {
  Future<void> alert(String message);

  Future<bool> confirm(String message);
}

/// Cổng tới WebView thật (`data/webview_flutter_embedded_view.dart`): màn chỉ
/// dùng cổng này nên test được bằng bản giả.
abstract interface class EmbeddedWebView {
  Widget build();

  Stream<EmbeddedWebEvent> get events;

  /// Cài luật điều hướng, hộp thoại, chọn tệp, làm cứng. Gọi một lần, trước [load].
  Future<void> attach(EmbeddedWebDialogs dialogs);

  Future<void> load(Uri uri);

  Future<void> reload();

  /// Lùi một trang trong WebView; `false` khi không còn trang để lùi.
  Future<bool> goBack();

  Future<void> dispose();
}
