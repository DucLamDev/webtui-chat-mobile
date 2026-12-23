import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../design_system/components/webtui_dialogs.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../l10n/app_strings.dart';
import '../../application/invoice_text.dart';
import '../../domain/entities/invoice.dart';
import '../../domain/invoice_rules.dart';
import '../controllers/invoice_providers.dart';
import '../widgets/invoice_widgets.dart';

final invoiceSitesProvider = FutureProvider.autoDispose
    .family<List<InvoiceSite>, String>((ref, workspaceId) async {
      ref.watch(invoiceRefreshTickProvider);
      return invoiceUnwrap(
        await ref.watch(invoiceRepositoryProvider).sites(workspaceId),
      );
    });

/// Các trang bot được tự gửi thông tin công ty.
class InvoiceSitesScreen extends ConsumerWidget {
  const InvoiceSitesScreen({required this.workspaceId, super.key});

  final String workspaceId;

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    InvoiceSite site,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showWebTuiConfirmDialog(
      context,
      title: tr('Gỡ ${site.host}?', 'Remove ${site.host}?'),
      message: tr(
        'Lần sau bot sẽ hỏi trước khi gửi.',
        'Next time the bot will ask before sending.',
      ),
      confirmLabel: tr('Gỡ', 'Remove'),
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final result = await ref
        .read(invoiceRepositoryProvider)
        .removeSite(workspaceId: workspaceId, siteId: site.id);
    if (!context.mounted) return;
    final failure = result.failureOrNull;
    if (failure != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(invoiceFailureText(failure))),
      );
    }
    ref.invalidate(invoiceSitesProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = ref.watch(invoiceSitesProvider(workspaceId));
    return Scaffold(
      backgroundColor: WebTuiColors.page,
      appBar: AppBar(
        title: Text(tr('Trang đã tin', 'Trusted sites')),
        backgroundColor: WebTuiColors.page,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        child: sites.when(
          skipLoadingOnReload: true,
          loading: () => const InvoiceSkeleton(),
          error: (error, _) => InvoiceStateView(
            icon: Icons.wifi_off_rounded,
            title: tr('Không tải được trang đã tin', 'Couldn\'t load sites'),
            message: invoiceFailureText(error),
            actionLabel: tr('Thử lại', 'Retry'),
            onAction: () => ref.invalidate(invoiceSitesProvider),
          ),
          data: (list) => list.isEmpty
              ? InvoiceStateView(
                  icon: WebTuiIcons.language,
                  title: tr('Chưa có trang đã tin', 'No trusted sites yet'),
                  message: tr(
                    'Trang được thêm sau khi người gửi xem ảnh và bấm Gửi.',
                    'A site is added after the sender checks the screenshot and taps Send.',
                  ),
                )
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, index) {
                    final site = list[index];
                    final last = site.lastUsedAt;
                    final lastText = last == null ? '' : formatInvoiceDay(last);
                    return ListTile(
                      key: ValueKey('invoice_site_${site.id}'),
                      title: Text(
                        site.host,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: invoiceRowTitle,
                      ),
                      subtitle: Text(
                        [
                          if (site.title.isNotEmpty) site.title,
                          if (site.confirmedBy.isNotEmpty)
                            tr(
                              '${site.confirmedBy} xác nhận',
                              'Confirmed by ${site.confirmedBy}',
                            ),
                          tr(
                            'Đã dùng ${site.uses} lần',
                            site.uses == 1
                                ? 'Used once'
                                : 'Used ${site.uses} times',
                          ),
                          if (lastText.isNotEmpty)
                            tr('Lần cuối $lastText', 'Last used $lastText'),
                        ].join('\n'),
                        style: invoiceRowMeta,
                      ),
                      trailing: TextButton(
                        key: ValueKey('invoice_site_remove_${site.id}'),
                        onPressed: () => _remove(context, ref, site),
                        child: Text(tr('Gỡ', 'Remove')),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
