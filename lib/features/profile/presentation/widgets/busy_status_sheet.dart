import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/components/webtui_components.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/user_busy_state.dart';
import '../controllers/user_status_controller.dart';

/// Tên một lựa chọn thời hạn.
String busyDurationLabel(BusyDuration duration) => switch (duration) {
  BusyDuration.thirtyMinutes => tr('Bận trong 30 phút', 'Busy for 30 minutes'),
  BusyDuration.oneHour => tr('Bận 1 giờ', 'Busy for 1 hour'),
  BusyDuration.endOfDay => tr('Bận tới hết hôm nay', 'Busy until end of today'),
  BusyDuration.untilTurnedOff => tr(
    'Bận tới khi tôi tắt',
    'Busy until I turn it off',
  ),
};

/// Dòng mô tả trạng thái hiện tại ("Đang bận · Họp · tới 15:30" / "Không bận").
String busyStatusSummary(UserBusyState state, DateTime now) {
  if (!state.activeAt(now)) return tr('Không bận', 'Not busy');
  final detail = state.detailText(now);
  return detail.isEmpty
      ? tr('Đang bận', 'Busy')
      : tr('Đang bận · $detail', 'Busy · $detail');
}

/// Bảng chọn trạng thái Bận. [now] là đồng hồ máy (test truyền giờ cố định).
Future<void> showBusyStatusSheet(
  BuildContext context, {
  DateTime Function()? now,
}) {
  return showWebTuiSheet<void>(
    context: context,
    builder: (context) => BusyStatusSheet(now: now ?? DateTime.now),
  );
}

class BusyStatusSheet extends ConsumerStatefulWidget {
  const BusyStatusSheet({required this.now, super.key});

  final DateTime Function() now;

  @override
  ConsumerState<BusyStatusSheet> createState() => _BusyStatusSheetState();
}

class _BusyStatusSheetState extends ConsumerState<BusyStatusSheet> {
  final _note = TextEditingController();
  BusyDuration _duration = BusyDuration.oneHour;
  bool _noteLoaded = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final controller = ref.read(userStatusControllerProvider.notifier);
    final ok = await controller.setBusy(
      duration: _duration,
      note: _note.text,
      now: widget.now(),
    );
    if (ok && mounted) Navigator.of(context).pop();
  }

  Future<void> _turnOff() async {
    final ok = await ref.read(userStatusControllerProvider.notifier).clear();
    if (ok && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(userStatusControllerProvider);
    final colors = WebTuiColors.of(context);
    final now = widget.now();
    final current = state.status;
    final busyNow = current != null && current.activeAt(now);
    if (!_noteLoaded && current != null) {
      _noteLoaded = true;
      if (busyNow) _note.text = current.note;
    }
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        bottom: WebTuiSpacing.lg + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          WebTuiSheetHeader(
            title: tr('Trạng thái', 'Status'),
            subtitle: current == null ? null : busyStatusSummary(current, now),
          ),
          for (final duration in BusyDuration.values)
            WebTuiSheetActionTile(
              key: ValueKey('busy_option_${duration.name}'),
              icon: WebTuiIcons.busy,
              title: busyDurationLabel(duration),
              selected: _duration == duration,
              trailing: _duration == duration
                  ? Icon(WebTuiIcons.check, color: colors.primary)
                  : null,
              onTap: state.isSaving
                  ? null
                  : () => setState(() => _duration = duration),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              WebTuiSpacing.xl,
              WebTuiSpacing.md,
              WebTuiSpacing.xl,
              0,
            ),
            child: WebTuiDialogTextField(
              key: const Key('busy_note_field'),
              controller: _note,
              label: tr('Ghi chú (tuỳ chọn)', 'Note (optional)'),
              hint: tr('Ví dụ: Đang họp', 'For example: In a meeting'),
              // Đếm theo ký tự Unicode như máy chủ, không theo maxLength của
              // Flutter (đếm cụm ký tự: emoji ghép sẽ lệch).
              showCounter: false,
              inputFormatters: [_BusyNoteFormatter()],
              onChanged: (_) => setState(() {}),
              enabled: !state.isSaving,
              textInputAction: TextInputAction.done,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              WebTuiSpacing.xl,
              WebTuiSpacing.xs,
              WebTuiSpacing.xl,
              0,
            ),
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                '${busyNoteLength(_note.text)}/$maxBusyNoteLength',
                key: const Key('busy_note_counter'),
                style: WebTuiTypography.bodySmall.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ),
          ),
          if (state.errorMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                WebTuiSpacing.xl,
                WebTuiSpacing.sm,
                WebTuiSpacing.xl,
                0,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  state.errorMessage!,
                  key: const Key('busy_error'),
                  style: WebTuiTypography.bodySmall.copyWith(
                    color: colors.danger,
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              WebTuiSpacing.xl,
              WebTuiSpacing.lg,
              WebTuiSpacing.xl,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  key: const Key('busy_confirm'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(44, 48),
                  ),
                  onPressed: state.isSaving
                      ? null
                      : () => unawaited(_confirm()),
                  child: state.isSaving
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(tr('Đặt trạng thái Bận', 'Set Busy status')),
                ),
                if (busyNow) ...[
                  const SizedBox(height: WebTuiSpacing.sm),
                  OutlinedButton(
                    key: const Key('busy_turn_off'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 48),
                      foregroundColor: colors.danger,
                    ),
                    onPressed: state.isSaving
                        ? null
                        : () => unawaited(_turnOff()),
                    child: Text(tr('Tắt trạng thái Bận', 'Turn off Busy')),
                  ),
                ],
                const SizedBox(height: WebTuiSpacing.sm),
                Text(
                  tr(
                    'Bận chỉ để đồng nghiệp biết; bạn vẫn nhận tin nhắn, cuộc gọi và thông báo như bình thường.',
                    'Busy only lets colleagues know; you still receive messages, calls and notifications as usual.',
                  ),
                  style: WebTuiTypography.bodySmall.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Giữ ghi chú ≤ [maxBusyNoteLength] ký tự Unicode (cả khi dán).
class _BusyNoteFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (busyNoteLength(newValue.text) <= maxBusyNoteLength) return newValue;
    final clamped = clampBusyNote(newValue.text);
    return TextEditingValue(
      text: clamped,
      selection: TextSelection.collapsed(offset: clamped.length),
    );
  }
}
