import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../application/embedded_web_view.dart';
import '../domain/embedded_web_page.dart';

/// WebView thật của trang nhúng (trang quản trị, AutoSocial). Cùng tệp IDE là
/// hai nơi DUY NHẤT của app import `webview_flutter*` (tool/check_architecture.dart).
final class WebViewFlutterEmbeddedView implements EmbeddedWebView {
  WebViewFlutterEmbeddedView(
    this._page, {
    MethodChannel channel = const MethodChannel('webtui/embedded_web_host'),
    Stream<Object?>? hostEvents,
  }) : _channel = channel,
       _hostEventStream = hostEvents ?? _sharedHostEvents {
    _controller = WebViewController.fromPlatformCreationParams(
      _creationParams(),
      // Trang nhúng không cần micro / camera của máy.
      onPermissionRequest: (request) => unawaited(request.deny()),
    );
  }

  /// Một luồng cho cả app: mỗi lần `receiveBroadcastStream` thay bộ nhận của
  /// lần trước, hai màn chồng nhau sẽ cướp sự kiện của nhau (lọc theo `webViewId`).
  static final Stream<Object?> _sharedHostEvents = const EventChannel(
    'webtui/embedded_web_host/events',
  ).receiveBroadcastStream();

  final EmbeddedWebPage _page;
  final MethodChannel _channel;
  final Stream<Object?> _hostEventStream;
  late final WebViewController _controller;
  final _events = StreamController<EmbeddedWebEvent>.broadcast();
  StreamSubscription<Object?>? _hostEvents;
  late final int _id = _webViewId();
  late final Widget _widget = WebViewWidget(controller: _controller);
  final _picked = <String>{};
  bool _disposed = false;

  /// Đang cố ý ở trang trống (vừa dừng trang ra ngoài phạm vi / đang huỷ).
  bool _blank = false;

  /// Trang chính đang tải / đang hiện (để biết lỗi chứng chỉ của trang chính).
  String? _mainUrl;

  static PlatformWebViewControllerCreationParams _creationParams() {
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      return WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
      );
    }
    return const PlatformWebViewControllerCreationParams();
  }

  int _webViewId() => switch (_controller.platform) {
    final AndroidWebViewController c => c.webViewIdentifier,
    final WebKitWebViewController c => c.webViewIdentifier,
    _ => throw UnsupportedError('WebView'),
  };

  void _add(EmbeddedWebEvent event) {
    if (!_disposed && !_events.isClosed) _events.add(event);
  }

  @override
  Widget build() => _widget;

  @override
  Stream<EmbeddedWebEvent> get events => _events.stream;

  @override
  Future<void> attach(EmbeddedWebDialogs dialogs) async {
    await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await _controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: _onNavigation,
        onPageStarted: _onPageStarted,
        onPageFinished: (_) {
          if (!_blank) _add(const EmbeddedWebLoaded());
        },
        onProgress: (percent) => _add(EmbeddedWebProgress(percent)),
        onWebResourceError: _onResourceError,
        onSslAuthError: (error) {
          // Lỗi chứng chỉ không bao giờ cho qua. Android báo cả tài nguyên con
          // (ảnh, khung con): chỉ trang chính hỏng mới che cả màn; iOS báo
          // trang chính hỏng qua onWebResourceError.
          unawaited(error.cancel());
          if (error.platform case final AndroidSslAuthError android
              when _isMainDocument(android.url)) {
            _add(const EmbeddedWebLoadFailed(offline: false));
          }
        },
        onHttpAuthRequest: (request) => request.onCancel(),
      ),
    );
    // Hộp thoại chỉ nhận từ chính trang (đúng origin, trong phạm vi): khung con
    // bên thứ ba hay trang lạ vừa lọt vào (Android POST) không được mượn tên
    // trang để hỏi người dùng.
    await _controller.setOnJavaScriptAlertDialog((request) async {
      if (_fromPage(request.url)) await dialogs.alert(request.message);
    });
    await _controller.setOnJavaScriptConfirmDialog(
      (request) async =>
          _fromPage(request.url) && await dialogs.confirm(request.message),
    );
    // `prompt()` chưa hỗ trợ: trả chuỗi rỗng như người dùng không nhập gì.
    await _controller.setOnJavaScriptTextInputDialog((_) async => '');
    if (_controller.platform case final AndroidWebViewController android) {
      await android.setAllowFileAccess(false);
      await android.setAllowContentAccess(false);
      await android.setGeolocationEnabled(false);
      await android.setMixedContentMode(MixedContentMode.neverAllow);
      await android.setOnShowFileSelector(_pickFiles);
      _hostEvents = _hostEventStream.listen(
        _onHostEvent,
        onError: (Object _) {},
      );
      try {
        await _channel.invokeMethod<bool>('harden', {'webViewId': _id});
      } on PlatformException {
        // Máy không lấy được WebView gốc: phần làm cứng của gói vẫn áp dụng.
      } on MissingPluginException {
        // Bản chạy test / nền tảng không có kênh.
      }
    }
    if (_controller.platform case final WebKitWebViewController webKit) {
      try {
        await webKit.setInspectable(kDebugMode);
      } on PlatformException {
        // iOS dưới 16.4 không có thuộc tính này (mặc định vẫn không soi được).
      }
    }
  }

  void _onHostEvent(Object? event) {
    if (event is! Map || event['webViewId'] != _id) return;
    switch (event['type']) {
      case 'render_gone':
        _add(const EmbeddedWebRendererGone());
      case 'download':
        _add(const EmbeddedWebDownloadBlocked());
    }
  }

  @override
  Future<void> load(Uri uri) {
    _blank = false;
    _mainUrl = uri.toString();
    return _controller.loadRequest(uri);
  }

  bool _fromPage(String url) =>
      !_blank && !_disposed && isEmbeddedWebDialogSource(_page, url);

  bool _isMainDocument(String url) {
    final main = _mainUrl;
    return main != null && isSameEmbeddedWebDocument(url, main);
  }

  @override
  Future<void> reload() async {
    if (_blank) {
      _blank = false;
      await _controller.loadRequest(_page.startUri);
      return;
    }
    await _controller.reload();
  }

  @override
  Future<bool> goBack() async {
    if (_blank || !await _controller.canGoBack()) return false;
    await _controller.goBack();
    return true;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _blank = true;
    await _hostEvents?.cancel();
    await _events.close();
    if (_controller.platform is AndroidWebViewController) {
      try {
        await _channel.invokeMethod<void>('release', {'webViewId': _id});
      } on Object {
        // WebView đã huỷ.
      }
    }
    try {
      // Trang trống để trang cũ ngừng chạy (hẹn giờ, kết nối) ngay.
      await _controller.loadRequest(Uri.parse('about:blank'));
    } on Object {
      // WebView đã huỷ.
    }
    await _deletePicked();
  }

  NavigationDecision _onNavigation(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    if (!request.isMainFrame) {
      // Khung con (vd. captcha khi đăng nhập) được tải trang khác, nhưng không
      // được dùng kiểu địa chỉ nguy hiểm.
      final scheme = uri.scheme.toLowerCase();
      return scheme == 'https' || scheme == 'about'
          ? NavigationDecision.navigate
          : NavigationDecision.prevent;
    }
    switch (decideEmbeddedWebNavigation(_page, uri)) {
      case EmbeddedWebNavigation.allow:
        if (uri.scheme != 'about') {
          _blank = false;
          _mainUrl = request.url;
        }
        return NavigationDecision.navigate;
      case EmbeddedWebNavigation.external:
        _add(EmbeddedWebOpenExternal(uri));
        return NavigationDecision.prevent;
      case EmbeddedWebNavigation.close:
        _add(const EmbeddedWebCloseRequested());
        return NavigationDecision.prevent;
      case EmbeddedWebNavigation.block:
        return NavigationDecision.prevent;
    }
  }

  void _onPageStarted(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (uri.scheme == 'about') return;
    // Android không hỏi trước khi điều hướng bằng POST (gửi form): kiểm lại ở
    // đây, trang ra ngoài phạm vi thì dừng ngay.
    if (decideEmbeddedWebNavigation(_page, uri) ==
        EmbeddedWebNavigation.allow) {
      _mainUrl = url;
    } else {
      _blank = true;
      unawaited(
        _controller.loadRequest(Uri.parse('about:blank')).catchError((_) {}),
      );
      _add(EmbeddedWebLeftScope(uri));
    }
  }

  void _onResourceError(WebResourceError error) {
    if (error.errorType == WebResourceErrorType.webContentProcessTerminated) {
      _add(const EmbeddedWebRendererGone());
      return;
    }
    // -999: điều hướng bị thay; 102: app chặn điều hướng (iOS).
    if (error.isForMainFrame != true ||
        _blank ||
        error.errorCode == -999 ||
        error.errorCode == 102) {
      return;
    }
    final offline = switch (error.errorType) {
      WebResourceErrorType.hostLookup ||
      WebResourceErrorType.connect ||
      WebResourceErrorType.timeout => true,
      _ => false,
    };
    _add(EmbeddedWebLoadFailed(offline: offline));
  }

  Future<List<String>> _pickFiles(FileSelectorParams params) async {
    final url = await _controller.currentUrl();
    final current = url == null ? null : Uri.tryParse(url);
    // Chỉ trang trong phạm vi được chọn tệp của máy.
    if (_disposed ||
        current == null ||
        decideEmbeddedWebNavigation(_page, current) !=
            EmbeddedWebNavigation.allow) {
      return const [];
    }
    final imagesOnly =
        params.acceptTypes.isNotEmpty &&
        params.acceptTypes.every((type) => type.startsWith('image/'));
    try {
      final result = await FilePicker.pickFiles(
        type: imagesOnly ? FileType.image : FileType.any,
        allowMultiple: params.mode == FileSelectorMode.openMultiple,
      );
      final paths = [
        for (final file in result?.files ?? const <PlatformFile>[]) ?file.path,
      ];
      _picked.addAll(paths);
      if (_disposed) {
        // Đóng màn / đăng xuất trong lúc đang chọn: không để bản sao nằm lại.
        await _deletePicked();
        return const [];
      }
      return [for (final path in paths) Uri.file(path).toString()];
    } on Object {
      return const [];
    }
  }

  /// Bản sao tệp người dùng chọn cho trang (bộ chọn tệp để trong cache).
  Future<void> _deletePicked() async {
    // Chép ra trước: lần chọn tệp về muộn có thể thêm vào danh sách giữa chừng.
    final paths = _picked.toList();
    _picked.clear();
    for (final path in paths) {
      // Chỉ xoá bản sao trong cache, không bao giờ xoá tệp gốc.
      if (!path.contains('/cache/file_picker/')) continue;
      try {
        await File(path).delete();
      } on FileSystemException {
        // Hệ điều hành tự dọn cache.
      }
    }
  }
}
