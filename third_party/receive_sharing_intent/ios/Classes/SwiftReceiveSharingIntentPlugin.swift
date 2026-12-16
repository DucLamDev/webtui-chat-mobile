import Flutter
import UIKit

/// Phía app của luồng nhận chia sẻ trên iPhone. Nội dung do target ShareExtension để trong App Group (`ShareInbox`);
/// plugin chuyển tệp vào thư mục tạm của app rồi giao cho Dart qua đúng hai kênh của bản gốc.
public class SwiftReceiveSharingIntentPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  static let messagesChannel = "receive_sharing_intent/messages"
  static let eventsChannel = "receive_sharing_intent/events-media"
  static let schemePrefix = "ShareMedia"
  /// Thư mục con trong Caches nhận tệp; khớp `sharedIntentCacheDirName` phía Dart.
  static let cacheDirectoryName = "receive_sharing_intent"

  public static let instance = SwiftReceiveSharingIntentPlugin()

  private var initialMedia: [SharedMediaFile] = []
  private var eventSink: FlutterEventSink?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: messagesChannel, binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: channel)
    FlutterEventChannel(name: eventsChannel, binaryMessenger: registrar.messenger())
      .setStreamHandler(instance)
    registrar.addApplicationDelegate(instance)
    // Phần mở rộng không mở được app (iOS chặn) thì người dùng tự mở: lúc app hiện lên vẫn nhận được nội dung.
    NotificationCenter.default.addObserver(
      instance,
      selector: #selector(SwiftReceiveSharingIntentPlugin.takePendingShare),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getInitialMedia":
      result(initialMedia.isEmpty ? nil : Self.json(initialMedia))
    case "reset":
      initialMedia = []
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  public func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    eventSink = events
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  public func application(
    _ application: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    guard isShareURL(url) else { return false }
    takePendingShare()
    return true
  }

  /// Địa chỉ chỉ dùng để gọi app dậy, không mang dữ liệu: app khác mở địa chỉ này cũng không đưa được gì vào.
  private func isShareURL(_ url: URL) -> Bool {
    guard let bundleId = Bundle.main.bundleIdentifier else { return false }
    return url.scheme?.lowercased() == "\(Self.schemePrefix)-\(bundleId)".lowercased()
  }

  @objc private func takePendingShare() {
    let manager = FileManager.default
    guard
      let bundleId = Bundle.main.bundleIdentifier,
      let inbox = ShareInbox(
        container: manager.containerURL(
          forSecurityApplicationGroupIdentifier: "group.\(bundleId)")),
      let caches = manager.urls(for: .cachesDirectory, in: .userDomainMask).first
    else { return }
    let destination = caches.appendingPathComponent(Self.cacheDirectoryName, isDirectory: true)
    ShareInbox.removeFolders(in: destination, olderThan: ShareInbox.receivedRetention)
    let received = inbox.takeAll(into: destination)
    ShareInbox.removeFolders(in: inbox.root, olderThan: ShareInbox.unclaimedRetention)
    guard !received.isEmpty else { return }
    let media = received.map(SharedMediaFile.init)
    if let eventSink {
      eventSink(Self.json(media))
    } else {
      // Dart chưa nghe (app vừa mở, hoặc đang ở màn đăng nhập): giữ lại cho getInitialMedia.
      initialMedia.append(contentsOf: media)
    }
  }

  private static func json(_ media: [SharedMediaFile]) -> String? {
    guard let data = try? JSONEncoder().encode(media) else { return nil }
    return String(data: data, encoding: .utf8)
  }
}

/// Khớp `SharedMediaFile.fromMap` phía Dart.
struct SharedMediaFile: Encodable {
  var path: String
  var mimeType: String?
  var type: String

  init(_ received: ShareInbox.Received) {
    path = received.value
    mimeType = received.mimeType
    type = received.kind.rawValue
  }
}
