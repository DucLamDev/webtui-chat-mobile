import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:sqlite3/sqlite3.dart';

/// Thuật toán mã hoá tệp DB của SQLite3MultipleCiphers (sqlite3mc).
///
/// Chọn ChaCha20-Poly1305 (sơ đồ mặc định của sqlite3mc, kiểu "sqleet"):
/// - có xác thực từng trang (Poly1305): sửa / tráo byte trong tệp thì SQLite
///   báo lỗi chứ không đọc ra dữ liệu sai;
/// - nhanh trên điện thoại kể cả máy không có lệnh AES phần cứng (Android
///   đời thấp), không cần OpenSSL như SQLCipher;
/// - ghi rõ ở đây cả thuật toán lẫn tham số ([databaseCipherParameters]),
///   không dựa vào mặc định, để bản sqlite3mc sau có đổi mặc định thì DB cũ
///   vẫn mở được.
const databaseCipher = 'chacha20';

/// Tham số của [databaseCipher], đặt TRƯỚC câu lệnh khoá. Đúng bằng mặc định
/// của sqlite3mc 2.3.6 (bản đi kèm gói sqlite3 3.5.0, đọc bằng
/// `sqlite3mc_config('chacha20', 'default:<tên>')`), nên DB tạo trước khi
/// ghi rõ các tham số này vẫn mở được:
/// - `kdf_iter`: số vòng PBKDF2-SHA256 dẫn khoá từ khoá đã cho;
/// - `legacy`: 0 = định dạng hiện tại (không phải sqleet cũ);
/// - `legacy_page_size`: cỡ trang của định dạng cũ (không dùng khi legacy = 0,
///   vẫn đặt cho đủ);
/// - `plaintext_header_size`: 0 = không để phần đầu tệp ở dạng thường.
///
/// KHÔNG đổi các giá trị này: DB đã tạo sẽ không mở được nữa.
const Map<String, int> databaseCipherParameters = {
  'kdf_iter': 64007,
  'legacy': 0,
  'legacy_page_size': 4096,
  'plaintext_header_size': 0,
};

/// Khoá DB: 32 byte ngẫu nhiên, lưu dạng 64 chữ số hex thường.
final RegExp _hexKeyPattern = RegExp(r'^[0-9a-f]{64}$');

/// 16 byte đầu của tệp SQLite chưa mã hoá.
const List<int> _plainSqliteHeader = [
  0x53, 0x51, 0x4c, 0x69, 0x74, 0x65, 0x20, 0x66, // "SQLite f"
  0x6f, 0x72, 0x6d, 0x61, 0x74, 0x20, 0x33, 0x00, // "ormat 3\0"
];

const _sidecarSuffixes = ['-journal', '-wal', '-shm'];

/// Khoá trong kho khoá không mở được DB (sai khoá hoặc tệp hỏng). Tệp DB
/// không bị đụng tới.
final class DatabaseKeyRejectedException implements Exception {
  const DatabaseKeyRejectedException();

  @override
  String toString() => 'DatabaseKeyRejectedException';
}

/// Bản SQLite đang chạy không phải sqlite3mc (cấu hình `hooks: user_defines`
/// trong pubspec.yaml hỏng): KHÔNG mở DB, vì `PRAGMA key` sẽ bị bỏ qua và
/// dữ liệu bị ghi ra dạng thường.
final class DatabaseCipherUnavailableException implements Exception {
  const DatabaseCipherUnavailableException();

  @override
  String toString() => 'DatabaseCipherUnavailableException';
}

/// Lượt chuyển DB chữ thường cũ gặp lỗi tạm: tệp tạm vừa chép không mở lại
/// được (SQLITE_NOTADB: ghi đĩa lỗi, tệp bị đụng giữa chừng). DB cũ còn
/// nguyên, tệp tạm đã xoá, lần sau làm lại. KHÔNG phải lỗi của DB cũ nên DB
/// cũ không bị cất.
final class LegacyDatabaseMigrationRetryException implements Exception {
  const LegacyDatabaseMigrationRetryException(this.reason);

  final String reason;

  @override
  String toString() => 'LegacyDatabaseMigrationRetryException($reason)';
}

/// DB chữ thường cũ không chuyển được và sẽ không bao giờ chuyển được (tệp
/// hỏng, bản chép không qua `quick_check` / sai số dòng, lỗi SQL khi chép).
/// Lỗi tạm (bận, I/O, đầy bộ nhớ) KHÔNG thuộc loại này: để nguyên, lần sau
/// thử lại.
final class LegacyDatabaseUnmigratableException implements Exception {
  const LegacyDatabaseUnmigratableException(this.reason);

  final String reason;

  @override
  String toString() => 'LegacyDatabaseUnmigratableException($reason)';
}

/// Mã lỗi SQLite (mã chính) không tự hết khi thử lại: SQLITE_ERROR (lỗi SQL),
/// SQLITE_CORRUPT, SQLITE_CONSTRAINT, SQLITE_MISMATCH, SQLITE_NOTADB. Các mã
/// khác (BUSY, LOCKED, NOMEM, IOERR, FULL, CANTOPEN...) coi là lỗi tạm.
const _permanentSqliteResultCodes = {1, 11, 19, 20, 26};

/// Kết quả chuẩn bị tệp DB trước khi drift mở.
enum EncryptedDatabaseState {
  /// Chưa có DB: drift tạo mới (đã mã hoá).
  fresh,

  /// DB đã mã hoá, khoá đúng.
  encrypted,

  /// Vừa chuyển DB chữ thường cũ sang DB mã hoá.
  migrated,
}

/// Các bước của lượt chuyển DB cũ, để test giả lập bị tắt giữa chừng.
enum DatabaseMigrationStage { copied, verified }

String generateDatabaseKeyHex([Random? random]) {
  final source = random ?? Random.secure();
  final buffer = StringBuffer();
  for (var i = 0; i < 32; i++) {
    buffer.write(source.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

bool isValidDatabaseKeyHex(String? value) =>
    value != null && _hexKeyPattern.hasMatch(value);

/// Đặt khoá cho kết nối vừa mở rồi kiểm DB đọc được thật. Gọi NGAY sau khi
/// mở, trước mọi câu lệnh khác (drift: `setup` của `NativeDatabase`).
///
/// Sai khoá ném [DatabaseKeyRejectedException]; SQLite không phải sqlite3mc
/// ném [DatabaseCipherUnavailableException].
void applyDatabaseKey(Database database, String hexKey) {
  if (!isValidDatabaseKeyHex(hexKey)) {
    throw ArgumentError('database key must be 64 lowercase hex digits');
  }
  _ensureCipherAvailable();
  database.execute("PRAGMA cipher = '$databaseCipher';");
  for (final parameter in databaseCipherParameters.entries) {
    database.execute('PRAGMA ${parameter.key} = ${parameter.value};');
  }
  // PRAGMA không nhận tham số ràng buộc: khoá đã được kiểm chỉ gồm 0-9a-f.
  executeKeyStatement(database, "PRAGMA hexkey = '$hexKey';");
  try {
    database.select('SELECT count(*) FROM sqlite_master;');
  } on SqliteException catch (error) {
    if (error.resultCode == 26 /* SQLITE_NOTADB */ ) {
      throw const DatabaseKeyRejectedException();
    }
    rethrow;
  }
}

/// Chạy câu lệnh có chứa khoá (hoặc mệnh đề `KEY`). Lỗi thì ném
/// [SqliteException] MỚI chỉ giữ mã lỗi SQLite: lỗi gốc in nguyên câu lệnh
/// (và tham số) trong `toString()`, tức là in cả khoá ra log / báo lỗi.
@visibleForTesting
void executeKeyStatement(
  Database database,
  String statement, [
  List<Object?> parameters = const [],
]) {
  try {
    database.execute(statement, parameters);
  } on SqliteException catch (error) {
    throw SqliteException(
      extendedResultCode: error.extendedResultCode,
      message: 'database key statement failed',
    );
  }
}

bool _cipherChecked = false;

/// Kiểm bằng một DB trong bộ nhớ (DB trên đĩa đã mã hoá thì chưa có khoá
/// không chạy được câu lệnh nào), mỗi isolate một lần.
void _ensureCipherAvailable() {
  if (_cipherChecked) return;
  final probe = sqlite3.openInMemory();
  try {
    probe.select('SELECT sqlite3mc_version();');
  } on SqliteException {
    throw const DatabaseCipherUnavailableException();
  } finally {
    probe.close();
  }
  _cipherChecked = true;
}

/// Tệp [path] là DB SQLite chưa mã hoá.
bool isPlaintextSqliteFile(String path) {
  final file = File(path);
  if (!file.existsSync()) return false;
  final raf = file.openSync();
  try {
    final head = raf.readSync(_plainSqliteHeader.length);
    if (head.length != _plainSqliteHeader.length) return false;
    for (var i = 0; i < head.length; i++) {
      if (head[i] != _plainSqliteHeader[i]) return false;
    }
    return true;
  } finally {
    raf.closeSync();
  }
}

/// Chuẩn bị tệp DB [path] cho khoá [hexKey] (chạy đồng bộ, nên gọi trong
/// isolate riêng):
/// - dọn tệp dở của lượt chuyển trước bị tắt giữa chừng;
/// - DB chữ thường cũ: chuyển sang DB mã hoá (xem [_migratePlaintext]);
/// - DB đã mã hoá: kiểm khoá mở được, sai khoá ném
///   [DatabaseKeyRejectedException] và không đổi tệp.
EncryptedDatabaseState prepareEncryptedDatabaseFile(
  String path,
  String hexKey, {
  @visibleForTesting void Function(DatabaseMigrationStage stage)? onStage,
}) {
  final temp = migrationTempPath(path);
  _deleteWithSidecars(temp);

  final file = File(path);
  if (!file.existsSync() || file.lengthSync() == 0) {
    // Tệp rỗng / không có: không có gì để giữ. Xoá cả journal mồ côi để
    // SQLite không áp nó vào DB mới.
    _deleteWithSidecars(path);
    return EncryptedDatabaseState.fresh;
  }

  if (isPlaintextSqliteFile(path)) {
    _migratePlaintext(path, temp, hexKey, onStage);
    return EncryptedDatabaseState.migrated;
  }

  final database = sqlite3.open(path, mode: OpenMode.readWrite);
  try {
    applyDatabaseKey(database, hexKey);
  } finally {
    database.close();
  }
  return EncryptedDatabaseState.encrypted;
}

/// Tệp tạm của lượt chuyển DB cũ.
String migrationTempPath(String path) => '$path.encrypting';

/// Xoá tệp tạm (bản mã dở) của lượt chuyển DB cũ.
void deleteMigrationTemp(String path) =>
    _deleteWithSidecars(migrationTempPath(path));

/// Số bản DB đã cất tối đa được giữ (bản cũ hơn bị xoá).
const maxQuarantinedDatabases = 2;

String _quarantinePrefix(String path) => '$path.unreadable-';

/// Các bản DB đã cất của [path] (tệp chính, không kể -wal / -shm / -journal
/// đi kèm), mới nhất trước. Tệp phụ đi theo tệp chính cùng tên; tệp phụ mồ
/// côi bị dọn ở [quarantineUnreadableDatabase].
List<String> quarantinedDatabasePaths(String path) {
  final found =
      _quarantinedFiles(
          path,
        ).where((file) => _sidecarBase(file) == null).toList()
        ..sort((left, right) => right.compareTo(left));
  return found;
}

/// Mọi tệp `<path>.unreadable-*` (tệp chính lẫn tệp phụ).
List<String> _quarantinedFiles(String path) {
  final directory = File(path).parent;
  if (!directory.existsSync()) return const [];
  final prefix = _quarantinePrefix(path);
  return [
    for (final entity in directory.listSync(followLinks: false))
      if (entity is File && entity.path.startsWith(prefix)) entity.path,
  ];
}

/// Tệp chính của tệp phụ [file]; `null` khi [file] không phải tệp phụ.
String? _sidecarBase(String file) {
  for (final suffix in _sidecarSuffixes) {
    if (file.endsWith(suffix)) {
      return file.substring(0, file.length - suffix.length);
    }
  }
  return null;
}

/// Cất DB [path] không dùng được nữa (không mở được bằng khoá hiện có, mất
/// khoá, DB cũ không chuyển được) sang `<path>.unreadable-<thời điểm>`, đổi
/// tên cả -wal / -shm / -journal đi kèm để bản cất còn nguyên vẹn. Giữ tối
/// đa [maxQuarantinedDatabases] bản (tính cả tệp phụ của từng bản), bản cũ
/// hơn và tệp phụ mồ côi bị xoá. App tạo DB mới và chạy tiếp.
///
/// Đổi tên TỆP CHÍNH trước: bị tắt giữa chừng thì tệp phụ còn ở tên cũ mà
/// không còn tệp chính, lần mở sau xoá đi (không bao giờ để tệp chính cũ
/// nằm lại mà mất journal / WAL của nó).
void quarantineUnreadableDatabase(String path) {
  final file = File(path);
  if (file.existsSync()) {
    final stamp = DateTime.now()
        .toUtc()
        .microsecondsSinceEpoch
        .toString()
        .padLeft(20, '0');
    var target = '${_quarantinePrefix(path)}$stamp';
    for (var i = 1; _existsWithSidecars(target); i++) {
      target = '${_quarantinePrefix(path)}$stamp-$i';
    }
    file.renameSync(target);
    for (final suffix in _sidecarSuffixes) {
      final sidecar = File('$path$suffix');
      if (sidecar.existsSync()) sidecar.renameSync('$target$suffix');
    }
  }
  _deleteSidecars(path);
  _pruneQuarantined(path);
}

bool _existsWithSidecars(String path) =>
    File(path).existsSync() ||
    _sidecarSuffixes.any((suffix) => File('$path$suffix').existsSync());

/// Giữ [maxQuarantinedDatabases] bản cất mới nhất cùng tệp phụ của chúng;
/// xoá bản cũ hơn (kèm tệp phụ) và tệp phụ không còn tệp chính đi kèm.
void _pruneQuarantined(String path) {
  final mains = quarantinedDatabasePaths(path);
  for (final old in mains.skip(maxQuarantinedDatabases)) {
    _deleteWithSidecars(old);
  }
  final kept = mains.take(maxQuarantinedDatabases).toSet();
  for (final file in _quarantinedFiles(path)) {
    final base = _sidecarBase(file);
    if (base != null && !kept.contains(base)) _deleteIfExists(file);
  }
}

/// Chuyển DB chữ thường [path] sang DB mã hoá, không bao giờ để mất dữ liệu:
/// 1. Mở DB cũ, đưa về journal_mode=DELETE (gộp WAL còn dở vào tệp chính).
/// 2. Tạo DB mã hoá ở [temp], ATTACH DB cũ (KEY '' = không mã hoá), chép
///    nguyên cấu trúc + mọi dòng của mọi bảng (kể cả hàng chờ gửi, nháp) và
///    `user_version` trong một transaction.
/// 3. Mở lại [temp] bằng khoá, kiểm `quick_check` và số dòng từng bảng khớp
///    DB cũ, tệp không còn là SQLite chữ thường.
/// 4. Đổi tên [temp] đè lên [path] (nguyên tử): tệp chữ thường biến mất cùng
///    lúc DB mã hoá xuất hiện.
///
/// Bị tắt trước bước 4: [path] vẫn là DB cũ nguyên vẹn, lần sau [temp] bị
/// dọn và làm lại từ đầu.
///
/// Lỗi không tự hết (xem [LegacyDatabaseUnmigratableException]) ném loại đó
/// để nơi gọi cất DB cũ; lỗi tạm ném nguyên để lần sau thử lại. Tệp tạm vừa
/// chép không mở lại được: xoá tệp tạm, ném
/// [LegacyDatabaseMigrationRetryException] (lỗi tạm, giữ DB cũ).
///
/// GIỚI HẠN: chép kiểu `CREATE` lại từ `sqlite_master` rồi
/// `INSERT … SELECT *`, chỉ đúng với bảng thường. KHÔNG đúng với bảng ảo
/// (FTS: bảng phụ bị tạo hai lần), AUTOINCREMENT (`sqlite_sequence` không
/// được chép, id cũ có thể bị dùng lại), cột generated (chưa kiểm hết các
/// trường hợp). Lược đồ hiện tại chỉ có bảng thường; test
/// `encrypted_database_test.dart` đỏ khi lược đồ có các loại trên.
void _migratePlaintext(
  String path,
  String temp,
  String hexKey,
  void Function(DatabaseMigrationStage stage)? onStage,
) {
  try {
    _copyAndVerify(path, temp, hexKey, onStage);
  } on LegacyDatabaseMigrationRetryException {
    _deleteWithSidecars(temp);
    rethrow;
  } on SqliteException catch (error) {
    if (_permanentSqliteResultCodes.contains(error.resultCode)) {
      throw LegacyDatabaseUnmigratableException(
        'sqlite error ${error.resultCode}',
      );
    }
    rethrow;
  }
  onStage?.call(DatabaseMigrationStage.verified);

  // DB cũ đã đóng sạch ở chế độ DELETE: không còn journal / WAL có dữ liệu.
  // Xoá cho chắc để SQLite không áp nhầm journal chữ thường vào DB mới.
  _deleteSidecars(path);
  _deleteSidecars(temp);
  File(temp).renameSync(path);
}

void _copyAndVerify(
  String path,
  String temp,
  String hexKey,
  void Function(DatabaseMigrationStage stage)? onStage,
) {
  final legacy = sqlite3.open(path, mode: OpenMode.readWrite);
  final Map<String, int> expectedCounts;
  final int userVersion;
  try {
    legacy.select('PRAGMA journal_mode = DELETE;');
    userVersion = legacy.userVersion;
    expectedCounts = _tableRowCounts(legacy, 'main');
  } finally {
    legacy.close();
  }

  final target = sqlite3.open(temp, mode: OpenMode.readWriteCreate);
  try {
    _applyKeyToTemp(target, hexKey);
    executeKeyStatement(target, "ATTACH DATABASE ? AS legacy KEY '';", [path]);
    target.execute('BEGIN IMMEDIATE;');
    try {
      final objects = target.select('''
        SELECT type, name, sql FROM legacy.sqlite_master
        WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\'
        ORDER BY CASE type WHEN 'table' THEN 0 ELSE 1 END, rowid;
      ''');
      for (final row in objects) {
        target.execute(row['sql'] as String);
        if (row['type'] == 'table') {
          final name = _quoteIdentifier(row['name'] as String);
          target.execute('INSERT INTO main.$name SELECT * FROM legacy.$name;');
        }
      }
      target.userVersion = userVersion;
      target.execute('COMMIT;');
    } on Object {
      try {
        target.execute('ROLLBACK;');
      } on SqliteException {
        // SQLite đã tự huỷ transaction: không còn gì để huỷ.
      }
      rethrow;
    }
    target.execute('DETACH DATABASE legacy;');
  } finally {
    target.close();
  }
  onStage?.call(DatabaseMigrationStage.copied);

  final check = sqlite3.open(temp, mode: OpenMode.readOnly);
  try {
    _applyKeyToTemp(check, hexKey);
    final integrity = check.select('PRAGMA quick_check;');
    if (integrity.length != 1 || integrity.first.values.first != 'ok') {
      throw const LegacyDatabaseUnmigratableException('quick_check');
    }
    final counts = _tableRowCounts(check, 'main');
    if (!_sameCounts(counts, expectedCounts) ||
        check.userVersion != userVersion) {
      throw const LegacyDatabaseUnmigratableException('row counts');
    }
  } finally {
    check.close();
  }
  if (isPlaintextSqliteFile(temp)) {
    throw const DatabaseCipherUnavailableException();
  }
}

/// Đặt khoá cho tệp tạm của lượt chuyển. Tệp tạm do chính lượt này vừa tạo
/// mà khoá không mở được (SQLITE_NOTADB) thì là lỗi ghi tệp tạm, không phải
/// lỗi của DB cũ hay của khoá: báo lỗi tạm để giữ DB cũ, lần sau làm lại.
void _applyKeyToTemp(Database database, String hexKey) {
  try {
    applyDatabaseKey(database, hexKey);
  } on DatabaseKeyRejectedException {
    throw const LegacyDatabaseMigrationRetryException('temp file unreadable');
  }
}

Map<String, int> _tableRowCounts(Database database, String schema) {
  final tables = database.select('''
    SELECT name FROM $schema.sqlite_master
    WHERE type = 'table' AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\';
  ''');
  return {
    for (final row in tables)
      row['name'] as String:
          database
                  .select(
                    'SELECT count(*) AS n FROM $schema.'
                    '${_quoteIdentifier(row['name'] as String)};',
                  )
                  .first['n']
              as int,
  };
}

bool _sameCounts(Map<String, int> left, Map<String, int> right) {
  if (left.length != right.length) return false;
  for (final entry in left.entries) {
    if (right[entry.key] != entry.value) return false;
  }
  return true;
}

String _quoteIdentifier(String name) => '"${name.replaceAll('"', '""')}"';

void _deleteWithSidecars(String path) {
  _deleteIfExists(path);
  _deleteSidecars(path);
}

void _deleteSidecars(String path) {
  for (final suffix in _sidecarSuffixes) {
    _deleteIfExists('$path$suffix');
  }
}

void _deleteIfExists(String path) {
  final file = File(path);
  if (file.existsSync()) file.deleteSync();
}

/// Bytes ngẫu nhiên từ bộ sinh số an toàn.
Uint8List secureRandomBytes(int length, [Random? random]) {
  final source = random ?? Random.secure();
  return Uint8List.fromList(
    List<int>.generate(length, (_) => source.nextInt(256)),
  );
}
