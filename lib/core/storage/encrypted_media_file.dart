import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

/// Lỗi đọc tệp mã hoá: không đúng định dạng, bị sửa / cắt cụt, hoặc khoá
/// khác. Nơi gọi coi như tệp không có trong kho (xoá rồi tải lại).
final class MediaFileCorruptException implements Exception {
  const MediaFileCorruptException(this.reason);

  final String reason;

  @override
  String toString() => 'MediaFileCorruptException($reason)';
}

/// Mã hoá tệp đã tải lưu trên máy (ảnh, video, ghi âm, tệp).
///
/// Định dạng (phiên bản 1):
/// - đầu tệp 32 byte: `WTEM` | 0x01 | 3 byte 0 | muối 16 byte | độ dài bản
///   rõ 8 byte (big-endian);
/// - sau đó là các khối 64 KiB bản rõ, mỗi khối mã hoá ChaCha20-Poly1305
///   (AEAD, thẻ xác thực 16 byte). Nonce = 4 byte 0 + số thứ tự khối 8 byte;
///   dữ liệu xác thực kèm = 32 byte đầu tệp + cờ "khối cuối". Đổi thứ tự,
///   bỏ bớt, cắt cụt khối hay sửa đầu tệp đều bị phát hiện.
///
/// Khoá từng tệp = HMAC-SHA256(khoá gốc, nhãn | muối ngẫu nhiên của tệp): mỗi
/// tệp một khoá riêng nên nonce theo số khối không bao giờ lặp. Khoá gốc nằm
/// trong DB đã mã hoá (`AppDatabase.mediaCacheKey`).
///
/// Chọn ChaCha20-Poly1305 thay AES-GCM: bản thuần Dart (pointycastle) của
/// AES-GCM chậm hơn khoảng 50 lần, không đủ cho video vài trăm MB; độ an toàn
/// tương đương, cùng thuật toán với tệp DB.
final class MediaFileCipher {
  MediaFileCipher(Uint8List masterKey)
    : _masterKey = Uint8List.fromList(masterKey) {
    if (masterKey.length != 32) {
      throw ArgumentError.value(masterKey.length, 'masterKey', 'must be 32');
    }
  }

  final Uint8List _masterKey;

  static const headerLength = 32;
  static const chunkSize = 64 * 1024;
  static const tagLength = 16;
  static const _magic = [0x57, 0x54, 0x45, 0x4d]; // "WTEM"
  static const _version = 1;
  static const _saltLength = 16;
  static const _keyLabel = 'webtui-media-file-v1';

  /// Bytes lớn hơn mức này thì mã hoá / giải mã trong isolate riêng.
  static const _isolateThreshold = 256 * 1024;

  static int chunkCount(int plainLength) =>
      plainLength == 0 ? 1 : (plainLength + chunkSize - 1) ~/ chunkSize;

  /// Cỡ tệp mã hoá của [plainLength] byte bản rõ.
  static int encryptedLength(int plainLength) =>
      headerLength + plainLength + tagLength * chunkCount(plainLength);

  /// Độ dài bản rõ ghi trong đầu tệp; `null` khi tệp không phải định dạng
  /// này (vd. tệp chữ thường của bản app cũ) hoặc cỡ tệp không khớp.
  static Future<int?> plaintextLength(File file) async {
    try {
      final raf = await file.open();
      try {
        final total = await raf.length();
        final header = await raf.read(headerLength);
        final length = _parseHeader(header);
        if (length == null || encryptedLength(length) != total) return null;
        return length;
      } finally {
        await raf.close();
      }
    } on FileSystemException {
      return null;
    }
  }

  Future<Uint8List> encryptBytes(Uint8List plain) {
    if (plain.length <= _isolateThreshold) {
      return Future.value(_encryptBytesSync(plain));
    }
    return Isolate.run(() => _encryptBytesSync(plain));
  }

  Future<Uint8List> decryptBytes(Uint8List data) {
    if (data.length <= _isolateThreshold) {
      return Future.sync(() => _decryptBytesSync(data));
    }
    return Isolate.run(() => _decryptBytesSync(data));
  }

  /// Mã hoá [source] (bản rõ) vào [target]. Ghi vào tệp tạm cạnh [target]
  /// rồi đổi tên: [target] không bao giờ là tệp dở.
  Future<void> encryptFile(File source, File target) {
    final sourcePath = source.path;
    final targetPath = target.path;
    return Isolate.run(() => _encryptFileSync(sourcePath, targetPath));
  }

  /// Giải [source] (bản mã) ra [target]; sai / hỏng ném
  /// [MediaFileCorruptException] và không để lại tệp dở.
  Future<void> decryptFile(File source, File target) {
    final sourcePath = source.path;
    final targetPath = target.path;
    return Isolate.run(() => _decryptFileSync(sourcePath, targetPath));
  }

  Uint8List _encryptBytesSync(Uint8List plain) {
    final header = _newHeader(plain.length);
    final key = _fileKey(header);
    final out = BytesBuilder(copy: false)..add(header);
    final chunks = chunkCount(plain.length);
    for (var index = 0; index < chunks; index++) {
      final start = index * chunkSize;
      final end = min(start + chunkSize, plain.length);
      out.add(
        _crypt(
          true,
          key,
          header,
          index,
          index == chunks - 1,
          Uint8List.sublistView(plain, start, end),
        ),
      );
    }
    return out.takeBytes();
  }

  Uint8List _decryptBytesSync(Uint8List data) {
    if (data.length < headerLength) {
      throw const MediaFileCorruptException('short');
    }
    final header = Uint8List.sublistView(data, 0, headerLength);
    final length = _parseHeader(header);
    if (length == null || encryptedLength(length) != data.length) {
      throw const MediaFileCorruptException('header');
    }
    final key = _fileKey(header);
    final out = BytesBuilder(copy: false);
    final chunks = chunkCount(length);
    var offset = headerLength;
    for (var index = 0; index < chunks; index++) {
      final plainSize = min(chunkSize, length - index * chunkSize);
      final end = offset + plainSize + tagLength;
      out.add(
        _crypt(
          false,
          key,
          header,
          index,
          index == chunks - 1,
          Uint8List.sublistView(data, offset, end),
        ),
      );
      offset = end;
    }
    return out.takeBytes();
  }

  void _encryptFileSync(String sourcePath, String targetPath) {
    final source = File(sourcePath).openSync();
    final part = File(_partPath(targetPath));
    RandomAccessFile? sink;
    try {
      final length = source.lengthSync();
      final header = _newHeader(length);
      final key = _fileKey(header);
      sink = part.openSync(mode: FileMode.writeOnly);
      sink.writeFromSync(header);
      final chunks = chunkCount(length);
      for (var index = 0; index < chunks; index++) {
        final plain = source.readSync(chunkSize);
        final expected = min(chunkSize, length - index * chunkSize);
        if (plain.length != expected) {
          throw const FileSystemException('source changed while encrypting');
        }
        sink.writeFromSync(
          _crypt(true, key, header, index, index == chunks - 1, plain),
        );
      }
      sink.flushSync();
      sink.closeSync();
      sink = null;
      part.renameSync(targetPath);
    } on Object {
      sink?.closeSync();
      if (part.existsSync()) part.deleteSync();
      rethrow;
    } finally {
      source.closeSync();
    }
  }

  void _decryptFileSync(String sourcePath, String targetPath) {
    final source = File(sourcePath).openSync();
    final part = File(_partPath(targetPath));
    RandomAccessFile? sink;
    try {
      final total = source.lengthSync();
      final header = source.readSync(headerLength);
      final length = _parseHeader(header);
      if (length == null || encryptedLength(length) != total) {
        throw const MediaFileCorruptException('header');
      }
      final key = _fileKey(header);
      sink = part.openSync(mode: FileMode.writeOnly);
      final chunks = chunkCount(length);
      for (var index = 0; index < chunks; index++) {
        final plainSize = min(chunkSize, length - index * chunkSize);
        final sealed = source.readSync(plainSize + tagLength);
        if (sealed.length != plainSize + tagLength) {
          throw const MediaFileCorruptException('truncated');
        }
        sink.writeFromSync(
          _crypt(false, key, header, index, index == chunks - 1, sealed),
        );
      }
      sink.flushSync();
      sink.closeSync();
      sink = null;
      part.renameSync(targetPath);
    } on Object {
      sink?.closeSync();
      if (part.existsSync()) part.deleteSync();
      rethrow;
    } finally {
      source.closeSync();
    }
  }

  Uint8List _fileKey(Uint8List header) {
    final salt = Uint8List.sublistView(header, 8, 8 + _saltLength);
    final mac = Hmac(
      sha256,
      _masterKey,
    ).convert([...utf8.encode(_keyLabel), 0, ...salt]);
    return Uint8List.fromList(mac.bytes);
  }

  static Uint8List _crypt(
    bool encrypt,
    Uint8List key,
    Uint8List header,
    int index,
    bool last,
    Uint8List input,
  ) {
    final nonce = Uint8List(12);
    ByteData.sublistView(nonce).setUint64(4, index);
    final aad = Uint8List(headerLength + 1)
      ..setAll(0, header)
      ..[headerLength] = last ? 1 : 0;
    final cipher = ChaCha20Poly1305(ChaCha7539Engine(), Poly1305())
      ..init(
        encrypt,
        AEADParameters(KeyParameter(key), tagLength * 8, nonce, aad),
      );
    // KHÔNG dùng `cipher.process`: bản của pointycastle chỉ gọi
    // processBytes, không ghi thẻ khi mã hoá và KHÔNG kiểm thẻ khi giải mã.
    // Phải gọi doFinal (test RFC 8439 giữ điều này).
    try {
      final out = Uint8List(cipher.getOutputSize(input.length));
      var written = cipher.processBytes(input, 0, input.length, out, 0);
      written += cipher.doFinal(out, written);
      return written == out.length
          ? out
          : Uint8List.sublistView(out, 0, written);
    } on InvalidCipherTextException {
      throw const MediaFileCorruptException('authentication');
    } on ArgumentError {
      throw const MediaFileCorruptException('authentication');
    }
  }

  static Uint8List _newHeader(int plainLength) {
    final random = Random.secure();
    final header = Uint8List(headerLength)
      ..setAll(0, _magic)
      ..[4] = _version;
    for (var i = 0; i < _saltLength; i++) {
      header[8 + i] = random.nextInt(256);
    }
    ByteData.sublistView(header).setUint64(24, plainLength);
    return header;
  }

  static int? _parseHeader(Uint8List header) {
    if (header.length != headerLength) return null;
    for (var i = 0; i < _magic.length; i++) {
      if (header[i] != _magic[i]) return null;
    }
    if (header[4] != _version) return null;
    final length = ByteData.sublistView(header).getUint64(24);
    return length < 0 ? null : length;
  }

  static int _partCounter = 0;

  static String _partPath(String targetPath) {
    _partCounter += 1;
    return '$targetPath.part-${DateTime.now().microsecondsSinceEpoch}'
        '$_partCounter';
  }
}

/// Nguồn khoá mã hoá cho kho tệp đã tải. App gắn ([bind]) khi khởi động,
/// sau khi có DB; chưa gắn thì [load] báo lỗi (tải ảnh coi như lỗi, không
/// bao giờ ghi bản rõ vào kho).
final class MediaCacheCipherSource {
  Future<Uint8List> Function()? _loader;
  Future<MediaFileCipher>? _cipher;

  void bind(Future<Uint8List> Function() loader) {
    _loader = loader;
    _cipher = null;
  }

  Future<MediaFileCipher> load() {
    final pending = _cipher;
    if (pending != null) return pending;
    final loader = _loader;
    if (loader == null) {
      return Future.error(StateError('media cache cipher is not bound'));
    }
    final next = Future.sync(loader).then(MediaFileCipher.new);
    _cipher = next;
    next.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_cipher, next)) _cipher = null;
      },
    );
    return next;
  }
}
