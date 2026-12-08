import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/icons/webtui_icons.dart';
import '../../../../l10n/app_strings.dart';
import '../../../embedded_web/application/embedded_web_access.dart';
import '../../../ide_web/application/ide_web_access.dart';
import '../../../ide_web/presentation/controllers/ide_web_controller.dart';
import '../../../my_notes/presentation/controllers/my_notes_access_provider.dart';

/// Mô tả một tiện ích hiện trong tab Công việc. Thêm tiện ích mới = thêm một
/// mục vào [workspaceModulesProvider]; mục `enabled == false` không hiện.
final class WorkspaceModule {
  const WorkspaceModule({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.routeFor,
    required this.enabled,
    this.beforeOpen,
  });

  final String id;
  final String title;
  final String description;
  final IconData icon;

  /// Đường dẫn route mở tiện ích cho một workspace.
  final String Function(String workspaceId) routeFor;
  final bool enabled;

  /// Chạy trước khi mở (vd. hỏi Face ID / vân tay cho VPSTTT IDE); trả `false`
  /// thì ở lại chỗ cũ.
  final Future<bool> Function()? beforeOpen;
}

/// Danh sách tiện ích đã đăng ký (bật theo máy chủ): My Note, VPSTTT IDE,
/// AutoSocial; tiện ích khác (mini app...) đăng ký thêm ở đây khi sẵn sàng.
final workspaceModulesProvider = Provider<List<WorkspaceModule>>((ref) {
  return [
    WorkspaceModule(
      id: 'my_notes',
      title: 'My Note',
      description: tr(
        'Ghi chú riêng, chỉ mình bạn xem',
        'Private notes, only you can see them',
      ),
      icon: WebTuiIcons.note,
      routeFor: (workspaceId) => Uri(
        path: '/my-notes',
        queryParameters: {'workspaceId': workspaceId},
      ).toString(),
      enabled: ref.watch(myNotesEnabledProvider),
    ),
    WorkspaceModule(
      id: 'ide_web',
      title: 'VPSTTT IDE',
      description: tr(
        'Mở VPSTTT IDE ngay trong ứng dụng',
        'Open VPSTTT IDE inside the app',
      ),
      icon: WebTuiIcons.bot,
      routeFor: (_) => ideWebRoutePath,
      enabled: ref.watch(ideWebEnabledProvider),
      beforeOpen: ref.watch(ideWebEntryProvider),
    ),
    WorkspaceModule(
      id: 'autosocial',
      title: 'AutoSocial',
      description: tr(
        'Đăng bài mạng xã hội, ngay trong ứng dụng',
        'Social media publishing, inside the app',
      ),
      icon: WebTuiIcons.announcement,
      routeFor: (_) => autosocialWebRoutePath,
      enabled: ref.watch(autosocialWebEnabledProvider),
    ),
  ];
});
