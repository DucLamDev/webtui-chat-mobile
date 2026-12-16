import 'dart:convert';

import 'client_error_report.dart';
import 'client_error_session.dart';

/// Hàng chờ tối đa 50 báo cáo.
const clientErrorQueueLimit = 50;

/// Báo cáo quá hạn này thì bỏ (không còn giúp gì cho việc sửa lỗi).
const clientErrorMaxAge = Duration(days: 7);

/// Cùng một lỗi trong khoảng này chỉ giữ một bản (giữa các lượt chạy app).
const clientErrorDedupeWindow = Duration(minutes: 1);

/// Máy chủ nhận 1–20 báo cáo mỗi lần.
const clientErrorBatchLimit = 20;

/// Thân yêu cầu tối đa 512 KB; chừa dư cho phần bọc ngoài.
const clientErrorBatchMaxBytes = 450 * 1024;

/// Bỏ báo cáo quá hạn; quá [clientErrorQueueLimit] bản thì bỏ bản cũ nhất
/// KHÔNG fatal trước (lỗi làm sập app là thứ cần nhất), hết bản thường mới tới
/// bản fatal cũ nhất. Giữ nguyên thứ tự.
List<ClientErrorReport> pruneClientErrors(
  List<ClientErrorReport> reports,
  DateTime now,
) {
  final oldest = now.toUtc().subtract(clientErrorMaxAge);
  final fresh = [
    for (final report in reports)
      if (!report.occurredAt.isBefore(oldest)) report,
  ];
  var excess = fresh.length - clientErrorQueueLimit;
  if (excess <= 0) return fresh;
  final dropped = <ClientErrorReport>{};
  for (final report in fresh) {
    if (excess == 0) break;
    if (!report.fatal) {
      dropped.add(report);
      excess--;
    }
  }
  for (final report in fresh) {
    if (excess == 0) break;
    if (report.fatal) {
      dropped.add(report);
      excess--;
    }
  }
  return [
    for (final report in fresh)
      if (!dropped.contains(report)) report,
  ];
}

/// Đã có bản cùng lỗi (hoặc cùng `id`) trong vòng [clientErrorDedupeWindow].
bool isDuplicateClientError(
  List<ClientErrorReport> existing,
  ClientErrorReport report,
) {
  final key = report.dedupeKey;
  for (final other in existing.reversed) {
    if (other.id == report.id) return true;
    if (other.dedupeKey != key) continue;
    final gap = report.occurredAt.difference(other.occurredAt).abs();
    if (gap < clientErrorDedupeWindow) return true;
  }
  return false;
}

/// Thêm [report] vào cuối hàng chờ (gộp trùng, bỏ quá hạn, giới hạn số bản).
/// Trả hàng chờ cũ (đã bỏ quá hạn) khi bản mới trùng.
List<ClientErrorReport> enqueueClientError(
  List<ClientErrorReport> existing,
  ClientErrorReport report,
  DateTime now,
) {
  final pruned = pruneClientErrors(existing, now);
  if (isDuplicateClientError(pruned, report)) return pruned;
  return pruneClientErrors([...pruned, report], now);
}

/// Báo cáo gửi được bằng [session]: cùng máy chủ + cùng người dùng, hoặc báo
/// cáo chưa gắn phiên (lỗi trước khi từng đăng nhập).
bool clientErrorBelongsTo(
  ClientErrorReport report,
  ClientErrorSession session,
) {
  final owner = report.session;
  return owner == null || owner.sameAccount(session);
}

/// Workspace nhận báo cáo: workspace lúc ghi, không có thì workspace đang mở.
String clientErrorTargetWorkspace(
  ClientErrorReport report,
  ClientErrorSession session,
) {
  final own = report.session?.workspaceId;
  if (own != null && own.isNotEmpty) return own;
  return session.workspaceId ?? '';
}

/// Lô gửi đầu tiên: tối đa [clientErrorBatchLimit] bản và [maxBytes] byte JSON.
/// Luôn có ít nhất một bản nếu hàng chờ không rỗng.
List<ClientErrorReport> nextClientErrorBatch(
  List<ClientErrorReport> queue, {
  int maxBytes = clientErrorBatchMaxBytes,
}) {
  final batch = <ClientErrorReport>[];
  var bytes = 0;
  for (final report in queue) {
    if (batch.length >= clientErrorBatchLimit) break;
    final size = utf8.encode(jsonEncode(report.toJson())).length;
    if (batch.isNotEmpty && bytes + size > maxBytes) break;
    batch.add(report);
    bytes += size;
  }
  return batch;
}
