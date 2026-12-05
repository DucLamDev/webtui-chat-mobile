import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/message_extras_use_cases.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/link_preview.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_extras.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/message_extras_repository.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/composer_link_preview_controller.dart';

void main() {
  testWidgets(
    'chờ ~600 ms sau khi ngừng gõ mới hỏi máy chủ, chỉ hỏi URL cuối',
    (tester) async {
      final repo = _Repo();
      final controller = ComposerLinkPreviewController(
        workspaceId: 'ws',
        fetchLinkPreview: FetchLinkPreviewUseCase(repo),
      );
      addTearDown(controller.dispose);
      controller.onDraftChanged('xem https://a.vn');
      await tester.pump(const Duration(milliseconds: 300));
      controller.onDraftChanged('xem https://b.vn ');
      await tester.pump(const Duration(milliseconds: 599));
      expect(repo.urls, isEmpty);
      await tester.pump(const Duration(milliseconds: 2));
      await tester.pump();
      expect(repo.urls, ['https://b.vn']);
      expect(controller.state.preview?.title, 'Trang B');
      expect(controller.state.visible, isTrue);
    },
  );

  test('bấm × thì tin gửi kèm no_link_preview, rồi xoá thanh', () async {
    final repo = _Repo();
    final controller = ComposerLinkPreviewController.forTesting(
      fetchLinkPreview: FetchLinkPreviewUseCase(repo),
    );
    addTearDown(controller.dispose);
    controller.onDraftChanged('https://b.vn');
    await pumpEventQueue();
    expect(controller.state.visible, isTrue);

    controller.dismiss();
    expect(controller.state.visible, isFalse);
    // Sửa chữ quanh cùng liên kết: vẫn giữ lựa chọn tắt, không hỏi lại.
    controller.onDraftChanged('https://b.vn nhé');
    await pumpEventQueue();
    expect(repo.urls, hasLength(1));

    expect(controller.takeNoLinkPreview(), isTrue);
    expect(controller.state.url, isNull);
    // Tin sau không bị tắt.
    controller.onDraftChanged('https://b.vn');
    await pumpEventQueue();
    expect(controller.takeNoLinkPreview(), isFalse);
  });

  test(
    'máy chủ không xem trước được: không hiện thanh; lỗi mạng: hiện lỗi',
    () async {
      final repo = _Repo();
      final controller = ComposerLinkPreviewController.forTesting(
        fetchLinkPreview: FetchLinkPreviewUseCase(repo),
      );
      addTearDown(controller.dispose);
      controller.onDraftChanged('https://none.vn');
      await pumpEventQueue();
      expect(controller.state.visible, isFalse);

      controller.onDraftChanged('https://fail.vn');
      await pumpEventQueue();
      expect(controller.state.failed, isTrue);
      expect(controller.state.visible, isTrue);

      controller.onDraftChanged('không còn liên kết');
      expect(controller.state.visible, isFalse);
      expect(controller.state.url, isNull);
    },
  );
}

final class _Repo implements MessageExtrasRepository {
  final urls = <String>[];

  @override
  Future<Result<LinkPreview?>> fetchLinkPreview({
    required String workspaceId,
    required String url,
  }) async {
    urls.add(url);
    if (url.contains('fail')) {
      return const FailureResult(
        Failure(kind: FailureKind.network, message: 'Mất mạng'),
      );
    }
    if (url.contains('none')) return const Success(null);
    return Success(LinkPreview(id: 'p', url: url, title: 'Trang B'));
  }

  @override
  Future<Uint8List?> loadLinkPreviewImage({
    required String workspaceId,
    required String previewId,
  }) async => null;

  @override
  Future<Result<ChannelReadMarker>> loadReadMarker({
    required String workspaceId,
    required String channelId,
    String? currentUserId,
  }) => throw UnimplementedError();

  @override
  Future<Result<MessagePage>> listMessagesAfter({
    required String workspaceId,
    required String channelId,
    required String afterId,
    int limit = 50,
  }) => throw UnimplementedError();

  @override
  Future<Result<List<UnreadMention>>> listUnreadMentions({
    required String workspaceId,
    required String channelId,
  }) => throw UnimplementedError();

  @override
  Future<Result<List<String>>> hideMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
  }) => throw UnimplementedError();

  @override
  Future<Result<List<String>>> unhideMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
  }) => throw UnimplementedError();

  @override
  Future<Result<List<ForwardedBatch>>> forwardMessages({
    required String workspaceId,
    required String channelId,
    required List<String> messageIds,
    required List<String> targetChannelIds,
  }) => throw UnimplementedError();
}
