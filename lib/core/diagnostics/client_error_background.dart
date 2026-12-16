import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'client_error_report.dart';
import 'client_error_reporter.dart';
import 'client_error_sanitizer.dart';
import 'client_error_store.dart';

/// Phiên bản app (cùng nguồn `--dart-define` với cấu hình app).
const clientErrorAppVersion = String.fromEnvironment(
  'WEBTUI_APP_VERSION',
  defaultValue: '1.0.0',
);

/// Ghi lỗi của isolate nền (thông báo đẩy, hành động cuộc gọi khi app chưa mở)
/// thành một tệp trong hộp thư; isolate chính gom vào hàng chờ lúc mở app /
/// trước khi gửi. Tôn trọng công tắc, bộ lọc và dấu phiên. Không bao giờ ném.
Future<void> recordBackgroundClientError(
  Object error,
  StackTrace stack, {
  required String source,
  Directory? directory,
  String? platform,
  DateTime Function()? clock,
  String Function()? newId,
}) async {
  try {
    final resolvedPlatform = platform ?? currentClientErrorPlatform();
    if (resolvedPlatform == null) return;
    final dir = directory ?? await getApplicationSupportDirectory();
    final store = ClientErrorStore(dir, clock: clock);
    if (!store.readEnabled()) return;
    final report = ClientErrorReport.fromError(
      id: (newId ?? () => const Uuid().v4())(),
      kind: ClientErrorKind.dart,
      fatal: false,
      message: describeClientError(error),
      stack: stack.toString(),
      platform: resolvedPlatform,
      appVersion: clientErrorAppVersion,
      osVersion: defaultClientErrorOsVersion(resolvedPlatform),
      screen: source,
      occurredAt: (clock ?? DateTime.now)(),
      session: store.readSession(),
    );
    await store.addToInbox(report);
  } on Object {
    // Báo lỗi không được tự gây lỗi.
  }
}

/// Chạy [body] của một trình xử lý nền; lỗi thì ghi vào hộp thư rồi ném lại
/// (giữ nguyên hành vi cũ).
Future<T> runReportingBackgroundErrors<T>(
  String source,
  Future<T> Function() body,
) async {
  try {
    return await body();
  } on Object catch (error, stack) {
    await recordBackgroundClientError(error, stack, source: source);
    rethrow;
  }
}
