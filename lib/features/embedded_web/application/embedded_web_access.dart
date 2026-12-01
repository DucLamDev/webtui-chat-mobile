import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/foundation_providers.dart';
import '../../../l10n/app_strings.dart';
import '../../admin_panel/application/admin_panel_access.dart';
import '../../workspace/presentation/controllers/workspace_controller.dart';
import '../data/webview_flutter_embedded_view.dart';
import '../domain/embedded_web_page.dart';
import 'embedded_web_view.dart';

const adminWebRoutePath = '/admin-web';
const autosocialWebRoutePath = '/autosocial';

/// Trang nhúng chỉ chạy trên Android và iOS (WebView của hệ điều hành).
bool embeddedWebSupportedPlatform([TargetPlatform? platform]) {
  if (kIsWeb) return false;
  return switch (platform ?? defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => true,
    _ => false,
  };
}

/// Trang quản trị mở trong app từ địa chỉ đã tính ở `adminPanelUri` (luôn kèm
/// `from=app`, nên nút "Về giao diện chat" của trang gửi `webtui://chat` và màn
/// tự đóng). Chỉ nhận https; nền tảng không có WebView hoặc địa chỉ http (máy
/// chủ thử) thì `null` và app mở bằng trình duyệt như trước.
EmbeddedWebPage? adminWebPageFor(Uri? adminUri, {TargetPlatform? platform}) {
  if (adminUri == null ||
      adminUri.scheme != 'https' ||
      !embeddedWebSupportedPlatform(platform)) {
    return null;
  }
  return EmbeddedWebPage(
    id: 'admin',
    title: tr('Trang quản trị', 'Admin dashboard'),
    startUri: adminUri,
  );
}

/// Trang quản trị trong app cho workspace đang mở: chỉ khi có quyền vào trang
/// quản trị (`admin.view`). Ẩn / hiện chỉ là giao diện: trang quản trị và máy
/// chủ tự kiểm quyền khi đăng nhập và ở mọi API.
final adminWebPageProvider = Provider<EmbeddedWebPage?>((ref) {
  final permissions = ref.watch(
    workspaceControllerProvider.select((state) => state.permissions),
  );
  if (!canOpenAdminPanel(permissions)) return null;
  return adminWebPageFor(
    adminPanelUri(ref.watch(activeServerDiscoveryProvider)),
  );
});

/// Trang AutoSocial (ô ở tab Công việc): chỉ máy chủ nội bộ VPSTTT đã bật
/// (`capabilities.autosocial_web` + địa chỉ hợp lệ). Đăng nhập bằng tài khoản
/// AutoSocial ngay trong trang.
final autosocialWebPageProvider = Provider<EmbeddedWebPage?>((ref) {
  if (!embeddedWebSupportedPlatform()) return null;
  final discovery = ref.watch(activeServerDiscoveryProvider);
  final uri = discovery?.autosocialWebUri;
  if (discovery == null || !discovery.autosocialWebEnabled || uri == null) {
    return null;
  }
  return EmbeddedWebPage(id: 'autosocial', title: 'AutoSocial', startUri: uri);
});

final autosocialWebEnabledProvider = Provider<bool>(
  (ref) => ref.watch(autosocialWebPageProvider) != null,
);

/// Tạo WebView thật cho một trang; test thay bằng bản giả.
final embeddedWebViewFactoryProvider =
    Provider<EmbeddedWebView Function(EmbeddedWebPage page)>(
      (_) => WebViewFlutterEmbeddedView.new,
    );
