package com.vpsttt.webtui_chat

import android.content.pm.ApplicationInfo
import android.os.Build
import android.view.WindowInsets
import android.webkit.CookieManager
import android.webkit.WebSettings
import android.webkit.WebView
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi

/**
 * Làm cứng WebView của trang nhúng (trang quản trị, AutoSocial): kênh `webtui/embedded_web_host`, sự kiện
 * `webtui/embedded_web_host/events`. Tách khỏi cầu nối IDE: trang nhúng không có cầu nối, không có mic, và sự kiện
 * của nó không được lẫn vào màn IDE đang giữ ngầm. Mọi hàm chạy ở luồng giao diện; không ghi nhật ký địa chỉ.
 */
class EmbeddedWebHost : FlutterPlugin, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private var binding: FlutterPlugin.FlutterPluginBinding? = null
    private var channel: MethodChannel? = null
    private var events: EventChannel? = null
    private var sink: EventChannel.EventSink? = null
    private val guards = mutableMapOf<Long, IdeWebRenderGuardClient>()

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        binding = flutterPluginBinding
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "webtui/embedded_web_host").also {
            it.setMethodCallHandler(this)
        }
        events = EventChannel(flutterPluginBinding.binaryMessenger, "webtui/embedded_web_host/events").also {
            it.setStreamHandler(this)
        }
    }

    override fun onDetachedFromEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        events?.setStreamHandler(null)
        channel = null
        events = null
        sink = null
        guards.values.forEach { it.onGone = null }
        guards.clear()
        binding = null
    }

    override fun onListen(arguments: Any?, eventSink: EventChannel.EventSink) {
        sink = eventSink
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val id = (call.argument<Number>("webViewId"))?.toLong()
        when (call.method) {
            "harden" -> harden(id, result)
            "release" -> {
                id?.let { guards.remove(it)?.onGone = null }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun harden(id: Long?, result: MethodChannel.Result) {
        val webView = id?.let { webViewId ->
            binding?.let { WebViewFlutterAndroidExternalApi.getWebView(it, webViewId) }
        }
        if (id == null || webView == null) {
            result.error("failed", "invalid web view", null)
            return
        }
        webView.settings.apply {
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            setGeolocationEnabled(false)
            @Suppress("DEPRECATION")
            allowFileAccessFromFileURLs = false
            @Suppress("DEPRECATION")
            allowUniversalAccessFromFileURLs = false
            // `window.open` / `target=_blank` mở trong khung chính (đi qua luật điều hướng của Dart) thay vì
            // cửa sổ tạm không có chính sách.
            setSupportMultipleWindows(false)
        }
        // Gói webview_flutter coi tải tệp là một lần điều hướng và tải lại đúng địa chỉ đó, lặp không dừng: nhận ở
        // đây, không tải, báo Dart để nói với người dùng.
        webView.setDownloadListener { _, _, _, _, _ ->
            sink?.success(mapOf("type" to "download", "webViewId" to id))
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, false)
        // Khung Flutter đã chừa thanh trạng thái, nhưng WebView (Chromium 136+) vẫn chuyển inset hệ thống vào
        // `env(safe-area-inset-*)` nên trang chừa thêm một dải trống. Nuốt inset để trang nhận 0.
        webView.setOnApplyWindowInsetsListener { _, insets ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                WindowInsets.CONSUMED
            } else {
                @Suppress("DEPRECATION")
                insets.consumeSystemWindowInsets()
            }
        }
        webView.requestApplyInsets()
        val flags = webView.context.applicationInfo.flags
        WebView.setWebContentsDebuggingEnabled(flags and ApplicationInfo.FLAG_DEBUGGABLE != 0)
        guardRenderer(id, webView)
        result.success(true)
    }

    /** Tiến trình dựng trang chết mà không ai nhận thì Android đóng cả app: nhận và báo Dart. */
    private fun guardRenderer(id: Long, webView: WebView) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val current = webView.webViewClient
        val guard = current as? IdeWebRenderGuardClient ?: IdeWebRenderGuardClient(current)
        guard.onGone = {
            if (guards[id] === guard) {
                guards.remove(id)
                sink?.success(mapOf("type" to "render_gone", "webViewId" to id))
            }
        }
        guards[id] = guard
        if (guard !== current) webView.webViewClient = guard
    }
}
