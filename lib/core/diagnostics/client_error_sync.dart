import '../network/api_transport.dart';
import '../network/self_hosted_server_discovery.dart';
import 'client_error_reporter.dart';
import 'client_error_session.dart';

/// Gắn phiên đang dùng cho báo lỗi rồi gửi các báo cáo của đúng phiên ấy lên
/// máy chủ đang dùng. Chỉ gửi khi máy chủ có cờ `client_errors`: thiếu cờ (máy
/// chủ cũ) thì giữ nguyên hàng chờ, không gọi mạng. Trả số báo cáo đã gửi.
Future<int> syncClientErrors({
  required ClientErrorReporter reporter,
  required ApiTransport api,
  required SelfHostedCapabilities? capabilities,
  required ClientErrorSession session,
}) async {
  if (!session.isValid) return 0;
  reporter.setSession(session);
  if (capabilities?.clientErrors != true) return 0;
  return reporter.flush(
    session: session,
    send: (workspaceId, batch) async {
      await api.post<Object>(
        '/api/v1/workspaces/${Uri.encodeComponent(workspaceId)}/client-errors',
        data: {
          'reports': [for (final report in batch) report.toJson()],
        },
      );
    },
  );
}
