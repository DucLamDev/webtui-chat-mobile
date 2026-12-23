import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:webtui_chat/features/conversations/presentation/controllers/message_file_saver.dart';

/// Lưu tệp của tin nhắn về máy qua kênh nền tảng `webtui/downloads`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('webtui/downloads');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late Directory temp;
  late File cached;

  void answer(Object? Function(MethodCall call) reply) =>
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return reply(call);
      });

  setUp(() async {
    calls.clear();
    temp = await Directory.systemTemp.createTemp('message-file-saver-');
    cached = await File('${temp.path}/3f9c.pdf').writeAsString('nội dung');
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await temp.delete(recursive: true);
  });

  const android = PlatformMessageFileSaver(platform: TargetPlatform.android);
  const ios = PlatformMessageFileSaver(platform: TargetPlatform.iOS);

  test('Android: chép vào thư mục Tải về, mang tên gốc và đúng loại', () async {
    answer((_) => true);
    final result = await android.save(cached, name: '../Hợp đồng 2026.pdf');
    expect(result, MessageFileSaveResult.saved);
    expect(calls.single.method, 'saveToDownloads');
    expect(calls.single.arguments, {
      'path': cached.path,
      'name': 'Hợp đồng 2026.pdf',
      'mime': 'application/pdf',
    });
  });

  test('Android dưới 10 không lưu thẳng được; kênh lỗi thì báo lỗi', () async {
    answer((_) => false);
    expect(
      await android.save(cached, name: 'a.pdf'),
      MessageFileSaveResult.unsupported,
    );
    answer((_) => throw PlatformException(code: 'SAVE_FAILED'));
    expect(
      await android.save(cached, name: 'a.pdf'),
      MessageFileSaveResult.failed,
    );
  });

  test('iPhone: chia sẻ bản mang tên gốc, nằm cạnh bản trong kho', () async {
    answer((_) => null);
    // Lưu hai lần: lần sau ghi đè, không sinh thêm bản.
    for (var i = 0; i < 2; i++) {
      expect(
        await ios.save(cached, name: '../../Hợp đồng 2026.pdf'),
        MessageFileSaveResult.shared,
      );
    }
    expect(calls.map((call) => call.method), ['shareFile', 'shareFile']);
    final shared = File((calls.last.arguments as Map)['path'] as String);
    expect(path.basename(shared.path), 'Hợp đồng 2026.pdf');
    expect(path.isWithin(temp.path, shared.path), isTrue);
    expect(await shared.readAsString(), 'nội dung');
    expect(shared.parent.listSync(), hasLength(1));
    expect(cached.existsSync(), isTrue);
  });
}
