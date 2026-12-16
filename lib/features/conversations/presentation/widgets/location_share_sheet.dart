import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/platform/device_location_service.dart';
import '../../../../design_system/components/webtui_components.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/message_location.dart';

/// Bảng xác nhận gửi vị trí: xin quyền LÚC BẤM, lấy vị trí hiện tại một lần,
/// hiện toạ độ + độ chính xác rồi mới gửi. Trả [MessageLocation] khi người dùng
/// bấm "Gửi vị trí này", `null` khi huỷ.
Future<MessageLocation?> showLocationShareSheet(BuildContext context) {
  return showWebTuiSheet<MessageLocation>(
    context: context,
    builder: (context) => const LocationShareSheet(),
  );
}

class LocationShareSheet extends ConsumerStatefulWidget {
  const LocationShareSheet({super.key});

  @override
  ConsumerState<LocationShareSheet> createState() => _LocationShareSheetState();
}

class _LocationShareSheetState extends ConsumerState<LocationShareSheet> {
  bool _loading = true;
  MessageLocation? _location;
  DeviceLocationProblem? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_fetch());
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _problem = null;
      _location = null;
    });
    final result = await ref
        .read(deviceLocationServiceProvider)
        .currentPosition();
    if (!mounted) return;
    final fix = result.fix;
    setState(() {
      _loading = false;
      if (fix == null) {
        _problem = result.problem ?? DeviceLocationProblem.unavailable;
      } else {
        _location = MessageLocation(
          latitude: fix.latitude,
          longitude: fix.longitude,
          accuracyMeters: fix.accuracyMeters,
        );
      }
    });
  }

  String _problemText(DeviceLocationProblem problem) => switch (problem) {
    DeviceLocationProblem.serviceDisabled => tr(
      'Định vị của máy đang tắt. Hãy bật định vị rồi thử lại.',
      'Location services are off. Turn them on and try again.',
    ),
    DeviceLocationProblem.denied => tr(
      'Bạn chưa cho phép WebTUI Chat dùng vị trí. Bấm Thử lại để cấp quyền.',
      'WebTUI Chat does not have permission to use your location. Tap Retry to grant it.',
    ),
    DeviceLocationProblem.deniedForever => tr(
      'Quyền vị trí đã bị từ chối. Hãy bật lại trong Cài đặt của máy.',
      'Location permission was denied. Turn it back on in the device Settings.',
    ),
    DeviceLocationProblem.timeout => tr(
      'Chưa xác định được vị trí. Hãy ra chỗ thoáng hơn rồi thử lại.',
      'Could not get your location in time. Move somewhere with a clearer sky and try again.',
    ),
    DeviceLocationProblem.unavailable => tr(
      'Không lấy được vị trí. Hãy thử lại.',
      'Could not get your location. Please try again.',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final colors = WebTuiColors.of(context);
    final location = _location;
    final problem = _problem;
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        bottom: WebTuiSpacing.lg + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          WebTuiSheetHeader(title: tr('Gửi vị trí', 'Share location')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: WebTuiSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_loading)
                  Row(
                    key: const Key('location_loading'),
                    children: [
                      const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: WebTuiSpacing.md),
                      Expanded(
                        child: Text(
                          tr(
                            'Đang lấy vị trí hiện tại...',
                            'Getting your current location...',
                          ),
                          style: WebTuiTypography.bodyMedium.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  )
                else if (problem != null) ...[
                  Row(
                    key: const Key('location_error'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(WebTuiIcons.location, color: colors.danger),
                      const SizedBox(width: WebTuiSpacing.md),
                      Expanded(
                        child: Text(
                          _problemText(problem),
                          style: WebTuiTypography.bodyMedium.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else if (location != null) ...[
                  Row(
                    children: [
                      Icon(WebTuiIcons.location, color: colors.primary),
                      const SizedBox(width: WebTuiSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              location.shortCoordinates,
                              key: const Key('location_confirm_coordinates'),
                              style: WebTuiTypography.titleMedium.copyWith(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (location.accuracyText case final accuracy?)
                              Text(
                                tr(
                                  'Độ chính xác $accuracy',
                                  'Accuracy $accuracy',
                                ),
                                key: const Key('location_confirm_accuracy'),
                                style: WebTuiTypography.bodySmall.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: WebTuiSpacing.sm),
                  Text(
                    tr(
                      'Vị trí này sẽ được gửi vào cuộc trò chuyện. Ứng dụng không theo dõi vị trí của bạn.',
                      'This location will be sent to the chat. The app does not track your location.',
                    ),
                    style: WebTuiTypography.bodySmall.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ],
                const SizedBox(height: WebTuiSpacing.lg),
                _actions(location, problem),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _actions(MessageLocation? location, DeviceLocationProblem? problem) {
    final service = ref.read(deviceLocationServiceProvider);
    const minSize = Size(44, 48);
    final cancel = OutlinedButton(
      key: const Key('location_cancel'),
      style: OutlinedButton.styleFrom(minimumSize: minSize),
      onPressed: () => Navigator.of(context).pop(),
      child: Text(tr('Huỷ', 'Cancel')),
    );
    if (location != null) {
      return Row(
        children: [
          Expanded(child: cancel),
          const SizedBox(width: WebTuiSpacing.md),
          Expanded(
            flex: 2,
            child: FilledButton(
              key: const Key('location_send_confirm'),
              style: FilledButton.styleFrom(minimumSize: minSize),
              onPressed: () => Navigator.of(context).pop(location),
              child: Text(tr('Gửi vị trí này', 'Send this location')),
            ),
          ),
        ],
      );
    }
    if (problem == null) return SizedBox(width: double.infinity, child: cancel);
    final settingsAction = switch (problem) {
      DeviceLocationProblem.deniedForever => (
        label: tr('Mở Cài đặt', 'Open Settings'),
        run: service.openAppSettings,
      ),
      DeviceLocationProblem.serviceDisabled => (
        label: tr('Mở cài đặt định vị', 'Open location settings'),
        run: service.openLocationSettings,
      ),
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (settingsAction != null) ...[
          FilledButton(
            key: const Key('location_open_settings'),
            style: FilledButton.styleFrom(minimumSize: minSize),
            onPressed: () => unawaited(settingsAction.run()),
            child: Text(settingsAction.label),
          ),
          const SizedBox(height: WebTuiSpacing.sm),
        ],
        Row(
          children: [
            Expanded(child: cancel),
            const SizedBox(width: WebTuiSpacing.md),
            Expanded(
              child: OutlinedButton(
                key: const Key('location_retry'),
                style: OutlinedButton.styleFrom(minimumSize: minSize),
                onPressed: () => unawaited(_fetch()),
                child: Text(tr('Thử lại', 'Retry')),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
