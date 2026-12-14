import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart'
    show OpeningDetails, QueryExecutor, QueryExecutorUser, SqlDialect;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:webtui_chat/core/database/app_database.dart';
import 'package:webtui_chat/core/database/encrypted_database.dart';
import 'package:webtui_chat/core/security/protected_data_gate.dart';
import 'package:webtui_chat/core/security/secure_key_value_store.dart';

/// Kho khoá giả trong bộ nhớ.
final class _MemoryKeyStore implements DatabaseKeyStore {
  _MemoryKeyStore([this.value]);

  String? value;
  Object? readError;
  int writes = 0;
  int deletes = 0;

  @override
  Future<String?> read() async {
    final error = readError;
    if (error != null) throw error;
    return value;
  }

  @override
  Future<void> write(String hexKey) async {
    writes += 1;
    value = hexKey;
  }

  /// Xoá mục khoá hỏng: lần đọc sau không còn lỗi.
  @override
  Future<void> delete() async {
    deletes += 1;
    value = null;
    readError = null;
  }
}

/// Kho khoá máy giả: [failures] lần đọc / ghi đầu ném lỗi.
final class _FlakySecureStore implements SecureKeyValueStore {
  _FlakySecureStore({this.value, this.failures = 0});

  String? value;
  int failures;
  int reads = 0;

  void _maybeFail() {
    if (failures > 0) {
      failures -= 1;
      throw StateError('keystore unavailable');
    }
  }

  @override
  Future<String?> read(SecureStoreKey key) async {
    expect(key, SecureStoreKey.localDatabaseKey);
    reads += 1;
    _maybeFail();
    return value;
  }

  @override
  Future<void> write(SecureStoreKey key, String value) async {
    expect(key, SecureStoreKey.localDatabaseKey);
    _maybeFail();
    this.value = value;
  }

  @override
  Future<void> delete(SecureStoreKey key) async => fail('must not delete');

  @override
  Future<void> clearSession() async => fail('must not clear');
}

const _scope = 'instance_v2:1111aaaa:';
const _marker = 'CHUOI-DANH-DAU-BI-MAT-7f3a';

final _entries = <({String scope, String key, String value})>[
  (
    scope: '${_scope}message_cache:ws-1:ch-1',
    key: 'messages',
    value: '[{"body":"tin $_marker"}]',
  ),
  (
    scope: '${_scope}conversation_drafts',
    key: 'ws-1:ch-1',
    value: 'nháp $_marker',
  ),
  (
    scope: '${_scope}message_outbox:ws-1:ch-1',
    key: 'pending',
    value: '[{"client_id":"c-1","body":"chờ gửi $_marker"}]',
  ),
];

void main() {
  late Directory temp;
  late String dbPath;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('encrypted-db-');
    dbPath = p.join(temp.path, 'webtui_chat.sqlite');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  AppDatabase openEncrypted(
    DatabaseKeyStore keys, {
    DateTime Function()? clock,
  }) => AppDatabase(
    createDriftConnection(
      keyStore: keys,
      directory: () async => temp,
      clock: clock,
    ),
  );

  Future<void> writeEntries(AppDatabase database) async {
    for (final entry in _entries) {
      await database.putKeyValue(
        scope: entry.scope,
        key: entry.key,
        value: entry.value,
      );
    }
  }

  Future<void> expectEntries(AppDatabase database) async {
    for (final entry in _entries) {
      expect(
        await database.readKeyValue(scope: entry.scope, key: entry.key),
        entry.value,
      );
    }
  }

  /// Mọi byte trên đĩa của thư mục DB (kể cả journal / WAL / tệp tạm).
  String diskContents() {
    final buffer = StringBuffer();
    for (final entity in temp.listSync(recursive: true)) {
      if (entity is File) {
        buffer.write(latin1.decode(entity.readAsBytesSync()));
      }
    }
    return buffer.toString();
  }

  bool diskContainsMarker() {
    final text = diskContents();
    return text.contains(_marker) ||
        text.contains(latin1.decode(utf8.encode(_marker)));
  }

  Future<void> createLegacyPlaintextDatabase() async {
    final legacy = AppDatabase(NativeDatabase(File(dbPath)));
    await writeEntries(legacy);
    await legacy.close();
    expect(isPlaintextSqliteFile(dbPath), isTrue);
    expect(diskContainsMarker(), isTrue, reason: 'DB cũ phải là chữ thường');
  }

  String sha(String path) =>
      sha256.convert(File(path).readAsBytesSync()).toString();

  test('tin, nháp, hàng chờ gửi không lộ ra byte của tệp DB', () async {
    final keys = _MemoryKeyStore();
    final database = openEncrypted(keys);
    await writeEntries(database);
    await expectEntries(database);
    await database.close();

    expect(isValidDatabaseKeyHex(keys.value), isTrue);
    expect(File(dbPath).existsSync(), isTrue);
    expect(isPlaintextSqliteFile(dbPath), isFalse);
    expect(diskContainsMarker(), isFalse);

    // Mở lại bằng đúng khoá đọc được đủ.
    final reopened = openEncrypted(keys);
    await expectEntries(reopened);
    await reopened.close();
  });

  test('chuyển DB chữ thường cũ sang DB mã hoá giữ đủ dữ liệu', () async {
    await createLegacyPlaintextDatabase();

    final keys = _MemoryKeyStore();
    final database = openEncrypted(keys);
    await expectEntries(database);
    await database.close();

    expect(isPlaintextSqliteFile(dbPath), isFalse);
    expect(File(migrationTempPath(dbPath)).existsSync(), isFalse);
    expect(diskContainsMarker(), isFalse);
    expect(keys.writes, 1);

    // Lần mở sau không chuyển lại, dữ liệu vẫn đủ.
    expect(
      prepareEncryptedDatabaseFile(dbPath, keys.value!),
      EncryptedDatabaseState.encrypted,
    );
    final again = openEncrypted(keys);
    await expectEntries(again);
    await again.close();
  });

  for (final stage in DatabaseMigrationStage.values) {
    test(
      'bị tắt giữa chừng (${stage.name}) thì lần sau chuyển lại đúng',
      () async {
        await createLegacyPlaintextDatabase();
        final key = generateDatabaseKeyHex();
        final before = sha(dbPath);

        expect(
          () => prepareEncryptedDatabaseFile(
            dbPath,
            key,
            onStage: (current) {
              if (current == stage) throw const _Killed();
            },
          ),
          throwsA(isA<_Killed>()),
        );
        // DB cũ còn nguyên, tệp tạm dở còn nằm đó như sau khi bị tắt thật.
        expect(sha(dbPath), before);
        expect(File(migrationTempPath(dbPath)).existsSync(), isTrue);

        final database = openEncrypted(_MemoryKeyStore(key));
        await expectEntries(database);
        await database.close();
        expect(File(migrationTempPath(dbPath)).existsSync(), isFalse);
        expect(diskContainsMarker(), isFalse);
      },
    );
  }

  test('tệp tạm hỏng của lượt trước được dọn trước khi chuyển', () async {
    await createLegacyPlaintextDatabase();
    File(migrationTempPath(dbPath)).writeAsStringSync('rác $_marker');
    File('${migrationTempPath(dbPath)}-journal').writeAsStringSync('rác');

    final database = openEncrypted(_MemoryKeyStore());
    await expectEntries(database);
    await database.close();
    expect(File(migrationTempPath(dbPath)).existsSync(), isFalse);
    expect(diskContainsMarker(), isFalse);
  });

  test('sai khoá thì không mở được và không đụng tới tệp', () async {
    final keys = _MemoryKeyStore();
    final database = openEncrypted(keys);
    await writeEntries(database);
    await database.close();
    final before = sha(dbPath);

    final wrong = generateDatabaseKeyHex();
    expect(
      () => prepareEncryptedDatabaseFile(dbPath, wrong),
      throwsA(isA<DatabaseKeyRejectedException>()),
    );
    final raw = sqlite3.open(dbPath);
    expect(
      () => applyDatabaseKey(raw, wrong),
      throwsA(isA<DatabaseKeyRejectedException>()),
    );
    raw.close();
    expect(sha(dbPath), before);

    // Đúng khoá vẫn đọc đủ sau các lần thử sai.
    final reopened = openEncrypted(keys);
    await expectEntries(reopened);
    await reopened.close();
  });

  test('khoá trong kho khác khoá của DB: cất tệp cũ, tạo DB mới', () async {
    final database = openEncrypted(_MemoryKeyStore());
    await writeEntries(database);
    await database.close();
    final before = sha(dbPath);

    final other = _MemoryKeyStore(generateDatabaseKeyHex());
    final fresh = openEncrypted(other);
    expect(
      await fresh.readKeyValue(scope: _entries.first.scope, key: 'messages'),
      isNull,
    );
    await fresh.close();
    // Tệp cũ không bị sửa / xoá, chỉ được cất sang chỗ khác.
    final kept = quarantinedDatabasePaths(dbPath);
    expect(kept, hasLength(1));
    expect(sha(kept.single), before);
  });

  test('cất DB: đổi tên cả -wal / -shm / -journal, giữ tối đa 2 bản', () {
    for (var round = 0; round < 3; round++) {
      File(dbPath).writeAsStringSync('db $round');
      File('$dbPath-wal').writeAsStringSync('wal $round');
      File('$dbPath-journal').writeAsStringSync('journal $round');
      quarantineUnreadableDatabase(dbPath);
      expect(File(dbPath).existsSync(), isFalse);
      expect(File('$dbPath-wal').existsSync(), isFalse);
      expect(File('$dbPath-journal').existsSync(), isFalse);
    }
    final kept = quarantinedDatabasePaths(dbPath);
    expect(kept, hasLength(maxQuarantinedDatabases));
    // Mới nhất trước, mỗi bản đi cùng WAL / journal của chính nó.
    expect(File(kept.first).readAsStringSync(), 'db 2');
    expect(File('${kept.first}-wal').readAsStringSync(), 'wal 2');
    expect(File('${kept.first}-journal').readAsStringSync(), 'journal 2');
    expect(File(kept.last).readAsStringSync(), 'db 1');
    // Bản cũ nhất bị xoá cùng tệp đi kèm.
    final leftovers = temp
        .listSync()
        .whereType<File>()
        .map((f) => File(f.path).readAsStringSync())
        .where((text) => text.endsWith(' 0'));
    expect(leftovers, isEmpty);
  });

  for (final empty in <String?>[null, '']) {
    test(
      'mất khoá (kho khoá trả ${empty == null ? 'null' : 'rỗng'}) thì cất DB '
      'mã hoá, không xoá, tạo DB mới',
      () async {
        final database = openEncrypted(_MemoryKeyStore());
        await writeEntries(database);
        await database.close();
        final before = sha(dbPath);

        final keys = _MemoryKeyStore(empty);
        final fresh = openEncrypted(keys);
        await fresh.putKeyValue(scope: 'app', key: 'k', value: 'v');
        expect(await fresh.readKeyValue(scope: 'app', key: 'k'), 'v');
        expect(
          await fresh.readKeyValue(
            scope: _entries.first.scope,
            key: 'messages',
          ),
          isNull,
        );
        await fresh.close();
        expect(isValidDatabaseKeyHex(keys.value), isTrue);
        expect(diskContainsMarker(), isFalse);
        final kept = quarantinedDatabasePaths(dbPath);
        expect(kept, hasLength(1));
        expect(sha(kept.single), before);
      },
    );
  }

  test(
    'DB cũ không chuyển được (lỗi SQL khi chép) thì cất, tạo DB mới',
    () async {
      await createLegacyPlaintextDatabase();
      // Bảng ảo FTS: bảng phụ bị tạo hai lần, lỗi SQL, thử lại bao nhiêu lần
      // cũng vậy.
      final raw = sqlite3.open(dbPath);
      raw.execute('CREATE VIRTUAL TABLE broken USING fts5(body);');
      raw.execute("INSERT INTO broken (body) VALUES ('x');");
      raw.close();
      final before = sha(dbPath);

      final keys = _MemoryKeyStore();
      final fresh = openEncrypted(keys);
      await fresh.putKeyValue(scope: 'app', key: 'k', value: 'v');
      expect(await fresh.readKeyValue(scope: 'app', key: 'k'), 'v');
      await fresh.close();
      expect(isPlaintextSqliteFile(dbPath), isFalse);
      expect(File(migrationTempPath(dbPath)).existsSync(), isFalse);
      final kept = quarantinedDatabasePaths(dbPath);
      expect(kept, hasLength(1));
      expect(sha(kept.single), before);
    },
  );

  test(
    'DB cũ đang bận (lỗi tạm): không cất, lần dùng sau chuyển lại được',
    () async {
      await createLegacyPlaintextDatabase();
      final before = sha(dbPath);
      final holder = sqlite3.open(dbPath);
      holder.execute('BEGIN EXCLUSIVE;');

      final keys = _MemoryKeyStore();
      var now = DateTime.utc(2026, 12, 8, 9);
      final database = openEncrypted(keys, clock: () => now);
      await expectLater(
        database.readKeyValue(scope: _entries.first.scope, key: 'messages'),
        throwsA(anything),
      );
      expect(quarantinedDatabasePaths(dbPath), isEmpty);
      holder.execute('ROLLBACK;');
      holder.close();
      expect(sha(dbPath), before);

      // Trong thời gian chờ: báo lỗi tạm ngay, không mở lại.
      await expectLater(
        database.readKeyValue(scope: _entries.first.scope, key: 'messages'),
        throwsA(isA<DatabaseRetryLaterException>()),
      );
      expect(isPlaintextSqliteFile(dbPath), isTrue);

      // Cùng đối tượng DB: lượt mở lỗi không bị nhớ, hết chờ thì mở lại.
      now = now.add(const Duration(seconds: 5));
      await expectEntries(database);
      await database.close();
      expect(isPlaintextSqliteFile(dbPath), isFalse);
      expect(diskContainsMarker(), isFalse);
    },
  );

  test(
    'lược đồ chỉ có bảng thường (lượt chuyển DB cũ chỉ đúng với loại này)',
    () async {
      final database = AppDatabase(NativeDatabase(File(dbPath)));
      await writeEntries(database);
      await database.close();

      final raw = sqlite3.open(dbPath);
      addTearDown(raw.close);
      const reminder =
          'Lược đồ có bảng ảo / AUTOINCREMENT / cột generated: sửa lượt chuyển '
          'DB cũ trong lib/core/database/encrypted_database.dart '
          '(_migratePlaintext) trước, rồi mới sửa test này.';
      final objects = raw.select(
        'SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL;',
      );
      expect(objects, isNotEmpty);
      for (final row in objects) {
        final sql = (row['sql'] as String).toUpperCase();
        expect(sql, isNot(contains('VIRTUAL TABLE')), reason: reminder);
        expect(sql, isNot(contains('AUTOINCREMENT')), reason: reminder);
        expect(sql, isNot(contains('GENERATED')), reason: reminder);
        if (row['type'] == 'table') {
          final name = (row['name'] as String).replaceAll('"', '""');
          for (final column in raw.select('PRAGMA table_xinfo("$name");')) {
            expect(column['hidden'], 0, reason: reminder);
          }
        }
      }
      expect(
        raw.select(
          "SELECT 1 FROM sqlite_master WHERE name = 'sqlite_sequence';",
        ),
        isEmpty,
        reason: reminder,
      );
    },
  );

  test('đọc kho khoá lỗi thì báo lỗi, không tạo khoá mới / xoá DB', () async {
    final keys = _MemoryKeyStore();
    final database = openEncrypted(keys);
    await writeEntries(database);
    await database.close();
    final before = sha(dbPath);
    final key = keys.value;

    keys.readError = StateError('keychain locked');
    await expectLater(
      prepareEncryptedDatabase(path: dbPath, keyStore: keys),
      throwsA(isA<StateError>()),
    );
    expect(keys.value, key);
    expect(sha(dbPath), before);
  });

  test('khoá DB là 32 byte ngẫu nhiên, khoá sai dạng bị từ chối', () {
    final first = generateDatabaseKeyHex();
    expect(isValidDatabaseKeyHex(first), isTrue);
    expect(first, isNot(generateDatabaseKeyHex()));
    expect(isValidDatabaseKeyHex("abc'; --"), isFalse);
    final memory = sqlite3.openInMemory();
    expect(() => applyDatabaseKey(memory, "x'; --"), throwsArgumentError);
    memory.close();
  });

  test(
    'khoá gốc của kho tệp nằm trong DB, gọi lại vẫn cùng một khoá',
    () async {
      final keys = _MemoryKeyStore();
      final database = openEncrypted(keys);
      final results = await Future.wait([
        database.mediaCacheKey(),
        database.mediaCacheKey(),
      ]);
      expect(results.first, hasLength(32));
      expect(results.last, results.first);
      await database.close();

      final reopened = openEncrypted(keys);
      expect(await reopened.mediaCacheKey(), results.first);
      await reopened.close();
    },
  );

  group('đọc khoá lỗi nhiều lần mở app (Android)', () {
    /// Một lần mở app: [attempts] lượt mở DB (thử lại trong lần mở đó).
    Future<String?> launch(
      _MemoryKeyStore keys, {
      int attempts = 2,
      bool isAndroid = true,
    }) async {
      final counter = DatabaseKeyReadFailureCounter(dbPath);
      for (var i = 0; i < attempts; i++) {
        try {
          return await prepareEncryptedDatabase(
            path: dbPath,
            keyStore: keys,
            readFailures: counter,
            isAndroid: isAndroid,
          );
        } on StateError {
          // Lỗi đọc khoá: thử lại.
        }
      }
      return null;
    }

    Future<(_MemoryKeyStore, String)> encryptedDatabase() async {
      final keys = _MemoryKeyStore();
      final database = openEncrypted(keys);
      await writeEntries(database);
      await database.close();
      return (keys, sha(dbPath));
    }

    String counterText() =>
        File(DatabaseKeyReadFailureCounter(dbPath).path).readAsStringSync();

    test(
      '2 lần mở lỗi chưa cất DB, lần mở thứ 3 cất DB, tạo khoá mới',
      () async {
        final (keys, before) = await encryptedDatabase();
        final oldKey = keys.value;
        keys.readError = StateError('keystore broken');

        // Lần mở 1 thử 3 lượt: chỉ tính một lần mở.
        expect(await launch(keys, attempts: 3), isNull);
        expect(counterText(), '1');
        expect(await launch(keys), isNull);
        expect(counterText(), '2');
        expect(quarantinedDatabasePaths(dbPath), isEmpty);
        expect(sha(dbPath), before);
        expect(keys.deletes, 0);

        // Lần mở 3: lượt đầu vẫn chỉ báo lỗi, lượt thử lại thì coi là mất khoá.
        final counter = DatabaseKeyReadFailureCounter(dbPath);
        await expectLater(
          prepareEncryptedDatabase(
            path: dbPath,
            keyStore: keys,
            readFailures: counter,
            isAndroid: true,
          ),
          throwsA(isA<StateError>()),
        );
        expect(quarantinedDatabasePaths(dbPath), isEmpty);
        final newKey = await prepareEncryptedDatabase(
          path: dbPath,
          keyStore: keys,
          readFailures: counter,
          isAndroid: true,
        );
        expect(keys.deletes, 1);
        expect(isValidDatabaseKeyHex(newKey), isTrue);
        expect(newKey, isNot(oldKey));
        expect(keys.value, newKey);
        // DB cũ được cất nguyên vẹn (không xoá), bộ đếm về 0.
        final kept = quarantinedDatabasePaths(dbPath);
        expect(kept, hasLength(1));
        expect(sha(kept.single), before);
        expect(File(counter.path).existsSync(), isFalse);

        // Kho mới dùng được.
        final fresh = openEncrypted(keys);
        await fresh.putKeyValue(scope: 'app', key: 'k', value: 'v');
        expect(await fresh.readKeyValue(scope: 'app', key: 'k'), 'v');
        await fresh.close();
      },
    );

    test('đọc được khoá thì đặt lại bộ đếm', () async {
      final (keys, before) = await encryptedDatabase();
      final key = keys.value;
      keys.readError = StateError('keystore busy');
      await launch(keys);
      await launch(keys);
      expect(counterText(), '2');

      keys.readError = null;
      expect(await launch(keys), key);
      expect(
        File(DatabaseKeyReadFailureCounter(dbPath).path).existsSync(),
        isFalse,
      );

      keys.readError = StateError('keystore busy');
      await launch(keys);
      await launch(keys);
      expect(counterText(), '2');
      expect(quarantinedDatabasePaths(dbPath), isEmpty);
      expect(sha(dbPath), before);
      expect(keys.deletes, 0);
    });

    test('iPhone: lỗi đọc khoá luôn là lỗi tạm, không cất DB', () async {
      final (keys, before) = await encryptedDatabase();
      final key = keys.value;
      keys.readError = StateError('keychain locked');
      for (var i = 0; i < 5; i++) {
        expect(await launch(keys, isAndroid: false), isNull);
      }
      expect(quarantinedDatabasePaths(dbPath), isEmpty);
      expect(sha(dbPath), before);
      expect(keys.deletes, 0);
      expect(keys.value, key);
      expect(
        File(DatabaseKeyReadFailureCounter(dbPath).path).existsSync(),
        isFalse,
      );
    });
  });

  test('câu lệnh chứa khoá lỗi: chuỗi lỗi không chứa khoá', () {
    final key = generateDatabaseKeyHex();
    final memory = sqlite3.openInMemory();
    addTearDown(memory.close);
    // Lỗi gốc của SQLite in nguyên câu lệnh (gồm khoá).
    expect(
      () => memory.execute("SELECT '$key' FROM no_such_table;"),
      throwsA(predicate((Object error) => error.toString().contains(key))),
    );

    Object? caught;
    try {
      executeKeyStatement(memory, "SELECT '$key' FROM no_such_table;");
    } on SqliteException catch (error) {
      caught = error;
      expect(error.resultCode, 1);
      expect(error.causingStatement, isNull);
      expect(error.parametersToStatement, isNull);
    }
    expect(caught, isNotNull);
    expect(caught.toString(), isNot(contains(key)));

    // Tham số ràng buộc (đường dẫn DB ở ATTACH ... KEY) cũng không lộ ra.
    try {
      executeKeyStatement(memory, 'SELECT ? FROM no_such_table;', [key]);
      fail('must throw');
    } on SqliteException catch (error) {
      expect(error.toString(), isNot(contains(key)));
    }
  });

  test('tham số mã hoá cố định: mở lại DB sau khi đóng vẫn đọc được', () async {
    final keys = _MemoryKeyStore();
    final database = openEncrypted(keys);
    await writeEntries(database);
    await database.close();

    final raw = sqlite3.open(dbPath);
    applyDatabaseKey(raw, keys.value!);
    for (final parameter in databaseCipherParameters.entries) {
      expect(
        '${raw.select('PRAGMA ${parameter.key};').first.values.first}',
        '${parameter.value}',
        reason: parameter.key,
      );
    }
    raw.close();

    final reopened = openEncrypted(keys);
    await expectEntries(reopened);
    await reopened.close();
  });

  test('DB tạo bằng tham số mặc định (bản trước) vẫn mở được', () {
    final key = generateDatabaseKeyHex();
    final created = sqlite3.open(dbPath);
    created.execute("PRAGMA cipher = '$databaseCipher';");
    created.execute("PRAGMA hexkey = '$key';");
    created.execute('CREATE TABLE t (v TEXT);');
    created.execute("INSERT INTO t VALUES ('$_marker');");
    created.close();
    expect(isPlaintextSqliteFile(dbPath), isFalse);

    final reopened = sqlite3.open(dbPath);
    addTearDown(reopened.close);
    applyDatabaseKey(reopened, key);
    expect(reopened.select('SELECT v FROM t;').single['v'], _marker);
  });

  test(
    'tệp tạm vừa chép không mở được: lỗi tạm, giữ DB cũ, xoá tệp tạm',
    () async {
      await createLegacyPlaintextDatabase();
      final key = generateDatabaseKeyHex();
      final before = sha(dbPath);

      expect(
        () => prepareEncryptedDatabaseFile(
          dbPath,
          key,
          onStage: (stage) {
            if (stage != DatabaseMigrationStage.copied) return;
            // Ghi hỏng tệp tạm: mở lại bằng khoá báo SQLITE_NOTADB.
            final temp = File(migrationTempPath(dbPath));
            final random = Random(7);
            temp.writeAsBytesSync([
              for (var i = 0; i < temp.lengthSync(); i++) random.nextInt(256),
            ]);
          },
        ),
        throwsA(isA<LegacyDatabaseMigrationRetryException>()),
      );
      expect(sha(dbPath), before);
      expect(File(migrationTempPath(dbPath)).existsSync(), isFalse);
      expect(quarantinedDatabasePaths(dbPath), isEmpty);

      // Lần sau chuyển được.
      final database = openEncrypted(_MemoryKeyStore(key));
      await expectEntries(database);
      await database.close();
      expect(quarantinedDatabasePaths(dbPath), isEmpty);
      expect(diskContainsMarker(), isFalse);
    },
  );

  test('cất DB: dọn tệp phụ mồ côi, giữ tệp phụ của bản còn giữ', () {
    final prefix = '$dbPath.unreadable-';
    // Tệp phụ không có tệp chính (bị tắt giữa chừng / bản cũ đã xoá).
    final orphanWal = File('${prefix}00000000000000000001-wal')
      ..writeAsStringSync('orphan');
    final orphanJournal = File('${prefix}00000000000000000002-journal')
      ..writeAsStringSync('orphan');

    File(dbPath).writeAsStringSync('db');
    File('$dbPath-wal').writeAsStringSync('wal');
    File('$dbPath-shm').writeAsStringSync('shm');
    quarantineUnreadableDatabase(dbPath);

    expect(orphanWal.existsSync(), isFalse);
    expect(orphanJournal.existsSync(), isFalse);
    final kept = quarantinedDatabasePaths(dbPath);
    expect(kept, hasLength(1));
    expect(File(kept.single).readAsStringSync(), 'db');
    expect(File('${kept.single}-wal').readAsStringSync(), 'wal');
    expect(File('${kept.single}-shm').readAsStringSync(), 'shm');
    expect(temp.listSync().whereType<File>().map((f) => f.path).toSet(), {
      kept.single,
      '${kept.single}-wal',
      '${kept.single}-shm',
    });
  });

  group('RetryingLazyDatabase', () {
    test('mở lỗi thì chờ tăng dần 5, 10, 20, 40, 60, 60 giây', () async {
      var now = DateTime.utc(2026, 12, 8);
      var opens = 0;
      final database = RetryingLazyDatabase(() async {
        opens += 1;
        throw const FileSystemException('disk full');
      }, clock: () => now);
      final user = _User();

      await expectLater(
        database.ensureOpen(user),
        throwsA(isA<FileSystemException>()),
      );
      expect(opens, 1);
      for (final wait in const [5, 10, 20, 40, 60, 60]) {
        now = now.add(Duration(seconds: wait - 1));
        await expectLater(
          database.ensureOpen(user),
          throwsA(
            isA<DatabaseRetryLaterException>().having(
              (error) => error.retryIn,
              'retryIn',
              const Duration(seconds: 1),
            ),
          ),
        );
        final before = opens;
        now = now.add(const Duration(seconds: 1));
        await expectLater(
          database.ensureOpen(user),
          throwsA(isA<FileSystemException>()),
        );
        expect(opens, before + 1, reason: 'sau $wait giây');
      }
      await database.close();
    });

    test('mở được thì đặt lại thời gian chờ', () async {
      var now = DateTime.utc(2026, 12, 8);
      var openerFailures = 2;
      final delegates = <_FakeExecutor>[];
      final database = RetryingLazyDatabase(() async {
        if (openerFailures > 0) {
          openerFailures -= 1;
          throw const FileSystemException('busy');
        }
        final next = _FakeExecutor();
        delegates.add(next);
        return next;
      }, clock: () => now);
      final user = _User();

      await expectLater(database.ensureOpen(user), throwsA(anything));
      now = now.add(const Duration(seconds: 5));
      await expectLater(database.ensureOpen(user), throwsA(anything));
      // Lần lỗi thứ hai: chờ 10 giây.
      now = now.add(const Duration(seconds: 9));
      await expectLater(
        database.ensureOpen(user),
        throwsA(isA<DatabaseRetryLaterException>()),
      );
      now = now.add(const Duration(seconds: 1));
      expect(await database.ensureOpen(user), isTrue);
      expect(delegates, hasLength(1));

      // Kết nối hỏng về sau: bỏ kết nối, chờ tính lại từ 5 giây.
      delegates.single.failOpen = true;
      await expectLater(database.ensureOpen(user), throwsA(isA<StateError>()));
      expect(delegates.single.closed, isTrue);
      await expectLater(
        database.ensureOpen(user),
        throwsA(
          isA<DatabaseRetryLaterException>().having(
            (error) => error.retryIn,
            'retryIn',
            const Duration(seconds: 5),
          ),
        ),
      );
      now = now.add(const Duration(seconds: 5));
      expect(await database.ensureOpen(user), isTrue);
      expect(delegates, hasLength(2));
      await database.close();
      expect(delegates.last.closed, isTrue);
    });

    test(
      'close() khi đang mở dở: đóng kết nối vừa mở, không dùng được nữa',
      () async {
        final opening = Completer<QueryExecutor>();
        final database = RetryingLazyDatabase(() => opening.future);
        final user = _User();

        final open = database.ensureOpen(user);
        final closing = database.close();
        final delegate = _FakeExecutor();
        opening.complete(delegate);

        await expectLater(open, throwsA(isA<StateError>()));
        await closing;
        expect(delegate.closed, isTrue);
        expect(delegate.opened, isFalse);
        await expectLater(
          database.ensureOpen(user),
          throwsA(isA<StateError>()),
        );
      },
    );
  });

  group('SecureDatabaseKeyStore', _secureStoreTests);
}

final class _User implements QueryExecutorUser {
  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

/// Kết nối giả: chỉ ghi lại mở / đóng.
final class _FakeExecutor extends QueryExecutor {
  _FakeExecutor();

  bool failOpen = false;
  bool opened = false;
  bool closed = false;

  @override
  SqlDialect get dialect => SqlDialect.sqlite;

  @override
  Future<bool> ensureOpen(QueryExecutorUser user) async {
    if (failOpen) throw StateError('cannot open');
    opened = true;
    return true;
  }

  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _secureStoreTests() {
  const unlocked = ProtectedDataGate(probe: _alwaysAvailable);

  test(
    'kho khoá đọc lỗi khi máy mở khoá: ném lỗi, không trả "chưa có"',
    () async {
      final store = _FlakySecureStore(
        value: generateDatabaseKeyHex(),
        failures: 5,
      );
      final keys = SecureDatabaseKeyStore(store, gate: unlocked);
      await expectLater(keys.read(), throwsA(isA<StateError>()));
    },
  );

  test('kho khoá trả rỗng: coi là chưa có khoá (không ném)', () async {
    final keys = SecureDatabaseKeyStore(
      _FlakySecureStore(value: ''),
      gate: unlocked,
    );
    final value = await keys.read();
    expect(isValidDatabaseKeyHex(value), isFalse);
  });

  test('máy đang khoá: chờ mở khoá rồi đọc lại đúng khoá', () async {
    final key = generateDatabaseKeyHex();
    final store = _FlakySecureStore(value: key, failures: 1);
    var probes = 0;
    final gate = ProtectedDataGate(
      // Lần hỏi đầu: máy khoá; sau đó: đã mở khoá.
      probe: () async => probes++ > 0,
      pollInterval: Duration.zero,
    );
    final keys = SecureDatabaseKeyStore(store, gate: gate);
    expect(await keys.read(), key);
    expect(store.reads, 2);
    expect(probes, greaterThanOrEqualTo(2));
  });

  test('ghi khoá lỗi khi máy mở khoá: ném lỗi', () async {
    final store = _FlakySecureStore(failures: 5);
    final keys = SecureDatabaseKeyStore(store, gate: unlocked);
    await expectLater(
      keys.write(generateDatabaseKeyHex()),
      throwsA(isA<StateError>()),
    );
  });
}

Future<bool?> _alwaysAvailable() async => true;

final class _Killed implements Exception {
  const _Killed();
}
