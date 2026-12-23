import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/chat_room_controller.dart';
import 'package:webtui_chat/features/conversations/presentation/widgets/message_cards/message_card_view.dart';

import '../conversations/presentation/chat_room_body_harness.dart';
import 'invoice_fakes.dart';
import 'invoice_samples.dart';

/// Tin của Bot Kế toán trong phòng chat: ảnh trang phải thấy được.
void main() {
  Future<ChatMessage> botMessage(
    WidgetTester tester,
    Map<String, Object?> metadata,
  ) async {
    final dir = Directory.systemTemp.createTempSync('invoice_bot');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = (await tester.runAsync(
      () => writeFakePng(
        dir,
        'trang',
        width: 40,
        height: 60,
        top: Colors.blue,
        bottom: Colors.green,
      ),
    ))!;
    final media = harnessMedia(
      'm1',
      mine: false,
      at: harnessTime(9, 0),
      mime: 'image/png',
      name: 'trang.png',
      body: 'HD-6 · ảnh trang',
      localPath: path,
      width: 40,
      height: 60,
    );
    return ChatMessage(
      id: media.id,
      workspaceId: media.workspaceId,
      channelId: media.channelId,
      kind: 'bot',
      body: media.body,
      createdAt: media.createdAt,
      senderId: 'peer',
      metadata: metadata,
      attachments: media.attachments,
    );
  }

  testWidgets('tin ảnh riêng: tải tệp đính kèm và hiện ảnh', (tester) async {
    final message = await botMessage(tester, {
      'has_attachments': true,
      'invoice_bot': true,
      'silent': true,
    });
    // Sự kiện tin mới chưa kèm tệp: cờ has_attachments khiến app tải thêm.
    expect(
      shouldHydrateMessageAttachments(
        ChatMessage(
          id: message.id,
          workspaceId: message.workspaceId,
          channelId: message.channelId,
          kind: message.kind,
          body: message.body,
          createdAt: message.createdAt,
          metadata: message.metadata,
        ),
      ),
      isTrue,
    );
    await pumpChatRoom(tester, messages: [message]);
    await settleImages(tester);
    expect(find.byType(RawImage), findsWidgets);
  });

  testWidgets('tin có thẻ kèm ảnh: ảnh đứng dưới thẻ', (tester) async {
    final message = await botMessage(tester, sample(botCardJson));
    await pumpChatRoom(tester, messages: [message]);
    await settleImages(tester);
    final card = find.byType(MessageCardView);
    final image = find.byType(RawImage);
    expect(card, findsOneWidget);
    expect(image, findsWidgets);
    expect(
      tester.getTopLeft(image.first).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(card).dy),
    );
  });
}
