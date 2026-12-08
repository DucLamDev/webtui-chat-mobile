part of 'e2ee_core.dart';

// Tệp mã hoá (đặc tả E2EE v1, mục 5.5): mỗi tệp một khoá 32 byte và tiền tố
// nonce 7 byte. Khối 64 KiB, nonce = tiền tố ‖ u32(i) ‖ cờ khối cuối: chống cắt
// bớt khối, đảo khối và nối thêm dữ liệu sau khối cuối.

const int fileChunkSize = 65536;
const int fileNoncePrefixLength = 7;
const _fileTagSize = 16;

/// Tối đa 2 GiB.
const int maxFileSize = 2 << 30;

const _tagFileChunkSize = 0x03;

/// Khoá của một tệp.
final class FileKey {
  FileKey({required List<int> key, required List<int> noncePrefix})
    : key = Uint8List.fromList(key),
      noncePrefix = Uint8List.fromList(noncePrefix) {
    if (this.key.length != e2eeKeySize ||
        this.noncePrefix.length != fileNoncePrefixLength) {
      throw ArgumentError('khoá tệp cần 32 byte, tiền tố nonce cần 7 byte');
    }
  }

  final Uint8List key;
  final Uint8List noncePrefix;
}

/// Sinh khoá tệp mới.
FileKey newFileKey() {
  final b = secureRandomBytes(e2eeKeySize + fileNoncePrefixLength);
  return FileKey(key: b.sublist(0, 32), noncePrefix: b.sublist(32));
}

Uint8List _fileAad() => encodeTlv([
  ..._versionFields(),
  _u32Field(_tagFileChunkSize, fileChunkSize),
]);

Uint8List _fileNonce(List<int> prefix, int index, {required bool last}) =>
    _concat([
      prefix,
      _u32be(index),
      [last ? 1 : 0],
    ]);

/// Cỡ bản mã của tệp [n] byte: n + 16 × max(1, ⌈n / 65536⌉).
int encryptedFileSize(int n) {
  var chunks = (n + fileChunkSize - 1) ~/ fileChunkSize;
  if (chunks == 0) {
    chunks = 1;
  }
  return n + chunks * _fileTagSize;
}

/// Mã hoá cả tệp trong bộ nhớ bằng một khoá tệp MỚI (mỗi tệp một khoá: nonce
/// khối chỉ khác nhau trong một tệp). Trả kèm khoá để gửi trong tin.
Future<({FileKey key, Uint8List ciphertext})> encryptFile(
  List<int> plaintext,
) async {
  final fk = newFileKey();
  return (key: fk, ciphertext: await _encryptFile(fk, plaintext));
}

/// Như [encryptFile] với khoá tệp [fk] cho trước. CHỈ cho dữ liệu thử: mã hoá
/// hai tệp bằng một khoá là trùng nonce AES-GCM.
@visibleForTesting
Future<Uint8List> encryptFileWithKey(FileKey fk, List<int> plaintext) =>
    _encryptFile(fk, plaintext);

/// Tệp rỗng vẫn có một khối cuối rỗng.
Future<Uint8List> _encryptFile(FileKey fk, List<int> plaintext) async {
  if (plaintext.length > maxFileSize) {
    throw _malformed('tệp quá 2 GiB');
  }
  final aad = _fileAad();
  final out = BytesBuilder(copy: false);
  for (var index = 0; ; index++) {
    final start = index * fileChunkSize;
    final end = min(start + fileChunkSize, plaintext.length);
    final last = end == plaintext.length;
    out.add(
      await _aesGcmSeal(
        fk.key,
        _fileNonce(fk.noncePrefix, index, last: last),
        plaintext.sublist(start, end),
        aad,
      ),
    );
    if (last) {
      return out.toBytes();
    }
  }
}

/// Giải mã và kiểm cả tệp: khối hỏng, thiếu khối cuối, khối cuối nằm giữa hay
/// thừa dữ liệu đều là `decrypt`.
Future<Uint8List> decryptFile(FileKey fk, List<int> ciphertext) async {
  if (ciphertext.length < _fileTagSize ||
      ciphertext.length > encryptedFileSize(maxFileSize)) {
    throw _decryptError();
  }
  final aad = _fileAad();
  const piece = fileChunkSize + _fileTagSize;
  final out = BytesBuilder(copy: false);
  for (var index = 0; ; index++) {
    final start = index * piece;
    final end = min(start + piece, ciphertext.length);
    final last = end == ciphertext.length;
    if (end - start < _fileTagSize) {
      throw _decryptError();
    }
    out.add(
      await _aesGcmOpen(
        fk.key,
        _fileNonce(fk.noncePrefix, index, last: last),
        ciphertext.sublist(start, end),
        aad,
      ),
    );
    if (last) {
      return out.toBytes();
    }
  }
}
