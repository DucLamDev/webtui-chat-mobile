import Foundation

/// Hộp chuyển tiếp trong App Group, nối phần mở rộng Chia sẻ với app.
///
/// Tệp này được biên dịch ở CẢ hai nơi (plugin trong app và target ShareExtension) để hai bên luôn cùng một định dạng,
/// nên chỉ dùng Foundation.
///
/// Mỗi lần chia sẻ là một thư mục `ShareInbox/<uuid>/`: tệp nằm ở `<số thứ tự>/<tên tệp>`, danh sách nằm trong
/// `manifest.json` ghi SAU CÙNG. Chưa có `manifest.json` nghĩa là phần mở rộng chưa chép xong (hoặc bị tắt giữa chừng):
/// app bỏ qua thư mục đó.
struct ShareInbox {
  static let directoryName = "ShareInbox"
  static let manifestName = "manifest.json"
  /// Số mục nhận trong một lần chia sẻ; khớp `NSExtensionActivationSupports…WithMaxCount` trong Info.plist.
  static let maxItems = 20
  /// Lần chia sẻ không được app nhận sau chừng này thì xoá, để tệp riêng tư không nằm lại trong App Group.
  static let unclaimedRetention: TimeInterval = 24 * 60 * 60
  /// Tệp đã giao cho app giữ lâu hơn: tin gửi lúc mất mạng vẫn đọc tệp tại đây cho tới khi gửi xong.
  static let receivedRetention: TimeInterval = 7 * 24 * 60 * 60

  let root: URL

  /// `container` là thư mục App Group; app chưa được cấp App Group thì iOS trả `nil` và không có hộp.
  init?(container: URL?) {
    guard let container else { return nil }
    root = container.appendingPathComponent(Self.directoryName, isDirectory: true)
  }

  struct Manifest: Codable {
    var items: [Item]
  }

  struct Item: Codable {
    enum Kind: String, Codable {
      case image
      case video
      case file
      case text
      case url
    }

    var kind: Kind
    /// Chữ hoặc liên kết (`text`, `url`).
    var text: String?
    /// Đường dẫn tương đối trong thư mục của lần chia sẻ (`image`, `video`, `file`).
    var file: String?
    var mimeType: String?
  }

  // MARK: - Phần mở rộng ghi

  func makeBatch() throws -> Batch {
    let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return Batch(directory: directory)
  }

  /// Chỉ dùng tuần tự (chép xong mục này mới tới mục sau) nên chuyển giữa các luồng an toàn.
  final class Batch: @unchecked Sendable {
    let directory: URL
    private(set) var items: [Item] = []

    fileprivate init(directory: URL) {
      self.directory = directory
    }

    func add(text: String, kind: Item.Kind) {
      let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return }
      items.append(Item(kind: kind, text: trimmed, file: nil, mimeType: nil))
    }

    /// Chỗ ghi tệp tiếp theo. Mỗi tệp một thư mục số thứ tự nên hai tệp trùng tên không đè nhau.
    func reserveFile(named name: String) throws -> (url: URL, relativePath: String) {
      let slot = String(items.count)
      let folder = directory.appendingPathComponent(slot, isDirectory: true)
      try? FileManager.default.removeItem(at: folder)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let safeName = ShareInbox.safeFileName(name)
      return (folder.appendingPathComponent(safeName, isDirectory: false), "\(slot)/\(safeName)")
    }

    func add(file relativePath: String, kind: Item.Kind, mimeType: String?) {
      items.append(Item(kind: kind, text: nil, file: relativePath, mimeType: mimeType))
    }

    func commit() throws {
      let data = try JSONEncoder().encode(Manifest(items: items))
      try data.write(to: directory.appendingPathComponent(ShareInbox.manifestName), options: .atomic)
    }

    func discard() {
      try? FileManager.default.removeItem(at: directory)
    }
  }

  // MARK: - App đọc

  struct Received {
    /// Tên thư mục của lần chia sẻ, dùng để xác nhận đã nhận (`remove(shareIds:)`).
    var shareId: String
    var kind: Item.Kind
    /// Chữ, liên kết, hoặc đường dẫn tuyệt đối của bản sao trong thư mục của app.
    var value: String
    var mimeType: String?
  }

  /// Đọc mọi lần chia sẻ đang chờ (cũ trước), chép tệp sang `destination`. Bản trong App Group còn nguyên cho tới khi app
  /// gọi `remove(shareIds:)`: app bị tắt trước lúc đó thì lần mở sau vẫn đọc lại được. `excluding` là các lần chia sẻ đã
  /// đọc trong lần chạy này. Lần chia sẻ hỏng (không có mục nào dùng được) thì xoá luôn.
  func readPending(into destination: URL, excluding known: Set<String> = []) -> [Received] {
    let manager = FileManager.default
    var received: [Received] = []
    for batch in pendingBatches() {
      let shareId = batch.lastPathComponent
      if known.contains(shareId) { continue }
      // Không đọc được lúc này thì để nguyên cho lần sau; chỉ xoá khi nội dung hỏng thật.
      guard let data = try? Data(contentsOf: batch.appendingPathComponent(Self.manifestName)) else {
        continue
      }
      guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else {
        try? manager.removeItem(at: batch)
        continue
      }
      let target = destination.appendingPathComponent(UUID().uuidString, isDirectory: true)
      var items: [Received] = []
      var copyFailed = false
      for (index, item) in manifest.items.prefix(Self.maxItems).enumerated() {
        switch item.kind {
        case .text, .url:
          if let text = item.text, !text.isEmpty {
            items.append(
              Received(shareId: shareId, kind: item.kind, value: text, mimeType: "text/plain"))
          }
        case .image, .video, .file:
          guard
            let relativePath = item.file,
            let source = Self.regularFile(relativePath, in: batch)
          else { continue }
          let folder = target.appendingPathComponent(String(index), isDirectory: true)
          let copy = folder.appendingPathComponent(
            Self.safeFileName(source.lastPathComponent), isDirectory: false)
          do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            try manager.copyItem(at: source, to: copy)
            items.append(
              Received(
                shareId: shareId, kind: item.kind, value: copy.path, mimeType: item.mimeType))
          } catch {
            copyFailed = true
          }
        }
      }
      if copyFailed {
        // Không chép đủ (máy hết chỗ trống): không giao thiếu, để nguyên cho lần sau trong hạn `unclaimedRetention`.
        try? manager.removeItem(at: target)
      } else if items.isEmpty {
        try? manager.removeItem(at: batch)
      } else {
        received.append(contentsOf: items)
      }
    }
    return received
  }

  /// App đã nhận hẳn các lần chia sẻ này: xoá bản trong App Group. Chỉ xoá thư mục con có thật của hộp nên tên lạ không
  /// trỏ ra ngoài được.
  func remove(shareIds: Set<String>) {
    for batch in Self.subfolders(of: root) where shareIds.contains(batch.lastPathComponent) {
      try? FileManager.default.removeItem(at: batch)
    }
  }

  /// Xoá thư mục con cũ hơn `age`: lần chia sẻ bị bỏ dở, không được nhận, hoặc tệp app đã dùng xong từ lâu.
  static func removeFolders(in directory: URL, olderThan age: TimeInterval, now: Date = Date()) {
    let manager = FileManager.default
    for folder in subfolders(of: directory) {
      guard let modified = modificationDate(of: folder) else { continue }
      if now.timeIntervalSince(modified) > age {
        try? manager.removeItem(at: folder)
      }
    }
  }

  private func pendingBatches() -> [URL] {
    let manager = FileManager.default
    return Self.subfolders(of: root)
      .filter {
        manager.fileExists(atPath: $0.appendingPathComponent(Self.manifestName).path)
      }
      .sorted {
        (Self.modificationDate(of: $0) ?? .distantPast)
          < (Self.modificationDate(of: $1) ?? .distantPast)
      }
  }

  private static func subfolders(of directory: URL) -> [URL] {
    let contents = try? FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
    return (contents ?? []).filter { url in
      var isDirectory: ObjCBool = false
      return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        && isDirectory.boolValue
    }
  }

  private static func modificationDate(of url: URL) -> Date? {
    let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
    return attributes?[.modificationDate] as? Date
  }

  /// Chỉ nhận tệp thường nằm trong thư mục của lần chia sẻ (không `..`, không liên kết tượng trưng).
  private static func regularFile(_ relativePath: String, in batch: URL) -> URL? {
    let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false)
    guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
      return nil
    }
    let url = batch.appendingPathComponent(relativePath, isDirectory: false)
    let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
    guard attributes?[.type] as? FileAttributeType == .typeRegular else { return nil }
    return url
  }

  /// Tên tệp an toàn: chỉ một đoạn tên, bỏ ký tự điều khiển và dấu chấm đầu, giữ phần mở rộng, dài tối đa 120 ký tự.
  static func safeFileName(_ name: String) -> String {
    let lastPart = name.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
    let visible = String(
      lastPart.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && $0 != ":" })
    let cleaned = visible.trimmingCharacters(in: .whitespaces)
    let withoutLeadingDots = String(cleaned.drop(while: { $0 == "." }))
    guard !withoutLeadingDots.isEmpty else { return "shared_file" }
    guard withoutLeadingDots.count > 120 else { return withoutLeadingDots }
    let fileExtension = (withoutLeadingDots as NSString).pathExtension
    guard !fileExtension.isEmpty, fileExtension.count <= 12 else {
      return String(withoutLeadingDots.prefix(120))
    }
    let stem = (withoutLeadingDots as NSString).deletingPathExtension
    return "\(stem.prefix(119 - fileExtension.count)).\(fileExtension)"
  }
}
