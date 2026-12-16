import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webtui_chat/l10n/app_strings.dart';

import '../../../design_system/tokens/webtui_radii.dart';
import '../../../design_system/tokens/webtui_spacing.dart';
import '../application/meeting_room_controller.dart';

const _stageColor = Color(0xFF0B0F17);

/// Khung lớn hiện màn hình người khác chia sẻ: vừa khung, không cắt mép, chụm
/// để phóng to, chạm hai lần để về cỡ gốc.
class MeetingShareStage extends StatefulWidget {
  const MeetingShareStage({
    required this.share,
    required this.video,
    this.onFullscreen,
    this.onRotate,
    this.onClose,
    super.key,
  });

  final MeetingScreenShareView share;

  /// Hình màn hình; `null` khi track chưa có khung hình.
  final Widget? video;

  /// Có thì hiện nút xem toàn màn hình.
  final VoidCallback? onFullscreen;

  /// Có thì hiện nút xoay ngang / dọc (chỉ ở chế độ toàn màn hình).
  final VoidCallback? onRotate;

  /// Có thì hiện nút thoát toàn màn hình.
  final VoidCallback? onClose;

  @override
  State<MeetingShareStage> createState() => _MeetingShareStageState();
}

class _MeetingShareStageState extends State<MeetingShareStage> {
  final _transform = TransformationController();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _resetZoom() => _transform.value = Matrix4.identity();

  @override
  Widget build(BuildContext context) {
    final share = widget.share;
    final video = widget.video;
    final label = share.isLocal
        ? tr('Màn hình của bạn', 'Your screen')
        : tr('Màn hình của ${share.name}', '${share.name}\'s screen');
    return ColoredBox(
      color: _stageColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (video == null)
            Center(
              key: const Key('meeting-share-loading'),
              child: Padding(
                padding: const EdgeInsets.all(WebTuiSpacing.xxl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: WebTuiSpacing.lg),
                    Text(
                      tr(
                        'Đang tải màn hình của ${share.name}...',
                        'Loading ${share.name}\'s screen...',
                      ),
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
            )
          else
            GestureDetector(
              key: const Key('meeting-share-video'),
              behavior: HitTestBehavior.opaque,
              onDoubleTap: _resetZoom,
              child: InteractiveViewer(
                transformationController: _transform,
                minScale: 1,
                maxScale: 6,
                child: SizedBox.expand(child: video),
              ),
            ),
          Positioned(
            left: WebTuiSpacing.sm,
            top: WebTuiSpacing.sm,
            right: WebTuiSpacing.sm,
            child: Row(
              children: [
                if (widget.onClose != null)
                  _StageButton(
                    key: const Key('meeting-share-close'),
                    icon: Icons.fullscreen_exit_rounded,
                    tooltip: tr('Thoát toàn màn hình', 'Exit full screen'),
                    onPressed: widget.onClose!,
                  ),
                if (widget.onClose != null)
                  const SizedBox(width: WebTuiSpacing.xs),
                // Nhãn dùng hết chỗ trống giữa các nút (Flexible + Spacer
                // chỉ cho nhãn nửa chỗ, tên người chia sẻ bị cắt sớm).
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(WebTuiRadii.sm),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: WebTuiSpacing.sm,
                          vertical: WebTuiSpacing.xs,
                        ),
                        child: Text(
                          label,
                          key: const Key('meeting-share-label'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: WebTuiSpacing.xs),
                if (widget.onRotate != null)
                  _StageButton(
                    key: const Key('meeting-share-rotate'),
                    icon: Icons.screen_rotation_rounded,
                    tooltip: tr('Xoay màn hình', 'Rotate'),
                    onPressed: widget.onRotate!,
                  ),
                if (widget.onFullscreen != null)
                  _StageButton(
                    key: const Key('meeting-share-fullscreen'),
                    icon: Icons.fullscreen_rounded,
                    tooltip: tr('Xem toàn màn hình', 'Full screen'),
                    onPressed: widget.onFullscreen!,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Nút tròn nền mờ trên khung chia sẻ, vùng bấm 48 px.
class _StageButton extends StatelessWidget {
  const _StageButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      style: IconButton.styleFrom(backgroundColor: Colors.black54),
      icon: Icon(icon, color: Colors.white),
    );
  }
}

/// Chọn người để xem khi có nhiều người cùng chia sẻ.
class MeetingSharePicker extends StatelessWidget {
  const MeetingSharePicker({
    required this.shares,
    required this.activeId,
    required this.onSelect,
    super.key,
  });

  final List<MeetingScreenShareView> shares;
  final String? activeId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ListView.separated(
        key: const Key('meeting-share-picker'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: WebTuiSpacing.sm,
          vertical: WebTuiSpacing.xs,
        ),
        itemCount: shares.length,
        separatorBuilder: (_, _) => const SizedBox(width: WebTuiSpacing.sm),
        itemBuilder: (context, index) {
          final share = shares[index];
          final selected = share.participantId == activeId;
          return ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220, minHeight: 44),
            child: ChoiceChip(
              key: Key('meeting-share-pick-${share.participantId}'),
              selected: selected,
              showCheckmark: false,
              avatar: const Icon(Icons.screen_share_rounded, size: 18),
              label: Text(
                share.isLocal ? tr('Bạn', 'You') : share.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onSelected: (_) => onSelect(share.participantId),
            ),
          );
        },
      ),
    );
  }
}

/// Toàn màn hình + xoay ngang. Tự đóng khi người chia sẻ dừng hoặc rời họp.
class MeetingShareFullscreenPage extends StatefulWidget {
  const MeetingShareFullscreenPage({required this.controller, super.key});

  final MeetingRoomController controller;

  @override
  State<MeetingShareFullscreenPage> createState() =>
      _MeetingShareFullscreenPageState();
}

class _MeetingShareFullscreenPageState
    extends State<MeetingShareFullscreenPage> {
  bool _landscape = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    // Trả máy về trạng thái bình thường dù thoát bằng cách nào.
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    );
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  void _rotate() {
    setState(() => _landscape = !_landscape);
    SystemChrome.setPreferredOrientations(
      _landscape
          ? const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]
          : const [DeviceOrientation.portraitUp],
    );
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _stageColor,
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final share = widget.controller.activeShare;
          if (share == null) {
            // Người chia sẻ đã dừng: về lưới, không để màn trống.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _close();
            });
            return const SizedBox.shrink();
          }
          return SafeArea(
            child: MeetingShareStage(
              key: ValueKey(share.participantId),
              share: share,
              video: widget.controller.screenFor(share.participantId),
              onRotate: _rotate,
              onClose: _close,
            ),
          );
        },
      ),
    );
  }
}
