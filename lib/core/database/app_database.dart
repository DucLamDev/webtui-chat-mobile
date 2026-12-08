import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../security/protected_data_gate.dart';
import '../security/secure_key_value_store.dart';
import 'encrypted_database.dart';

/// Scope / khoá của khoá gốc mã hoá tệp đã tải (xem [AppDatabase.mediaCacheKey]).
/// Không theo máy chủ: kho tệp dùng chung, mỗi tệp có muối riêng.
const _localSecurityScope = 'local_security';
const _mediaCacheKeyName = 'media_cache_key_v1';

final class AppDatabase implements QueryExecutorUser {
  AppDatabase(this._executor);

  final QueryExecutor _executor;
  bool _isOpen = false;
  bool _schemaReady = false;

  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}

  Future<void> putKeyValue({
    required String scope,
    required String key,
    required String value,
    DateTime? updatedAt,
  }) async {
    await _ensureOpen();

    await _executor.runInsert(
      '''
      INSERT INTO key_value_entries(scope, key, value, updated_at)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(scope, key) DO UPDATE SET
        value = excluded.value,
        updated_at = excluded.updated_at;
      ''',
      [
        scope,
        key,
        value,
        (updatedAt ?? DateTime.now().toUtc()).toIso8601String(),
      ],
    );
  }

  Future<String?> readKeyValue({
    required String scope,
    required String key,
  }) async {
    await _ensureOpen();

    final rows = await _executor.runSelect(
      '''
      SELECT value
      FROM key_value_entries
      WHERE scope = ? AND key = ?
      LIMIT 1;
      ''',
      [scope, key],
    );

    if (rows.isEmpty) {
      return null;
    }
    return rows.single['value']?.toString();
  }

  /// Giá trị [key] của mọi scope bắt đầu đúng bằng [prefix]. So khớp tiền tố
  /// bằng `substr` (không dùng LIKE) để `_` / `%` trong mã không thành ký tự
  /// đại diện.
  Future<List<({String scope, String value})>> readKeyValuesWithScopePrefix({
    required String prefix,
    required String key,
  }) async {
    await _ensureOpen();

    final rows = await _executor.runSelect(
      '''
      SELECT scope, value
      FROM key_value_entries
      WHERE key = ? AND substr(scope, 1, length(?)) = ?
      ORDER BY scope;
      ''',
      [key, prefix, prefix],
    );
    return [
      for (final row in rows)
        if (row['scope'] != null && row['value'] != null)
          (scope: row['scope'].toString(), value: row['value'].toString()),
    ];
  }

  Future<void> deleteKeyValue({
    required String scope,
    required String key,
  }) async {
    await _ensureOpen();

    await _executor.runDelete(
      '''
      DELETE FROM key_value_entries
      WHERE scope = ? AND key = ?;
      ''',
      [scope, key],
    );
  }

  Future<void> deleteScope(String scope) async {
    await _ensureOpen();

    await _executor.runDelete(
      '''
      DELETE FROM key_value_entries
      WHERE scope = ?;
      ''',
      [scope],
    );
  }

  Future<void> deleteScopesWithPrefix(String prefix) async {
    await _ensureOpen();

    await _executor.runDelete(
      '''
      DELETE FROM key_value_entries
      WHERE scope LIKE ?;
      ''',
      ['$prefix%'],
    );
  }

  /// Khoá gốc (32 byte) mã hoá tệp đã tải trên máy
  /// (`lib/core/storage/encrypted_media_file.dart`). Nằm trong DB đã mã hoá,
  /// sinh một lần bằng bộ sinh số an toàn; hai lượt gọi cùng lúc vẫn nhận cùng
  /// một khoá (INSERT OR IGNORE rồi đọc lại).
  Future<Uint8List> mediaCacheKey() {
    final pending = _mediaCacheKey;
    if (pending != null) return pending;
    final next = _loadMediaCacheKey();
    _mediaCacheKey = next;
    // Lỗi (DB chưa mở được) thì lần sau đọc lại, không nhớ lỗi mãi.
    next.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_mediaCacheKey, next)) _mediaCacheKey = null;
      },
    );
    return next;
  }

  Future<Uint8List>? _mediaCacheKey;

  Future<Uint8List> _loadMediaCacheKey() async {
    await _ensureOpen();
    await _executor.runInsert(
      '''
      INSERT OR IGNORE INTO key_value_entries(scope, key, value, updated_at)
      VALUES (?, ?, ?, ?);
      ''',
      [
        _localSecurityScope,
        _mediaCacheKeyName,
        generateDatabaseKeyHex(),
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    final stored = await readKeyValue(
      scope: _localSecurityScope,
      key: _mediaCacheKeyName,
    );
    if (!isValidDatabaseKeyHex(stored)) {
      throw StateError('media cache key is missing or malformed');
    }
    return Uint8List.fromList([
      for (var i = 0; i < stored!.length; i += 2)
        int.parse(stored.substring(i, i + 2), radix: 16),
    ]);
  }

  Future<void> close() => _executor.close();

  Future<void> _ensureOpen() async {
    if (_isOpen) {
      return;
    }

    await _executor.ensureOpen(this);
    _isOpen = true;
    await _ensureSchema();
  }

  Future<void> _ensureSchema() async {
    if (_schemaReady) {
      return;
    }

    await _executor.runCustom('''
      CREATE TABLE IF NOT EXISTS key_value_entries (
        scope TEXT NOT NULL DEFAULT 'app',
        key TEXT NOT NULL,
        value TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (scope, key)
      );
    ''');
    // Version 1 wrote server-derived data without an instance boundary. It is
    // impossible to attribute those rows safely after enabling multi-instance
    // self-hosting, so migrate by deleting them instead of guessing ownership.
    await _executor.runDelete('''
      DELETE FROM key_value_entries
      WHERE scope IN ('conversation_drafts', 'workspace_runtime', 'session')
         OR scope LIKE 'conversation_cache:%'
         OR scope LIKE 'message_cache:%'
         OR scope LIKE 'message_outbox:%'
         OR scope LIKE 'workspace_sync:%'
         OR scope LIKE 'workspace:%';
      ''', const []);
    _schemaReady = true;
  }
}

/// Nơi cất khoá DB (64 chữ số hex).
abstract interface class DatabaseKeyStore {
  Future<String?> read();
  Future<void> write(String hexKey);

  /// Xoá mục khoá (chỉ dùng khi mục khoá hỏng hẳn, xem
  /// [prepareEncryptedDatabase]).
  Future<void> delete();
}

/// Khoá DB trong kho khoá của máy (`flutter_secure_storage`: Keychain chế độ
/// "sau lần mở khoá đầu, chỉ máy này" / Android Keystore).
final class SecureDatabaseKeyStore implements DatabaseKeyStore {
  const SecureDatabaseKeyStore(
    this._store, {
    ProtectedDataGate gate = const ProtectedDataGate(),
  }) : _gate = gate;

  final SecureKeyValueStore _store;
  final ProtectedDataGate _gate;

  // Thử ngay trước (máy khoá mà đã mở khoá lần đầu vẫn đọc được); lỗi thì
  // chờ máy mở khoá rồi thử lại, không bao giờ coi lỗi đọc là "chưa có khoá".
  @override
  Future<String?> read() async {
    try {
      return await _store.read(SecureStoreKey.localDatabaseKey);
    } on Object {
      return _gate.run(() => _store.read(SecureStoreKey.localDatabaseKey));
    }
  }

  @override
  Future<void> write(String hexKey) async {
    try {
      await _store.write(SecureStoreKey.localDatabaseKey, hexKey);
    } on Object {
      await _gate.run(
        () => _store.write(SecureStoreKey.localDatabaseKey, hexKey),
      );
    }
  }

  @override
  Future<void> delete() async {
    try {
      await _store.delete(SecureStoreKey.localDatabaseKey);
    } on Object {
      await _gate.run(() => _store.delete(SecureStoreKey.localDatabaseKey));
    }
  }
}

/// Đếm số LẦN MỞ APP liên tiếp đọc khoá DB lỗi (Android), lưu ở tệp nhỏ
/// không bí mật cạnh DB (`<DB>.key-read-failures`, chỉ chứa một số).
///
/// Một lần mở app chỉ được tính khi đọc lỗi lần thứ [failuresPerLaunch]
/// trong chính lần mở đó (đã thử lại, cách nhau theo chờ tăng dần của
/// [RetryingLazyDatabase]), và chỉ tính một lần. Đọc được khoá (kể cả "chưa
/// có khoá") thì đặt lại 0.
///
/// Mỗi lần mở app dùng một đối tượng mới ([createDriftConnection] tạo một
/// cái cho mỗi kết nối).
final class DatabaseKeyReadFailureCounter {
  DatabaseKeyReadFailureCounter(String databasePath)
    : path = '$databasePath.key-read-failures';

  /// Số lần đọc lỗi trong một lần mở app để tính lần mở đó là lỗi.
  static const failuresPerLaunch = 2;

  final String path;
  int _failuresThisLaunch = 0;
  int? _launches;

  /// Lần mở app này đã đọc lỗi đủ [failuresPerLaunch] lần chưa.
  bool get launchCounted => _failuresThisLaunch >= failuresPerLaunch;

  /// Ghi nhận một lần đọc lỗi; trả số lần mở app liên tiếp đã đọc lỗi (kể cả
  /// lần này nếu đã được tính).
  Future<int> recordFailure() async {
    _failuresThisLaunch += 1;
    final stored = _launches ?? await _read();
    if (_failuresThisLaunch == failuresPerLaunch) {
      _launches = stored + 1;
      try {
        await _write(_launches!);
      } on FileSystemException {
        // Không ghi được (đầy bộ nhớ...): lần mở sau đếm lại từ số cũ.
      }
    } else {
      _launches = stored;
    }
    return _launches!;
  }

  /// Đọc được khoá: đặt lại 0.
  Future<void> reset() async {
    _failuresThisLaunch = 0;
    _launches = 0;
    final file = File(path);
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      try {
        await _write(0);
      } on FileSystemException {
        // Lần đọc khoá được sau đặt lại.
      }
    }
  }

  Future<int> _read() async {
    try {
      return int.tryParse((await File(path).readAsString()).trim()) ?? 0;
    } on FileSystemException {
      return 0;
    }
  }

  /// Ghi nguyên tử: ghi tệp tạm rồi đổi tên đè lên.
  Future<void> _write(int value) async {
    final temp = File('$path.tmp');
    await temp.writeAsString('$value', flush: true);
    await temp.rename(path);
  }
}

/// Số lần mở app liên tiếp đọc khoá DB lỗi (Android) thì coi là mất khoá.
const unreadableKeyLaunchLimit = 3;

/// Kho tin trên máy: tệp SQLite mã hoá bằng SQLite3MultipleCiphers
/// ([databaseCipher]), khoá lấy từ [keyStore]. Lần đầu chạy bản này thì DB
/// chữ thường cũ được chuyển sang DB mã hoá (giữ đủ tin, nháp, hàng chờ gửi).
///
/// Mở lỗi (kho khoá chưa đọc được, DB bận, đầy bộ nhớ...) thì mở lại sau
/// một lúc, chờ tăng dần ([RetryingLazyDatabase]), không hỏng suốt lần chạy.
QueryExecutor createDriftConnection({
  required DatabaseKeyStore keyStore,
  String fileName = 'webtui_chat.sqlite',
  Future<Directory> Function()? directory,
  @visibleForTesting bool? isAndroid,
  @visibleForTesting DateTime Function()? clock,
}) {
  DatabaseKeyReadFailureCounter? failures;
  return RetryingLazyDatabase(() async {
    final folder = await (directory ?? getApplicationSupportDirectory)();
    final path = p.join(folder.path, fileName);
    final counter = failures ??= DatabaseKeyReadFailureCounter(path);
    final key = await prepareEncryptedDatabase(
      path: path,
      keyStore: keyStore,
      readFailures: counter,
      isAndroid: isAndroid,
    );
    return NativeDatabase.createInBackground(
      File(path),
      setup: (database) => applyDatabaseKey(database, key),
    );
  }, clock: clock);
}

/// Kho tin đang trong thời gian chờ sau lần mở lỗi ([RetryingLazyDatabase]):
/// lỗi tạm, thử lại sau [retryIn].
final class DatabaseRetryLaterException implements Exception {
  const DatabaseRetryLaterException(this.retryIn);

  final Duration retryIn;

  @override
  String toString() =>
      'DatabaseRetryLaterException(${retryIn.inMilliseconds} ms)';
}

/// Như `LazyDatabase` của drift nhưng KHÔNG nhớ lỗi mở: lượt mở lỗi thì chạy
/// lại [opener] từ đầu, sau thời gian chờ tăng dần ([retryDelays]: 5 s,
/// 10 s, 20 s, 40 s, rồi 60 s mỗi lần). Trong thời gian chờ, mọi lệnh gọi DB
/// ném ngay [DatabaseRetryLaterException] (không mở lại: đầy bộ nhớ thì mỗi
/// lần mở lại là một lần chép cả kho). Mở được thì đặt lại. Các lượt gọi
/// cùng lúc dùng chung một lượt mở.
final class RetryingLazyDatabase extends QueryExecutor {
  RetryingLazyDatabase(this.opener, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// Thời gian chờ sau lần mở lỗi thứ 1, 2, 3...; hết danh sách thì dùng
  /// mục cuối.
  static const retryDelays = [
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 40),
    Duration(seconds: 60),
  ];

  final Future<QueryExecutor> Function() opener;
  final DateTime Function() _clock;

  QueryExecutor? _delegate;
  Future<QueryExecutor>? _opening;
  bool _closed = false;
  int _failures = 0;
  DateTime? _retryAt;

  void _noteFailure() {
    final delay =
        retryDelays[_failures < retryDelays.length
            ? _failures
            : retryDelays.length - 1];
    _failures += 1;
    _retryAt = _clock().add(delay);
  }

  void _noteOpened() {
    _failures = 0;
    _retryAt = null;
  }

  @override
  SqlDialect get dialect => SqlDialect.sqlite;

  QueryExecutor get _open {
    final delegate = _delegate;
    if (delegate == null) {
      throw StateError('database is not open');
    }
    return delegate;
  }

  Future<QueryExecutor> _awaitOpened() {
    final delegate = _delegate;
    if (delegate != null) return Future.value(delegate);
    if (_closed) return Future.error(StateError('database is closed'));
    final pending = _opening;
    if (pending != null) return pending;
    final retryAt = _retryAt;
    if (retryAt != null) {
      final wait = retryAt.difference(_clock());
      if (wait > Duration.zero) {
        return Future.error(DatabaseRetryLaterException(wait));
      }
    }
    final next = Future.sync(opener);
    _opening = next;
    next.then<void>(
      (opened) {
        if (!identical(_opening, next)) return;
        _opening = null;
        _delegate = opened;
      },
      onError: (Object _) {
        // Lần sau (hết thời gian chờ) mở lại từ đầu.
        if (identical(_opening, next)) {
          _opening = null;
          _noteFailure();
        }
      },
    );
    return next;
  }

  @override
  Future<bool> ensureOpen(QueryExecutorUser user) async {
    final delegate = await _awaitOpened();
    // Đóng trong lúc đang mở dở: [close] đóng kết nối vừa mở.
    if (_closed) throw StateError('database is closed');
    // [_delegate] được gán trong `then` ở trên, có thể chưa chạy tới.
    _delegate ??= delegate;
    try {
      final opened = await delegate.ensureOpen(user);
      _noteOpened();
      return opened;
    } on Object {
      // Mở tệp lỗi sau khi đã chuẩn bị: bỏ kết nối này, lần sau (hết thời
      // gian chờ) làm lại.
      if (identical(_delegate, delegate)) {
        _delegate = null;
        _noteFailure();
      }
      try {
        await delegate.close();
      } on Object {
        // Kết nối hỏng: không đóng được cũng bỏ.
      }
      rethrow;
    }
  }

  @override
  QueryExecutor beginExclusive() => _open.beginExclusive();

  @override
  TransactionExecutor beginTransaction() => _open.beginTransaction();

  @override
  Future<void> runBatched(BatchedStatements statements) =>
      _open.runBatched(statements);

  @override
  Future<void> runCustom(String statement, [List<Object?>? args]) =>
      _open.runCustom(statement, args);

  @override
  Future<int> runDelete(String statement, List<Object?> args) =>
      _open.runDelete(statement, args);

  @override
  Future<int> runInsert(String statement, List<Object?> args) =>
      _open.runInsert(statement, args);

  @override
  Future<List<Map<String, Object?>>> runSelect(
    String statement,
    List<Object?> args,
  ) => _open.runSelect(statement, args);

  @override
  Future<int> runUpdate(String statement, List<Object?> args) =>
      _open.runUpdate(statement, args);

  @override
  Future<void> close() async {
    _closed = true;
    var delegate = _delegate;
    final pending = _opening;
    if (delegate == null && pending != null) {
      try {
        delegate = await pending;
      } on Object {
        return;
      }
    }
    _delegate = null;
    await delegate?.close();
  }
}

/// Lấy (hoặc tạo) khoá DB rồi chuẩn bị tệp [path]; trả khoá để mở DB.
///
/// - Đọc kho khoá lỗi: ném lỗi, không tạo khoá mới, không đụng tệp DB.
///   Riêng Android ([isAndroid]): đọc lỗi ở [unreadableKeyLaunchLimit] lần
///   mở app liên tiếp ([readFailures], mỗi lần đã thử lại) thì coi là mất
///   khoá (Keystore hỏng, dữ liệu bị chép sang máy khác mà khoá Keystore
///   không theo): cất DB như khi mất khoá (không xoá), xoá mục khoá hỏng
///   rồi tạo khoá mới. iPhone: lỗi Keychain luôn coi là tạm (đã chờ máy mở
///   khoá trong [SecureDatabaseKeyStore]).
/// - Chưa có khoá (cài mới, hoặc kho khoá bị xoá): DB mã hoá còn sót không
///   mở được nữa nên được cất ([quarantineUnreadableDatabase], không xoá);
///   DB chữ thường cũ thì được chuyển.
/// - Có khoá mà DB không mở được (tệp hỏng / khoá khác): cất tệp rồi tạo DB
///   mới, app vẫn chạy.
/// - DB chữ thường cũ không chuyển được và sẽ không bao giờ chuyển được
///   ([LegacyDatabaseUnmigratableException]): cất tệp, tạo DB mới. Lỗi tạm
///   (bận, I/O, đầy bộ nhớ) ném ra để lần sau thử lại.
Future<String> prepareEncryptedDatabase({
  required String path,
  required DatabaseKeyStore keyStore,
  DatabaseKeyReadFailureCounter? readFailures,
  bool? isAndroid,
}) async {
  String? key;
  var readOk = false;
  try {
    key = await keyStore.read();
    readOk = true;
  } on Object {
    if (readFailures == null || !(isAndroid ?? Platform.isAndroid)) rethrow;
    final launches = await readFailures.recordFailure();
    if (!readFailures.launchCounted || launches < unreadableKeyLaunchLimit) {
      rethrow;
    }
    debugPrint(
      'Local database key unreadable on $launches launches; '
      'database set aside, new key created.',
    );
    await Isolate.run(() => _quarantineEncryptedDatabase(path));
    await keyStore.delete();
    key = null;
  }
  if (readOk) await readFailures?.reset();
  if (!isValidDatabaseKeyHex(key)) {
    await Isolate.run(() => _quarantineEncryptedDatabase(path));
    final created = generateDatabaseKeyHex();
    await keyStore.write(created);
    if (await keyStore.read() != created) {
      throw StateError('database key was not persisted');
    }
    key = created;
    await readFailures?.reset();
  }
  final hexKey = key!;
  try {
    await Isolate.run(() => prepareEncryptedDatabaseFile(path, hexKey));
  } on DatabaseKeyRejectedException {
    debugPrint('Local database key rejected; database set aside.');
    await Isolate.run(() => quarantineUnreadableDatabase(path));
  } on LegacyDatabaseUnmigratableException catch (error) {
    debugPrint(
      'Legacy local database could not be migrated ($error); '
      'database set aside.',
    );
    await Isolate.run(() {
      deleteMigrationTemp(path);
      quarantineUnreadableDatabase(path);
    });
  }
  return hexKey;
}

/// Cất DB mã hoá không còn khoá để mở; DB chữ thường cũ thì để nguyên (được
/// chuyển bằng khoá mới).
void _quarantineEncryptedDatabase(String path) {
  final file = File(path);
  if (file.existsSync() &&
      file.lengthSync() > 0 &&
      !isPlaintextSqliteFile(path)) {
    quarantineUnreadableDatabase(path);
  }
}

QueryExecutor createInMemoryDriftConnection() {
  return NativeDatabase.memory();
}
