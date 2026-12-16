import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../design_system/components/webtui_avatar.dart';
import '../../../../design_system/components/webtui_badges.dart';
import '../../../../design_system/tokens/webtui_colors.dart';
import '../../../../design_system/tokens/webtui_typography.dart';
import '../../../../l10n/app_strings.dart';
import '../../domain/entities/announcement.dart';

/// Giờ địa phương dạng `dd/MM/yyyy HH:mm`.
String formatAnnouncementTime(DateTime? value) {
  if (value == null) return '';
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}/${local.year} '
      '${two(local.hour)}:${two(local.minute)}';
}

String announcementBadgeLabel(AnnouncementBadge badge) => switch (badge) {
  AnnouncementBadge.needsAck => tr('Cần xác nhận', 'Needs confirmation'),
  AnnouncementBadge.unread => tr('Chưa đọc', 'Unread'),
  AnnouncementBadge.withdrawn => tr('Đã thu hồi', 'Withdrawn'),
  AnnouncementBadge.requiresAck => tr(
    'Yêu cầu xác nhận',
    'Confirmation required',
  ),
};

const _amberTextLight = Color(0xFF8F5400);

// Chữ nhãn nhỏ trên nền nhạt cùng màu phải đạt 4,5:1. Nền sáng: màu nhấn
// thường chỉ 2–4:1 nên dùng bản đậm hơn; nền tối giữ màu nhấn.
Color _badgeColor(AnnouncementBadge badge) {
  final dark = WebTuiColors.brightness == Brightness.dark;
  return switch (badge) {
    AnnouncementBadge.needsAck =>
      dark ? WebTuiColors.accentAmber : _amberTextLight,
    AnnouncementBadge.unread || AnnouncementBadge.requiresAck =>
      dark ? WebTuiColors.primary : WebTuiColors.primaryPressed,
    AnnouncementBadge.withdrawn =>
      dark ? WebTuiColors.textMuted : WebTuiColors.textSecondary,
  };
}

/// Các nhãn trạng thái của một bài (xuống dòng khi hẹp).
class AnnouncementBadges extends StatelessWidget {
  const AnnouncementBadges({required this.badges, super.key});

  final List<AnnouncementBadge> badges;

  @override
  Widget build(BuildContext context) {
    if (badges.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final badge in badges)
          WebTuiStatusPill(
            key: Key('announcement_badge_${badge.name}'),
            label: announcementBadgeLabel(badge),
            color: _badgeColor(badge),
          ),
      ],
    );
  }
}

/// Một dòng trong danh sách. Vùng bấm cao ≥ 64.
class AnnouncementTile extends StatelessWidget {
  const AnnouncementTile({
    required this.announcement,
    required this.onTap,
    super.key,
  });

  final Announcement announcement;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final item = announcement;
    final pending = item.isPending;
    final meta = [
      if (item.author.displayName.trim().isNotEmpty) item.author.displayName,
      if (item.createdAt != null) formatAnnouncementTime(item.createdAt),
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: WebTuiTypography.bodyMedium.copyWith(
                  fontSize: 16,
                  fontWeight: pending ? FontWeight.w700 : FontWeight.w500,
                  color: item.isWithdrawn
                      ? WebTuiColors.textMuted
                      : WebTuiColors.textPrimary,
                ),
              ),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  meta,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: WebTuiTypography.bodySmall.copyWith(
                    color: WebTuiColors.textMuted,
                  ),
                ),
              ],
              if (item.badges.isNotEmpty) ...[
                const SizedBox(height: 6),
                AnnouncementBadges(badges: item.badges),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Tách [body] thành đoạn chữ và liên kết http(s). Dấu câu cuối câu không tính
/// vào liên kết. Chỉ nhận http / https: không bao giờ mở scheme khác.
List<({String text, bool link})> splitAnnouncementLinks(String body) {
  final pattern = RegExp(r'''https?://[^\s<>"']+''', caseSensitive: false);
  final parts = <({String text, bool link})>[];
  var cursor = 0;
  for (final match in pattern.allMatches(body)) {
    var url = match.group(0)!;
    // Bỏ dấu câu dính cuối liên kết ("xem https://a.vn/x.").
    var end = match.end;
    while (url.isNotEmpty && '.,;:!?)]}'.contains(url[url.length - 1])) {
      url = url.substring(0, url.length - 1);
      end--;
    }
    if (url.length <= 'https://'.length - 1 || Uri.tryParse(url)?.host == '') {
      continue;
    }
    if (match.start > cursor) {
      parts.add((text: body.substring(cursor, match.start), link: false));
    }
    parts.add((text: url, link: true));
    cursor = end;
  }
  if (cursor < body.length) {
    parts.add((text: body.substring(cursor), link: false));
  }
  return parts;
}

/// Nội dung chữ thường: giữ xuống dòng, liên kết http(s) bấm được. Không vẽ
/// HTML / markdown.
class LinkifiedText extends StatefulWidget {
  const LinkifiedText({
    required this.text,
    required this.onOpenLink,
    super.key,
  });

  final String text;
  final void Function(String url) onOpenLink;

  @override
  State<LinkifiedText> createState() => _LinkifiedTextState();
}

class _LinkifiedTextState extends State<LinkifiedText> {
  final _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
    final base = WebTuiTypography.bodyMedium.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w400,
      height: 1.5,
      color: WebTuiColors.textPrimary,
    );
    return Text.rich(
      key: const Key('announcement_body'),
      TextSpan(
        style: base,
        children: [
          for (final part in splitAnnouncementLinks(widget.text))
            if (part.link)
              TextSpan(
                text: part.text,
                style: base.copyWith(
                  color: WebTuiColors.primary,
                  decoration: TextDecoration.underline,
                ),
                recognizer: () {
                  final recognizer = TapGestureRecognizer()
                    ..onTap = () => widget.onOpenLink(part.text);
                  _recognizers.add(recognizer);
                  return recognizer;
                }(),
              )
            else
              TextSpan(text: part.text),
        ],
      ),
    );
  }
}

/// Khối tiến độ cho người có quyền: thanh % và "x / y đã xác nhận / đã đọc".
class AnnouncementProgress extends StatelessWidget {
  const AnnouncementProgress({required this.announcement, super.key});

  final Announcement announcement;

  @override
  Widget build(BuildContext context) {
    final item = announcement;
    final total = item.recipientCount ?? 0;
    final done = item.requireAck
        ? (item.acknowledgedCount ?? 0)
        : (item.readCount ?? 0);
    final ratio = total <= 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    // Làm tròn xuống: còn một người chưa xong thì chưa được ghi 100%.
    final percent = (ratio * 100).floor();
    final label = item.requireAck
        ? tr('$done / $total đã xác nhận', '$done / $total confirmed')
        : tr('$done / $total đã đọc', '$done / $total read');
    return Semantics(
      container: true,
      label: '$label, $percent%',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  key: const Key('announcement_progress_label'),
                  style: WebTuiTypography.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                    color: WebTuiColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$percent%',
                style: WebTuiTypography.bodyMedium.copyWith(
                  color: WebTuiColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              key: const Key('announcement_progress_bar'),
              value: ratio,
              minHeight: 8,
              backgroundColor: WebTuiColors.backgroundMuted,
              color: WebTuiColors.accentGreen,
            ),
          ),
          if (item.requireAck) ...[
            const SizedBox(height: 6),
            Text(
              tr(
                '${item.readCount ?? 0} / $total đã đọc',
                '${item.readCount ?? 0} / $total read',
              ),
              style: WebTuiTypography.bodySmall.copyWith(
                color: WebTuiColors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Một người nhận trong danh sách tiến độ.
class AnnouncementRecipientTile extends StatelessWidget {
  const AnnouncementRecipientTile({
    required this.recipient,
    required this.requireAck,
    super.key,
  });

  final AnnouncementRecipient recipient;
  final bool requireAck;

  @override
  Widget build(BuildContext context) {
    final r = recipient;
    final String status;
    if (requireAck && r.acknowledgedAt != null) {
      status = tr(
        'Đã xác nhận ${formatAnnouncementTime(r.acknowledgedAt)}',
        'Confirmed ${formatAnnouncementTime(r.acknowledgedAt)}',
      );
    } else if (r.readAt != null) {
      status = tr(
        'Đã đọc ${formatAnnouncementTime(r.readAt)}',
        'Read ${formatAnnouncementTime(r.readAt)}',
      );
    } else {
      status = tr('Chưa đọc', 'Unread');
    }
    final name = r.displayName.trim().isEmpty
        ? tr('Người dùng', 'User')
        : r.displayName;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          WebTuiAvatar(label: name, imageUrl: r.avatarUrl, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WebTuiTypography.bodyMedium.copyWith(
                    color: WebTuiColors.textPrimary,
                  ),
                ),
                Text(
                  status,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: WebTuiTypography.bodySmall.copyWith(
                    color: WebTuiColors.textMuted,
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

/// Mở liên kết http(s) bằng trình duyệt ngoài; báo khi không mở được.
Future<void> openAnnouncementLink(
  BuildContext context,
  WidgetRef ref,
  String url,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final opened = await ref.read(externalUrlLauncherProvider).open(url);
  if (!opened) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          tr('Không mở được liên kết này.', 'Couldn\'t open this link.'),
        ),
      ),
    );
  }
}
