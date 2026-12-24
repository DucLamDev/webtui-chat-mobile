import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';

import 'chat_room_body_harness.dart';

MessageAttachmentUploadItem _pending(
  String id,
  String fileName, {
  MessageAttachmentKind kind = MessageAttachmentKind.image,
  String mimeType = 'image/jpeg',
  MessageAttachmentUploadStatus status = MessageAttachmentUploadStatus.queued,
}) => MessageAttachmentUploadItem(
  clientAttachmentId: id,
  status: status,
  picked: PickedMessageAttachment(
    // Không có tệp thật: bài kiểm chỉ xét màn xem ảnh lấy đúng đường dẫn nào.
    path: '/khong-co-that/$fileName',
    fileName: fileName,
    mimeType: mimeType,
    byteSize: 466033,
    kind: kind,
  ),
);

/// Đường dẫn các ảnh đang vẽ trong màn xem ảnh.
Iterable<String> _shownPaths(WidgetTester tester) => tester
    .widgetList<Image>(
      find.descendant(
        of: find.byType(InteractiveViewer),
        matching: find.byType(Image),
      ),
    )
    .map((image) => (image.image as FileImage).file.path);

void main() {
  final attachments = [
    _pending('a', 'mat-truoc.jpg'),
    _pending(
      'b',
      'hop-dong.pdf',
      kind: MessageAttachmentKind.file,
      mimeType: 'application/pdf',
    ),
    _pending('c', 'mat-sau.jpg', status: MessageAttachmentUploadStatus.failed),
  ];

  testWidgets('chạm ảnh chờ gửi thì xem đúng ảnh đó, vuốt sang ảnh khác', (
    tester,
  ) async {
    await pumpChatRoom(
      tester,
      messages: const [],
      pendingAttachments: attachments,
      size: const Size(800, 844),
    );
    await tester.tap(find.text('mat-sau.jpg'));
    await tester.pumpAndSettle();

    expect(find.text('Ảnh chờ gửi'), findsOneWidget);
    expect(find.text('2/2'), findsOneWidget);
    expect(_shownPaths(tester), ['/khong-co-that/mat-sau.jpg']);
    expect(find.byKey(const ValueKey('gallery-save')), findsNothing);

    await tester.fling(find.byType(PageView), const Offset(500, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    expect(_shownPaths(tester), ['/khong-co-that/mat-truoc.jpg']);

    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('Ảnh chờ gửi'), findsNothing);
    expect(find.text('mat-truoc.jpg'), findsOneWidget);
  });

  testWidgets('tệp không phải ảnh, nút Gỡ và nút Thử lại không mở màn xem', (
    tester,
  ) async {
    await pumpChatRoom(
      tester,
      messages: const [],
      pendingAttachments: attachments,
      size: const Size(800, 844),
    );
    for (final target in [
      find.text('hop-dong.pdf'),
      find.byTooltip('Gỡ').first,
      find.byTooltip('Thử lại'),
    ]) {
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
    }
  });

  testWidgets('trình đọc màn hình đọc ô ảnh là nút Xem ảnh kèm trạng thái', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpChatRoom(
      tester,
      messages: const [],
      pendingAttachments: attachments,
      size: const Size(800, 844),
    );
    expect(
      tester.getSemantics(
        find.bySemanticsLabel('Xem ảnh mat-truoc.jpg, 455,1 KB · Đang chờ'),
      ),
      isSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });
}
