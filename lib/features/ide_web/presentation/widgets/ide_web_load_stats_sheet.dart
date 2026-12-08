import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../application/ide_web_entry_log.dart';
import '../../application/ide_web_load_stats.dart';

/// Mở bảng "Số liệu lần tải IDE" trên navigator gốc (nằm trên mọi màn). Bảng
/// theo dõi provider nên khi trang IDE hiện ra phía sau, số liệu tự cập nhật.
Future<void> showIdeWebLoadStatsSheet(BuildContext context) {
  final c = WebTuiColors.of(context);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: c.surface,
    builder: (_) => const IdeWebLoadStatsSheet(),
  );
}

/// Nội dung bảng số liệu lần tải IDE (chỉ xem trên máy).
class IdeWebLoadStatsSheet extends ConsumerWidget {
  const IdeWebLoadStatsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = WebTuiColors.of(context);
    final state = ref.watch(ideWebLoadStatsProvider);
    final entries = ref.watch(ideWebEntryLogProvider);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                tr('Số liệu lần tải IDE', 'IDE load stats'),
                style: WebTuiTypography.titleMedium.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 12),
            ..._body(context, c, state),
            const SizedBox(height: 20),
            Semantics(
              header: true,
              child: Text(
                tr('Các lần vào gần đây', 'Recent entries'),
                style: WebTuiTypography.titleMedium.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 4),
            if (entries.isEmpty)
              _Note(
                key: const Key('ide_web_entries_none'),
                text: tr('Chưa có lần vào nào', 'No entries yet'),
                colors: c,
              )
            else
              for (final e in entries) _EntryRow(record: e),
            const SizedBox(height: 12),
            Text(
              tr(
                'Chỉ lưu trên máy này tới khi tắt app hoặc đăng xuất.',
                'Kept on this device only until the app is closed or you sign out.',
              ),
              style: WebTuiTypography.bodySmall.copyWith(color: c.textMuted),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const Key('ide_web_stats_close'),
                onPressed: () => Navigator.of(context).maybePop(),
                style: TextButton.styleFrom(
                  foregroundColor: c.textPrimary,
                  backgroundColor: c.chipBackground,
                  minimumSize: const Size(96, 48),
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  tr('Đóng', 'Close'),
                  style: WebTuiTypography.bodyMedium.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(
    BuildContext context,
    WebTuiPalette c,
    IdeWebLoadStatsState state,
  ) {
    switch (state) {
      case IdeWebLoadNone():
        return [
          _Note(
            key: const Key('ide_web_stats_none'),
            text: tr(
              'Chưa có số liệu, hãy mở IDE một lần',
              'No data yet, open the IDE once',
            ),
            colors: c,
          ),
        ];
      case IdeWebLoadMeasuring():
        return [
          _Note(
            key: const Key('ide_web_stats_measuring'),
            text: tr(
              'Đang tải… số liệu hiện khi xong',
              'Loading… figures appear when done',
            ),
            colors: c,
            spinner: true,
          ),
        ];
      case IdeWebLoadReady(:final stats):
        final r = stats.reading;
        return [
          _StatRow(
            label: tr('Tệp tải qua mạng', 'Files from network'),
            value: '${r.network}',
          ),
          _StatRow(
            label: tr('Tệp lấy từ bộ nhớ đệm', 'Files from cache'),
            value: '${r.cached}',
          ),
          _StatRow(
            label: tr('Dung lượng tải qua mạng', 'Downloaded size'),
            value: formatIdeWebBytes(r.transferBytes),
          ),
          _StatRow(
            label: tr('Cỡ thật của các tệp', 'Actual size of files'),
            value: formatIdeWebBytes(r.decodedBytes),
          ),
          _StatRow(
            label: tr('Thời gian tải trang', 'Page load time'),
            value: formatIdeWebSeconds(r.pageMs),
          ),
          _StatRow(
            label: tr(
              'Từ lúc mở trang tới lúc hiện IDE',
              'From page open to IDE shown',
            ),
            value: formatIdeWebSeconds(stats.totalMs),
          ),
        ];
      case IdeWebLoadUnavailable(:final files, :final pageMs, :final totalMs):
        return [
          _Note(
            key: const Key('ide_web_stats_unavailable'),
            text: tr(
              'Lần này không đo được dung lượng',
              'Size could not be measured this time',
            ),
            colors: c,
          ),
          if (files != null)
            _StatRow(label: tr('Số tệp', 'Files'), value: '$files'),
          if (pageMs != null)
            _StatRow(
              label: tr('Thời gian tải trang', 'Page load time'),
              value: formatIdeWebSeconds(pageMs),
            ),
          if (totalMs != null)
            _StatRow(
              label: tr(
                'Từ lúc mở trang tới lúc hiện IDE',
                'From page open to IDE shown',
              ),
              value: formatIdeWebSeconds(totalMs),
            ),
        ];
    }
  }
}

/// Dung lượng dạng KB / MB, một chữ số thập phân (dấu phẩy khi tiếng Việt).
String formatIdeWebBytes(int bytes) {
  final mb = bytes >= 1024 * 1024;
  final value = (mb ? bytes / (1024 * 1024) : bytes / 1024).toStringAsFixed(1);
  return '${_decimal(value)} ${mb ? 'MB' : 'KB'}';
}

/// Giây, một chữ số thập phân.
String formatIdeWebSeconds(int ms) {
  final value = (ms / 1000).toStringAsFixed(1);
  return tr('${_decimal(value)} giây', '$value s');
}

String _decimal(String value) =>
    AppStrings.current.isEnglish ? value : value.replaceAll('.', ',');

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    return Semantics(
      container: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.hairline)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              flex: 3,
              child: Text(
                label,
                style: WebTuiTypography.bodyMedium.copyWith(
                  fontSize: 15,
                  color: c.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              flex: 2,
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: WebTuiTypography.bodyMedium.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({
    required this.text,
    required this.colors,
    this.spinner = false,
    super.key,
  });

  final String text;
  final WebTuiPalette colors;
  final bool spinner;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (spinner) ...[
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.primary,
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              text,
              style: WebTuiTypography.bodyMedium.copyWith(
                fontSize: 15,
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _kindLabel(IdeWebEntryKind kind) => switch (kind) {
  IdeWebEntryKind.reused => tr('Dùng lại trang đang giữ', 'Reused kept page'),
  IdeWebEntryKind.fresh => tr('Mở trang mới', 'Opened new page'),
  IdeWebEntryKind.prewarmed => tr('Trang tải sẵn', 'Preloaded page'),
};

/// Vì sao trang trước bị đóng (lời thường cho người dùng chụp gửi).
String ideWebCloseLabel(IdeWebCloseReason reason) => switch (reason) {
  IdeWebCloseReason.firstInApp => tr(
    'lần đầu từ khi mở app',
    'first since app start',
  ),
  IdeWebCloseReason.unknown => tr('không rõ', 'unknown'),
  IdeWebCloseReason.pageGone => tr(
    'máy đã tắt trang IDE',
    'the system closed the IDE page',
  ),
  IdeWebCloseReason.gateExpired => tr(
    'phiên vào IDE đã hết',
    'IDE access session expired',
  ),
  IdeWebCloseReason.accessLost => tr(
    'IDE bị tắt hoặc mất quyền',
    'IDE disabled or access lost',
  ),
  IdeWebCloseReason.signedOut => tr('phiên chat đã hết', 'chat session ended'),
  IdeWebCloseReason.cleanup => tr(
    'đăng xuất / đổi tài khoản',
    'signed out / switched account',
  ),
  IdeWebCloseReason.userClosed => tr(
    'đã thoát khi trang chưa xong',
    'left before the page was ready',
  ),
  IdeWebCloseReason.failed => tr('lỗi khi mở', 'failed to open'),
  IdeWebCloseReason.disposed => tr('màn IDE đã đóng', 'IDE screen was closed'),
  IdeWebCloseReason.prewarmIdle => tr(
    'trang tải sẵn không dùng tới',
    'preloaded page went unused',
  ),
  IdeWebCloseReason.entryCancelled => tr(
    'đã huỷ xác nhận khi vào',
    'entry confirmation cancelled',
  ),
  IdeWebCloseReason.reopened => tr('mở lại trang', 'page reopened'),
};

String _clock(DateTime at) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
}

/// Dưới 1 giây ghi mili giây (API thường chỉ vài chục ms, "0,0 giây" dễ hiểu
/// nhầm là không đo được).
String _sec(int? ms) => switch (ms) {
  null => '–',
  < 1000 => '$ms ms',
  _ => formatIdeWebSeconds(ms),
};

/// Một lần vào IDE: loại trang, giờ, thời gian chờ thật; dòng dưới là các mốc.
class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.record});

  final IdeWebEntryRecord record;

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final r = record;
    final title = '${_kindLabel(r.kind)} · ${_clock(r.at)}';
    final wait = tr('Chờ ${_sec(r.waitMs)}', 'Waited ${_sec(r.waitMs)}');
    final lines = [
      if (r.kind != IdeWebEntryKind.reused)
        tr(
          'Trước đó: ${ideWebCloseLabel(r.previousClose)}',
          'Before: ${ideWebCloseLabel(r.previousClose)}',
        ),
      if (r.kind != IdeWebEntryKind.reused)
        tr(
          'API ${_sec(r.launchMs)} · trang ${_sec(r.viewMs)} · '
              'hiện ${_sec(r.shownMs)}',
          'API ${_sec(r.launchMs)} · page ${_sec(r.viewMs)} · '
              'shown ${_sec(r.shownMs)}',
        ),
      if (r.network != null && r.cached != null)
        tr(
          '${r.network} tệp qua mạng · ${r.cached} tệp từ bộ nhớ đệm',
          '${r.network} files from network · ${r.cached} from cache',
        ),
    ];
    return Semantics(
      container: true,
      label: [title, wait, ...lines].join('. '),
      excludeSemantics: true,
      child: Container(
        key: Key('ide_web_entry_${r.id}'),
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.hairline)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: WebTuiTypography.bodyMedium.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  wait,
                  textAlign: TextAlign.end,
                  style: WebTuiTypography.bodyMedium.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  line,
                  style: WebTuiTypography.bodySmall.copyWith(
                    fontSize: 13,
                    color: c.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
