import 'package:flutter/material.dart';

import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_radii.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';

/// Dung lượng tệp: "455,1 KB" (bản tiếng Anh: "455.1 KB"); không rõ thì rỗng.
String messageFileSizeText(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  var value = bytes / 1024;
  var unit = 'KB';
  for (final next in const ['MB', 'GB']) {
    if (value < 1024) break;
    value /= 1024;
    unit = next;
  }
  final text = value.toStringAsFixed(1);
  return '${AppStrings.current.isEnglish ? text : text.replaceAll('.', ',')} $unit';
}

String _extensionOf(String name) {
  final dot = name.trim().lastIndexOf('.');
  return dot <= 0 ? '' : name.trim().substring(dot + 1).toLowerCase();
}

/// Chữ in trên trang giấy ("PDF", "DOCX"); đuôi dài quá 4 chữ hoặc không có
/// đuôi thì rỗng.
String fileTypeLabel(String name) {
  final extension = _extensionOf(name);
  return RegExp(r'^[a-z0-9]{1,4}$').hasMatch(extension)
      ? extension.toUpperCase()
      : '';
}

/// Màu trang giấy theo loại tệp, cùng bảng màu với bản web. Nền tối dùng màu
/// sáng hơn một bậc để trang giấy tách khỏi thẻ mà chữ trắng vẫn đủ rõ.
Color fileTypeColor(String name, {String mimeType = ''}) {
  final mime = mimeType.trim().toLowerCase();
  final (light, dark) = switch (_extensionOf(name)) {
    'pdf' => (0xFFDC2626, 0xFFDF2B29),
    'doc' ||
    'docx' ||
    'docm' ||
    'dot' ||
    'dotx' ||
    'odt' ||
    'rtf' => (0xFF1D4ED8, 0xFF336AF5),
    'xls' || 'xlsx' || 'xlsm' || 'ods' => (0xFF15803D, 0xFF1E8542),
    'csv' => (0xFF0F766E, 0xFF238179),
    'ppt' ||
    'pptx' ||
    'pps' ||
    'ppsx' ||
    'odp' ||
    'key' => (0xFFC2410C, 0xFFCB4A1A),
    'zip' ||
    'rar' ||
    '7z' ||
    'tar' ||
    'gz' ||
    'tgz' ||
    'bz2' => (0xFF92400E, 0xFFB35D31),
    'css' ||
    'go' ||
    'html' ||
    'js' ||
    'json' ||
    'php' ||
    'py' ||
    'sh' ||
    'sql' ||
    'ts' ||
    'tsx' ||
    'xml' ||
    'yaml' ||
    'yml' => (0xFF0E7490, 0xFF1F7E9A),
    'md' || 'markdown' => (0xFF334155, 0xFF66758C),
    _ when mime == 'application/pdf' => (0xFFDC2626, 0xFFDF2B29),
    _ when mime.startsWith('image/') => (0xFF047857, 0xFF1D8462),
    _ when mime.startsWith('video/') => (0xFFBE185D, 0xFFD4336E),
    _ when mime.startsWith('audio/') => (0xFF6D28D9, 0xFF874DFB),
    _ => (0xFF475569, 0xFF67768B),
  };
  return Color(WebTuiColors.brightness == Brightness.dark ? dark : light);
}

/// Trang giấy gấp góc in đuôi tệp, màu theo loại. Tệp không có đuôi ngắn thì
/// vẽ ba dòng kẻ. Dùng ở thẻ tệp trong tin và ô tệp chờ gửi.
class FileTypePage extends StatelessWidget {
  const FileTypePage({
    required this.name,
    this.mimeType = '',
    this.width = 42,
    super.key,
  });

  final String name;
  final String mimeType;
  final double width;

  @override
  Widget build(BuildContext context) {
    final label = fileTypeLabel(name);
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(width, width * 52 / 42),
        painter: _FileTypePagePainter(
          color: fileTypeColor(name, mimeType: mimeType),
          lines: label.isEmpty,
        ),
        child: SizedBox(
          width: width,
          height: width * 52 / 42,
          child: Align(
            alignment: const Alignment(0, 0.3),
            child: Text(
              label,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: Colors.white,
                fontSize: width * (label.length > 3 ? 0.27 : 0.33),
                fontWeight: FontWeight.w700,
                height: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FileTypePagePainter extends CustomPainter {
  const _FileTypePagePainter({required this.color, required this.lines});

  final Color color;
  final bool lines;

  @override
  void paint(Canvas canvas, Size size) {
    // Vẽ theo khung 42 × 52 rồi co giãn theo cỡ thật.
    canvas.scale(size.width / 42, size.height / 52);
    const corner = Radius.circular(6);
    final paper = Path()
      ..moveTo(6, 0)
      ..lineTo(28, 0)
      ..lineTo(42, 14)
      ..lineTo(42, 46)
      ..arcToPoint(const Offset(36, 52), radius: corner)
      ..lineTo(6, 52)
      ..arcToPoint(const Offset(0, 46), radius: corner)
      ..lineTo(0, 6)
      ..arcToPoint(const Offset(6, 0), radius: corner)
      ..close();
    canvas.drawPath(
      paper,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          // Sáng dần từ dưới dòng chữ trở xuống, chữ trắng không bị nhạt.
          stops: const [0.72, 1],
          colors: [color, Color.lerp(color, Colors.white, 0.16)!],
        ).createShader(const Rect.fromLTWH(0, 0, 42, 52)),
    );
    final fold = Path()
      ..moveTo(28, 0)
      ..lineTo(42, 14)
      ..lineTo(33, 14)
      ..arcToPoint(const Offset(28, 9), radius: const Radius.circular(5))
      ..close();
    canvas.drawPath(fold, Paint()..color = const Color(0x73FFFFFF));
    if (!lines) return;
    final stroke = Paint()
      ..color = const Color(0xD9FFFFFF)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5;
    canvas
      ..drawLine(const Offset(11, 25), const Offset(31, 25), stroke)
      ..drawLine(const Offset(11, 32), const Offset(31, 32), stroke)
      ..drawLine(const Offset(11, 39), const Offset(23, 39), stroke);
  }

  @override
  bool shouldRepaint(_FileTypePagePainter old) =>
      old.color != color || old.lines != lines;
}

/// Thẻ tệp trong tin nhắn, dáng theo Zalo: trang giấy in đuôi tệp, tên, dung
/// lượng, nút lưu vuông ở góc phải dưới. Bấm thẻ để mở, bấm nút để lưu về máy.
class MessageFileCard extends StatelessWidget {
  const MessageFileCard({
    required this.name,
    required this.byteSize,
    this.mimeType = '',
    this.status,
    this.progress,
    this.onOpen,
    this.onSave,
    super.key,
  });

  /// Bề ngang tối đa; chỗ hẹp hơn thì thẻ co theo.
  static const double maxWidth = 304;

  static const double _buttonArea = 44;
  static const double _buttonSize = 34;

  final String name;
  final int byteSize;
  final String mimeType;

  /// Việc đang chạy ("Đang tải về 40%"): đứng chỗ lời mời mở, nút lưu quay
  /// vòng và cả thẻ chưa bấm được.
  final String? status;

  /// Phần đã xong (0..1) của việc đang chạy; `null`: chưa biết.
  final double? progress;

  /// `null`: tệp chưa có trên máy chủ (tin đang gửi, gửi lỗi).
  final VoidCallback? onOpen;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final busy = status != null;
    final size = messageFileSizeText(byteSize);
    final action =
        status ?? (onOpen == null ? '' : tr('Nhấn để mở', 'Tap to open'));
    final metaStyle = WebTuiTypography.bodySmall.copyWith(
      color: WebTuiColors.textMuted,
      letterSpacing: 0,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: maxWidth),
      child: Material(
        color: WebTuiColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(WebTuiRadii.md),
          side: BorderSide(color: WebTuiColors.border),
        ),
        child: Stack(
          children: [
            Semantics(
              button: onOpen != null,
              enabled: onOpen != null && !busy,
              label: [
                tr('Tệp $name', 'File $name'),
                size,
                action,
              ].where((part) => part.isNotEmpty).join(', '),
              excludeSemantics: true,
              onTap: busy ? null : onOpen,
              child: InkWell(
                onTap: busy ? null : onOpen,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    WebTuiSpacing.md,
                    10,
                    WebTuiSpacing.md + _buttonSize + 10,
                    10,
                  ),
                  child: Row(
                    children: [
                      FileTypePage(name: name, mimeType: mimeType),
                      const SizedBox(width: WebTuiSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: WebTuiTypography.bodyMedium.copyWith(
                                color: WebTuiColors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                                letterSpacing: 0,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Wrap(
                              spacing: WebTuiSpacing.sm,
                              children: [
                                if (size.isNotEmpty)
                                  Text(size, style: metaStyle),
                                if (action.isNotEmpty)
                                  Text(
                                    action,
                                    style: metaStyle.copyWith(
                                      color: WebTuiColors.primary,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (busy || onSave != null)
              Positioned(
                right: WebTuiSpacing.md - (_buttonArea - _buttonSize) / 2,
                bottom: 10 - (_buttonArea - _buttonSize) / 2,
                child: _SaveButton(
                  name: name,
                  busy: busy,
                  progress: progress,
                  onPressed: onSave,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Ô vuông viền mảnh 34px, vùng bấm 44px.
class _SaveButton extends StatelessWidget {
  const _SaveButton({
    required this.name,
    required this.busy,
    required this.progress,
    required this.onPressed,
  });

  final String name;
  final bool busy;
  final double? progress;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final onTap = busy ? null : onPressed;
    // Không dùng Tooltip: nhấn giữ trên nút vẫn phải mở bảng thao tác của tin.
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: tr('Lưu $name về máy', 'Save $name to this device'),
      excludeSemantics: true,
      onTap: onTap,
      child: InkResponse(
        onTap: onTap,
        radius: MessageFileCard._buttonArea / 2,
        child: SizedBox.square(
          dimension: MessageFileCard._buttonArea,
          child: Center(
            child: Container(
              width: MessageFileCard._buttonSize,
              height: MessageFileCard._buttonSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(WebTuiRadii.xs),
                border: Border.all(color: WebTuiColors.border, width: 1.2),
              ),
              child: busy
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: WebTuiColors.primary,
                        value: (progress ?? 0) > 0 ? progress : null,
                      ),
                    )
                  : Icon(
                      WebTuiIcons.download,
                      size: 19,
                      color: WebTuiColors.textPrimary,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
