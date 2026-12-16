import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Mục "WebTUI Chat" trong bảng Chia sẻ của iPhone: chép ảnh, video, tệp, chữ, liên kết vào App Group (`ShareInbox`) rồi
/// mở app để chọn nơi gửi. Phần mở rộng không đăng nhập, không gọi mạng và không đọc dữ liệu chat.
@objc(ShareViewController)
final class ShareViewController: UIViewController {
  private let spinner = UIActivityIndicatorView(style: .large)
  private let titleLabel = UILabel()
  private let messageLabel = UILabel()
  private let openButton = UIButton(type: .system)
  private let closeButton = UIButton(type: .system)
  private var batch: ShareInbox.Batch?
  private var skippedCount = 0
  private var hasStarted = false
  private var isFinished = false

  override func viewDidLoad() {
    super.viewDidLoad()
    buildLayout()
    showProgress()
  }

  /// Chờ màn hiện hẳn mới bắt đầu: trước đó view chưa nằm trong cửa sổ nên chưa tìm được đường mở app.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !hasStarted else { return }
    hasStarted = true
    Task { [weak self] in
      await self?.collect()
    }
  }

  // MARK: - Nhận nội dung

  private func collect() async {
    guard
      let hostBundleId,
      let inbox = ShareInbox(
        container: FileManager.default.containerURL(
          forSecurityApplicationGroupIdentifier: "group.\(hostBundleId)"))
    else {
      showFailure()
      return
    }
    ShareInbox.removeFolders(in: inbox.root, olderThan: ShareInbox.unclaimedRetention)

    let batch: ShareInbox.Batch
    do {
      batch = try inbox.makeBatch()
    } catch {
      showFailure()
      return
    }
    self.batch = batch

    let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
    let providers = items.flatMap { $0.attachments ?? [] }
    for provider in providers.prefix(ShareInbox.maxItems) {
      // Lần lượt từng mục để không giữ nhiều tệp lớn trong bộ nhớ cùng lúc.
      await add(provider, to: batch)
      if isFinished {
        // Người dùng bấm Huỷ lúc đang chép: bỏ luôn phần vừa chép thêm.
        batch.discard()
        return
      }
    }
    if batch.items.isEmpty {
      // Vài app chỉ đưa chữ, không kèm mục nào.
      for item in items {
        batch.add(text: item.attributedContentText?.string ?? "", kind: .text)
      }
    }

    guard !batch.items.isEmpty else {
      batch.discard()
      showFailure()
      return
    }
    do {
      try batch.commit()
    } catch {
      batch.discard()
      showFailure()
      return
    }
    skippedCount = max(0, providers.count - batch.items.count)
    if skippedCount > 0 {
      // Có mục không đọc được: nói rõ trước khi chuyển sang app, không lặng lẽ gửi thiếu.
      showReady()
    } else {
      openHostApp()
    }
  }

  private func add(_ provider: NSItemProvider, to batch: ShareInbox.Batch) async {
    if let type = provider.firstType(conformingTo: .image) {
      if await addFile(from: provider, type: type, kind: .image, to: batch) { return }
      await addLoadedImage(from: provider, type: type, to: batch)
    } else if let type = provider.firstType(conformingTo: .movie) {
      _ = await addFile(from: provider, type: type, kind: .video, to: batch)
    } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
      await addSharedFile(from: provider, to: batch)
    } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
      if let url = await provider.load(.url) as? URL {
        batch.add(text: url.absoluteString, kind: .url)
      }
    } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
      await addText(from: provider, to: batch)
    } else if let type = provider.firstType(conformingTo: .data) {
      _ = await addFile(from: provider, type: type, kind: .file, to: batch)
    }
  }

  /// App gốc đưa tệp: iOS chép ra một bản tạm chỉ tồn tại trong lúc gọi lại, nên phải chép sang App Group ngay tại đó.
  private func addFile(
    from provider: NSItemProvider, type: UTType, kind: ShareInbox.Item.Kind,
    to batch: ShareInbox.Batch
  ) async -> Bool {
    await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
      provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
        guard let url else {
          continuation.resume(returning: false)
          return
        }
        continuation.resume(returning: SharedFileCopier.store(url, type: type, kind: kind, in: batch))
      }
    }
  }

  /// Một số app (ảnh chụp màn hình vừa sửa) đưa thẳng ảnh trong bộ nhớ thay vì tệp.
  private func addLoadedImage(
    from provider: NSItemProvider, type: UTType, to batch: ShareInbox.Batch
  ) async {
    let loaded = await provider.load(type)
    let encoded: Data?
    var name = "image.jpg"
    switch loaded {
    case let image as UIImage:
      encoded = image.jpegData(compressionQuality: 0.9)
    case let url as URL:
      _ = SharedFileCopier.store(url, type: type, kind: .image, in: batch)
      return
    case let raw as Data:
      encoded = raw
      name = "image.\(type.preferredFilenameExtension ?? "jpg")"
    default:
      encoded = nil
    }
    guard let data = encoded, let slot = try? batch.reserveFile(named: name) else { return }
    guard (try? data.write(to: slot.url)) != nil else { return }
    batch.add(file: slot.relativePath, kind: .image, mimeType: SharedFileCopier.mimeType(of: slot.url))
  }

  private func addSharedFile(from provider: NSItemProvider, to batch: ShareInbox.Batch) async {
    if let url = await provider.load(.fileURL) as? URL, url.isFileURL {
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      if SharedFileCopier.store(url, type: nil, kind: .file, in: batch) { return }
    }
    if let type = provider.firstType(conformingTo: .data, excluding: [.fileURL, .url]) {
      _ = await addFile(from: provider, type: type, kind: .file, to: batch)
    }
  }

  private func addText(from provider: NSItemProvider, to batch: ShareInbox.Batch) async {
    switch await provider.load(.plainText) {
    case let text as String:
      batch.add(text: text, kind: .text)
    case let url as URL where url.isFileURL:
      _ = SharedFileCopier.store(url, type: nil, kind: .file, in: batch)
    case let data as Data:
      batch.add(text: String(decoding: data, as: UTF8.self), kind: .text)
    default:
      break
    }
  }

  // MARK: - Mở app

  /// `com.vpsttt.webtuiChat.ShareExtension` → `com.vpsttt.webtuiChat`.
  private var hostBundleId: String? {
    guard
      let bundleId = Bundle.main.bundleIdentifier,
      let dot = bundleId.lastIndex(of: ".")
    else { return nil }
    return String(bundleId[..<dot])
  }

  /// iOS không có lệnh chính thức để phần mở rộng Chia sẻ mở app của nó; cách dùng chung của các app chat là tìm
  /// UIApplication trong chuỗi phản hồi rồi gọi `openURL:options:completionHandler:` qua bộ máy Objective-C. Gọi thẳng
  /// thì trình biên dịch chặn, vì phần mở rộng bắt buộc dựng với APPLICATION_EXTENSION_API_ONLY = YES. iOS chặn hoặc
  /// không còn hàm đó thì chuyển sang nhắc người dùng tự mở: nội dung đã nằm sẵn trong App Group.
  private func openHostApp() {
    let selector = NSSelectorFromString("openURL:options:completionHandler:")
    guard
      let hostBundleId,
      let url = URL(string: "ShareMedia-\(hostBundleId):share"),
      let application = hostApplication,
      application.responds(to: selector),
      let implementation = application.method(for: selector)
    else {
      showReady()
      return
    }
    typealias OpenURL = @convention(c) (
      NSObject, Selector, NSURL, NSDictionary, @convention(block) (Bool) -> Void
    ) -> Void
    let open = unsafeBitCast(implementation, to: OpenURL.self)
    open(application, selector, url as NSURL, NSDictionary()) { [weak self] opened in
      DispatchQueue.main.async {
        if opened {
          self?.finish()
        } else {
          self?.showReady()
        }
      }
    }
  }

  private var hostApplication: UIApplication? {
    var responder: UIResponder? = self
    while let current = responder {
      if let application = current as? UIApplication { return application }
      responder = current.next
    }
    return nil
  }

  private func finish() {
    guard !isFinished else { return }
    isFinished = true
    extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
  }

  @objc private func openTapped() {
    openHostApp()
  }

  /// Đóng khi đã chép xong thì giữ nội dung lại cho app; đóng giữa chừng hoặc khi lỗi thì bỏ.
  @objc private func closeTapped() {
    guard !isFinished else { return }
    if !openButton.isHidden {
      finish()
      return
    }
    isFinished = true
    batch?.discard()
    extensionContext?.cancelRequest(
      withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
  }

  // MARK: - Giao diện

  private func showProgress() {
    spinner.startAnimating()
    titleLabel.text = text("Đang chuyển vào WebTUI Chat…", "Sending to WebTUI Chat…")
    messageLabel.isHidden = true
    openButton.isHidden = true
    closeButton.setTitle(text("Huỷ", "Cancel"), for: .normal)
  }

  /// Đã chép xong nhưng cần người dùng tự bấm mở app (iOS chặn mở tự động, hoặc có mục không đọc được).
  private func showReady() {
    spinner.stopAnimating()
    let count = batch?.items.count ?? 0
    titleLabel.text = text("Đã nhận \(count) mục", count == 1 ? "1 item ready" : "\(count) items ready")
    var message = text(
      "Mở WebTUI Chat để chọn nơi gửi.", "Open WebTUI Chat to choose where to send.")
    if skippedCount > 0 {
      message = text(
        "\(skippedCount) mục không nhận được (mỗi lần tối đa \(ShareInbox.maxItems) mục). ",
        "\(skippedCount) could not be added (up to \(ShareInbox.maxItems) items at a time). ") + message
    }
    messageLabel.text = message
    messageLabel.isHidden = false
    openButton.setTitle(text("Mở WebTUI Chat", "Open WebTUI Chat"), for: .normal)
    openButton.isHidden = false
    closeButton.setTitle(text("Đóng", "Close"), for: .normal)
    UIAccessibility.post(notification: .screenChanged, argument: titleLabel)
  }

  private func showFailure() {
    spinner.stopAnimating()
    titleLabel.text = text("Không nhận được nội dung này", "Couldn't read this content")
    messageLabel.text = text(
      "Hãy lưu vào Ảnh hoặc Tệp rồi gửi từ trong WebTUI Chat.",
      "Save it to Photos or Files, then send it from WebTUI Chat.")
    messageLabel.isHidden = false
    openButton.isHidden = true
    closeButton.setTitle(text("Đóng", "Close"), for: .normal)
    UIAccessibility.post(notification: .screenChanged, argument: titleLabel)
  }

  private func text(_ vietnamese: String, _ english: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("vi") == false ? english : vietnamese
  }

  private func buildLayout() {
    view.backgroundColor = .systemBackground

    titleLabel.font = .preferredFont(forTextStyle: .headline)
    titleLabel.textColor = .label
    messageLabel.font = .preferredFont(forTextStyle: .subheadline)
    messageLabel.textColor = .secondaryLabel
    for label in [titleLabel, messageLabel] {
      label.adjustsFontForContentSizeCategory = true
      label.numberOfLines = 0
      label.textAlignment = .center
    }

    openButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
    openButton.addTarget(self, action: #selector(openTapped), for: .touchUpInside)
    closeButton.titleLabel?.font = .preferredFont(forTextStyle: .body)
    closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
    for button in [openButton, closeButton] {
      button.titleLabel?.adjustsFontForContentSizeCategory = true
      button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }

    let stack = UIStackView(arrangedSubviews: [
      spinner, titleLabel, messageLabel, openButton, closeButton,
    ])
    stack.axis = .vertical
    stack.alignment = .fill
    stack.spacing = 12
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    let guide = view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 24),
      stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -24),
      stack.centerYAnchor.constraint(equalTo: guide.centerYAnchor),
    ])
  }
}

/// Chép tệp vào App Group. Tách khỏi màn hình vì iOS gọi lại ở luồng nền.
private enum SharedFileCopier {
  /// Ảnh HEIC đổi sang JPEG với cạnh dài tối đa chừng này: máy khác xem được, và phần mở rộng (iOS chỉ cho khoảng
  /// 120 MB bộ nhớ) không bị tắt khi gặp ảnh 48 MP.
  private static let maxImagePixels = 4096

  static func store(
    _ source: URL, type: UTType?, kind: ShareInbox.Item.Kind, in batch: ShareInbox.Batch
  ) -> Bool {
    // Thư mục (vd. chọn cả thư mục trong app Tệp) không gửi được như một tệp.
    guard (try? source.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else {
      return false
    }
    var name = source.lastPathComponent
    if source.pathExtension.isEmpty, let suffix = type?.preferredFilenameExtension {
      name += ".\(suffix)"
    }
    if kind == .image, isHEIF(source, type: type) {
      let jpegName = ((name as NSString).deletingPathExtension) + ".jpg"
      if let slot = try? batch.reserveFile(named: jpegName),
        writeJPEG(from: source, to: slot.url) {
        batch.add(file: slot.relativePath, kind: .image, mimeType: "image/jpeg")
        return true
      }
    }
    guard let slot = try? batch.reserveFile(named: name) else { return false }
    do {
      try FileManager.default.copyItem(at: source, to: slot.url)
    } catch {
      return false
    }
    batch.add(file: slot.relativePath, kind: kind, mimeType: mimeType(of: slot.url))
    return true
  }

  private static func isHEIF(_ url: URL, type: UTType?) -> Bool {
    let actual = UTType(filenameExtension: url.pathExtension) ?? type
    return actual?.conforms(to: .heic) == true || actual?.conforms(to: .heif) == true
  }

  /// Đọc ảnh ở cỡ cần dùng (không giải nén cả ảnh gốc vào bộ nhớ) và giữ đúng chiều xoay.
  private static func writeJPEG(from source: URL, to target: URL) -> Bool {
    autoreleasepool {
      let readOptions = [kCGImageSourceShouldCache: false] as CFDictionary
      let resizeOptions =
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: maxImagePixels,
        ] as CFDictionary
      guard
        let imageSource = CGImageSourceCreateWithURL(source as CFURL, readOptions),
        let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, resizeOptions),
        let destination = CGImageDestinationCreateWithURL(
          target as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
      else { return false }
      CGImageDestinationAddImage(
        destination, image,
        [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
      return CGImageDestinationFinalize(destination)
    }
  }

  static func mimeType(of url: URL) -> String? {
    UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
  }
}

extension NSItemProvider {
  /// Kiểu cụ thể đầu tiên app gốc đăng ký (vd. `public.heic`) thuộc nhóm `parent`.
  fileprivate func firstType(conformingTo parent: UTType, excluding excluded: [UTType] = []) -> UTType? {
    registeredTypeIdentifiers.lazy
      .compactMap { UTType($0) }
      .first { type in
        type.conforms(to: parent) && !excluded.contains { type.conforms(to: $0) }
      }
  }

  fileprivate func load(_ type: UTType) async -> NSSecureCoding? {
    await withCheckedContinuation { (continuation: CheckedContinuation<NSSecureCoding?, Never>) in
      loadItem(forTypeIdentifier: type.identifier, options: nil) { item, _ in
        continuation.resume(returning: item)
      }
    }
  }
}
