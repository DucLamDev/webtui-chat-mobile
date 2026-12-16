import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../design_system/icons/webtui_icons.dart';
import '../../../../../design_system/tokens/webtui_colors.dart';
import '../../../../../l10n/app_strings.dart';

/// Quãng kéo (dp) để tính là "trả lời".
const swipeToReplyThreshold = 64.0;

/// Quãng kéo tối đa của tin.
const swipeToReplyMaxDrag = 96.0;

/// Vuốt tin sang TRÁI quá ngưỡng thì gọi [onReply] (như bấm "Trả lời" ở menu
/// tin). Hướng trái để không đụng cử chỉ vuốt-quay-lại của iPhone (từ mép
/// trái). Cuộn dọc, bấm, nhấn giữ của phần con vẫn chạy bình thường: chỉ kéo
/// ngang mới vào đây.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({
    required this.enabled,
    required this.onReply,
    required this.child,
    super.key,
  });

  /// `false` (tin hệ thống / đã xoá / đang chọn nhiều / không có ô soạn):
  /// bỏ qua cử chỉ, trả thẳng [child].
  final bool enabled;
  final VoidCallback onReply;
  final Widget child;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply>
    with SingleTickerProviderStateMixin {
  late final AnimationController _settle;
  double _drag = 0;
  bool _crossed = false;
  double _settleFrom = 0;

  /// Cử chỉ bắt đầu bằng hướng PHẢI (vd. vuốt-quay-lại từ mép trái): bỏ cả
  /// cử chỉ đó, kể cả khi sau đó ngón tay đổi chiều sang trái.
  bool _rejected = false;
  bool _decided = false;

  @override
  void initState() {
    super.initState();
    _settle = AnimationController(vsync: this)..addListener(_onSettleTick);
  }

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  void _onSettleTick() {
    setState(
      () => _drag = _settleFrom * (1 - Curves.easeOut.transform(_settle.value)),
    );
  }

  void _onStart(DragStartDetails _) {
    _rejected = false;
    _decided = false;
  }

  void _onUpdate(DragUpdateDetails details) {
    if (_rejected) return;
    if (!_decided && details.delta.dx != 0) {
      _decided = true;
      if (details.delta.dx > 0 && _drag == 0) {
        _rejected = true;
        return;
      }
    }
    _settle.stop();
    final next = (_drag - details.delta.dx).clamp(0.0, swipeToReplyMaxDrag);
    if (next == _drag) return;
    if (!_crossed && next >= swipeToReplyThreshold) {
      _crossed = true;
      // Rung nhẹ đúng một lần khi qua ngưỡng.
      HapticFeedback.lightImpact();
    } else if (_crossed && next < swipeToReplyThreshold) {
      _crossed = false;
    }
    setState(() => _drag = next);
  }

  void _onEnd(DragEndDetails _) => _finish(trigger: _crossed && !_rejected);

  /// Hệ thống huỷ cử chỉ (vd. bị cuộn giành): tin trượt về, không trả lời.
  void _onCancel() => _finish(trigger: false);

  void _finish({required bool trigger}) {
    _crossed = false;
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (_drag > 0) {
      if (reduce) {
        setState(() => _drag = 0);
      } else {
        _settleFrom = _drag;
        _settle
          ..duration = const Duration(milliseconds: 180)
          ..forward(from: 0);
      }
    }
    if (trigger) widget.onReply();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final progress = (_drag / swipeToReplyThreshold).clamp(0.0, 1.0);
    final colors = WebTuiColors.of(context);
    return GestureDetector(
      key: const Key('swipe_to_reply'),
      behavior: HitTestBehavior.translucent,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: _onStart,
      onHorizontalDragUpdate: _onUpdate,
      onHorizontalDragEnd: _onEnd,
      onHorizontalDragCancel: _onCancel,
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          if (_drag > 0)
            Positioned.fill(
              child: Align(
                alignment: Alignment.centerRight,
                child: ExcludeSemantics(
                  child: Opacity(
                    opacity: progress,
                    child: Transform.scale(
                      scale: 0.6 + 0.4 * progress,
                      child: DecoratedBox(
                        key: const Key('swipe_to_reply_icon'),
                        decoration: BoxDecoration(
                          color: colors.primarySoft,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Icon(
                            WebTuiIcons.reply,
                            size: 20,
                            color: colors.primary,
                            semanticLabel: tr('Trả lời', 'Reply'),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(-math.min(_drag, swipeToReplyMaxDrag), 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}
