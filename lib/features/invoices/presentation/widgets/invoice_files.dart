import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../design_system/components/webtui_dialogs.dart';
import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_radii.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../../ide_web/application/ide_web_providers.dart';
import '../../../ide_web/domain/ide_web_file.dart';
import '../../../ide_web/domain/ide_web_ports.dart';
import '../../application/invoice_text.dart';
import '../../domain/entities/invoice.dart';
import '../controllers/invoice_providers.dart';
import 'invoice_widgets.dart';

/// Lưu / chia sẻ tệp đã tải bằng cách app đang dùng (thư mục Tải về trên
/// Android, bảng chia sẻ trên iPhone). Giữ một bản cho mỗi màn để dọn tệp tạm.
class InvoiceSaver {
  InvoiceSaver(WidgetRef ref)
    : _saver = ref.read(ideWebFileSaverFactoryProvider)();

  final IdeWebFileSaver _saver;

  Future<({String? message, String? error})> save(
    BuildContext context, {
    required String name,
    required String mime,
    required List<int> bytes,
  }) async {
    final failed = tr(
      'Không lưu được tệp. Bạn thử lại.',
      'Couldn\'t save the file. Please try again.',
    );
    final IdeWebFile file;
    try {
      file = IdeWebFile.download(name: name, mime: mime, bytes: bytes);
    } on IdeWebFileException {
      return (message: null, error: failed);
    }
    final result = await _saver.save(
      file,
      confirmOpen: () async =>
          context.mounted &&
          await showWebTuiConfirmDialog(
            context,
            title: tr('Mở tệp', 'Open the file'),
            message: tr(
              'Máy này chưa lưu thẳng được. Mở bằng ứng dụng khác để lưu?',
              'This device can\'t save it directly. Open it in another app to save?',
            ),
            confirmLabel: tr('Mở', 'Open'),
          ),
    );
    return switch (result) {
      IdeWebFileSaveResult.saved => (
        message: tr('Đã lưu ${file.name}', 'Saved ${file.name}'),
        error: null,
      ),
      IdeWebFileSaveResult.cancelled => (message: null, error: null),
      IdeWebFileSaveResult.failed => (message: null, error: failed),
    };
  }

  void dispose() => _saver.disposeTemp();
}

String invoiceFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  final mb = (bytes / (1024 * 1024)).toStringAsFixed(1);
  return '${AppStrings.current.isEnglish ? mb : mb.replaceAll('.', ',')} MB';
}

/// Xem to một ảnh của hoá đơn.
void showInvoiceImage(
  BuildContext context, {
  required InvoiceFileKey fileKey,
  required String name,
}) {
  Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(name, style: const TextStyle(color: Colors.white)),
        ),
        body: Consumer(
          builder: (context, ref, _) => ref
              .watch(invoiceImageProvider(fileKey))
              .when(
                data: (bytes) => InteractiveViewer(
                  maxScale: 6,
                  child: Center(
                    child: Image.memory(
                      bytes,
                      semanticLabel: name,
                      errorBuilder: (_, _, _) => const _Broken(Colors.white),
                    ),
                  ),
                ),
                error: (_, _) => const _Broken(Colors.white),
                loading: () => const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              ),
        ),
      ),
    ),
  );
}

class _Broken extends StatelessWidget {
  const _Broken(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => Center(
    child: Icon(
      Icons.broken_image_outlined,
      color: color,
      semanticLabel: tr('Không tải được ảnh', 'Couldn\'t load the image'),
    ),
  );
}

/// Ảnh nhỏ bấm để xem to.
class InvoiceThumbnail extends ConsumerWidget {
  const InvoiceThumbnail({
    required this.fileKey,
    required this.label,
    super.key,
  });

  final InvoiceFileKey fileKey;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = ref.watch(invoiceImageProvider(fileKey));
    return Semantics(
      button: true,
      image: true,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(WebTuiRadii.sm),
        onTap: () => showInvoiceImage(context, fileKey: fileKey, name: label),
        child: Container(
          width: 96,
          height: 72,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: WebTuiColors.chipBackground,
            border: Border.all(color: WebTuiColors.border),
            borderRadius: BorderRadius.circular(WebTuiRadii.sm),
          ),
          child: image.when(
            data: (bytes) => Image.memory(
              bytes,
              fit: BoxFit.cover,
              cacheWidth: 288,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => _Broken(WebTuiColors.textMuted),
            ),
            error: (_, _) => _Broken(WebTuiColors.textMuted),
            loading: () => const Center(
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Phần "Tệp": tệp hoá đơn trước, ảnh chụp trang sau.
class InvoiceFilesSection extends ConsumerStatefulWidget {
  const InvoiceFilesSection({
    required this.invoiceKey,
    required this.files,
    super.key,
  });

  final InvoiceKey invoiceKey;
  final List<InvoiceFile> files;

  @override
  ConsumerState<InvoiceFilesSection> createState() =>
      _InvoiceFilesSectionState();
}

class _InvoiceFilesSectionState extends ConsumerState<InvoiceFilesSection> {
  late final InvoiceSaver _saver;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _saver = InvoiceSaver(ref);
  }

  @override
  void dispose() {
    _saver.dispose();
    super.dispose();
  }

  InvoiceFileKey _key(InvoiceFile file) => (
    workspaceId: widget.invoiceKey.workspaceId,
    invoiceId: widget.invoiceKey.invoiceId,
    fileId: file.id,
  );

  Future<void> _download(InvoiceFile file) async {
    if (_busyId != null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyId = file.id);
    final result = await ref
        .read(invoiceRepositoryProvider)
        .file(
          workspaceId: widget.invoiceKey.workspaceId,
          invoiceId: widget.invoiceKey.invoiceId,
          fileId: file.id,
        );
    if (!mounted) return;
    final bytes = result.valueOrNull;
    String? text;
    if (bytes == null) {
      text = invoiceFailureText(result.failureOrNull!);
    } else {
      final saved = await _saver.save(
        context,
        name: file.name,
        mime: file.mimeType,
        bytes: bytes,
      );
      text = saved.error ?? saved.message;
    }
    if (!mounted) return;
    setState(() => _busyId = null);
    if (text != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final documents = widget.files.where((file) => !file.isPageShot).toList();
    final shots = widget.files.where((file) => file.isPageShot).toList();
    final removed = tr('Đã xoá sau 90 ngày', 'Deleted after 90 days');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (documents.isNotEmpty) ...[
          InvoiceSectionTitle(tr('Tệp', 'Files')),
          for (final file in documents)
            ListTile(
              key: ValueKey('invoice_file_${file.id}'),
              contentPadding: EdgeInsets.zero,
              leading: file.available && file.isImage
                  ? SizedBox(
                      width: 56,
                      child: InvoiceThumbnail(
                        fileKey: _key(file),
                        label: file.name,
                      ),
                    )
                  : Icon(WebTuiIcons.file, color: WebTuiColors.textSecondary),
              title: Text(
                file.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: invoiceRowTitle,
              ),
              subtitle: Text(
                file.available ? invoiceFileSize(file.size) : removed,
                style: invoiceRowMeta,
              ),
              trailing: !file.available
                  ? null
                  : _busyId == file.id
                  ? const SizedBox.square(
                      dimension: 44,
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      key: ValueKey('invoice_download_${file.id}'),
                      tooltip: tr('Tải ${file.name}', 'Download ${file.name}'),
                      icon: const Icon(WebTuiIcons.download),
                      onPressed: () => _download(file),
                    ),
            ),
        ],
        if (shots.isNotEmpty) ...[
          const SizedBox(height: WebTuiSpacing.sm),
          InvoiceSectionTitle(tr('Ảnh chụp trang', 'Page screenshots')),
          Wrap(
            spacing: WebTuiSpacing.sm,
            runSpacing: WebTuiSpacing.sm,
            children: [
              for (final (index, file) in shots.indexed)
                file.available
                    ? InvoiceThumbnail(
                        fileKey: _key(file),
                        label: tr(
                          'Ảnh chụp trang ${index + 1}',
                          'Page screenshot ${index + 1}',
                        ),
                      )
                    : Text(
                        removed,
                        style: WebTuiTypography.bodySmall.copyWith(
                          color: WebTuiColors.textSecondary,
                        ),
                      ),
            ],
          ),
        ],
      ],
    );
  }
}
