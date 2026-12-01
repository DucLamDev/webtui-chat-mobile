import 'package:flutter/foundation.dart';

/// Trang web của hệ thống khác mở ngay trong app (WebView): trang quản trị,
/// AutoSocial. Người dùng đăng nhập ngay trong trang (tài khoản của trang đó);
/// app không chuyển token chat sang. Chỉ nhận `https`.
@immutable
final class EmbeddedWebPage {
  EmbeddedWebPage({
    required this.id,
    required this.title,
    required Uri startUri,
  }) : startUri = startUri.normalizePath() {
    if (startUri.scheme != 'https' ||
        startUri.host.isEmpty ||
        startUri.userInfo.isNotEmpty ||
        startUri.hasFragment) {
      throw ArgumentError.value(startUri, 'startUri', 'cần https://<host>');
    }
  }

  /// Khoá ổn định (`admin`, `autosocial`): tên route, khoá widget, test.
  final String id;

  /// Tên đọc cho trình đọc màn hình và hộp thoại của trang.
  final String title;

  /// Trang mở đầu tiên.
  final Uri startUri;

  /// `https://<host>[:cổng]` của trang.
  String get origin => _origin(startUri);

  /// Tên máy hiện trong hộp thoại của trang (người dùng biết lời nhắn đến từ
  /// đâu, không nhầm với hộp của app).
  String get host => startUri.host;

  /// Tiền tố đường dẫn được ở trong WebView (vd. `/admin`); rỗng = cả trang.
  /// Chỉ để trải nghiệm (không lạc sang web chat / API), KHÔNG phải ranh giới
  /// bảo mật: mọi trang cùng origin dùng chung cookie / localStorage.
  String get scopePath {
    final path = startUri.path;
    return path.endsWith('/') ? path.substring(0, path.length - 1) : path;
  }

  @override
  bool operator ==(Object other) =>
      other is EmbeddedWebPage &&
      other.id == id &&
      other.title == title &&
      other.startUri == startUri;

  @override
  int get hashCode => Object.hash(id, title, startUri);
}

/// Làm gì với một lần điều hướng khung chính của trang nhúng.
enum EmbeddedWebNavigation {
  /// Ở lại trong WebView (cùng origin, trong tiền tố đường dẫn của trang).
  allow,

  /// Mở bằng trình duyệt / ứng dụng của hệ thống (trang khác, mailto, tel).
  external,

  /// Đóng màn, về app: nút "Về giao diện chat" của trang quản trị (`webtui://chat`).
  close,

  /// Bỏ qua: kiểu địa chỉ không an toàn (`javascript:`, `data:`, `file:`,
  /// `intent:`, `blob:`…) hoặc liên kết vào app không rõ.
  block,
}

const _externalSchemes = {'http', 'https', 'mailto', 'tel', 'sms'};

/// Luật điều hướng của trang nhúng; mọi thứ không khớp luật nào đều bị chặn.
EmbeddedWebNavigation decideEmbeddedWebNavigation(
  EmbeddedWebPage page,
  Uri target,
) {
  final scheme = target.scheme.toLowerCase();
  if (scheme == 'about') {
    final path = target.path.toLowerCase();
    return path == 'blank' || path == 'srcdoc'
        ? EmbeddedWebNavigation.allow
        : EmbeddedWebNavigation.block;
  }
  if (scheme == 'webtui') {
    return target.host.toLowerCase() == 'chat' &&
            (target.path.isEmpty || target.path == '/')
        ? EmbeddedWebNavigation.close
        : EmbeddedWebNavigation.block;
  }
  if (scheme == 'https' &&
      target.userInfo.isEmpty &&
      _origin(target) == page.origin &&
      _inScope(target.normalizePath().path, page.scopePath)) {
    return EmbeddedWebNavigation.allow;
  }
  if (_externalSchemes.contains(scheme)) {
    // Có tài khoản trong địa chỉ (`https://a@b`) dễ giả tên trang: không mở.
    if ((scheme == 'http' || scheme == 'https') &&
        (target.host.isEmpty || target.userInfo.isNotEmpty)) {
      return EmbeddedWebNavigation.block;
    }
    return EmbeddedWebNavigation.external;
  }
  return EmbeddedWebNavigation.block;
}

/// Hộp `alert` / `confirm` chỉ được hiện khi do chính trang gọi: khung https
/// đúng origin. Khung con bên thứ ba hay trang lạ vừa lọt vào (Android gửi form
/// POST) không được mượn tên trang để hỏi người dùng. Không xét tiền tố đường
/// dẫn (không phải ranh giới bảo mật; WebView có thể báo địa chỉ khung ban đầu).
bool isEmbeddedWebDialogSource(EmbeddedWebPage page, String url) {
  final uri = Uri.tryParse(url);
  return uri != null &&
      uri.scheme.toLowerCase() == 'https' &&
      uri.userInfo.isEmpty &&
      _origin(uri) == page.origin;
}

/// [a] và [b] cùng một tài liệu (bỏ khác biệt chữ hoa tên máy, cổng mặc định,
/// "/" ở gốc, fragment): lỗi chứng chỉ Android báo kèm địa chỉ, chỉ trang chính
/// hỏng mới che cả màn.
bool isSameEmbeddedWebDocument(String a, String b) {
  String key(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null) return value;
    final path = uri.path.isEmpty ? '/' : uri.path;
    return '${_origin(uri)}$path?${uri.query}';
  }

  return key(a) == key(b);
}

String _origin(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  final host = uri.host.toLowerCase();
  final port = uri.hasPort ? uri.port : (scheme == 'https' ? 443 : 80);
  final defaultPort = scheme == 'https' ? 443 : 80;
  return port == defaultPort ? '$scheme://$host' : '$scheme://$host:$port';
}

bool _inScope(String path, String scope) {
  if (scope.isEmpty) return true;
  return path == scope || path.startsWith('$scope/');
}
