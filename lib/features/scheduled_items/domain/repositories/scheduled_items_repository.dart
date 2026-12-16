import '../../../../core/result/result.dart';
import '../entities/scheduled_items.dart';

abstract interface class ScheduledItemsRepository {
  Future<Result<List<ScheduledMessageItem>>> listScheduled({
    required String workspaceId,
  });

  Future<Result<void>> cancelScheduled({
    required String workspaceId,
    required String id,
  });

  Future<Result<List<MessageReminderItem>>> listReminders({
    required String workspaceId,
  });

  Future<Result<void>> deleteReminder({
    required String workspaceId,
    required String id,
  });
}
