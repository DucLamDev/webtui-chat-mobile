import 'dart:async';

import 'package:flutter/material.dart';

import '../design_system/theme/webtui_theme.dart';
import '../design_system/tokens/webtui_colors.dart';
import '../design_system/tokens/webtui_spacing.dart';
import '../design_system/tokens/webtui_typography.dart';
import '../l10n/app_strings.dart';

/// Màn thay thế khi bước khởi động không đọc được phiên đã lưu (lỗi keychain
/// lúc máy đang mở khoá, lỗi nền tảng). Trước đây lỗi này làm app đứng mãi ở
/// màn khởi động trắng. [onRetry] chạy lại toàn bộ bước khởi động; thành công
/// thì app thật thay chỗ màn này, vẫn lỗi thì màn này hiện lại.
///
/// Tự thử lại mỗi lần app quay lại màn hình: lỗi xảy ra lúc máy vừa khoá (app
/// được push VoIP mở ở nền) thì người dùng mở khoá, mở app là chạy lại, không
/// phải bấm gì.
class StartupFailureApp extends StatefulWidget {
  const StartupFailureApp({required this.onRetry, super.key});

  final Future<void> Function() onRetry;

  @override
  State<StartupFailureApp> createState() => _StartupFailureAppState();
}

class _StartupFailureAppState extends State<StartupFailureApp> {
  late final AppLifecycleListener _lifecycle;
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_retry()));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      await widget.onRetry();
    } on Object {
      // onRetry tự hiện lại màn này khi vẫn lỗi; ở đây chỉ mở lại nút.
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: WebTuiTheme.light(),
      darkTheme: WebTuiTheme.dark(),
      home: _StartupFailureScreen(
        retrying: _retrying,
        onRetry: () => unawaited(_retry()),
      ),
    );
  }
}

class _StartupFailureScreen extends StatelessWidget {
  const _StartupFailureScreen({required this.retrying, required this.onRetry});

  final bool retrying;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? WebTuiPalette.dark
        : WebTuiPalette.light;
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(WebTuiSpacing.xxl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 48,
                    color: palette.danger,
                  ),
                  const SizedBox(height: WebTuiSpacing.lg),
                  Text(
                    tr('Chưa mở được ứng dụng', 'Could not open the app'),
                    textAlign: TextAlign.center,
                    style: WebTuiTypography.titleLarge.copyWith(
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: WebTuiSpacing.sm),
                  Text(
                    tr(
                      'Chưa đọc được dữ liệu đăng nhập lưu trên máy. Bấm Thử '
                          'lại; nếu vẫn lỗi, tắt hẳn ứng dụng rồi mở lại.',
                      'Could not read the sign-in data saved on this device. '
                          'Tap Retry; if it keeps failing, close the app '
                          'completely and open it again.',
                    ),
                    textAlign: TextAlign.center,
                    style: WebTuiTypography.bodyMedium.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                  const SizedBox(height: WebTuiSpacing.xxl),
                  FilledButton.icon(
                    key: const Key('startup_failure_retry_button'),
                    onPressed: retrying ? null : onRetry,
                    icon: retrying
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded),
                    label: Text(tr('Thử lại', 'Retry')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
