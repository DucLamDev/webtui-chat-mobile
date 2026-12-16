import '../../../../core/network/api_response.dart';
import '../../../../core/network/api_transport.dart';
import '../../../../core/result/result.dart';
import '../../../../core/result/result_guard.dart';
import '../../domain/entities/message_receipts.dart';
import '../../domain/repositories/message_receipts_repository.dart';

final class MessageReceiptsRepositoryImpl implements MessageReceiptsRepository {
  const MessageReceiptsRepositoryImpl(this._api);

  final ApiTransport _api;

  @override
  Future<Result<MessageReceipts>> load({
    required String workspaceId,
    required String channelId,
    required String messageId,
  }) {
    return guardResult(() async {
      final response = await _api.get<Object>(
        '/api/v1/workspaces/${Uri.encodeComponent(workspaceId)}'
        '/channels/${Uri.encodeComponent(channelId)}'
        '/messages/${Uri.encodeComponent(messageId)}/receipts',
      );
      final map = envelopeItem(response.data, 'receipts');
      List<ReceiptPerson> people(String key) => [
        for (final item in jsonMapList(map[key]))
          if (stringField(item, const ['user_id']).trim().isNotEmpty)
            ReceiptPerson(
              userId: stringField(item, const ['user_id']).trim(),
              name: _personName(item),
              avatarUrl: nullableStringField(item, const ['avatar_url']),
            ),
      ];
      return MessageReceipts(
        messageId: stringField(map, const ['message_id'], fallback: messageId),
        seen: people('seen'),
        delivered: people('delivered'),
        pending: people('pending'),
      );
    });
  }
}

String _personName(JsonMap item) {
  final display = stringField(item, const ['display_name']).trim();
  return display.isNotEmpty
      ? display
      : stringField(item, const ['username']).trim();
}
