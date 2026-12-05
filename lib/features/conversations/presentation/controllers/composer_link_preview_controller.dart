import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/result/result.dart';
import '../../application/chat_message_extras.dart';
import '../../application/use_cases/message_extras_use_cases.dart';
import '../../domain/entities/link_preview.dart';
import 'chat_room_controller.dart';

/// Thanh xem trước liên kết trên ô soạn của một phòng chat.
final composerLinkPreviewControllerProvider = StateNotifierProvider.autoDispose
    .family<
      ComposerLinkPreviewController,
      ComposerLinkPreviewState,
      ChatRoomScope
    >((ref, scope) {
      return ComposerLinkPreviewController(
        workspaceId: scope.workspaceId,
        fetchLinkPreview: ref.watch(fetchLinkPreviewUseCaseProvider),
      );
    });

final class ComposerLinkPreviewState {
  const ComposerLinkPreviewState({
    this.url,
    this.preview,
    this.loading = false,
    this.failed = false,
    this.dismissedUrl,
  });

  /// URL http(s) đầu tiên đang có trong ô soạn.
  final String? url;
  final LinkPreview? preview;
  final bool loading;
  final bool failed;

  /// URL người dùng đã bấm × (tin gửi kèm `no_link_preview`).
  final String? dismissedUrl;

  bool get dismissed => url != null && dismissedUrl == url;

  /// Hiện thanh: có URL, chưa bị tắt, đang tải / có bản xem trước / lỗi mạng.
  bool get visible =>
      url != null && !dismissed && (loading || preview != null || failed);
}

final class ComposerLinkPreviewController
    extends StateNotifier<ComposerLinkPreviewState> {
  ComposerLinkPreviewController({
    required String workspaceId,
    required FetchLinkPreviewUseCase fetchLinkPreview,
    Duration debounce = const Duration(milliseconds: 600),
  }) : _workspaceId = workspaceId,
       _fetchLinkPreview = fetchLinkPreview,
       _debounce = debounce,
       super(const ComposerLinkPreviewState());

  @visibleForTesting
  factory ComposerLinkPreviewController.forTesting({
    required FetchLinkPreviewUseCase fetchLinkPreview,
    Duration debounce = Duration.zero,
  }) => ComposerLinkPreviewController(
    workspaceId: 'ws',
    fetchLinkPreview: fetchLinkPreview,
    debounce: debounce,
  );

  final String _workspaceId;
  final FetchLinkPreviewUseCase _fetchLinkPreview;
  final Duration _debounce;
  Timer? _timer;

  /// Gọi mỗi lần nội dung ô soạn đổi; gõ ngừng ~600 ms mới hỏi máy chủ.
  void onDraftChanged(String text) {
    final url = firstHttpUrl(text);
    if (url == state.url) return;
    _timer?.cancel();
    if (url == null) {
      state = const ComposerLinkPreviewState();
      return;
    }
    state = ComposerLinkPreviewState(
      url: url,
      // Giữ lựa chọn tắt khi người dùng sửa chữ quanh cùng một liên kết.
      dismissedUrl: state.dismissedUrl == url ? url : null,
    );
    if (state.dismissed) return;
    _timer = Timer(_debounce, () => unawaited(_fetch(url)));
  }

  Future<void> _fetch(String url) async {
    if (!mounted || state.url != url || state.dismissed) return;
    state = ComposerLinkPreviewState(url: url, loading: true);
    final result = await _fetchLinkPreview.execute(
      workspaceId: _workspaceId,
      url: url,
    );
    if (!mounted || state.url != url || state.dismissed) return;
    state = switch (result) {
      Success<LinkPreview?>(value: final preview) => ComposerLinkPreviewState(
        url: url,
        preview: preview,
      ),
      FailureResult<LinkPreview?>() => ComposerLinkPreviewState(
        url: url,
        failed: true,
      ),
    };
  }

  /// Nút ×: tắt xem trước cho tin đang soạn.
  void dismiss() {
    final url = state.url;
    if (url == null) return;
    _timer?.cancel();
    state = ComposerLinkPreviewState(url: url, dismissedUrl: url);
  }

  /// Lúc bấm Gửi: tin này có tắt xem trước không; sau đó xoá thanh.
  bool takeNoLinkPreview() {
    final noPreview = state.dismissed;
    _timer?.cancel();
    state = const ComposerLinkPreviewState();
    return noPreview;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
