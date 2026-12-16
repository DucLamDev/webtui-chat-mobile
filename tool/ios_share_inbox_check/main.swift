// Chạy thử hộp chuyển tiếp của mục Chia sẻ trên iPhone (ShareInbox.swift chỉ dùng Foundation nên chạy thẳng được trên
// máy macOS, không cần iPhone). CI dùng trong job ios-compile-check:
//
//   swiftc third_party/receive_sharing_intent/ios/Classes/ShareInbox.swift tool/ios_share_inbox_check/main.swift -o check
//   ./check
import Foundation

var failures = 0

func check(_ condition: Bool, _ message: String, line: UInt = #line) {
  if condition { return }
  failures += 1
  print("FAIL (line \(line)): \(message)")
}

let manager = FileManager.default
let sandbox = manager.temporaryDirectory.appendingPathComponent("share-inbox-\(UUID().uuidString)")
let container = sandbox.appendingPathComponent("group", isDirectory: true)
let destination = sandbox.appendingPathComponent("caches/receive_sharing_intent", isDirectory: true)
try manager.createDirectory(at: container, withIntermediateDirectories: true)

func text(at path: String) -> String? {
  try? String(contentsOfFile: path, encoding: .utf8)
}

func addFile(_ name: String, _ content: String, to batch: ShareInbox.Batch) throws {
  let slot = try batch.reserveFile(named: name)
  try content.write(to: slot.url, atomically: true, encoding: .utf8)
  batch.add(file: slot.relativePath, kind: .file, mimeType: "text/plain")
}

func folders(in directory: URL) -> [String] {
  (try? manager.contentsOfDirectory(atPath: directory.path)) ?? []
}

func writeManifest(_ items: [ShareInbox.Item], in folder: URL) throws {
  try manager.createDirectory(at: folder, withIntermediateDirectories: true)
  try JSONEncoder().encode(ShareInbox.Manifest(items: items))
    .write(to: folder.appendingPathComponent(ShareInbox.manifestName))
}

// Chưa được cấp App Group thì không có hộp.
check(ShareInbox(container: nil) == nil, "no inbox without an App Group container")

guard let inbox = ShareInbox(container: container) else {
  print("FAIL: inbox was not created")
  exit(1)
}
check(inbox.readPending(into: destination).isEmpty, "nothing to take before the first share")

// Một lần chia sẻ: giữ đúng thứ tự, hai tệp trùng tên không đè nhau, chỉ xoá khi app xác nhận đã nhận.
do {
  let batch = try inbox.makeBatch()
  batch.add(text: "  xin chào \n", kind: .text)
  batch.add(text: "   ", kind: .text)
  try addFile("báo cáo.txt", "một", to: batch)
  try addFile("báo cáo.txt", "hai", to: batch)
  batch.add(text: "https://example.com/a", kind: .url)
  try batch.commit()

  let received = inbox.readPending(into: destination)
  check(received.map(\.kind) == [.text, .file, .file, .url], "items keep their order")
  check(received.first?.value == "xin chào", "text is trimmed")
  check(received.last?.value == "https://example.com/a", "link is kept")
  let files = received.filter { $0.kind == .file }
  check(files.map { text(at: $0.value) } == ["một", "hai"], "files with the same name stay separate")
  check(
    files.allSatisfy { $0.value.hasPrefix(destination.path + "/") && $0.value.hasSuffix("/báo cáo.txt") },
    "files are copied into the app folder under their own name")
  let shareId = batch.directory.lastPathComponent
  check(received.allSatisfy { $0.shareId == shareId }, "items carry the id of their share")
  check(
    inbox.readPending(into: destination, excluding: [shareId]).isEmpty,
    "a delivered share is not read again in the same run")
  // App bị tắt trước khi xác nhận: lần chạy sau (chưa biết lần chia sẻ này) đọc lại được đủ.
  let again = inbox.readPending(into: destination)
  check(
    again.filter { $0.kind == .file }.map { text(at: $0.value) } == ["một", "hai"],
    "an unconfirmed share survives until the next run")
  inbox.remove(shareIds: ["..", "", "khac"])
  check(folders(in: inbox.root) == [shareId], "unknown ids remove nothing")
  inbox.remove(shareIds: [shareId])
  check(folders(in: inbox.root).isEmpty, "a confirmed share leaves the App Group")
  check(files.map { text(at: $0.value) } == ["một", "hai"], "received files stay after confirming")
}

// Chưa ghi manifest (phần mở rộng đang chép hoặc bị tắt giữa chừng): app không đụng vào.
do {
  let batch = try inbox.makeBatch()
  try addFile("dang-chep.txt", "dở", to: batch)
  check(inbox.readPending(into: destination).isEmpty, "an unfinished share is ignored")
  check(manager.fileExists(atPath: batch.directory.path), "an unfinished share is not deleted")

  ShareInbox.removeFolders(in: inbox.root, olderThan: ShareInbox.unclaimedRetention)
  check(manager.fileExists(atPath: batch.directory.path), "a recent share is kept")
  ShareInbox.removeFolders(
    in: inbox.root, olderThan: ShareInbox.unclaimedRetention,
    now: Date().addingTimeInterval(ShareInbox.unclaimedRetention + 60))
  check(!manager.fileExists(atPath: batch.directory.path), "an abandoned share is cleaned up")
}

// Nhiều lần chia sẻ chờ cùng lúc: nhận hết, lần cũ trước.
do {
  for (index, name) in ["cu", "moi"].enumerated() {
    let batch = try inbox.makeBatch()
    batch.add(text: name, kind: .text)
    try batch.commit()
    try manager.setAttributes(
      [.modificationDate: Date(timeIntervalSinceNow: Double(index - 10) * 60)],
      ofItemAtPath: batch.directory.path)
  }
  let received = inbox.readPending(into: destination)
  check(received.map(\.value) == ["cu", "moi"], "older shares come first")
  inbox.remove(shareIds: Set(received.map(\.shareId)))
}

// Danh sách trỏ ra ngoài thư mục của lần chia sẻ: từ chối, không chuyển tệp khác của máy.
do {
  let secret = sandbox.appendingPathComponent("secret.txt")
  try "bí mật".write(to: secret, atomically: true, encoding: .utf8)
  let folder = inbox.root.appendingPathComponent(UUID().uuidString, isDirectory: true)
  try manager.createDirectory(at: folder, withIntermediateDirectories: true)
  try manager.createSymbolicLink(
    at: folder.appendingPathComponent("link.txt"), withDestinationURL: secret)
  try manager.createDirectory(
    at: folder.appendingPathComponent("folder"), withIntermediateDirectories: true)
  let paths = ["../../../secret.txt", secret.path, "link.txt", "folder", "missing.txt", "a//b", ""]
  try writeManifest(
    paths.map { ShareInbox.Item(kind: .file, text: nil, file: $0, mimeType: nil) }, in: folder)

  check(inbox.readPending(into: destination).isEmpty, "paths outside the share are refused")
  check(text(at: secret.path) == "bí mật", "a file outside the share is left alone")
  check(folders(in: inbox.root).isEmpty, "a bad share is deleted")
}

// Manifest hỏng, và quá số mục cho phép.
do {
  let broken = inbox.root.appendingPathComponent(UUID().uuidString, isDirectory: true)
  try manager.createDirectory(at: broken, withIntermediateDirectories: true)
  try "{".write(
    to: broken.appendingPathComponent(ShareInbox.manifestName), atomically: true, encoding: .utf8)
  check(inbox.readPending(into: destination).isEmpty, "a broken share gives nothing")
  check(folders(in: inbox.root).isEmpty, "a broken share is deleted")

  let many = (0..<30).map {
    ShareInbox.Item(kind: .text, text: "\($0)", file: nil, mimeType: nil)
  }
  try writeManifest(many, in: inbox.root.appendingPathComponent(UUID().uuidString))
  let capped = inbox.readPending(into: destination)
  check(capped.count == ShareInbox.maxItems, "items are capped")
  inbox.remove(shareIds: Set(capped.map(\.shareId)))
}

// Huỷ giữa chừng thì xoá phần đã chép.
do {
  let batch = try inbox.makeBatch()
  try addFile("a.txt", "a", to: batch)
  batch.discard()
  check(folders(in: inbox.root).isEmpty, "a cancelled share leaves nothing")
}

// Tên tệp.
check(ShareInbox.safeFileName("../../etc/passwd") == "passwd", "only the last path part is kept")
check(ShareInbox.safeFileName("a\\b\\c.txt") == "c.txt", "backslashes split too")
check(ShareInbox.safeFileName("..hidden.txt") == "hidden.txt", "leading dots are removed")
check(ShareInbox.safeFileName("a:b\u{0007}.txt") == "ab.txt", "control characters are removed")
for empty in ["", "..", "/", "   "] {
  check(ShareInbox.safeFileName(empty) == "shared_file", "'\(empty)' falls back to a name")
}
let long = ShareInbox.safeFileName(String(repeating: "ả", count: 300) + ".jpeg")
check(long.count == 120 && long.hasSuffix(".jpeg"), "long names keep their extension")

try? manager.removeItem(at: sandbox)
if failures > 0 {
  print("\(failures) check(s) failed")
  exit(1)
}
print("Share inbox checks passed")
