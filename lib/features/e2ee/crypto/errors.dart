part of 'e2ee_core.dart';

/// Nhóm lỗi của lõi mã hoá. Bên gọi chọn cách xử lý theo nhóm (đặc tả E2EE v1,
/// mục 9: `malformed`, `unsupported`, `signature`, `decrypt`, `mismatch`,
/// `recovery_code`), không theo câu chữ.
enum E2eeErrorKind {
  /// Byte sai định dạng (thẻ lạ, thiếu trường, sai độ dài, không ở dạng chuẩn).
  malformed,

  /// Phiên bản / bộ thuật toán chưa hỗ trợ: báo "Cập nhật app để đọc tin này".
  unsupported,

  /// Chữ ký không hợp lệ (kể cả khoá ký hay R không ở nhóm con bậc L).
  signature,

  /// Giải mã thất bại: sai khoá hoặc bản mã đã bị sửa.
  decrypt,

  /// Dữ liệu hợp lệ nhưng không khớp ngữ cảnh (khác kênh, khác người, sai cam kết...).
  mismatch,

  /// Mã khôi phục gõ sai.
  recoveryCode,

  /// Khoá chủ đã đổi: chuỗi danh sách máy hợp lệ nhưng phải cảnh báo "mã an
  /// toàn đã đổi". Luôn ném dưới dạng [E2eeKeyChangedException].
  keyChanged,
}

/// Lý do cụ thể của một lỗi `mismatch` mà bên gọi phải xử lý riêng.
enum E2eeMismatchReason {
  /// Danh sách mới hơn danh sách đã tin từ 2 số thứ tự trở lên: tải phần ở giữa.
  deviceListGap,

  /// Bản ghi thành viên sau phần đã neo do máy đã gỡ ký: chờ đợt mới rồi kiểm lại.
  recordByRemovedDevice,

  /// Cần tải thêm danh sách máy rồi kiểm lại.
  needDeviceLists,

  /// Hai danh sách máy khác nhau cùng số thứ tự: báo động, dừng gửi.
  deviceListFork,

  /// Đợt khoá đã cũ: tạo đợt mới trước khi gửi.
  epochStale,

  /// Máy gửi đã bị gỡ trước giờ gửi.
  deviceRemoved,
}

/// Lỗi của lõi mã hoá. [message] chỉ để ghi log, không hiện cho người dùng.
base class E2eeException implements Exception {
  const E2eeException(this.kind, this.message, {this.reason});

  final E2eeErrorKind kind;
  final E2eeMismatchReason? reason;
  final String message;

  @override
  String toString() =>
      'E2eeException(${kind.name}${reason == null ? '' : '/${reason!.name}'}): '
      '$message';
}

/// Khoá chủ đã đổi (Go: `ErrKeyChanged`): danh sách mới hợp lệ (chữ ký, chuỗi
/// băm đều đúng) nhưng ký bằng khoá chủ khác khoá đã tin — người đó đặt lại
/// khoá, hoặc máy chủ / kẻ giữ khoá chủ cũ đang tráo khoá. Luôn NÉM ra (không
/// trả cờ) để bên gọi không lỡ nhận khoá mới: bắt riêng lỗi này, hiện cảnh báo
/// "mã an toàn đã đổi" và chỉ dùng [lists] khi người dùng xác nhận.
final class E2eeKeyChangedException extends E2eeException {
  E2eeKeyChangedException(List<DeviceList> lists)
    : lists = List.unmodifiable(lists),
      super(E2eeErrorKind.keyChanged, 'khoá chủ đã đổi');

  /// Các danh sách đã kiểm đủ (chữ ký, nối chuỗi), cùng thứ tự đầu vào; phần
  /// tử cuối là danh sách mới nhất.
  final List<DeviceList> lists;

  /// Danh sách mới nhất (ký bằng khoá chủ mới).
  DeviceList get latest => lists.last;
}

E2eeException _malformed(String message) =>
    E2eeException(E2eeErrorKind.malformed, message);

E2eeException _unsupported(String message) =>
    E2eeException(E2eeErrorKind.unsupported, message);

E2eeException _signatureError(String message) =>
    E2eeException(E2eeErrorKind.signature, message);

E2eeException _decryptError() =>
    const E2eeException(E2eeErrorKind.decrypt, 'không giải mã được');

E2eeException _mismatch(String message, [E2eeMismatchReason? reason]) =>
    E2eeException(E2eeErrorKind.mismatch, message, reason: reason);

E2eeException _recoveryCodeError(String message) =>
    E2eeException(E2eeErrorKind.recoveryCode, message);
