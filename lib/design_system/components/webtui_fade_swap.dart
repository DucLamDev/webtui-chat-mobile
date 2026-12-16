import 'package:flutter/widgets.dart';

/// Hai nội dung thay chỗ nhau (ô soạn tin và thanh "không được nhắn"): nội dung
/// cũ mờ đi rồi nội dung mới mới hiện dần, mỗi chiều [duration].
///
/// Khác [AnimatedSwitcher]: không bao giờ dựng cả hai cùng lúc, nên dùng được
/// cho nội dung giữ chung [FocusNode] / [TextEditingController]. Đang mờ đi thì
/// không bấm được. Máy bật giảm chuyển động thì đổi ngay.
class WebTuiFadeSwap<T> extends StatefulWidget {
  const WebTuiFadeSwap({
    required this.value,
    required this.builder,
    this.duration = const Duration(milliseconds: 180),
    super.key,
  });

  /// Nội dung cần hiện; đổi giá trị là chạy chuyển cảnh.
  final T value;

  /// Dựng nội dung cho giá trị đang hiện (còn là giá trị cũ khi đang mờ đi).
  final Widget Function(BuildContext context, T shown) builder;

  final Duration duration;

  @override
  State<WebTuiFadeSwap<T>> createState() => _WebTuiFadeSwapState<T>();
}

class _WebTuiFadeSwapState<T> extends State<WebTuiFadeSwap<T>>
    with SingleTickerProviderStateMixin {
  late T _shown = widget.value;
  late final AnimationController _opacity = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  )..addStatusListener(_onStatus);

  void _onStatus(AnimationStatus status) {
    // Nội dung cũ đã mờ hẳn: thay bằng nội dung mới rồi hiện dần.
    if (status != AnimationStatus.dismissed) return;
    setState(() => _shown = widget.value);
    _opacity.forward();
  }

  @override
  void didUpdateWidget(WebTuiFadeSwap<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _opacity.duration = widget.duration;
    if (widget.value == oldWidget.value) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _shown = widget.value;
      _opacity.value = 1;
    } else if (widget.value == _shown) {
      // Đổi lại khi đang mờ dở: hiện lại nội dung cũ, không thay.
      _opacity.forward();
    } else {
      _opacity.reverse();
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: IgnorePointer(
        ignoring: widget.value != _shown,
        child: widget.builder(context, _shown),
      ),
    );
  }
}
