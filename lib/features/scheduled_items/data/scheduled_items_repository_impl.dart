import '../../../core/network/api_response.dart';
import '../../../core/network/api_transport.dart';
import '../../../core/result/result.dart';
import '../../../core/result/result_guard.dart';
import '../domain/entities/scheduled_items.dart';
import '../domain/repositories/scheduled_items_repository.dart';

final class ScheduledItemsRepositoryImpl implements ScheduledItemsRepository {
  const ScheduledItemsRepositoryImpl(this._api);

  final ApiTransport _api;

  String _base(String workspaceId) =>
      '/api/v1/workspaces/${Uri.encodeComponent(workspaceId)}/messages';

  @override
  Future<Result<List<ScheduledMessageItem>>> listScheduled({
    required String workspaceId,
  }) {
    return guardResult(() async {
      final response = await _api.get<Object>(
        '${_base(workspaceId)}/scheduled',
        queryParameters: {'limit': 100},
      );
      return [
        for (final map in envelopeList(response.data, 'scheduled_messages'))
          if (stringField(map, const ['id']).trim().isNotEmpty)
            ScheduledMessageItem(
              id: stringField(map, const ['id']).trim(),
              channelId: stringField(map, const ['channel_id']).trim(),
              body: stringField(map, const ['body']),
              scheduledFor: dateTimeField(map, const ['scheduled_for']),
              status: stringField(map, const [
                'status',
              ], fallback: 'pending').trim(),
              encrypted: _isEncrypted(map),
              lastError: nullableStringField(map, const ['last_error']),
            ),
      ];
    });
  }

  @override
  Future<Result<void>> cancelScheduled({
    required String workspaceId,
    required String id,
  }) {
    return guardResult(() async {
      await _api.delete<Object>(
        '${_base(workspaceId)}/scheduled/${Uri.encodeComponent(id)}',
      );
    });
  }

  @override
  Future<Result<List<MessageReminderItem>>> listReminders({
    required String workspaceId,
  }) {
    return guardResult(() async {
      final response = await _api.get<Object>(
        '${_base(workspaceId)}/reminders',
        queryParameters: {'limit': 100},
      );
      return [
        for (final map in envelopeList(response.data, 'reminders'))
          if (stringField(map, const ['id']).trim().isNotEmpty)
            MessageReminderItem(
              id: stringField(map, const ['id']).trim(),
              channelId: stringField(map, const ['channel_id']).trim(),
              messageId: stringField(map, const ['message_id']).trim(),
              remindAt: dateTimeField(map, const ['remind_at']),
              status: stringField(map, const [
                'status',
              ], fallback: 'pending').trim(),
              note: stringField(map, const ['note']).trim(),
            ),
      ];
    });
  }

  @override
  Future<Result<void>> deleteReminder({
    required String workspaceId,
    required String id,
  }) {
    return guardResult(() async {
      await _api.delete<Object>(
        '${_base(workspaceId)}/reminders/${Uri.encodeComponent(id)}',
      );
    });
  }
}

/// Câu máy chủ trả ở `body` thay nội dung tin mã hoá đầu cuối (cho app cũ
/// không hiểu khối `e2ee`).
const _e2eeBodyNotice = 'Tin nhắn được mã hoá đầu cuối. Cập nhật app để đọc.';

/// Tin hẹn giờ của kênh mã hoá. Khối `e2ee` chỉ có khi tin còn chờ gửi; tin đã
/// gửi / huỷ / lỗi không còn khối này nên nhận theo mã lỗi `E2EE_…` hoặc câu
/// thay nội dung của máy chủ, để không hiện câu đó như nội dung tin.
bool _isEncrypted(JsonMap map) {
  if (jsonMapOrNull(map['e2ee']) != null) return true;
  final lastError = nullableStringField(map, const ['last_error']) ?? '';
  if (lastError.trim().toUpperCase().startsWith('E2EE_')) return true;
  return stringField(map, const ['body']).trim().endsWith(_e2eeBodyNotice);
}
