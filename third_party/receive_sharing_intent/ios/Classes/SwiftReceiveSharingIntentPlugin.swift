import Flutter
import UIKit

/// Phía app của luồng nhận chia sẻ trên iPhone. Nội dung do target ShareExtension để trong App Group (`ShareInbox`);
/// plugin chép tệp vào thư mục tạm của app rồi giao cho Dart qua đúng hai kênh của bản gốc. Bản trong App Group chỉ bị
/// xoá khi Dart báo màn hình đã nhận (`reset` kèm `shareIds`) hoặc khi quá hạn.
public class SwiftReceiveSharingIntentPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  static let messagesChannel = "receive_sharing_intent/messages"
  static let eventsChannel = "receive_sharing_intent/events-media"
  static let schemePrefix = "ShareMedia"
  /// Thư mục con trong Caches nhận tệp; khớp `sharedIntentCacheDirName` phía Dart.
  static let cacheDirectoryName = "receive_sharing_intent"

  public static let instance = SwiftReceiveSharingIntentPlugin()

  /// Các lần chia sẻ đã giao cho Dart trong lần chạy này: không giao lại dù bản trong App Group còn đó.
  private var deliveredShareIds: Set<String> = []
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
      selector: #selector(SwiftReceiveSharingIntentPlugin.deliverPendingShares),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getInitialMedia":
      let media = readPendingShares()
      result(media.isEmpty ? nil : Self.json(media))
    case "reset":
      let arguments = call.arguments as? [String: Any]
      let shareIds = arguments?["shareIds"] as? [String] ?? []
      inbox?.remove(shareIds: Set(shareIds))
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
    deliverPendingShares()
    return true
  }

  /// Địa chỉ chỉ dùng để gọi app dậy, không mang dữ liệu: app khác mở địa chỉ này cũng không đưa được gì vào.
  private func isShareURL(_ url: URL) -> Bool {
    guard let bundleId = Bundle.main.bundleIdentifier else { return false }
    return url.scheme?.lowercased() == "\(Self.schemePrefix)-\(bundleId)".lowercased()
  }

  private var inbox: ShareInbox? {
    guard let bundleId = Bundle.main.bundleIdentifier else { return nil }
    return ShareInbox(
      container: FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: "group.\(bundleId)"))
  }

  /// Dart chưa nghe (chưa vào màn chính lần nào) thì không đọc gì: nội dung nằm yên trong App Group tới `getInitialMedia`.
  @objc private func deliverPendingShares() {
    guard let eventSink else {
      removeExpired()
      return
    }
    let media = readPendingShares()
    guard !media.isEmpty else { return }
    eventSink(Self.json(media))
  }

  private func readPendingShares() -> [SharedMediaFile] {
    removeExpired()
    guard let inbox, let destination = Self.receivedDirectory else { return [] }
    let received = inbox.readPending(into: destination, excluding: deliveredShareIds)
    deliveredShareIds.formUnion(received.map(\.shareId))
    return received.map(SharedMediaFile.init)
  }

  private func removeExpired() {
    if let inbox {
      ShareInbox.removeFolders(in: inbox.root, olderThan: ShareInbox.unclaimedRetention)
    }
    if let destination = Self.receivedDirectory {
      ShareInbox.removeFolders(in: destination, olderThan: ShareInbox.receivedRetention)
    }
  }

  private static var receivedDirectory: URL? {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
      .appendingPathComponent(cacheDirectoryName, isDirectory: true)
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
  var shareId: String

  init(_ received: ShareInbox.Received) {
    path = received.value
    mimeType = received.mimeType
    type = received.kind.rawValue
    shareId = received.shareId
  }
}
