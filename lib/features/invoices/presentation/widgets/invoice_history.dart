import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/invoice.dart';
import '../../domain/invoice_rules.dart';
import '../controllers/invoice_providers.dart';
import 'invoice_files.dart';
import 'invoice_widgets.dart';

/// "Bot đã làm gì": đường dọc các bước, cũ trước.
class InvoiceHistory extends ConsumerWidget {
  const InvoiceHistory({
    required this.invoiceKey,
    required this.detail,
    super.key,
  });

  final InvoiceKey invoiceKey;
  final InvoiceDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final steps = detail.steps;
    final images = {
      for (final file in detail.files)
        if (file.available && file.isImage) file.id,
    };
    final muted = WebTuiTypography.bodySmall.copyWith(
      color: WebTuiColors.textSecondary,
    );
    final children = <Widget>[
      InvoiceSectionTitle(tr('Bot đã làm gì', 'What the bot did')),
    ];
    var attempt = steps.isEmpty ? 1 : steps.first.attempt;
    for (final (index, step) in steps.indexed) {
      if (step.attempt != attempt) {
        attempt = step.attempt;
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: WebTuiSpacing.sm),
            child: Semantics(
              header: true,
              child: Text(
                tr('Chạy lại lần $attempt', 'Run again, attempt $attempt'),
                style: muted.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        );
      }
      final running = index == steps.length - 1 && detail.item.isWorking;
      final meta = [
        if (step.createdAt != null) formatInvoiceDateTime(step.createdAt),
        if (step.actor.isNotEmpty) step.actor,
      ].join(' · ');
      final uri = Uri.tryParse(step.url);
      final link =
          uri != null &&
              (uri.scheme == 'https' || uri.scheme == 'http') &&
              uri.host.isNotEmpty
          ? uri
          : null;
      children.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                children: [
                  _StepIcon(state: step.state, running: running),
                  if (index < steps.length - 1)
                    Expanded(
                      child: Container(width: 2, color: WebTuiColors.hairline),
                    ),
                ],
              ),
              const SizedBox(width: WebTuiSpacing.md),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: WebTuiSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        step.message,
                        style: WebTuiTypography.bodyMedium.copyWith(
                          color: WebTuiColors.textPrimary,
                        ),
                      ),
                      if (meta.isNotEmpty) Text(meta, style: muted),
                      if (link != null)
                        InvoiceLink(
                          link.host,
                          onPressed: () => ref
                              .read(externalUrlLauncherProvider)
                              .open(link.toString()),
                        ),
                      if (images.contains(step.fileId))
                        Padding(
                          padding: const EdgeInsets.only(top: WebTuiSpacing.xs),
                          child: InvoiceThumbnail(
                            fileKey: (
                              workspaceId: invoiceKey.workspaceId,
                              invoiceId: invoiceKey.invoiceId,
                              fileId: step.fileId,
                            ),
                            label: tr(
                              'Ảnh của bước này',
                              'Image for this step',
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

class _StepIcon extends StatelessWidget {
  const _StepIcon({required this.state, required this.running});

  final String state;
  final bool running;

  @override
  Widget build(BuildContext context) {
    if (running) {
      return Semantics(
        label: tr('Đang làm', 'In progress'),
        child: SizedBox.square(
          dimension: 20,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: MediaQuery.disableAnimationsOf(context)
                ? Icon(
                    Icons.hourglass_top_rounded,
                    size: 16,
                    color: WebTuiColors.primary,
                  )
                : const CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    final (icon, color, label) = switch (state) {
      'ok' => (
        Icons.check_circle_rounded,
        WebTuiColors.accentGreen,
        tr('Xong', 'Done'),
      ),
      'wait' => (
        Icons.schedule_rounded,
        WebTuiColors.accentAmber,
        tr('Đang chờ', 'Waiting'),
      ),
      'warn' => (
        Icons.warning_amber_rounded,
        WebTuiColors.accentAmber,
        tr('Cần chú ý', 'Warning'),
      ),
      'error' => (Icons.error_rounded, WebTuiColors.danger, tr('Lỗi', 'Error')),
      _ => (
        Icons.circle_outlined,
        WebTuiColors.textMuted,
        tr('Ghi nhận', 'Note'),
      ),
    };
    return Icon(
      icon,
      size: 20,
      color: invoiceReadable(color, WebTuiColors.page),
      semanticLabel: label,
    );
  }
}
