import 'package:flutter/material.dart';

import '../../../../core/platform/biometric_auth_service.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_spacing.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../controllers/ide_web_controller.dart';
import 'ide_web_buttons.dart';
import 'ide_web_code_window.dart';

/// Màn trạng thái của VPSTTT IDE (mọi trạng thái trừ lúc đã mở trang).
class IdeWebStateView extends StatelessWidget {
  const IdeWebStateView({
    required this.state,
    required this.onRetry,
    required this.onClose,
    super.key,
  });

  final IdeWebState state;
  final VoidCallback onRetry;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final cancel = IdeWebAction(
      key: const Key('ide_web_cancel'),
      label: tr('Huỷ', 'Cancel'),
      onPressed: onClose,
    );
    final close = IdeWebAction(
      key: const Key('ide_web_close_action'),
      label: tr('Đóng', 'Close'),
      onPressed: onClose,
    );
    IdeWebAction retry(String label) => IdeWebAction(
      key: const Key('ide_web_retry'),
      label: label,
      onPressed: onRetry,
    );
    return switch (state) {
      IdeWebLoading() || IdeWebReady() || IdeWebClosed() => _Frame(
        key: const Key('ide_web_loading'),
        mood: IdeWebWindowMood.opening,
        title: tr('Đang mở VPSTTT IDE…', 'Opening VPSTTT IDE…'),
        message: tr(
          'Đang nối tới không gian làm việc của bạn.',
          'Connecting to your workspace.',
        ),
        secondary: cancel,
      ),
      IdeWebWaitingBrowser() => _Frame(
        key: const Key('ide_web_waiting'),
        mood: IdeWebWindowMood.browser,
        title: tr('Đăng nhập trong trình duyệt', 'Sign in in your browser'),
        body: _Steps([
          tr(
            'Đăng nhập ở trang vừa mở trong trình duyệt',
            'Sign in on the page that just opened',
          ),
          tr(
            'Làm theo bước xác nhận trên trang đó',
            'Follow the confirmation steps there',
          ),
          tr(
            'Xong thì ứng dụng tự mở VPSTTT IDE',
            'The app opens VPSTTT IDE by itself',
          ),
        ]),
        primary: retry(tr('Mở lại trang đăng nhập', 'Reopen the sign-in page')),
        secondary: cancel,
      ),
      IdeWebUnavailable(rateLimited: true) => _Frame(
        key: const Key('ide_web_unavailable'),
        badge: Icons.hourglass_top_rounded,
        badgeColor: IdeWebInk.alertAmber,
        title: tr('Mở quá nhiều lần', 'Too many attempts'),
        message: tr(
          'Chờ ít phút rồi thử lại. Trò chuyện không bị ảnh hưởng.',
          'Wait a few minutes and try again. Chat is not affected.',
        ),
        primary: retry(tr('Thử lại', 'Retry')),
        secondary: close,
      ),
      IdeWebUnavailable() => _Frame(
        key: const Key('ide_web_unavailable'),
        badge: Icons.cloud_off_rounded,
        badgeColor: IdeWebInk.alertRed,
        title: tr(
          'Chưa kết nối được VPSTTT IDE',
          'Could not connect to VPSTTT IDE',
        ),
        message: tr(
          'Kiểm tra mạng rồi thử lại.',
          'Check your connection and try again.',
        ),
        body: _StatusRows([
          (
            icon: Icons.chat_bubble_rounded,
            label: tr('Trò chuyện', 'Chat'),
            value: tr('Không bị ảnh hưởng', 'Not affected'),
            color: c.accentGreen,
          ),
          (
            icon: Icons.dns_rounded,
            label: tr('Máy chủ IDE', 'IDE server'),
            value: tr('Chưa phản hồi', 'No response'),
            color: c.danger,
          ),
        ]),
        primary: retry(tr('Thử lại', 'Retry')),
        secondary: close,
      ),
      IdeWebDisabled() => _Frame(
        key: const Key('ide_web_disabled'),
        badge: Icons.power_settings_new_rounded,
        badgeColor: IdeWebInk.slate,
        title: tr('VPSTTT IDE đang tắt', 'VPSTTT IDE is turned off'),
        message: tr(
          'Quản trị đang tạm tắt. Vui lòng quay lại sau.',
          'Your administrator has turned it off. Come back later.',
        ),
        secondary: close,
      ),
      IdeWebNotAllowed() => _Frame(
        key: const Key('ide_web_not_allowed'),
        badge: Icons.lock_rounded,
        badgeColor: IdeWebInk.slate,
        title: tr('Chưa được cấp quyền', 'No access yet'),
        message: tr(
          'Tài khoản của bạn chưa được dùng VPSTTT IDE. Liên hệ quản trị để được cấp quyền.',
          'Your account cannot use VPSTTT IDE yet. Ask your administrator for access.',
        ),
        secondary: close,
      ),
      IdeWebExpired() => _Frame(
        key: const Key('ide_web_expired'),
        badge: Icons.history_rounded,
        badgeColor: c.primaryFill,
        title: tr('Phiên đã hết hạn', 'Session expired'),
        message: tr(
          'Mở lại để tiếp tục làm việc trong VPSTTT IDE.',
          'Reopen to keep working in VPSTTT IDE.',
        ),
        primary: retry(tr('Mở lại', 'Reopen')),
        secondary: close,
      ),
      IdeWebViewTooOld() => _Frame(
        key: const Key('ide_web_too_old'),
        badge: Icons.system_update_rounded,
        badgeColor: IdeWebInk.alertAmber,
        title: tr(
          'Cần cập nhật Android System WebView',
          'Update Android System WebView',
        ),
        message: tr(
          'Cập nhật trong kho ứng dụng rồi mở lại VPSTTT IDE.',
          'Update it in the app store, then open VPSTTT IDE again.',
        ),
        secondary: close,
      ),
    };
  }
}

/// Che VPSTTT IDE tới khi chủ máy xác nhận (vân tay / khuôn mặt / mã mở máy):
/// ai cầm được máy đã mở khoá cũng không vào thẳng được terminal.
///
/// Gọn như lớp khoá của app ngân hàng / khoá app của iOS: nền trơn, ổ khoá nhỏ
/// và tên ứng dụng; hộp hỏi của hệ thống hiện đè lên. Lúc đang hỏi chỉ còn
/// "Quay lại" (lối thoát nếu hộp của hệ thống không trả lời); huỷ rồi mới hiện
/// thêm "Mở khoá".
class IdeWebConfirmView extends StatelessWidget {
  const IdeWebConfirmView({
    required this.busy,
    required this.failure,
    required this.onConfirm,
    required this.onClose,
    super.key,
  });

  /// Hộp hỏi của hệ thống đang mở.
  final bool busy;

  /// Lần hỏi trước không xong (`null`: chưa hỏi / người dùng tự huỷ).
  final DeviceConfirmResult? failure;
  final VoidCallback onConfirm;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final noLock = failure == DeviceConfirmResult.noLock;
    final message = switch (failure) {
      DeviceConfirmResult.noLock => tr(
        'VPSTTT IDE cần vân tay, khuôn mặt hoặc mã mở máy. Đặt khoá màn hình trong Cài đặt của máy rồi thử lại.',
        'VPSTTT IDE needs a fingerprint, face or device passcode. Set a screen lock in your phone settings, then try again.',
      ),
      DeviceConfirmResult.unavailable => tr(
        'Chưa hỏi được vân tay hoặc mã mở máy.',
        'Could not ask for your fingerprint or passcode.',
      ),
      _ => null,
    };
    return ColoredBox(
      key: const Key('ide_web_confirm'),
      color: c.background,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: (noLock ? IdeWebInk.alertAmber : c.primaryFill)
                        .withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    noLock ? Icons.phonelink_lock_rounded : Icons.lock_rounded,
                    size: 30,
                    color: noLock ? IdeWebInk.alertAmber : c.primaryFill,
                  ),
                ),
                const SizedBox(height: 16),
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Column(
                    children: [
                      Text(
                        noLock
                            ? tr(
                                'Máy chưa đặt khoá màn hình',
                                'This phone has no screen lock',
                              )
                            : 'VPSTTT IDE',
                        textAlign: TextAlign.center,
                        style: WebTuiTypography.titleLarge.copyWith(
                          fontSize: 20,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                      if (message != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          message,
                          textAlign: TextAlign.center,
                          style: WebTuiTypography.bodyMedium.copyWith(
                            fontSize: 15,
                            height: 1.45,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                // Hộp hỏi của hệ thống đang mở: không nút Mở khoá (tránh bấm
                // trùng), giữ chỗ để "Quay lại" không nhảy.
                Visibility.maintain(
                  visible: !busy,
                  child: SizedBox(
                    width: double.infinity,
                    child: IdeWebButton.primary(
                      IdeWebAction(
                        key: const Key('ide_web_confirm_button'),
                        label: failure == null
                            ? tr('Mở khoá', 'Unlock')
                            : tr('Thử lại', 'Try again'),
                        onPressed: onConfirm,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: WebTuiSpacing.xs),
                SizedBox(
                  width: double.infinity,
                  child: IdeWebButton.secondary(
                    IdeWebAction(
                      key: const Key('ide_web_confirm_close'),
                      label: tr('Quay lại', 'Back'),
                      onPressed: onClose,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Khung chung: hình ở trên, chữ căn trái (dài thì cuộn), nút luôn ghim đáy. Màn
/// thấp hoặc chữ to thì hình thu nhỏ.
class _Frame extends StatelessWidget {
  const _Frame({
    required this.title,
    this.mood = IdeWebWindowMood.resting,
    this.badge,
    this.badgeColor,
    this.message,
    this.body,
    this.primary,
    this.secondary,
    super.key,
  });

  final IdeWebWindowMood mood;
  final IconData? badge;
  final Color? badgeColor;
  final String title;
  final String? message;
  final Widget? body;
  final IdeWebAction? primary;
  final IdeWebAction? secondary;

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    final message = this.message;
    final body = this.body;
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxHeight < 600 || ideWebLargeText(context);
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      24,
                      // Hình ở một chỗ cố định: đổi trạng thái không bị nhảy.
                      compact ? 12 : (box.maxHeight * 0.07).clamp(20, 64),
                      24,
                      20,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        IdeWebCodeWindow(
                          mood: mood,
                          height: compact ? 120 : 200,
                          badge: badge,
                          badgeColor: badgeColor,
                        ),
                        SizedBox(height: compact ? 20 : 28),
                        Semantics(
                          container: true,
                          liveRegion: true,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                title,
                                style: WebTuiTypography.titleLarge.copyWith(
                                  fontSize: 24,
                                  height: 1.25,
                                  fontWeight: FontWeight.w800,
                                  color: c.textPrimary,
                                ),
                              ),
                              if (message != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  message,
                                  style: WebTuiTypography.bodyMedium.copyWith(
                                    fontSize: 15.5,
                                    height: 1.5,
                                    color: c.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (body != null) ...[const SizedBox(height: 20), body],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (primary case final action?) ...[
                        IdeWebButton.primary(action),
                        const SizedBox(height: WebTuiSpacing.xs),
                      ],
                      if (secondary case final action?)
                        IdeWebButton.secondary(action),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Các bước theo thứ tự (số có nghĩa: phải làm lần lượt).
class _Steps extends StatelessWidget {
  const _Steps(this.steps);

  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == steps.length - 1 ? 0 : 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.primarySoft,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    textScaler: TextScaler.noScaling,
                    style: WebTuiTypography.labelSmall.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: IdeWebInk.stepNumber(context),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      steps[i],
                      style: WebTuiTypography.bodyMedium.copyWith(
                        fontSize: 15.5,
                        height: 1.4,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

typedef _StatusRow = ({IconData icon, String label, String value, Color color});

/// Phần nào còn chạy, phần nào hỏng.
class _StatusRows extends StatelessWidget {
  const _StatusRows(this.rows);

  final List<_StatusRow> rows;

  @override
  Widget build(BuildContext context) {
    final c = WebTuiColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 48, color: c.hairline),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Icon(rows[i].icon, size: 20, color: c.textSecondary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 2,
                      children: [
                        Text(
                          rows[i].label,
                          style: WebTuiTypography.bodyMedium.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: rows[i].color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                rows[i].value,
                                style: WebTuiTypography.bodySmall.copyWith(
                                  fontSize: 14,
                                  color: c.textSecondary,
                                ),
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
          ],
        ],
      ),
    );
  }
}
