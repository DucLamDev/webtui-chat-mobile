import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Hỏi hệ điều hành: keychain (chế độ "khi máy mở khoá") đọc được chưa.
/// `null` = nền tảng không có khái niệm này (Android, Linux).
typedef ProtectedDataProbe = Future<bool?> Function();

/// iPhone có mật mã: lúc máy khoá, keychain mặc định của app (chế độ "khi mở
/// khoá") không đọc / ghi / xoá được, mọi lệnh ném lỗi -25308. Push VoIP vẫn
/// đánh thức app đã tắt khi máy đang khoá, nên mã chạy lúc đó (khởi động app,
/// xử lý bấm Nghe / Từ chối trên màn khoá) phải CHỜ máy mở khoá, không coi đó
/// là lỗi thật.
///
/// Không dùng `onCupertinoProtectedDataAvailabilityChanged`: FlutterAppDelegate
/// không chuyển `applicationProtectedDataDidBecomeAvailable` cho plugin nên
/// luồng đó không bao giờ phát; hỏi lại theo chu kỳ ngắn thay thế.
final class ProtectedDataGate {
  const ProtectedDataGate({
    ProtectedDataProbe probe = _platformProbe,
    this.pollInterval = const Duration(milliseconds: 500),
  }) : _probe = probe;

  final ProtectedDataProbe _probe;

  /// Khoảng cách giữa hai lần hỏi lại khi máy còn khoá.
  final Duration pollInterval;

  static Future<bool?> _platformProbe() =>
      const FlutterSecureStorage().isCupertinoProtectedDataAvailable();

  /// `true` khi keychain đọc được. Nền tảng không có khái niệm này (`null`)
  /// hoặc hỏi bị lỗi: coi như đọc được để không bao giờ chờ mãi; lệnh keychain
  /// thật vẫn tự báo lỗi nếu có.
  Future<bool> isAvailable() async {
    try {
      return await _probe() ?? true;
    } on Object {
      return true;
    }
  }

  /// Chờ tới khi [isAvailable]; đọc được rồi thì trả về ngay.
  Future<void> waitUntilAvailable() async {
    while (!await isAvailable()) {
      await Future<void>.delayed(pollInterval);
    }
  }

  /// Chạy [action] khi keychain đọc được. [action] lỗi mà lúc đó máy đã khoá
  /// lại (khoá giữa chừng) thì chờ mở khoá rồi chạy lại từ đầu; lỗi khi máy
  /// đang mở khoá là lỗi thật, ném ra cho nơi gọi. [action] phải chạy lại được
  /// an toàn: lỗi đọc keychain không được dẫn tới xoá dữ liệu.
  Future<T> run<T>(Future<T> Function() action) async {
    while (true) {
      await waitUntilAvailable();
      try {
        return await action();
      } on Object {
        if (await isAvailable()) rethrow;
      }
    }
  }
}
