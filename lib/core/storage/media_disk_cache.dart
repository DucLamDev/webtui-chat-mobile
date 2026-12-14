import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as path;

import 'encrypted_media_file.dart';

/// Kho tệp đã tải về máy, dùng chung cho ảnh, ảnh thu nhỏ, video, ghi âm, tệp
/// và ảnh đại diện: mở lại không phải tải lại từ máy chủ.
///
/// - Tệp không được dùng quá [maxAge] (mặc định 7 ngày) thì bị xoá; mỗi lần
///   dùng lại tính lại từ đầu (giờ sửa của tệp là lần dùng cuối).
/// - Tổng dung lượng dưới thư mục gốc vượt [maxBytes] (mặc định 1 GB) thì xoá
///   tệp cũ: tệp quá lớn trước, rồi tệp lâu không dùng nhất. Tệp vừa dùng
///   trong [abandonedAge] không bao giờ bị xoá (có thể đang phát / đang mở
///   bằng app khác).
/// - Ghi vào kho nhiều (từ 1/10 [maxBytes]) kể từ lần dọn trước thì dọn ngay,
///   không chờ hết [trimInterval].
/// - Ghi nguyên khối (ghi tệp tạm rồi đổi tên): không bao giờ đọc phải tệp dở.
/// - Nhiều chỗ cùng xin một tệp một lúc thì chỉ tải một lần.
///
/// Kho không tự chọn thư mục theo máy chủ / tài khoản: nơi gọi truyền đúng tệp
/// đích (xem `ScopedAttachmentFileStore.cacheFileFor`).
///
/// Có [cipher] (bản app thật): tệp trong kho luôn là bản mã
/// ([MediaFileCipher]), không bao giờ ghi bản rõ dưới [root]. Video, ghi âm,
/// tệp cần đường dẫn bản rõ (trình phát, app khác) thì được giải ra bản sao
/// dưới [plainRoot] — thư mục tạm riêng của app:
/// - bản sao không dùng quá [plainMaxIdle] (1 giờ) bị xoá, tổng vượt
///   [plainMaxBytes] (512 MB) thì xoá bản cũ nhất ([trimPlaintextCopies],
///   chạy cùng [trim] — app gọi [scheduleTrim] mỗi 15 phút khi đang mở — và
///   khi app trở lại từ nền); bản vừa dùng trong [plainRecentAge] (15 phút)
///   không bao giờ bị xoá vì dung lượng, kể cả khi riêng nó đã vượt mức;
/// - lượt dọn / xoá hết bản sao không chạy chồng lên lượt giải mã / dùng lại
///   bản sao (khoá bất đồng bộ chung trong kho): không xoá tệp vừa trả cho
///   nơi gọi, không xoá thư mục ngay trước khi bản giải mã được ghi vào;
/// - tệp kho bị xoá (hết hạn, dọn dung lượng, hỏng) thì bản sao đi theo;
/// - xoá hết khi mở app / đóng app ([clearPlaintextCopies]) và khi đăng xuất.
///
/// Tải ngầm (`keepPlainCopy: false`) không để lại bản rõ. Chưa có khoá (chưa
/// gắn, kho tin chưa mở được) thì tải thẳng, không lưu kho. Tệp chữ thường
/// của bản app cũ còn trong kho bị xoá (tải lại khi cần).
final class MediaDiskCache {
  MediaDiskCache({
    required Future<Directory> Function() root,
    Future<Directory> Function()? plainRoot,
    Future<MediaFileCipher> Function()? cipher,
    this.maxAge = const Duration(days: 7),
    this.maxBytes = 1024 * 1024 * 1024,
    this.trimInterval = const Duration(minutes: 15),
    this.plainMaxIdle = const Duration(hours: 1),
    this.plainMaxBytes = 512 * 1024 * 1024,
    DateTime Function()? now,
  }) : assert(maxBytes > 0),
       assert(plainMaxBytes > 0),
       assert((cipher == null) == (plainRoot == null)),
       _root = root,
       _plainRoot = plainRoot,
       _cipher = cipher,
       _now = now ?? DateTime.now;

  final Future<Directory> Function() _root;
  final Future<Directory> Function()? _plainRoot;
  final Future<MediaFileCipher> Function()? _cipher;

  bool get _encrypted => _cipher != null;

  /// Đã quét xoá tệp chữ thường của bản app cũ trong lần chạy này chưa.
  bool _legacySwept = false;
  final Duration maxAge;
  final int maxBytes;

  /// Bản sao bản rõ không dùng quá mức này thì bị xoá.
  final Duration plainMaxIdle;

  /// Tổng bản sao bản rõ vượt mức này thì xoá bản cũ nhất.
  final int plainMaxBytes;

  /// Khoảng cách tối thiểu giữa hai lần tự dọn ([scheduleTrim]).
  final Duration trimInterval;
  final DateTime Function() _now;

  /// Tệp vừa được đánh dấu dùng trong khoảng này thì không ghi lại giờ sửa
  /// (đỡ ghi đĩa khi cuộn qua cùng một ảnh nhiều lần). Phải nhỏ hơn hẳn
  /// [abandonedAge]: tệp vừa mở lại (đang phát) luôn được coi là "vừa dùng"
  /// và không bị bước dọn theo dung lượng xoá giữa chừng.
  static const touchGranularity = Duration(minutes: 10);

  /// Tệp tải dở / thư mục rỗng cũ hơn mức này coi như bị bỏ, được dọn đi.
  /// Mới hơn thì để yên: có thể đang có lượt tải ghi vào.
  static const abandonedAge = Duration(hours: 1);

  /// Bản sao bản rõ vừa dùng (vừa giải ra / tải về / mở lại) trong khoảng này
  /// không bị bước dung lượng của [trimPlaintextCopies] xoá, kể cả khi riêng nó
  /// đã vượt [plainMaxBytes]: nơi gọi vừa nhận đường dẫn (trình phát, app
  /// khác) phải mở được tệp. Bản sao cũ hơn thì vẫn bị xoá, cũ nhất trước, cho
  /// tổng về dưới [plainMaxBytes]; hết [plainMaxIdle] thì xoá như thường.
  static const plainRecentAge = Duration(minutes: 15);

  static final RegExp _partialName = RegExp(r'\.part(-\d+)?$');

  final Map<String, Future<Object>> _inFlight = {};

  /// Khoá thư mục bản sao bản rõ: lượt giải mã / dùng lại bản sao chạy chung
  /// (`shared`, nhiều tệp cùng lúc), lượt dọn / xoá hết chạy riêng
  /// (`exclusive`).
  final _SharedExclusiveLock _plainLock = _SharedExclusiveLock();
  Future<void>? _trimming;
  DateTime? _lastTrimStarted;
  int _partCounter = 0;

  /// Số byte đã ghi vào kho từ lần dọn trước (xem [scheduleTrim]).
  int _bytesSinceTrim = 0;

  /// Có ghi nhiều trong lúc đang dọn: dọn xong thì dọn lại một lượt.
  bool _trimAgain = false;

  /// Tệp còn dùng được trong kho (và đánh dấu vừa dùng); `null` khi chưa có,
  /// đã quá hạn hoặc sai cỡ ([expectedBytes] > 0) — hai trường hợp sau xoá
  /// luôn tệp cũ.
  ///
  /// Kho mã hoá: trả bản sao bản rõ dưới [plainCopyFor] (giải mã nếu chưa
  /// có), không phải tệp kho. Chưa có khoá / khoá lỗi thì coi như chưa có.
  Future<File?> lookup(File file, {int? expectedBytes}) async {
    final entry = await _validEntry(file, expectedBytes: expectedBytes);
    if (entry == null) return null;
    if (!_encrypted) return entry.file;
    final cipher = await _tryCipher();
    if (cipher == null) return null;
    try {
      return await _materialize(entry.file, entry.plainLength, cipher);
    } on MediaFileCorruptException {
      return null; // Tệp kho hỏng / khoá khác: đã xoá, tải lại.
    } on FileSystemException {
      return null;
    }
  }

  /// Kho có [file] dùng được không (như [lookup] nhưng không giải mã).
  Future<bool> contains(File file, {int? expectedBytes}) async =>
      await _validEntry(file, expectedBytes: expectedBytes) != null;

  /// Chỗ đặt bản sao bản rõ của tệp kho [file]: cùng đường dẫn tương đối
  /// dưới [plainRoot] (nên xoá theo máy chủ được cùng tệp kho).
  Future<File> plainCopyFor(File file) async {
    final plainRoot = _plainRoot;
    if (plainRoot == null) return file;
    final root = (await _root()).path;
    final base = (await plainRoot()).path;
    final relative = path.relative(file.path, from: root);
    if (path.isAbsolute(relative) ||
        relative == '.' ||
        path.split(relative).contains('..')) {
      final digest = sha256.convert(file.path.codeUnits).toString();
      return File(
        path.join(base, 'other', '$digest${path.extension(file.path)}'),
      );
    }
    return File(path.join(base, relative));
  }

  /// Xoá mọi bản sao bản rõ (gọi khi app khởi động / đóng). Tệp đang mở ở
  /// app khác từ lần chạy trước cũng bị xoá: đúng ý, không để bản rõ lại.
  Future<void> clearPlaintextCopies() async {
    final plainRoot = _plainRoot;
    if (plainRoot == null) return;
    await _plainLock.exclusive(() async {
      try {
        final directory = await plainRoot();
        if (await directory.exists()) await directory.delete(recursive: true);
      } on FileSystemException {
        // Lần sau xoá lại.
      }
    });
  }

  /// Dọn bản sao bản rõ: xoá bản không dùng quá [plainMaxIdle], rồi tổng còn
  /// vượt [plainMaxBytes] thì xoá bản cũ nhất (trừ tệp đang tải dở và bản vừa
  /// dùng trong [plainRecentAge]: vẫn tính vào tổng nhưng không xoá); cuối
  /// cùng xoá thư mục rỗng cũ. Lỗi chỉ bỏ qua (lần sau dọn lại).
  ///
  /// Chạy riêng (khoá [_plainLock]): không chồng lên lượt giải mã / dùng lại
  /// bản sao (không xoá tệp vừa trả, không xoá thư mục sắp ghi vào).
  Future<void> trimPlaintextCopies() async {
    final plainRoot = _plainRoot;
    if (plainRoot == null) return;
    await _plainLock.exclusive(() => _trimPlaintextCopies(plainRoot));
  }

  Future<void> _trimPlaintextCopies(
    Future<Directory> Function() plainRoot,
  ) async {
    final now = _now();
    // Bản sao được phép xoá khi vượt dung lượng (không tải dở, không vừa dùng).
    final removable = <_CachedEntry>[];
    final directories = <Directory>[];
    var total = 0;
    try {
      final root = await plainRoot();
      if (!await root.exists()) return;
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is Directory) {
          directories.add(entity);
          continue;
        }
        if (entity is! File) continue;
        final FileStat stat;
        try {
          stat = await entity.stat();
        } on FileSystemException {
          continue;
        }
        if (stat.type != FileSystemEntityType.file) continue;
        final idle = now.difference(stat.modified);
        if (idle > plainMaxIdle) {
          await _deleteQuietly(entity);
          continue;
        }
        total += stat.size;
        // Tệp vừa trả cho nơi gọi (video 600 MB đang mở...) phải còn nguyên:
        // trước đây riêng nó vượt 512 MB là bị xoá ngay sau khi tải xong.
        if (!_partialName.hasMatch(entity.path) && idle > plainRecentAge) {
          removable.add(_CachedEntry(entity, stat.size, stat.modified));
        }
      }
    } on FileSystemException {
      // Thư mục vừa bị xoá (đăng xuất...): không còn gì để dọn.
      return;
    }
    if (total > plainMaxBytes) {
      removable.sort((left, right) => left.modified.compareTo(right.modified));
      for (final entry in removable) {
        if (total <= plainMaxBytes) break;
        if (await _deleteQuietly(entry.file)) total -= entry.size;
      }
    }
    await _deleteEmptyDirectories(directories, now);
  }

  /// Khoá mã hoá; `null` khi kho không mã hoá, hoặc chưa có khoá (chưa gắn,
  /// kho tin chưa mở được, lỗi đọc khoá): nơi gọi tải thẳng, không lưu kho.
  Future<MediaFileCipher?> _tryCipher() async {
    final load = _cipher;
    if (load == null) return null;
    try {
      return await load();
    } on Object {
      return null;
    }
  }

  Future<File> _materialize(
    File cacheFile,
    int plainLength,
    MediaFileCipher cipher,
  ) {
    return _dedupe<File>('plain:${cacheFile.path}', () async {
      final target = await plainCopyFor(cacheFile);
      final reused = await _plainLock.shared(() async {
        try {
          if (plainLength > 0 && await target.length() == plainLength) {
            await _touch(target);
            return true;
          }
        } on FileSystemException {
          // Chưa có bản sao: giải ra bên dưới.
        }
        await target.parent.create(recursive: true);
        try {
          await cipher.decryptFile(cacheFile, target);
        } on MediaFileCorruptException {
          await _deleteEntry(cacheFile);
          rethrow;
        }
        return false;
      });
      // Bản rõ mới: lượt dọn định kỳ giữ đúng hạn 1 giờ / 512 MB (gọi ngoài
      // khoá: lượt dọn chờ khoá riêng).
      if (!reused) scheduleTrim();
      return target;
    });
  }

  Future<_ValidEntry?> _validEntry(File file, {int? expectedBytes}) async {
    try {
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) return null;
      final now = _now();
      final idle = now.difference(stat.modified);
      var plainLength = stat.size;
      if (_encrypted) {
        final length = await MediaFileCipher.plaintextLength(file);
        if (length == null) {
          // Tệp chữ thường của bản app cũ / tệp hỏng: không dùng, xoá.
          await _deleteEntry(file);
          return null;
        }
        plainLength = length;
      }
      final wrongSize =
          plainLength <= 0 ||
          (expectedBytes != null &&
              expectedBytes > 0 &&
              plainLength != expectedBytes);
      if (idle > maxAge || wrongSize) {
        await _deleteEntry(file);
        return null;
      }
      if (idle > touchGranularity) {
        try {
          await file.setLastModified(now);
        } on FileSystemException {
          // Không đánh dấu được thì tệp chỉ bị dọn sớm hơn, vẫn dùng được.
        }
      }
      return _ValidEntry(file, plainLength);
    } on FileSystemException {
      return null;
    }
  }

  /// Trả tệp đã có trong kho; chưa có thì gọi [download] ghi vào [file] (tải
  /// về tệp tạm rồi đổi tên, như `RedirectSafeFileDownloader.download`).
  ///
  /// Kho mã hoá: trả bản sao bản rõ. [keepPlainCopy] = false (tải ngầm, nơi
  /// gọi không cần đường dẫn): chỉ lưu bản mã vào kho, không để lại bản rõ,
  /// trả tệp kho (bản mã); chưa có khoá thì ném
  /// [MediaCacheUnavailableException] (không tải).
  Future<File> ensureFile(
    File file, {
    int? expectedBytes,
    required Future<File> Function(File target) download,
    bool keepPlainCopy = true,
  }) {
    if (_encrypted && !keepPlainCopy) {
      return _ensureCachedOnly(file, expectedBytes, download);
    }
    return _dedupe<File>('file:${file.path}', () async {
      if (_encrypted) {
        // Đang có lượt tải ngầm cùng tệp: chờ nó xong rồi giải từ kho, không
        // tải lại.
        await _awaitInFlight('cache:${file.path}');
        return _ensureEncryptedFile(file, expectedBytes, download);
      }
      final cached = await lookup(file, expectedBytes: expectedBytes);
      if (cached != null) return cached;
      await file.parent.create(recursive: true);
      final downloaded = await download(file);
      var written = 0;
      try {
        written = await downloaded.length();
      } on FileSystemException {
        // Không đọc được cỡ: chỉ không tính vào mức dọn sớm.
      }
      _noteWritten(written);
      return downloaded;
    });
  }

  /// Kho mã hoá: tải về bản sao bản rõ (thư mục tạm riêng), mã hoá vào kho,
  /// trả bản sao bản rõ cho trình phát / app khác. Chưa có khoá hoặc ghi kho
  /// lỗi (đầy bộ nhớ...) vẫn trả tệp đã tải, chỉ là lần sau phải tải lại.
  Future<File> _ensureEncryptedFile(
    File file,
    int? expectedBytes,
    Future<File> Function(File target) download,
  ) async {
    final cached = await lookup(file, expectedBytes: expectedBytes);
    if (cached != null) return cached;
    final cipher = await _tryCipher();
    final plainTarget = await plainCopyFor(file);
    await plainTarget.parent.create(recursive: true);
    final downloaded = await download(plainTarget);
    if (cipher == null) {
      scheduleTrim();
      return downloaded;
    }
    try {
      await file.parent.create(recursive: true);
      await cipher.encryptFile(downloaded, file);
      _noteWritten(await file.length());
    } on Object {
      // Không lưu được vào kho: lần sau tải lại.
      scheduleTrim();
    }
    return downloaded;
  }

  /// Tải ngầm vào kho mã hoá: bản rõ chỉ nằm trong tệp tạm tên riêng và bị
  /// xoá ngay sau khi mã hoá (kể cả khi lỗi).
  Future<File> _ensureCachedOnly(
    File file,
    int? expectedBytes,
    Future<File> Function(File target) download,
  ) async {
    // Đang có lượt mở (cần bản rõ) cùng tệp: lượt đó cũng lưu vào kho.
    await _awaitInFlight('file:${file.path}');
    return _dedupe<File>('cache:${file.path}', () async {
      if (await _validEntry(file, expectedBytes: expectedBytes) != null) {
        return file;
      }
      final cipher = await _tryCipher();
      if (cipher == null) throw const MediaCacheUnavailableException();
      final plainTarget = await plainCopyFor(file);
      _partCounter += 1;
      // Tên riêng: không đụng bản rõ cùng tệp mà nơi khác có thể đang mở.
      final scratch = File(
        '${plainTarget.path}.bg-${_now().microsecondsSinceEpoch}'
        '$_partCounter',
      );
      File? downloaded;
      try {
        await scratch.parent.create(recursive: true);
        downloaded = await download(scratch);
        await file.parent.create(recursive: true);
        await cipher.encryptFile(downloaded, file);
        _noteWritten(await file.length());
        return file;
      } finally {
        await _deleteQuietly(scratch);
        if (downloaded != null && downloaded.path != scratch.path) {
          await _deleteQuietly(downloaded);
        }
      }
    });
  }

  /// Bytes của một tệp nhỏ (ảnh, ảnh đại diện): đọc từ kho, chưa có thì gọi
  /// [download] rồi ghi vào kho. Ghi kho lỗi (đầy bộ nhớ...), chưa có khoá /
  /// khoá lỗi, mã hoá lỗi: vẫn trả bytes (không lưu kho).
  ///
  /// [isStillCurrent] trả false ngay trước khi ghi (vd. vừa đăng xuất / đổi
  /// máy chủ, thư mục kho của tài khoản vừa bị xoá) thì không ghi, vẫn trả
  /// bytes cho nơi gọi tự quyết.
  Future<Uint8List> ensureBytes(
    File file, {
    required int maxBytes,
    required Future<Uint8List> Function() download,
    Future<bool> Function()? isStillCurrent,
  }) {
    return _dedupe<Uint8List>('bytes:${file.path}', () async {
      final cipher = await _tryCipher();
      // Kho mã hoá mà chưa có khoá: không đọc / ghi kho, chỉ tải.
      final useCache = !_encrypted || cipher != null;
      if (useCache) {
        final cached = await _validEntry(file);
        if (cached != null &&
            cached.plainLength > 0 &&
            cached.plainLength <= maxBytes) {
          try {
            final stored = await cached.file.readAsBytes();
            return cipher == null ? stored : await cipher.decryptBytes(stored);
          } on FileSystemException {
            // Tệp vừa bị dọn: tải lại bên dưới.
          } on MediaFileCorruptException {
            await _deleteEntry(file);
          } on Object {
            // Lỗi giải mã khác (không chạy được isolate...): tải lại, giữ tệp.
          }
        }
      }
      final bytes = await download();
      if (useCache &&
          bytes.isNotEmpty &&
          bytes.lengthInBytes <= maxBytes &&
          await _stillCurrent(isStillCurrent)) {
        Uint8List? stored;
        try {
          stored = cipher == null ? bytes : await cipher.encryptBytes(bytes);
        } on Object {
          stored = null; // Mã hoá lỗi: không lưu kho, vẫn trả bytes.
        }
        if (stored != null && await _writeAtomically(file, stored)) {
          _noteWritten(stored.lengthInBytes);
        }
      }
      return bytes;
    });
  }

  /// Dọn kho: xoá tệp quá [maxAge], tệp tải dở bị bỏ; vượt [maxBytes] thì xoá
  /// tệp cũ (không dùng trong [abandonedAge]) cho vừa ngân sách; cuối cùng xoá
  /// thư mục rỗng cũ.
  ///
  /// Tệp vừa dùng / đang tải dở không bao giờ bị xoá ở bước dung lượng. Ngân
  /// sách cho tệp cũ = [maxBytes] − min(tổng tệp vừa dùng, [maxBytes] / 2): mở
  /// một video rất lớn không xoá sạch kho (và không xoá luôn chính nó). Tệp
  /// cũ quá lớn (> [maxBytes] / 4) bị xoá trước, sau đó tệp lâu không dùng nhất.
  Future<MediaDiskCacheTrimResult> trim() async {
    final root = await _root();
    if (!await root.exists()) return const MediaDiskCacheTrimResult();
    final now = _now();
    final old = <_CachedEntry>[];
    final directories = <Directory>[];
    var recentBytes = 0;
    var oldBytes = 0;
    var deletedFiles = 0;
    var deletedBytes = 0;
    // Lần dọn đầu của mỗi lần chạy: xoá tệp chữ thường của bản app cũ (chưa
    // mã hoá), không để lại bản rõ trong kho.
    final sweepLegacy = _encrypted && !_legacySwept;

    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is Directory) {
        directories.add(entity);
        continue;
      }
      if (entity is! File) continue;
      final FileStat stat;
      try {
        stat = await entity.stat();
      } on FileSystemException {
        continue;
      }
      if (stat.type != FileSystemEntityType.file) continue;
      final idle = now.difference(stat.modified);
      final partial = _partialName.hasMatch(entity.path);
      final legacy =
          sweepLegacy &&
          !partial &&
          await MediaFileCipher.plaintextLength(entity) == null;
      final expired = legacy || (partial ? idle > abandonedAge : idle > maxAge);
      if (expired) {
        if (await _deleteEntry(entity)) {
          deletedFiles += 1;
          deletedBytes += stat.size;
        }
        continue;
      }
      // Tệp đang tải dở / vừa dùng vẫn tính vào dung lượng nhưng không xoá.
      if (partial || idle <= abandonedAge) {
        recentBytes += stat.size;
      } else {
        oldBytes += stat.size;
        old.add(_CachedEntry(entity, stat.size, stat.modified));
      }
    }

    if (recentBytes + oldBytes > maxBytes) {
      final halfBudget = maxBytes ~/ 2;
      final oldBudget =
          maxBytes - (recentBytes < halfBudget ? recentBytes : halfBudget);
      final oversized = maxBytes ~/ 4;
      old.sort((left, right) {
        final leftLarge = left.size > oversized;
        final rightLarge = right.size > oversized;
        if (leftLarge != rightLarge) return leftLarge ? -1 : 1;
        return left.modified.compareTo(right.modified);
      });
      for (final entry in old) {
        if (oldBytes <= oldBudget) break;
        if (await _deleteEntry(entry.file)) {
          oldBytes -= entry.size;
          deletedFiles += 1;
          deletedBytes += entry.size;
        }
      }
    }

    await _deleteEmptyDirectories(directories, now);

    if (sweepLegacy) _legacySwept = true;

    // Bản sao bản rõ: hạn 1 giờ / 512 MB (xem [trimPlaintextCopies]).
    await trimPlaintextCopies();

    return MediaDiskCacheTrimResult(
      deletedFiles: deletedFiles,
      deletedBytes: deletedBytes,
      remainingBytes: recentBytes + oldBytes,
    );
  }

  /// Dọn kho ở nền, tối đa mỗi [trimInterval] một lần; lỗi chỉ bỏ qua. Đã
  /// ghi vào kho từ 1/10 [maxBytes] kể từ lần dọn trước thì dọn ngay.
  void scheduleTrim() {
    final writtenEnough = _bytesSinceTrim >= maxBytes ~/ 10;
    if (_trimming != null) {
      if (writtenEnough) _trimAgain = true;
      return;
    }
    final now = _now();
    final last = _lastTrimStarted;
    if (!writtenEnough && last != null && now.difference(last) < trimInterval) {
      return;
    }
    _lastTrimStarted = now;
    _bytesSinceTrim = 0;
    _trimAgain = false;
    _trimming = () async {
      try {
        await trim();
      } on Object {
        // Dọn là việc phụ: lần sau thử lại.
      } finally {
        _trimming = null;
      }
      if (_trimAgain) scheduleTrim();
    }();
  }

  /// Lượt dọn nền đang chạy (cho test chờ xong).
  @visibleForTesting
  Future<void>? get pendingTrim => _trimming;

  void _noteWritten(int bytes) {
    if (bytes > 0) _bytesSinceTrim += bytes;
    scheduleTrim();
  }

  Future<bool> _stillCurrent(Future<bool> Function()? isStillCurrent) async {
    if (isStillCurrent == null) return true;
    try {
      return await isStillCurrent();
    } on Object {
      return false;
    }
  }

  /// Chạy [run] một lần cho mỗi [key] đang chạy. Lượt đang chạy của nơi khác
  /// hỏng (vd. màn hình đó đã đóng nên huỷ tải) thì tự chạy lại một lần.
  Future<T> _dedupe<T extends Object>(
    String key,
    Future<T> Function() run,
  ) async {
    final pending = _inFlight[key];
    if (pending != null) {
      try {
        return await pending as T;
      } on Object {
        // Chạy lại bên dưới với [run] của chính nơi gọi này.
      }
    }
    final future = run();
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight[key], future)) _inFlight.remove(key);
    }
  }

  /// Ghi tệp nguyên khối; trả false khi ghi lỗi (đã dọn tệp tạm).
  Future<bool> _writeAtomically(File file, Uint8List bytes) async {
    _partCounter += 1;
    final part = File(
      '${file.path}.part-${_now().microsecondsSinceEpoch}$_partCounter',
    );
    try {
      await file.parent.create(recursive: true);
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
      return true;
    } on FileSystemException {
      await _deleteQuietly(part);
      return false;
    }
  }

  /// Xoá thư mục rỗng cũ (không đổi trong [abandonedAge]), sâu nhất trước
  /// để thư mục cha thành rỗng thì xoá được luôn.
  Future<void> _deleteEmptyDirectories(
    List<Directory> directories,
    DateTime now,
  ) async {
    directories.sort(
      (left, right) => right.path.length.compareTo(left.path.length),
    );
    for (final directory in directories) {
      try {
        final stat = await directory.stat();
        if (now.difference(stat.modified) <= abandonedAge) continue;
        if (await directory.list(followLinks: false).isEmpty) {
          await directory.delete();
        }
      } on FileSystemException {
        // Thư mục vừa có tệp mới / đã bị xoá: bỏ qua.
      }
    }
  }

  /// Xoá tệp kho [file] cùng bản sao bản rõ của nó (kho mã hoá).
  Future<bool> _deleteEntry(File file) async {
    final deleted = await _deleteQuietly(file);
    if (_plainRoot != null) {
      try {
        final plain = await plainCopyFor(file);
        if (plain.path != file.path) await _deleteQuietly(plain);
      } on Object {
        // Không tính được chỗ bản sao: lượt dọn bản rõ sẽ xoá theo hạn.
      }
    }
    return deleted;
  }

  /// Đánh dấu bản sao bản rõ vừa dùng (tính hạn [plainMaxIdle] lại từ đầu).
  Future<void> _touch(File file) async {
    try {
      await file.setLastModified(_now());
    } on FileSystemException {
      // Không đánh dấu được thì bản sao chỉ bị dọn sớm hơn.
    }
  }

  Future<void> _awaitInFlight(String key) async {
    final pending = _inFlight[key];
    if (pending == null) return;
    try {
      await pending;
    } on Object {
      // Lượt kia lỗi: nơi gọi tự làm lại.
    }
  }

  Future<bool> _deleteQuietly(File file) async {
    try {
      await file.delete();
      return true;
    } on FileSystemException {
      return false;
    }
  }
}

/// Kho mã hoá chưa có khoá (chưa gắn, kho tin chưa mở được): lượt tải ngầm
/// (`keepPlainCopy: false`) không làm gì.
final class MediaCacheUnavailableException implements Exception {
  const MediaCacheUnavailableException();

  @override
  String toString() => 'MediaCacheUnavailableException';
}

final class MediaDiskCacheTrimResult {
  const MediaDiskCacheTrimResult({
    this.deletedFiles = 0,
    this.deletedBytes = 0,
    this.remainingBytes = 0,
  });

  final int deletedFiles;
  final int deletedBytes;
  final int remainingBytes;
}

final class _ValidEntry {
  const _ValidEntry(this.file, this.plainLength);

  final File file;

  /// Cỡ bản rõ (kho mã hoá: đọc từ đầu tệp; kho thường: cỡ tệp).
  final int plainLength;
}

/// Khoá bất đồng bộ chung / riêng: nhiều lượt `shared` chạy cùng lúc; lượt
/// `exclusive` chờ mọi lượt `shared` xong và chặn lượt mới tới khi xong. Xếp
/// hàng theo thứ tự gọi (lượt `shared` gọi sau một lượt `exclusive` đang chờ
/// thì chờ theo), nên không lượt nào chờ mãi. KHÔNG gọi lồng (lấy khoá trong
/// lúc đang giữ khoá): có thể kẹt.
final class _SharedExclusiveLock {
  int _shared = 0;
  bool _exclusive = false;
  final Queue<({bool exclusive, Completer<void> ready})> _waiting = Queue();

  Future<T> shared<T>(Future<T> Function() action) async {
    if (_exclusive || _waiting.isNotEmpty) {
      await _wait(exclusive: false);
    } else {
      _shared += 1;
    }
    try {
      return await action();
    } finally {
      _shared -= 1;
      _wakeUp();
    }
  }

  Future<T> exclusive<T>(Future<T> Function() action) async {
    if (_exclusive || _shared > 0 || _waiting.isNotEmpty) {
      await _wait(exclusive: true);
    } else {
      _exclusive = true;
    }
    try {
      return await action();
    } finally {
      _exclusive = false;
      _wakeUp();
    }
  }

  /// Chờ tới lượt; [_wakeUp] đã tính lượt này vào [_shared] / [_exclusive]
  /// trước khi báo.
  Future<void> _wait({required bool exclusive}) {
    final ready = Completer<void>();
    _waiting.add((exclusive: exclusive, ready: ready));
    return ready.future;
  }

  void _wakeUp() {
    while (_waiting.isNotEmpty && !_exclusive) {
      final next = _waiting.first;
      if (next.exclusive) {
        if (_shared > 0) return;
        _waiting.removeFirst();
        _exclusive = true;
        next.ready.complete();
        return;
      }
      _waiting.removeFirst();
      _shared += 1;
      next.ready.complete();
    }
  }
}

final class _CachedEntry {
  const _CachedEntry(this.file, this.size, this.modified);

  final File file;
  final int size;
  final DateTime modified;
}
