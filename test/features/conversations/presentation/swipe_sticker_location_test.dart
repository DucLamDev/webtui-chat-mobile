import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/platform/device_location_service.dart';
import 'package:webtui_chat/core/platform/external_url_launcher.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_location.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_sticker.dart';
import 'package:webtui_chat/features/conversations/presentation/widgets/message_parts/sticker_message_view.dart';

import 'chat_room_body_harness.dart';

final class _Launcher implements ExternalUrlLauncher {
  final opened = <String>[];
  @override
  Future<bool> open(String url) async {
    opened.add(url);
    return true;
  }
}

final class _Location implements DeviceLocationService {
  _Location(this.result);
  DeviceLocationResult result;
  int calls = 0;
  int appSettings = 0;
  @override
  Future<DeviceLocationResult> currentPosition() async {
    calls++;
    return result;
  }

  @override
  Future<bool> openAppSettings() async {
    appSettings++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async => true;
}

void main() {
  final at = harnessTime(9, 0);

  group('vuốt để trả lời', () {
    testWidgets('qua ngưỡng sang trái thì vào chế độ trả lời', (tester) async {
      final replied = <String>[];
      final message = harnessText('m1', 'Xin chào bạn', mine: false, at: at);
      await pumpChatRoom(
        tester,
        messages: [message],
        onReply: (m) => replied.add(m.id),
      );
      await tester.drag(
        find.text('Xin chào bạn', findRichText: true),
        const Offset(-100, 0),
      );
      await tester.pumpAndSettle();
      expect(replied, ['m1']);
    });

    testWidgets('chưa tới ngưỡng hoặc vuốt sang phải thì không', (
      tester,
    ) async {
      final replied = <String>[];
      await pumpChatRoom(
        tester,
        messages: [harnessText('m1', 'Xin chào bạn', mine: false, at: at)],
        onReply: (m) => replied.add(m.id),
      );
      await tester.drag(
        find.text('Xin chào bạn', findRichText: true),
        const Offset(-30, 0),
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.text('Xin chào bạn', findRichText: true),
        const Offset(120, 0),
      );
      await tester.pumpAndSettle();
      expect(replied, isEmpty);
    });

    testWidgets('kéo bắt đầu bằng hướng phải thì bỏ cả cử chỉ', (tester) async {
      final replied = <String>[];
      await pumpChatRoom(
        tester,
        messages: [harnessText('m1', 'Xin chào bạn', mine: false, at: at)],
        onReply: (m) => replied.add(m.id),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Xin chào bạn', findRichText: true)),
      );
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-200, 0));
      await tester.pump();
      expect(
        tester
            .widget<Transform>(
              find
                  .descendant(
                    of: find.byKey(const Key('swipe_to_reply')),
                    matching: find.byType(Transform),
                  )
                  .last,
            )
            .transform
            .getTranslation()
            .x,
        0,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(replied, isEmpty);
    });

    testWidgets(
      'tin đã xoá, bị chặn khung chat, bot chỉ đọc, nhóm chỉ quản trị được nhắn thì không vuốt',
      (tester) async {
        final replied = <String>[];
        final deleted = harnessText(
          'm1',
          'Đã xoá',
          mine: false,
          at: at,
        ).copyWith(deletedAt: at);
        await pumpChatRoom(
          tester,
          messages: [deleted],
          onReply: (m) => replied.add(m.id),
        );
        expect(find.byKey(const Key('swipe_to_reply')), findsNothing);
        await pumpChatRoom(
          tester,
          messages: [harnessText('m2', 'Chào', mine: false, at: at)],
          interactionBlocked: true,
          onReply: (m) => replied.add(m.id),
        );
        expect(find.byKey(const Key('swipe_to_reply')), findsNothing);
        await pumpChatRoom(
          tester,
          messages: [harnessText('m3', 'Chào', mine: false, at: at)],
          noticeBot: true,
          onReply: (m) => replied.add(m.id),
        );
        expect(find.byKey(const Key('swipe_to_reply')), findsNothing);
        // Nhóm chỉ quản trị được nhắn (thành viên thường): không trả lời được.
        await pumpChatRoom(
          tester,
          messages: [harnessText('m4', 'Chào', mine: false, at: at)],
          postingRestricted: true,
          onReply: (m) => replied.add(m.id),
        );
        expect(find.byKey(const Key('swipe_to_reply')), findsNothing);
        expect(replied, isEmpty);
      },
    );

    testWidgets('tin hệ thống không vuốt được', (tester) async {
      final replied = <String>[];
      final system = ChatMessage(
        id: 's1',
        workspaceId: 'ws',
        channelId: 'ch',
        kind: 'system',
        body: 'Lâm đã tham gia',
        createdAt: at,
      );
      await pumpChatRoom(
        tester,
        messages: [system],
        onReply: (m) => replied.add(m.id),
      );
      expect(find.byKey(const Key('swipe_to_reply')), findsNothing);
      expect(replied, isEmpty);
    });
  });

  group('nhãn dán', () {
    testWidgets('bảng nhãn dán gửi đúng nhãn rồi đóng', (tester) async {
      final sent = <StickerDefinition>[];
      await pumpChatRoom(
        tester,
        messages: const [],
        allowStickers: true,
        onSendSticker: sent.add,
      );
      await tester.tap(find.byKey(const Key('chat_composer_sticker')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('sticker_picker_grid_meo-cam')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('sticker_pick_cam-on')));
      await tester.pumpAndSettle();
      expect(sent.single.id, 'cam-on');
      expect(stickerSendMetadata(sent.single), {
        'sticker': {'pack': 'meo-cam', 'id': 'cam-on'},
      });
      expect(
        find.byKey(const Key('sticker_picker_grid_meo-cam')),
        findsNothing,
      );
    });

    testWidgets('đổi sang bộ Bông rồi gửi; mở lại vẫn ở bộ Bông', (
      tester,
    ) async {
      final sent = <StickerDefinition>[];
      await pumpChatRoom(
        tester,
        messages: const [],
        allowStickers: true,
        onSendSticker: sent.add,
      );
      await tester.tap(find.byKey(const Key('chat_composer_sticker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bông'));
      await tester.pump(const Duration(milliseconds: 200));
      // Chữ đã vẽ trong hình, không lặp lại bên dưới; trình đọc màn hình vẫn có.
      expect(find.text('Ủa alo?'), findsNothing);
      expect(find.bySemanticsLabel('Ủa alo?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sticker_pick_ua-alo')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(stickerSendMetadata(sent.single), {
        'sticker': {'pack': 'bong', 'id': 'ua-alo'},
      });

      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const Key('chat_composer_sticker')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('sticker_picker_grid_bong')), findsOneWidget);
      // Trả về bộ đầu cho các test sau (bộ gần nhất nhớ theo lần mở app).
      await tester.tap(find.text('Mèo Cam'));
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('máy bật giảm chuyển động thì nhãn động dùng ảnh đứng yên', (
      tester,
    ) async {
      final sticker = findSticker('meo-tun', 'met-xiu')!;
      Future<String> assetOf({required bool reduce}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduce),
              child: StickerMessageView(sticker: sticker),
            ),
          ),
        );
        final image = tester.widget<Image>(find.byType(Image)).image;
        return ((image as ResizeImage).imageProvider as AssetImage).assetName;
      }

      expect(await assetOf(reduce: false), sticker.assetPath);
      expect(await assetOf(reduce: true), sticker.stillAssetPath);
    });

    testWidgets('mỗi nhãn có nhãn trợ năng bằng tên', (tester) async {
      await pumpChatRoom(
        tester,
        messages: const [],
        allowStickers: true,
        onSendSticker: (_) {},
      );
      await tester.tap(find.byKey(const Key('chat_composer_sticker')));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Xin chào'), findsWidgets);
    });

    testWidgets('thiếu cờ (hoặc kênh mã hoá) thì không có nút nhãn dán', (
      tester,
    ) async {
      await pumpChatRoom(tester, messages: const []);
      expect(find.byKey(const Key('chat_composer_sticker')), findsNothing);
    });

    testWidgets('tin nhãn dán vẽ ảnh 120, không sửa được; mã lạ hiện chữ', (
      tester,
    ) async {
      final sticker = harnessText(
        'm1',
        '[Nhãn dán] Xin chào',
        mine: true,
        at: at,
        metadata: const {
          'sticker': {'pack': 'meo-cam', 'id': 'xin-chao'},
        },
      );
      final unknown = harnessText(
        'm2',
        '[Nhãn dán] Mới',
        mine: false,
        at: at,
        metadata: const {
          'sticker': {'pack': 'moi', 'id': 'la'},
        },
      );
      await pumpChatRoom(tester, messages: [sticker, unknown]);
      final image = find.byKey(const ValueKey('sticker_meo-cam_xin-chao'));
      expect(image, findsOneWidget);
      expect(tester.getSize(image), const Size(120, 120));
      expect(
        find.text('[Nhãn dán] Xin chào', findRichText: true),
        findsNothing,
      );
      expect(find.text('[Nhãn dán] Mới', findRichText: true), findsOneWidget);
      expect(sticker.hasStickerOrLocation, isTrue);
    });
  });

  group('vị trí', () {
    testWidgets('thẻ vị trí dựng URL từ metadata, không từ body', (
      tester,
    ) async {
      final launcher = _Launcher();
      final message = harnessText(
        'm1',
        'Vị trí: https://doc-hai.example/x',
        mine: false,
        at: at,
        metadata: const {
          'location': {
            'lat': 21.028511,
            'lng': 105.804817,
            'accuracy_m': 15,
            'label': 'Văn phòng',
          },
        },
      );
      await pumpChatRoom(
        tester,
        messages: [message],
        overrides: [externalUrlLauncherProvider.overrideWithValue(launcher)],
      );
      expect(find.text('Văn phòng'), findsOneWidget);
      expect(find.text('21.02851, 105.80482'), findsOneWidget);
      expect(find.text('Độ chính xác ± 15 m'), findsOneWidget);
      await tester.tap(find.byKey(const Key('location_open_map')));
      await tester.pump();
      expect(launcher.opened.single, contains('www.google.com/maps'));
      expect(launcher.opened.single, contains('21.028511'));
      expect(launcher.opened.single, isNot(contains('doc-hai')));
    });

    testWidgets('metadata hỏng thì hiện body như tin thường', (tester) async {
      await pumpChatRoom(
        tester,
        messages: [
          harnessText(
            'm1',
            'Vị trí: https://x.example',
            mine: false,
            at: at,
            metadata: const {
              'location': {'lat': 999, 'lng': 0},
            },
          ),
        ],
      );
      expect(find.byKey(const Key('location_message_card')), findsNothing);
      expect(
        find.textContaining('Vị trí: https', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('menu đính kèm có mục Vị trí, gửi sau khi xác nhận', (
      tester,
    ) async {
      final service = _Location(
        const DeviceLocationResult.success(
          DeviceLocationFix(
            latitude: 21.0285,
            longitude: 105.8048,
            accuracyMeters: 12,
          ),
        ),
      );
      final sent = <MessageLocation>[];
      await pumpChatRoom(
        tester,
        messages: const [],
        allowLocation: true,
        onSendLocation: sent.add,
        overrides: [deviceLocationServiceProvider.overrideWithValue(service)],
      );
      // Chưa bấm thì chưa xin quyền / lấy vị trí.
      expect(service.calls, 0);
      await tester.tap(find.byKey(const Key('chat_composer_attach')));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.byKey(const Key('chat_composer_location')),
        find.byType(SingleChildScrollView).last,
        const Offset(0, -200),
      );
      await tester.tap(find.byKey(const Key('chat_composer_location')));
      await tester.pumpAndSettle();
      expect(service.calls, 1);
      expect(find.text('± 12 m'), findsNothing);
      expect(find.text('Độ chính xác ± 12 m'), findsOneWidget);
      expect(find.text('21.02850, 105.80480'), findsOneWidget);
      await tester.tap(find.byKey(const Key('location_send_confirm')));
      await tester.pumpAndSettle();
      expect(sent.single.latitude, 21.0285);
      expect(sent.single.toSendMetadata()['location'], {
        'lat': 21.0285,
        'lng': 105.8048,
        'accuracy_m': 12.0,
      });
    });

    testWidgets('bị từ chối hẳn: lời báo + nút mở Cài đặt; Huỷ không gửi', (
      tester,
    ) async {
      final service = _Location(
        const DeviceLocationResult.failure(DeviceLocationProblem.deniedForever),
      );
      final sent = <MessageLocation>[];
      await pumpChatRoom(
        tester,
        messages: const [],
        allowLocation: true,
        onSendLocation: sent.add,
        overrides: [deviceLocationServiceProvider.overrideWithValue(service)],
      );
      await tester.tap(find.byKey(const Key('chat_composer_attach')));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.byKey(const Key('chat_composer_location')),
        find.byType(SingleChildScrollView).last,
        const Offset(0, -200),
      );
      await tester.tap(find.byKey(const Key('chat_composer_location')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('location_error')), findsOneWidget);
      await tester.tap(find.byKey(const Key('location_open_settings')));
      await tester.pump();
      expect(service.appSettings, 1);
      service.result = const DeviceLocationResult.failure(
        DeviceLocationProblem.timeout,
      );
      await tester.tap(find.byKey(const Key('location_retry')));
      await tester.pumpAndSettle();
      expect(service.calls, 2);
      await tester.tap(find.byKey(const Key('location_cancel')));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
    });

    testWidgets('thiếu cờ thì menu không có mục Vị trí', (tester) async {
      await pumpChatRoom(tester, messages: const []);
      await tester.tap(find.byKey(const Key('chat_composer_attach')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat_composer_location')), findsNothing);
    });
  });
}
