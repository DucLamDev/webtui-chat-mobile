import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart';
import 'package:webtui_chat/core/storage/encrypted_media_file.dart';
import 'package:webtui_chat/core/storage/media_disk_cache.dart';

const _marker = 'TEP-DINH-KEM-BI-MAT-91c2';

Uint8List _hex(String value) => Uint8List.fromList([
  for (var i = 0; i < value.length; i += 2)
    int.parse(value.substring(i, i + 2), radix: 16),
]);

String _toHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List _key(int seed) =>
    Uint8List.fromList(List<int>.generate(32, (i) => (i * 7 + seed) & 0xff));

/// Bản rõ dài [length] byte có [_marker] ở đầu, giữa và cuối.
Uint8List _plain(int length) {
  final bytes = Uint8List(length);
  for (var i = 0; i < length; i++) {
    bytes[i] = (i * 31 + 5) & 0xff;
  }
  final marker = utf8.encode(_marker);
  for (final offset in [0, length ~/ 2, length - marker.length]) {
    if (offset >= 0 && offset + marker.length <= length) {
      bytes.setAll(offset, marker);
    }
  }
  return bytes;
}

bool _containsMarker(List<int> bytes) => latin1.decode(bytes).contains(_marker);

/// Dựng tệp mã hoá theo đúng định dạng v1 (đặc tả trong
/// `encrypted_media_file.dart`) nhưng cho phép đặt cờ "khối cuối" tuỳ ý, để
/// kiểm cờ này thật sự được xác thực (không chỉ nhờ độ dài trong đầu tệp).
Uint8List _forge(
  Uint8List masterKey,
  List<Uint8List> chunks, {
  required int declaredLength,
  required List<bool> lastFlags,
}) {
  final header = Uint8List(MediaFileCipher.headerLength)
    ..setAll(0, [0x57, 0x54, 0x45, 0x4d])
    ..[4] = 1;
  for (var i = 0; i < 16; i++) {
    header[8 + i] = i * 13 + 1;
  }
  ByteData.sublistView(header).setUint64(24, declaredLength);
  final fileKey = Uint8List.fromList(
    crypto.Hmac(crypto.sha256, masterKey).convert([
      ...utf8.encode('webtui-media-file-v1'),
      0,
      ...header.sublist(8, 24),
    ]).bytes,
  );
  final out = BytesBuilder()..add(header);
  for (var index = 0; index < chunks.length; index++) {
    final nonce = Uint8List(12);
    ByteData.sublistView(nonce).setUint64(4, index);
    final aad = Uint8List(MediaFileCipher.headerLength + 1)
      ..setAll(0, header)
      ..[MediaFileCipher.headerLength] = lastFlags[index] ? 1 : 0;
    final cipher = ChaCha20Poly1305(ChaCha7539Engine(), Poly1305())
      ..init(true, AEADParameters(KeyParameter(fileKey), 128, nonce, aad));
    final input = chunks[index];
    final sealed = Uint8List(cipher.getOutputSize(input.length));
    final written = cipher.processBytes(input, 0, input.length, sealed, 0);
    cipher.doFinal(sealed, written);
    out.add(sealed);
  }
  return out.takeBytes();
}

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('encrypted-media-');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('ChaCha20-Poly1305 của pointycastle khớp RFC 8439 (2.8.2)', () {
    final cipher = ChaCha20Poly1305(ChaCha7539Engine(), Poly1305())
      ..init(
        true,
        AEADParameters(
          KeyParameter(
            _hex(
              '808182838485868788898a8b8c8d8e8f'
              '909192939495969798999a9b9c9d9e9f',
            ),
          ),
          128,
          _hex('070000004041424344454647'),
          _hex('50515253c0c1c2c3c4c5c6c7'),
        ),
      );
    final plain = Uint8List.fromList(
      utf8.encode(
        'Ladies and Gentlemen of the class of \'99: If I could offer you '
        'only one tip for the future, sunscreen would be it.',
      ),
    );
    final sealed = Uint8List(cipher.getOutputSize(plain.length));
    final written = cipher.processBytes(plain, 0, plain.length, sealed, 0);
    cipher.doFinal(sealed, written);
    expect(_toHex(sealed.sublist(0, 16)), 'd31a8d34648e60db7b86afbc53ef7ec2');
    expect(
      _toHex(sealed.sublist(sealed.length - 16)),
      '1ae10b594f09e26a7e902ecbd0600691',
    );
  });

  test('bytes: mã hoá / giải mã đúng, không lộ bản rõ', () async {
    final cipher = MediaFileCipher(_key(1));
    for (final length in [
      0,
      1,
      MediaFileCipher.chunkSize,
      MediaFileCipher.chunkSize * 2 + 17,
    ]) {
      final plain = _plain(length);
      final sealed = await cipher.encryptBytes(plain);
      expect(sealed.length, MediaFileCipher.encryptedLength(length));
      if (length > _marker.length) expect(_containsMarker(sealed), isFalse);
      expect(await cipher.decryptBytes(sealed), plain);
    }
    // Cùng bản rõ, hai lần mã hoá ra hai bản mã khác nhau (muối riêng).
    final plain = _plain(100);
    expect(
      await cipher.encryptBytes(plain),
      isNot(await cipher.encryptBytes(plain)),
    );
  });

  test('tệp: bị sửa, cắt cụt hay sai khoá đều bị phát hiện', () async {
    final cipher = MediaFileCipher(_key(1));
    final source = File(p.join(temp.path, 'plain.bin'))
      ..writeAsBytesSync(_plain(MediaFileCipher.chunkSize * 3 + 5));
    final sealed = File(p.join(temp.path, 'sealed.bin'));
    await cipher.encryptFile(source, sealed);
    expect(_containsMarker(sealed.readAsBytesSync()), isFalse);
    expect(await MediaFileCipher.plaintextLength(sealed), source.lengthSync());

    final out = File(p.join(temp.path, 'out.bin'));
    await cipher.decryptFile(sealed, out);
    expect(out.readAsBytesSync(), source.readAsBytesSync());

    Future<void> expectRejected(Uint8List bytes, MediaFileCipher using) async {
      final bad = File(p.join(temp.path, 'bad.bin'))..writeAsBytesSync(bytes);
      final target = File(p.join(temp.path, 'bad-out.bin'));
      await expectLater(
        using.decryptFile(bad, target),
        throwsA(isA<MediaFileCorruptException>()),
      );
      expect(target.existsSync(), isFalse);
      // Không để lại tệp dở.
      expect(
        temp.listSync().whereType<File>().where(
          (f) => p.basename(f.path).startsWith('bad-out.bin'),
        ),
        isEmpty,
      );
    }

    final original = sealed.readAsBytesSync();
    final flipped = Uint8List.fromList(original);
    flipped[MediaFileCipher.headerLength + 70000] ^= 1;
    await expectRejected(flipped, cipher);

    // Bỏ khối cuối và sửa độ dài trong đầu tệp cho khớp: vẫn bị phát hiện
    // (khối kế cuối không mang cờ "khối cuối", đầu tệp nằm trong AAD).
    final chunkWithTag = MediaFileCipher.chunkSize + MediaFileCipher.tagLength;
    final truncated = Uint8List.fromList(
      original.sublist(0, MediaFileCipher.headerLength + chunkWithTag * 3),
    );
    ByteData.sublistView(
      truncated,
    ).setUint64(24, MediaFileCipher.chunkSize * 3);
    await expectRejected(truncated, cipher);

    await expectRejected(original, MediaFileCipher(_key(2)));

    // Tráo khối 0 và khối 1 (đầu tệp giữ nguyên): nonce theo số khối nên bị
    // phát hiện.
    final swapped = Uint8List.fromList(original);
    const h = MediaFileCipher.headerLength;
    swapped.setRange(h, h + chunkWithTag, original, h + chunkWithTag);
    swapped.setRange(h + chunkWithTag, h + chunkWithTag * 2, original, h);
    await expectRejected(swapped, cipher);
  });

  test('cờ "khối cuối" được xác thực (đầu tệp đúng, chỉ sai cờ)', () async {
    final master = _key(6);
    final cipher = MediaFileCipher(master);
    final chunk = _plain(MediaFileCipher.chunkSize);

    // Đối chứng: dựng đúng định dạng thì giải được (cách dựng khớp mã thật).
    final good = _forge(
      master,
      [chunk],
      declaredLength: chunk.length,
      lastFlags: [true],
    );
    expect(await cipher.decryptBytes(good), chunk);

    // Khối 0 của một tệp dài hơn (cờ = không phải khối cuối) đem dùng như tệp
    // một khối, đầu tệp khai đúng độ dài: phải bị từ chối nhờ cờ.
    final cut = _forge(
      master,
      [chunk],
      declaredLength: chunk.length,
      lastFlags: [false],
    );
    await expectLater(
      cipher.decryptBytes(cut),
      throwsA(isA<MediaFileCorruptException>()),
    );
    final file = File(p.join(temp.path, 'cut.bin'))..writeAsBytesSync(cut);
    await expectLater(
      cipher.decryptFile(file, File(p.join(temp.path, 'cut-out.bin'))),
      throwsA(isA<MediaFileCorruptException>()),
    );
  });

  group('kho tệp đã tải có mã hoá', () {
    late Directory root;
    late Directory plainRoot;

    MediaDiskCache cache({
      MediaFileCipher? cipher,
      bool keyUnavailable = false,
      DateTime Function()? now,
      int plainMaxBytes = 512 * 1024 * 1024,
    }) {
      final using = cipher ?? MediaFileCipher(_key(3));
      return MediaDiskCache(
        root: () async => root,
        plainRoot: () async => plainRoot,
        cipher: () async {
          if (keyUnavailable) throw StateError('database not open');
          return using;
        },
        now: now,
        plainMaxBytes: plainMaxBytes,
      );
    }

    List<File> plainFiles() => plainRoot.existsSync()
        ? plainRoot.listSync(recursive: true).whereType<File>().toList()
        : const [];

    Future<File> Function(File) downloader(Uint8List content) => (into) async {
      await into.parent.create(recursive: true);
      return into..writeAsBytesSync(content);
    };

    setUp(() {
      root = Directory(p.join(temp.path, 'webtui-attachments-v2'));
      plainRoot = Directory(p.join(temp.path, 'webtui-open-v1'));
    });

    test('tệp tải về lưu bản mã, mở ra bản rõ ở thư mục tạm riêng', () async {
      final content = _plain(MediaFileCipher.chunkSize + 123);
      final target = File(p.join(root.path, 'scope', 'cache', 'a', 'f.pdf'));
      var downloads = 0;
      Future<File> download(File into) async {
        downloads += 1;
        await into.parent.create(recursive: true);
        return into..writeAsBytesSync(content);
      }

      final kho = cache();
      final opened = await kho.ensureFile(
        target,
        expectedBytes: content.length,
        download: download,
      );
      expect(p.isWithin(plainRoot.path, opened.path), isTrue);
      expect(p.extension(opened.path), '.pdf');
      expect(opened.readAsBytesSync(), content);
      expect(_containsMarker(target.readAsBytesSync()), isFalse);
      expect(await kho.contains(target, expectedBytes: content.length), isTrue);

      // Đóng app: bản rõ bị xoá, kho bản mã còn.
      await kho.clearPlaintextCopies();
      expect(plainRoot.existsSync(), isFalse);
      expect(target.existsSync(), isTrue);

      // Mở lại (lần chạy sau): giải từ kho, không tải lại.
      final again = await cache().ensureFile(
        target,
        expectedBytes: content.length,
        download: download,
      );
      expect(again.readAsBytesSync(), content);
      expect(downloads, 1);

      // Mọi tệp dưới gốc kho là bản mã.
      for (final file in root.listSync(recursive: true).whereType<File>()) {
        expect(_containsMarker(file.readAsBytesSync()), isFalse);
      }
    });

    test('ảnh nhỏ (bytes) lưu bản mã, đọc lại đúng', () async {
      final content = _plain(4000);
      final target = File(p.join(root.path, 'scope', 'cache', 'a', 'i.jpg'));
      var downloads = 0;
      Future<Uint8List> download() async {
        downloads += 1;
        return content;
      }

      expect(
        await cache().ensureBytes(target, maxBytes: 10000, download: download),
        content,
      );
      expect(_containsMarker(target.readAsBytesSync()), isFalse);
      expect(
        await cache().ensureBytes(target, maxBytes: 10000, download: download),
        content,
      );
      expect(downloads, 1);
      expect(plainRoot.existsSync(), isFalse);
    });

    test('tệp chữ thường của bản cũ bị xoá, không dùng lại', () async {
      final legacy = File(p.join(root.path, 'scope', 'cache', 'a', 'old.mp4'))
        ..createSync(recursive: true)
        ..writeAsStringSync('video cũ $_marker');
      final other = File(p.join(root.path, 'scope', 'cache', 'a', 'b.ogg'))
        ..writeAsStringSync('ghi âm cũ $_marker');

      expect(await cache().lookup(legacy), isNull);
      expect(legacy.existsSync(), isFalse);

      // Lần dọn đầu tiên quét hết tệp chữ thường còn lại.
      final kho = cache();
      await kho.trim();
      expect(other.existsSync(), isFalse);
    });

    test('khoá khác (kho khoá mất) thì tệp kho bị bỏ, tải lại', () async {
      final target = File(p.join(root.path, 'scope', 'cache', 'a', 'v.mp4'));
      await cache(cipher: MediaFileCipher(_key(4))).ensureFile(
        target,
        download: (into) async => into..writeAsBytesSync(_plain(500)),
      );
      // Lần chạy sau (bản rõ đã bị xoá), khoá gốc đã khác.
      final next = cache(cipher: MediaFileCipher(_key(5)));
      await next.clearPlaintextCopies();
      expect(await next.lookup(target), isNull);
      expect(target.existsSync(), isFalse);
    });

    test('tải ngầm (keepPlainCopy: false) không để lại bản rõ', () async {
      final content = _plain(MediaFileCipher.chunkSize + 9);
      final target = File(p.join(root.path, 'scope', 'cache', 'a', 'bg.mp4'));
      final kho = cache();
      final stored = await kho.ensureFile(
        target,
        expectedBytes: content.length,
        keepPlainCopy: false,
        download: downloader(content),
      );
      expect(stored.path, target.path);
      expect(_containsMarker(target.readAsBytesSync()), isFalse);
      expect(plainFiles(), isEmpty);
      // Mở sau đó: giải từ kho, không tải lại.
      final opened = await kho.ensureFile(
        target,
        expectedBytes: content.length,
        download: (_) => fail('must not download again'),
      );
      expect(opened.readAsBytesSync(), content);
    });

    test('chưa có khoá: tải thẳng, không lưu kho, không báo lỗi', () async {
      final content = _plain(3000);
      final fileTarget = File(
        p.join(root.path, 'scope', 'cache', 'a', 'f.pdf'),
      );
      final kho = cache(keyUnavailable: true);
      final opened = await kho.ensureFile(
        fileTarget,
        download: downloader(content),
      );
      expect(opened.readAsBytesSync(), content);
      expect(fileTarget.existsSync(), isFalse);

      final imageTarget = File(
        p.join(root.path, 'scope', 'cache', 'a', 'i.jpg'),
      );
      expect(
        await kho.ensureBytes(
          imageTarget,
          maxBytes: 10000,
          download: () async => content,
        ),
        content,
      );
      expect(imageTarget.existsSync(), isFalse);

      // Tệp kho có sẵn (lưu lúc còn khoá) mà nay chưa đọc được khoá: coi như
      // không có, không xoá, không ném.
      await cache().ensureBytes(
        imageTarget,
        maxBytes: 10000,
        download: () async => content,
      );
      expect(imageTarget.existsSync(), isTrue);
      expect(await kho.lookup(imageTarget), isNull);
      expect(imageTarget.existsSync(), isTrue);
      await expectLater(
        kho.ensureFile(
          File(p.join(root.path, 'scope', 'cache', 'a', 'bg.mp4')),
          keepPlainCopy: false,
          download: (_) => fail('must not download without a key'),
        ),
        throwsA(isA<MediaCacheUnavailableException>()),
      );
    });

    test('tệp kho hết hạn bị dọn thì bản rõ đi theo', () async {
      final content = _plain(2000);
      final target = File(p.join(root.path, 'scope', 'cache', 'a', 'v.ogg'));
      final opened = await cache().ensureFile(
        target,
        download: downloader(content),
      );
      expect(opened.existsSync(), isTrue);

      final later = DateTime.now().add(const Duration(days: 8));
      final result = await cache(now: () => later).trim();
      expect(result.deletedFiles, 1);
      expect(target.existsSync(), isFalse);
      expect(opened.existsSync(), isFalse);
    });

    test('bản rõ không dùng quá 1 giờ bị xoá, tệp kho còn', () async {
      final content = _plain(2000);
      final target = File(p.join(root.path, 'scope', 'cache', 'a', 'w.ogg'));
      final opened = await cache().ensureFile(
        target,
        download: downloader(content),
      );

      final soon = DateTime.now().add(const Duration(minutes: 30));
      await cache(now: () => soon).trimPlaintextCopies();
      expect(opened.existsSync(), isTrue);

      final later = DateTime.now().add(const Duration(hours: 2));
      await cache(now: () => later).trim();
      expect(opened.existsSync(), isFalse);
      expect(target.existsSync(), isTrue);
    });

    test(
      'dọn bản rõ chạy chồng với lượt mở lại: không xoá tệp vừa trả',
      () async {
        final content = _plain(MediaFileCipher.chunkSize + 77);
        final target = File(p.join(root.path, 'scope', 'cache', 'a', 'c.mp4'));
        final kho = cache();
        final opened = await kho.ensureFile(
          target,
          download: downloader(content),
        );
        await kho.pendingTrim;
        for (var round = 0; round < 10; round++) {
          // Bản rõ đã quá 1 giờ không dùng: lượt dọn sẽ xoá nếu chưa ai mở.
          opened.setLastModifiedSync(
            DateTime.now().subtract(const Duration(hours: 2)),
          );
          final trimFirst = round.isEven;
          final results = await Future.wait<Object?>([
            if (trimFirst) kho.trimPlaintextCopies(),
            kho.lookup(target),
            if (!trimFirst) kho.trimPlaintextCopies(),
          ]);
          final returned = results.whereType<File>().single;
          expect(returned.path, opened.path);
          expect(returned.existsSync(), isTrue, reason: 'lượt $round');
          expect(returned.readAsBytesSync(), content);
        }
      },
    );

    test(
      'dọn thư mục rỗng chạy chồng với lượt giải mã vào thư mục đó',
      () async {
        final content = _plain(3000);
        final target = File(p.join(root.path, 'scope', 'cache', 'b', 'd.pdf'));
        await cache().ensureFile(target, download: downloader(content));
        // Đồng hồ của kho đi trước 2 giờ: thư mục bản rõ rỗng coi là cũ.
        final kho = cache(
          now: () => DateTime.now().add(const Duration(hours: 2)),
        );
        final plain = await kho.plainCopyFor(target);
        for (var round = 0; round < 10; round++) {
          if (plain.existsSync()) plain.deleteSync();
          plain.parent.createSync(recursive: true);
          final trimFirst = round.isEven;
          final results = await Future.wait<Object?>([
            if (trimFirst) kho.trimPlaintextCopies(),
            kho.lookup(target),
            if (!trimFirst) kho.trimPlaintextCopies(),
          ]);
          final returned = results.whereType<File>().single;
          expect(returned.existsSync(), isTrue, reason: 'lượt $round');
          expect(returned.readAsBytesSync(), content);
        }
      },
    );

    test('bản rõ vượt giới hạn dung lượng: xoá bản cũ nhất', () async {
      final content = _plain(4000);
      final older = File(p.join(root.path, 'scope', 'cache', 'a', '1.pdf'));
      final newer = File(p.join(root.path, 'scope', 'cache', 'a', '2.pdf'));
      final kho = cache(plainMaxBytes: 6000);
      final first = await kho.ensureFile(older, download: downloader(content));
      await kho.pendingTrim;
      first.setLastModifiedSync(
        DateTime.now().subtract(const Duration(minutes: 20)),
      );
      final second = await kho.ensureFile(newer, download: downloader(content));
      await kho.pendingTrim;
      await kho.trimPlaintextCopies();
      expect(first.existsSync(), isFalse);
      expect(second.existsSync(), isTrue);
      expect(older.existsSync(), isTrue);
    });

    test(
      'bản rõ vừa mở lớn hơn cả giới hạn: không bị xoá, quá 15 phút mới xoá',
      () async {
        // Như mở một video 600 MB khi giới hạn là 512 MB.
        final content = _plain(4000);
        final target = File(
          p.join(root.path, 'scope', 'cache', 'a', 'big.mp4'),
        );
        final kho = cache(plainMaxBytes: 3000);
        final opened = await kho.ensureFile(
          target,
          download: downloader(content),
        );
        await kho.pendingTrim;
        await kho.trimPlaintextCopies();
        expect(opened.existsSync(), isTrue);
        expect(opened.readAsBytesSync(), content);

        // Mở lại (giải từ kho): vẫn còn, không tải lại.
        final reopened = await kho.ensureFile(
          target,
          download: (_) => fail('must not download again'),
        );
        await kho.pendingTrim;
        await kho.trimPlaintextCopies();
        expect(reopened.path, opened.path);
        expect(reopened.readAsBytesSync(), content);

        // Không dùng quá 15 phút mà tổng vẫn vượt giới hạn: xoá như thường.
        final later = DateTime.now().add(
          MediaDiskCache.plainRecentAge + const Duration(minutes: 1),
        );
        await cache(
          plainMaxBytes: 3000,
          now: () => later,
        ).trimPlaintextCopies();
        expect(opened.existsSync(), isFalse);
        expect(target.existsSync(), isTrue);
      },
    );

    test('hai bản rõ vừa mở cùng vượt giới hạn: không xoá bản nào', () async {
      final content = _plain(4000);
      final kho = cache(plainMaxBytes: 6000);
      final first = await kho.ensureFile(
        File(p.join(root.path, 'scope', 'cache', 'a', '3.mp4')),
        download: downloader(content),
      );
      await kho.pendingTrim;
      final second = await kho.ensureFile(
        File(p.join(root.path, 'scope', 'cache', 'a', '4.mp4')),
        download: downloader(content),
      );
      await kho.pendingTrim;
      await kho.trimPlaintextCopies();
      expect(first.existsSync(), isTrue);
      expect(second.existsSync(), isTrue);
    });

    test(
      'bản rõ cũ được mở lại thì tính là vừa dùng, không bị bản mới đẩy ra',
      () async {
        final content = _plain(4000);
        final olderTarget = File(
          p.join(root.path, 'scope', 'cache', 'a', '5.mp4'),
        );
        final kho = cache(plainMaxBytes: 6000);
        final first = await kho.ensureFile(
          olderTarget,
          download: downloader(content),
        );
        await kho.pendingTrim;
        first.setLastModifiedSync(
          DateTime.now().subtract(const Duration(minutes: 20)),
        );
        // Đang phát lại video cũ: lượt mở lại đánh dấu vừa dùng.
        final replayed = await kho.lookup(olderTarget);
        expect(replayed?.path, first.path);

        final second = await kho.ensureFile(
          File(p.join(root.path, 'scope', 'cache', 'a', '6.mp4')),
          download: downloader(content),
        );
        await kho.pendingTrim;
        await kho.trimPlaintextCopies();
        expect(first.existsSync(), isTrue);
        expect(second.existsSync(), isTrue);
      },
    );
  });
}
