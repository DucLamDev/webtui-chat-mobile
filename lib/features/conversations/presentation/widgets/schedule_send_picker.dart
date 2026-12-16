import 'package:flutter/material.dart';

import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import 'message_cards/card_common.dart';

/// Máy chủ nhận giờ hẹn từ 15 giây tới 365 ngày sau (tính lúc máy chủ nhận).
/// Mốc sớm nhất app chừa dư 1 phút để bấm chậm / mạng chậm vẫn không bị từ
/// chối; mốc xa nhất đúng 365 ngày vì máy chủ nhận sau nên giới hạn của nó
/// luôn rộng hơn của app.
const scheduleMinLead = Duration(minutes: 1);
const scheduleMaxLead = Duration(days: 365);

/// Lỗi (tiếng Việt) nếu [when] không hẹn được, `null` nếu hợp lệ.
String? scheduleTimeError(DateTime when, DateTime now) {
  if (when.isBefore(now.add(scheduleMinLead))) {
    final minutes = scheduleMinLead.inMinutes;
    return tr(
      'Hãy chọn thời điểm sau hiện tại ít nhất $minutes phút.',
      'Pick a time at least $minutes minute(s) from now.',
    );
  }
  if (when.isAfter(now.add(scheduleMaxLead))) {
    final days = scheduleMaxLead.inDays;
    return tr(
      'Chỉ hẹn giờ được tối đa $days ngày tới.',
      'You can schedule up to $days days ahead.',
    );
  }
  return null;
}

/// Hỏi người dùng giờ gửi: vài mốc nhanh hoặc "Chọn ngày giờ…". Trả giờ tuyệt
/// đối đã kiểm (không quá khứ, không quá xa), hoặc `null` khi bỏ qua / không hợp lệ
/// (có báo lý do). [clock] chỉ để test.
Future<DateTime?> pickScheduleSendTime(
  BuildContext context, {
  DateTime Function()? clock,
}) async {
  DateTime now() => (clock ?? DateTime.now)();
  final messenger = ScaffoldMessenger.of(context);
  final choice = await showModalBottomSheet<_Choice>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => _ScheduleSheet(now: now()),
  );
  if (choice == null) return null;
  DateTime? when = choice.preset;
  if (choice.custom) {
    if (!context.mounted) return null;
    when = await _pickCustom(context, now());
    if (when == null) return null;
  }
  final error = scheduleTimeError(when!, now());
  if (error != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(error)));
    return null;
  }
  return when;
}

/// Thanh báo sau khi hẹn giờ xong, có nút "Xem" mở danh sách hẹn giờ. Tự mất
/// sau 5 giây: thanh báo có nút bấm mặc định nằm lại mãi nên phải tắt `persist`.
SnackBar messageScheduledSnackBar({required VoidCallback onView}) {
  return SnackBar(
    content: Text(tr('Đã lên lịch gửi tin nhắn.', 'Message scheduled.')),
    duration: const Duration(seconds: 5),
    persist: false,
    action: SnackBarAction(
      key: const Key('scheduled_view'),
      label: tr('Xem', 'View'),
      onPressed: onView,
    ),
  );
}

Future<DateTime?> _pickCustom(BuildContext context, DateTime now) async {
  final start = now.add(const Duration(hours: 1));
  final date = await showDatePicker(
    context: context,
    initialDate: start,
    firstDate: DateTime(now.year, now.month, now.day),
    lastDate: now.add(scheduleMaxLead),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(start),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

final class _Choice {
  const _Choice.preset(DateTime this.preset) : custom = false;
  const _Choice.custom() : preset = null, custom = true;

  final DateTime? preset;
  final bool custom;
}

class _ScheduleSheet extends StatelessWidget {
  const _ScheduleSheet({required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 8);
    Widget tile(
      Key key,
      IconData icon,
      String title,
      String? subtitle,
      _Choice c,
    ) {
      return ListTile(
        key: key,
        minTileHeight: 52,
        leading: Icon(icon),
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle),
        onTap: () => Navigator.pop(context, c),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          WebTuiSpacing.lg,
          WebTuiSpacing.sm,
          WebTuiSpacing.lg,
          WebTuiSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Hẹn giờ gửi', 'Schedule send'),
              style: WebTuiTypography.titleMedium.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: WebTuiSpacing.md),
            tile(
              const Key('schedule_15m'),
              Icons.timer_outlined,
              tr('Sau 15 phút', 'In 15 minutes'),
              null,
              _Choice.preset(now.add(const Duration(minutes: 15))),
            ),
            tile(
              const Key('schedule_1h'),
              Icons.schedule_outlined,
              tr('Sau 1 giờ', 'In 1 hour'),
              null,
              _Choice.preset(now.add(const Duration(hours: 1))),
            ),
            tile(
              const Key('schedule_tomorrow'),
              Icons.wb_sunny_outlined,
              tr('Sáng mai', 'Tomorrow morning'),
              formatCardDateTime(tomorrow),
              _Choice.preset(tomorrow),
            ),
            tile(
              const Key('schedule_custom'),
              WebTuiIcons.scheduleSend,
              tr('Chọn ngày giờ…', 'Pick date and time…'),
              null,
              const _Choice.custom(),
            ),
          ],
        ),
      ),
    );
  }
}
