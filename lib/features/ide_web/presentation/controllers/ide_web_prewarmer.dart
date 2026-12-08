import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/network/media_auto_download_policy.dart';
import '../../../conversations/presentation/controllers/media_cache_providers.dart';
import '../../application/ide_web_access.dart';
import 'ide_web_controller.dart';

/// Chờ sau khi app lên / trở lại trước rồi mới tải sẵn, để không tranh mạng
/// với tin nhắn, ảnh của màn đang mở.
const ideWebPrewarmDelay = Duration(seconds: 3);

/// Tải sẵn trang IDE trên Wi-Fi khi app mở / trở lại trước: bấm vào IDE thì
/// chỉ còn quét Face ID và IDE khởi động. Không tự đăng nhập: lệnh ký đăng
/// nhập của trang chờ tới khi người dùng vào (xem [IdeWebController.prewarm]).
///
/// Mỗi lần tốn một lượt mở IDE trên máy chủ, nên cách nhau ít nhất [minGap]
/// (bằng thời gian trang tải sẵn được giữ).
final class IdeWebPrewarmer {
  IdeWebPrewarmer({
    required bool Function() allowed,
    required Future<MediaNetworkType> Function() network,
    required bool Function() prewarm,
    DateTime Function()? now,
    this.minGap = ideWebPrewarmIdle,
  }) : _allowed = allowed,
       _network = network,
       _prewarm = prewarm,
       _now = now ?? DateTime.now;

  final bool Function() _allowed;
  final Future<MediaNetworkType> Function() _network;
  final bool Function() _prewarm;
  final DateTime Function() _now;
  final Duration minGap;

  DateTime? _last;
  bool _busy = false;

  /// Một trang vừa được tải sẵn ở chỗ khác (bấm vào IDE, đang quét Face ID):
  /// tính như một lượt, để trở lại app ngay sau đó không mở thêm lượt nữa.
  void noteStarted() => _last = _now();

  /// `true` = đã bắt đầu tải sẵn một trang.
  Future<bool> run() async {
    if (_busy) return false;
    final last = _last;
    if (last != null && _now().difference(last) < minGap) return false;
    if (!_allowed()) return false;
    _busy = true;
    try {
      if (await _network() != MediaNetworkType.wifi) return false;
      // Trong lúc đọc loại mạng có thể đã đăng xuất / mất quyền.
      if (!_allowed() || !_prewarm()) return false;
      _last = _now();
      return true;
    } on Object {
      return false;
    } finally {
      _busy = false;
    }
  }
}

final ideWebPrewarmerProvider = Provider<IdeWebPrewarmer>((ref) {
  return IdeWebPrewarmer(
    allowed: () {
      final token = ref.read(authAccessTokenProvider).valueOrNull ?? '';
      return token.isNotEmpty && ref.read(ideWebEnabledProvider);
    },
    network: () => ref.read(networkTypeReaderProvider).current(),
    prewarm: () => ref.read(ideWebControllerProvider.notifier).prewarm(),
  );
});
