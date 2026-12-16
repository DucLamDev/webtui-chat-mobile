import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/features/conversations/application/sticker_location_policy.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_location.dart';
import 'package:webtui_chat/features/conversations/domain/entities/message_sticker.dart';

ChatMessage _message(Map<String, Object?> metadata, {DateTime? deletedAt}) =>
    ChatMessage(
      id: 'm1',
      workspaceId: 'ws',
      channelId: 'ch',
      kind: 'text',
      body: 'x',
      createdAt: DateTime(2026, 12, 16),
      metadata: metadata,
      deletedAt: deletedAt,
    );

void main() {
  group('danh mục nhãn dán', () {
    test('đủ 16 nhãn khớp từng ảnh trong assets, đúng thứ tự máy chủ', () {
      final files =
          Directory('assets/stickers/meo-cam')
              .listSync()
              .whereType<File>()
              .map((file) => file.uri.pathSegments.last)
              .toList()
            ..sort();
      final ids = catFoxStickers.map((s) => s.id).toList();
      expect(ids.length, 16);
      expect(ids.toSet().length, 16, reason: 'mã không trùng');
      expect(files, [
        for (final id in [...ids]..sort()) '$id.webp',
      ]);
      expect(ids, [
        'xin-chao',
        'ok',
        'cam-on',
        'xin-loi',
        'tuyet-voi',
        'co-len',
        'haha',
        'khoc',
        'yeu-thuong',
        'gian',
        'ngac-nhien',
        'ngu-ngon',
        'dang-lam-viec',
        'ca-phe',
        'chuc-mung',
        'cho-chut',
      ]);
      expect(catFoxStickers[7].viLabel, 'Buồn quá');
      expect(catFoxStickers.every((s) => s.pack == 'meo-cam'), isTrue);
      for (final sticker in catFoxStickers) {
        expect(File(sticker.assetPath).existsSync(), isTrue);
      }
    });

    test('bộ Bông và Mèo Tũn: 24 nhãn, đủ ảnh động và ảnh đứng yên', () {
      expect(stickerPacks.map((p) => p.id), ['meo-cam', 'bong', 'meo-tun']);
      final pubspec = File('pubspec.yaml').readAsStringSync();
      for (final pack in stickerPacks.skip(1)) {
        final ids = pack.stickers.map((s) => s.id).toList()..sort();
        expect(ids.toSet().length, 24, reason: pack.id);
        for (final folder in ['', 'tinh/']) {
          final path = 'assets/stickers/${pack.id}/$folder';
          final files =
              Directory(path)
                  .listSync()
                  .whereType<File>()
                  .map((file) => file.uri.pathSegments.last)
                  .toList()
                ..sort();
          expect(files, [for (final id in ids) '$id.webp']);
          expect(pubspec, contains('- $path\n'));
        }
        for (final sticker in pack.stickers) {
          expect(sticker.pack, pack.id);
          expect(findSticker(pack.id, sticker.id), same(sticker));
        }
      }
      expect(findSticker('bong', 'haha')?.pack, 'bong');
      expect(findSticker('meo-cam', 'haha')?.pack, 'meo-cam');
      expect(findSticker('bong', 'xin-chao'), isNull);
    });

    test('pubspec khai thư mục assets/stickers/meo-cam/', () {
      expect(
        File('pubspec.yaml').readAsStringSync(),
        contains('- assets/stickers/meo-cam/'),
      );
    });

    test('metadata gửi đi chỉ có gói và mã', () {
      expect(stickerSendMetadata(catFoxStickers[2]), {
        'sticker': {'pack': 'meo-cam', 'id': 'cam-on'},
      });
    });
  });

  group('đọc metadata.sticker', () {
    test('đủ trường, trường lạ bị bỏ qua', () {
      final message = _message({
        'sticker': {'pack': 'meo-cam', 'id': 'ok', 'label': 'OK', 'extra': 1},
        'khac': true,
      });
      final sticker = message.sticker!;
      expect(sticker.label, 'OK');
      expect(sticker.definition?.assetPath, 'assets/stickers/meo-cam/ok.webp');
      expect(message.hasStickerOrLocation, isTrue);
    });

    test('gói / mã lạ: có metadata nhưng không có ảnh (hiện chữ body)', () {
      final sticker = _message({
        'sticker': {'pack': 'moi', 'id': 'la', 'label': 'Lạ'},
      }).sticker!;
      expect(sticker.definition, isNull);
    });

    test('thiếu trường / sai kiểu / tin đã xoá thì không có nhãn dán', () {
      expect(_message({}).sticker, isNull);
      expect(
        _message({
          'sticker': {'pack': 'meo-cam'},
        }).sticker,
        isNull,
      );
      expect(
        _message({
          'sticker': {'pack': 1, 'id': 2},
        }).sticker,
        isNull,
      );
      expect(_message({'sticker': 'abc'}).sticker, isNull);
      expect(
        _message({
          'sticker': {'pack': 'meo-cam', 'id': 'ok'},
        }, deletedAt: DateTime(2026, 12, 17)).sticker,
        isNull,
      );
    });
  });

  group('đọc metadata.location', () {
    test('đủ trường: toạ độ rút gọn 5 chữ số, độ chính xác, nhãn', () {
      final location = _message({
        'location': {
          'lat': 21.028511,
          'lng': 105.804817,
          'accuracy_m': 12.4,
          'label': ' Văn phòng ',
          'khac': 1,
        },
      }).location!;
      expect(location.shortCoordinates, '21.02851, 105.80482');
      expect(location.accuracyText, '± 12 m');
      expect(location.label, 'Văn phòng');
    });

    test('đường dẫn bản đồ dựng từ toạ độ trong metadata, không từ body', () {
      final message = ChatMessage(
        id: 'm',
        workspaceId: 'ws',
        channelId: 'ch',
        kind: 'text',
        body: 'Vị trí: https://doc-hai.example/x',
        createdAt: DateTime(2026, 12, 16),
        metadata: const {
          'location': {'lat': 21.0285, 'lng': 105.8048},
        },
      );
      final uri = message.location!.mapUri;
      expect(uri.host, 'www.google.com');
      expect(uri.path, '/maps');
      expect(uri.queryParameters['q'], '21.0285,105.8048');
      expect(uri.toString(), isNot(contains('doc-hai')));
    });

    test('thiếu độ chính xác / nhãn vẫn đọc được; số nguyên cũng được', () {
      final location = _message({
        'location': {'lat': 10, 'lng': -20},
      }).location!;
      expect(location.accuracyText, isNull);
      expect(location.label, isEmpty);
      expect(location.latitude, 10.0);
      expect(location.mapUri.queryParameters['q'], '10,-20');
    });

    test('toạ độ ngoài khoảng, sai kiểu, thiếu trường thì bỏ (hiện body)', () {
      for (final bad in <Object?>[
        {'lat': 91, 'lng': 0},
        {'lat': 0, 'lng': 181},
        {'lat': '1', 'lng': '2'},
        {'lat': 1},
        'abc',
        null,
        {'lat': double.nan, 'lng': 0},
      ]) {
        expect(_message({'location': bad}).location, isNull, reason: '$bad');
      }
    });

    test('độ chính xác ngoài 0–100000 thì bỏ, không bỏ cả vị trí', () {
      final location = _message({
        'location': {'lat': 1, 'lng': 2, 'accuracy_m': 200000},
      }).location!;
      expect(location.accuracyMeters, isNull);
    });

    test('metadata gửi đi: cắt nhãn 120 ký tự, độ chính xác trong khoảng', () {
      final location = MessageLocation(
        latitude: 21.0285,
        longitude: 105.8048,
        accuracyMeters: 8.5,
        label: 'a' * 200,
      );
      final sent = location.toSendMetadata()['location']! as Map;
      expect((sent['label'] as String).length, 120);
      expect(sent['lat'], 21.0285);
      expect(sent['lng'], 105.8048);
      expect(sent['accuracy_m'], 8.5);
      expect(
        location.sendBody,
        startsWith('Vị trí: https://www.google.com/maps?q='),
      );
      expect(location.sendBody, contains('21.0285,105.8048'));
      final bare = const MessageLocation(latitude: 1, longitude: 2);
      expect((bare.toSendMetadata()['location']! as Map).keys, ['lat', 'lng']);
    });
  });

  group('chữ xem trước một dòng', () {
    test('đúng dạng chữ máy chủ ghi cho tin vị trí thì thành "Vị trí"', () {
      for (final body in [
        'Vị trí: https://www.google.com/maps?q=21.0285,105.8048',
        'Vị trí: https://www.google.com/maps?q=-33.8688,151.2093',
        'Vị trí: https://www.google.com/maps?q=1,-2',
        '  Vị trí: https://www.google.com/maps?q=10.5,20  ',
      ]) {
        expect(messagePreviewText(body), 'Vị trí', reason: body);
      }
      // Chữ app gửi kèm cũng cùng dạng.
      const location = MessageLocation(latitude: 21.0285, longitude: 105.8048);
      expect(messagePreviewText(location.sendBody), 'Vị trí');
    });

    test('chữ người dùng gõ có liên kết bản đồ thì giữ nguyên', () {
      for (final body in [
        'Gặp ở đây nhé https://www.google.com/maps?q=21.0285,105.8048',
        'Vị trí: https://www.google.com/maps?q=21.0285,105.8048 cổng sau',
        'Vị trí: https://evil.example/maps?q=21.0285,105.8048',
        '[Nhãn dán] Mèo Cam cảm ơn',
        'Xin chào',
      ]) {
        expect(messagePreviewText(body), body, reason: body);
      }
    });

    test('có metadata.location hợp lệ thì "Vị trí" dù body khác', () {
      expect(
        messagePreviewText(
          'x',
          metadata: const {
            'location': {'lat': 21.0285, 'lng': 105.8048},
          },
        ),
        'Vị trí',
      );
      expect(
        _message(const {
          'location': {'lat': 21.0285, 'lng': 105.8048},
        }).previewText,
        'Vị trí',
      );
      // Tin đã xoá: giữ body (nơi gọi tự hiện "đã thu hồi").
      expect(
        _message(const {
          'location': {'lat': 21.0285, 'lng': 105.8048},
        }, deletedAt: DateTime(2026, 12, 16)).previewText,
        'x',
      );
      expect(_message(const {}).previewText, 'x');
    });
  });

  group('chính sách hiển thị / lỗi', () {
    test('thiếu cờ, kênh mã hoá hoặc tin bí mật thì ẩn', () {
      expect(stickerLocationAvailable(serverFlag: true), isTrue);
      expect(stickerLocationAvailable(serverFlag: false), isFalse);
      expect(
        stickerLocationAvailable(serverFlag: true, encryptedChannel: true),
        isFalse,
      );
      expect(
        stickerLocationAvailable(serverFlag: true, secretMode: true),
        isFalse,
      );
    });

    test('mất mạng báo rõ; 400 hiện lời chung, lỗi khác giữ lời máy chủ', () {
      expect(
        richMessageSendFailureText(
          const Failure(kind: FailureKind.network, message: 'x'),
        ),
        'Không gửi được khi mất mạng.',
      );
      expect(
        richMessageSendFailureText(
          const Failure(kind: FailureKind.timeout, message: 'x'),
        ),
        startsWith('Chưa chắc tin đã gửi được. Kiểm tra lại'),
      );
      expect(
        richMessageSendFailureText(
          const Failure(kind: FailureKind.validation, message: 'invalid'),
        ),
        isNot(contains('invalid')),
      );
      expect(
        richMessageSendFailureText(
          const Failure(kind: FailureKind.server, message: 'Lỗi máy chủ.'),
        ),
        'Lỗi máy chủ.',
      );
    });
  });
}
