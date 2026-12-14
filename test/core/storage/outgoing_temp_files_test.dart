import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:webtui_chat/core/storage/outgoing_temp_files.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('outgoing-temp-');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  File touch(String relative) => File(p.join(temp.path, relative))
    ..createSync(recursive: true)
    ..writeAsStringSync('x');

  test('mở app: xoá ảnh đại diện đã cắt và video đã nén, giữ ghi âm', () async {
    final avatar = touch('avatar_1733650000000000.png');
    final video = touch(p.join(compressedVideoFolderName, 'abc.mp4'));
    // Ghi âm vừa thu: hàng chờ gửi còn giữ đường dẫn, không được xoá.
    final voice = touch('voice_1733650000000.m4a');
    final other = touch('avatar_backup.png');

    await clearOutgoingTempFiles(temp);

    expect(avatar.existsSync(), isFalse);
    expect(video.existsSync(), isFalse);
    expect(voice.existsSync(), isTrue);
    expect(other.existsSync(), isTrue);
  });

  test('chỉ xoá ảnh đại diện do app tạo', () async {
    final avatar = touch('avatar_42.png');
    final userFile = touch('photo.png');

    await discardPickedAvatarFile(userFile.path);
    expect(userFile.existsSync(), isTrue);

    await discardPickedAvatarFile(avatar.path);
    expect(avatar.existsSync(), isFalse);

    // Đã xoá rồi: không ném lỗi.
    await discardPickedAvatarFile(avatar.path);
  });
}
