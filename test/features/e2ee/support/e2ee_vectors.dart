// Các bước kiểm của bộ dữ liệu thử dùng chung (đặc tả E2EE v1, mục 9). Mỗi hàm
// check* làm đúng việc máy khách làm khi nhận dữ liệu (đúng thứ tự của bản tham
// chiếu), rồi so các trường "kết quả". rebuild = true thì dựng lại bản ghi từ
// các trường và so từng byte.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:webtui_chat/features/e2ee/crypto/e2ee_crypto.dart';
import 'package:webtui_chat/features/e2ee/crypto/testing.dart';

typedef Json = Map<String, dynamic>;

Json loadVectors() =>
    jsonDecode(File('test/fixtures/e2ee-v1-vectors.json').readAsStringSync())
        as Json;

List<dynamic> loadFixtureList(String name) =>
    jsonDecode(File('test/fixtures/$name').readAsStringSync()) as List<dynamic>;

/// Kết quả đọc ra khác dữ liệu thử: lỗi của bản cài đặt (hoặc bộ thử), không
/// bao giờ là nhóm lỗi một ca tấn công chờ đợi.
final class VectorOutputError implements Exception {
  VectorOutputError(this.message);

  final String message;

  @override
  String toString() => 'kết quả khác: $message';
}

VectorOutputError outErr(String message) => VectorOutputError(message);

E2eeException mismatchErr(String what) =>
    E2eeException(E2eeErrorKind.mismatch, what);

/// Đổi lỗi thành tên nhóm dùng trong "expect" (như `errCategory` của Go).
String errCategory(Object? err) {
  if (err == null) {
    return 'ok';
  }
  if (err is VectorOutputError) {
    return 'output ($err)';
  }
  if (err is E2eeException) {
    if (err.reason == E2eeMismatchReason.recordByRemovedDevice) {
      return 'record_by_removed_device';
    }
    return switch (err.kind) {
      E2eeErrorKind.recoveryCode => 'recovery_code',
      E2eeErrorKind.unsupported => 'unsupported',
      E2eeErrorKind.malformed => 'malformed',
      E2eeErrorKind.signature => 'signature',
      E2eeErrorKind.decrypt => 'decrypt',
      E2eeErrorKind.mismatch => 'mismatch',
      E2eeErrorKind.keyChanged => 'lỗi lạ ($err)',
    };
  }
  return 'lỗi lạ ($err)';
}

String sendableCategory(Object? err) {
  if (err is E2eeException) {
    switch (err.reason) {
      case E2eeMismatchReason.needDeviceLists:
        return 'need_device_lists';
      case E2eeMismatchReason.deviceListFork:
        return 'device_list_fork';
      case E2eeMismatchReason.epochStale:
        return 'epoch_stale';
      default:
    }
  }
  return errCategory(err);
}

/// Chạy [body], trả lỗi (null nếu qua) để so nhóm lỗi.
Future<Object?> capture(Future<void> Function() body) async {
  try {
    await body();
    return null;
  } on E2eeException catch (e) {
    return e;
  } on VectorOutputError catch (e) {
    return e;
  }
}

// ---- Đọc trường ----

Uint8List hexOf(String s) {
  final out = Uint8List(s.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(s.substring(2 * i, 2 * i + 2), radix: 16);
  }
  return out;
}

String toHex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

/// Trường hex bắt buộc (thiếu = chuỗi rỗng như Go).
Uint8List hx(Json v, String key) => hexOf((v[key] as String?) ?? '');

/// Trường hex không bắt buộc: thiếu thì null (như slice nil của Go).
Uint8List? hxOpt(Json v, String key) {
  final s = v[key] as String?;
  return s == null ? null : hexOf(s);
}

E2eeId idOf(Json v, String key) => E2eeId.parse(v[key] as String);

E2eeId? idOpt(Json v, String key) =>
    v[key] == null ? null : E2eeId.parse(v[key] as String);

int intOf(Json v, String key) => (v[key] as num?)?.toInt() ?? 0;

String strOf(Json v, String key) => (v[key] as String?) ?? '';

List<Json> listOf(Json v, String key) =>
    ((v[key] as List<dynamic>?) ?? const []).cast<Json>();

Uint8List arr(String name, List<int> b, int n) {
  if (b.length != n) {
    throw outErr('$name cần $n byte, có ${b.length}');
  }
  return Uint8List.fromList(b);
}

bool _eq(List<int>? a, List<int>? b) {
  if (a == null || b == null) {
    return a == b;
  }
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

void sameBytes(String name, List<int>? got, List<int>? want) {
  if (!_eq(got ?? const [], want ?? const [])) {
    throw outErr(
      '$name = ${toHex(got ?? const [])}, cần ${toHex(want ?? const [])}',
    );
  }
}

void same(String name, Object? got, Object? want) {
  if (got != want) {
    throw outErr('$name = $got, cần $want');
  }
}

Uint8List zeros(int n) => Uint8List(n);

Device _lookupDevice(E2eeId id, List<int> dskPub) =>
    Device(id: id, dskPub: dskPub, dekPub: zeros(32), platform: 0, addedAt: 0);

/// Hàm tra khoá ký từ danh sách máy đã kiểm (ngữ cảnh). [withRemoved] = tra cả
/// máy đã gỡ ([DeviceKeys.any]).
DeviceKeyLookup lookupFrom(List<Json> dir, {required bool withRemoved}) {
  return (userId, deviceId) {
    for (var i = 0; i < dir.length; i++) {
      final d = dir[i];
      if (idOf(d, 'user_id') == userId &&
          idOf(d, 'device_id') == deviceId &&
          (withRemoved || d['removed'] != true)) {
        return _lookupDevice(
          deviceId,
          arr('devices[$i].dsk_pub', hx(d, 'dsk_pub'), 32),
        );
      }
    }
    return null;
  };
}

DeviceKeys keysFrom(List<Json> dir) => DeviceKeys(
  current: lookupFrom(dir, withRemoved: false),
  any: lookupFrom(dir, withRemoved: true),
);

// ---- Mã khôi phục ----

Future<void> checkRecoveryVector(Json v) async {
  final rc = arr('recovery_code', hx(v, 'recovery_code'), 16);
  same('display', encodeRecoveryCode(rc), v['display']);
  for (final input in (v['accepted_inputs'] as List<dynamic>).cast<String>()) {
    final Uint8List got;
    try {
      got = parseRecoveryCode(input);
    } on E2eeException catch (e) {
      throw outErr('không đọc được "$input": $e');
    }
    if (!_eq(got, rc)) {
      throw outErr('đọc "$input" ra mã khác');
    }
  }
  sameBytes(
    'recovery_key',
    recoveryKey(rc, idOf(v, 'user_id')),
    hx(v, 'recovery_key'),
  );
}

Future<void> checkRecoveryParse(String s) async {
  parseRecoveryCode(s);
}

// ---- Kho bí mật ----
// Thứ tự: phần đầu → đúng người → AES-GCM → nội dung → khoá chủ và bk_id khớp
// danh sách máy mới nhất đã kiểm.

Future<void> checkSecretStorageVector(Json v, {required bool rebuild}) async {
  final rc = arr('recovery_code', hx(v, 'recovery_code'), 16);
  final listUmk = arr('list_umk_pub', hx(v, 'list_umk_pub'), 32);
  final userId = idOf(v, 'user_id');
  final current = DeviceList(
    userId: userId,
    umkPub: listUmk,
    seq: 0,
    issuedAt: 0,
    devices: const [],
    bkId: idOf(v, 'list_bk_id'),
    prevHash: zeros(32),
  );
  final opened = await openSecretStorage(
    rc,
    userId,
    SecretStorage(
      header: hx(v, 'header'),
      nonce: hx(v, 'nonce'),
      ciphertext: hx(v, 'ciphertext'),
    ),
    current,
  );
  final h = opened.header;
  final c = opened.content;
  same('storage_id', h.storageId, idOf(v, 'storage_id'));
  same('created_at', h.createdAt, intOf(v, 'created_at'));
  sameBytes('umk_seed', c.umkSeed, hx(v, 'umk_seed'));
  sameBytes('umk_pub', await ed25519PublicKey(c.umkSeed), hx(v, 'umk_pub'));
  sameBytes('bk', c.bk, hx(v, 'bk'));
  same('bk_id', c.bkId, idOf(v, 'bk_id'));
  sameBytes('recovery_key', recoveryKey(rc, userId), hx(v, 'recovery_key'));
  if (!rebuild) {
    return;
  }
  final nonce = arr('nonce', hx(v, 'nonce'), 12);
  final s = await sealSecretStorageWithNonce(
    rc,
    SecretStorageHeader(
      userId: userId,
      storageId: idOf(v, 'storage_id'),
      createdAt: intOf(v, 'created_at'),
    ),
    c,
    nonce,
  );
  sameBytes('header', s.header, hx(v, 'header'));
  sameBytes('ciphertext', s.ciphertext, hx(v, 'ciphertext'));
}

// ---- Danh sách máy ----
// Thứ tự: đọc + kiểm chữ ký → đúng người → (nếu có danh sách đã tin) không có
// chain: checkDeviceListUpdate; có chain: checkDeviceListChain.

DeviceList deviceListFromVector(Json v) {
  final umk = arr('umk_pub', hx(v, 'umk_pub'), 32);
  final prev = arr('prev_hash', hx(v, 'prev_hash'), 32);
  final devices = <Device>[];
  final raw = listOf(v, 'devices');
  for (var i = 0; i < raw.length; i++) {
    final d = raw[i];
    devices.add(
      Device(
        id: idOf(d, 'id'),
        dskPub: arr('devices[$i].dsk_pub', hx(d, 'dsk_pub'), 32),
        dekPub: arr('devices[$i].dek_pub', hx(d, 'dek_pub'), 32),
        platform: intOf(d, 'platform'),
        addedAt: intOf(d, 'added_at'),
      ),
    );
  }
  return DeviceList(
    userId: idOf(v, 'user_id'),
    umkPub: umk,
    seq: intOf(v, 'seq'),
    issuedAt: intOf(v, 'issued_at'),
    devices: devices,
    bkId: idOf(v, 'bk_id'),
    prevHash: prev,
  );
}

SignedRecord signedOf(Json s) =>
    SignedRecord(hx(s, 'record'), hx(s, 'signature'));

Future<void> checkDeviceListVector(Json v, {required bool rebuild}) async {
  final record = hx(v, 'record');
  final sig = hx(v, 'signature');
  final l = await verifyDeviceList(record, sig);
  if (l.userId != idOf(v, 'user_id')) {
    throw mismatchErr('danh sách máy của người khác');
  }
  final previous = v['previous'] as Json?;
  final chain = v['chain'] as List<dynamic>?;
  final expectUpdate = strOf(v, 'expect_update');
  if (previous != null) {
    final prevRecord = hx(previous, 'record');
    final DeviceList prev;
    try {
      prev = await verifyDeviceList(prevRecord, hx(previous, 'signature'));
    } on E2eeException catch (e) {
      throw outErr('danh sách đã tin trước đó không hợp lệ: $e');
    }
    // Khoá chủ đổi là lỗi riêng (như ErrKeyChanged của Go); mọi lỗi khác
    // ném tiếp để so nhóm lỗi.
    var result = 'ok';
    try {
      if (chain == null) {
        checkDeviceListUpdate(prev, prevRecord, l, record);
      } else {
        final lists = await checkDeviceListChain(signedOf(previous), [
          for (final c in chain.cast<Json>()) signedOf(c),
          SignedRecord(record, sig),
        ]);
        same('số danh sách của chuỗi', lists.length, chain.length + 1);
      }
    } on E2eeKeyChangedException catch (e) {
      result = 'key_changed';
      same(
        'số danh sách kèm lỗi khoá chủ đổi',
        e.lists.length,
        chain == null ? 1 : chain.length + 1,
      );
      sameBytes('khoá chủ của danh sách mới nhất', e.latest.umkPub, l.umkPub);
    }
    same('expect_update', result, expectUpdate);
  } else if (expectUpdate.isNotEmpty || chain != null) {
    throw outErr('expect_update và chain chỉ dùng khi có previous');
  }
  final want = deviceListFromVector(v);
  sameBytes('umk_pub', l.umkPub, want.umkPub);
  same('seq', l.seq, want.seq);
  same('issued_at', l.issuedAt, want.issuedAt);
  same('bk_id', l.bkId, want.bkId);
  sameBytes('prev_hash', l.prevHash, want.prevHash);
  same('số máy', l.devices.length, want.devices.length);
  for (var i = 0; i < l.devices.length; i++) {
    if (l.devices[i] != want.devices[i]) {
      throw outErr('devices[$i] khác');
    }
  }
  final seed = hxOpt(v, 'umk_seed');
  if (!rebuild || seed == null) {
    return;
  }
  final signed = await signDeviceList(arr('umk_seed', seed, 32), want);
  sameBytes('record', signed.record, record);
  sameBytes('signature', signed.signature, sig);
}

// ---- Đợt khoá ----
// Thứ tự: đọc + kiểm chữ ký → đúng workspace / kênh → GK khớp commit → danh
// sách máy đi kèm khớp băm và ở dạng chuẩn.

Future<void> checkEpochVector(Json v, {required bool rebuild}) async {
  final pub = arr('creator_dsk_pub', hx(v, 'creator_dsk_pub'), 32);
  final e = await verifyEpoch(hx(v, 'record'), hx(v, 'signature'), pub);
  final ws = idOf(v, 'workspace_id');
  final ch = idOf(v, 'channel_id');
  if (e.workspaceId != ws || e.channelId != ch) {
    throw mismatchErr('đợt khoá của kênh khác');
  }
  final gk = arr('gk', hx(v, 'gk'), 32);
  e.checkKey(gk);
  final refs = e.deviceListRefs(hx(v, 'device_lists'));
  final epochId = idOf(v, 'epoch_id');
  same('epoch_id', e.epochId, epochId);
  same('parent_id', e.parentId, idOf(v, 'parent_id'));
  same('creator_user_id', e.creatorUserId, idOf(v, 'creator_user_id'));
  same('creator_device_id', e.creatorDeviceId, idOf(v, 'creator_device_id'));
  same('created_at', e.createdAt, intOf(v, 'created_at'));
  sameBytes('commit', e.commit, hx(v, 'commit'));
  sameBytes(
    'commit (tính lại)',
    epochCommit(gk, ws, ch, epochId),
    hx(v, 'commit'),
  );
  sameBytes('membership_head', e.membershipHead, hx(v, 'membership_head'));
  sameBytes('device_lists_hash', e.deviceListsHash, hx(v, 'device_lists_hash'));
  final wantRefs = listOf(v, 'device_list_refs');
  same('số mục device_list_refs', refs.length, wantRefs.length);
  for (var i = 0; i < refs.length; i++) {
    same(
      'device_list_refs[$i].user_id',
      refs[i].userId,
      idOf(wantRefs[i], 'user_id'),
    );
    same('device_list_refs[$i].seq', refs[i].seq, intOf(wantRefs[i], 'seq'));
    sameBytes(
      'device_list_refs[$i].hash',
      refs[i].hash,
      hx(wantRefs[i], 'hash'),
    );
  }
  final seed = hxOpt(v, 'creator_dsk_seed');
  if (!rebuild || seed == null) {
    return;
  }
  final encoded = encodeDeviceListRefs(refs);
  final signed = await signEpoch(
    arr('creator_dsk_seed', seed, 32),
    gk,
    Epoch(
      workspaceId: ws,
      channelId: ch,
      epochId: epochId,
      parentId: idOf(v, 'parent_id'),
      creatorUserId: idOf(v, 'creator_user_id'),
      creatorDeviceId: idOf(v, 'creator_device_id'),
      createdAt: intOf(v, 'created_at'),
      membershipHead: e.membershipHead,
      deviceListsHash: deviceListRefsHash(encoded),
    ),
  );
  sameBytes('device_lists', encoded, hx(v, 'device_lists'));
  sameBytes('record', signed.record, hx(v, 'record'));
  sameBytes('signature', signed.signature, hx(v, 'signature'));
}

// ---- Đợt còn dùng để gửi ----

/// Các danh sách đã biết của một người: chữ ký đúng, cùng người, seq tăng dần
/// chặt, hai danh sách liền số thì nối đúng băm. Được thiếu ở giữa.
Future<KnownDeviceLists> knownFromVector(List<Json> lists) async {
  final out = <DeviceList>[];
  final hashes = <Uint8List>[];
  for (var i = 0; i < lists.length; i++) {
    final record = hx(lists[i], 'record');
    final l = await verifyDeviceList(record, hx(lists[i], 'signature'));
    if (i > 0) {
      final prev = out[i - 1];
      if (l.userId != prev.userId ||
          l.seq <= prev.seq ||
          (l.seq == prev.seq + 1 && !_eq(l.prevHash, hashes[i - 1]))) {
        throw mismatchErr('các danh sách đã biết không nối đúng');
      }
    }
    out.add(l);
    hashes.add(deviceListHash(record));
  }
  return KnownDeviceLists(lists: out, hashes: hashes);
}

Future<KnownDeviceListsLookup> knownMapFromVector(List<Json> known) async {
  final m = <E2eeId, KnownDeviceLists>{};
  for (final k in known) {
    try {
      m[idOf(k, 'user_id')] = await knownFromVector(listOf(k, 'lists'));
    } on E2eeException catch (e) {
      throw outErr('danh sách đã biết của ${k['user_id']}: $e');
    }
  }
  return (userId) => m[userId];
}

Future<({Epoch epoch, List<DeviceListRef> refs})> _verifiedEpochContext(
  Json v,
) async {
  final pub = arr('creator_dsk_pub', hx(v, 'creator_dsk_pub'), 32);
  final Epoch e;
  try {
    e = await verifyEpoch(hx(v, 'epoch_record'), hx(v, 'epoch_signature'), pub);
  } on E2eeException catch (err) {
    throw outErr('kiểm đợt: $err');
  }
  try {
    return (epoch: e, refs: e.deviceListRefs(hx(v, 'device_lists')));
  } on E2eeException catch (err) {
    throw outErr('danh sách máy của đợt: $err');
  }
}

Future<void> checkEpochSendableVector(Json v) async {
  final ctx = await _verifiedEpochContext(v);
  final known = await knownMapFromVector(listOf(v, 'known_device_lists'));
  final hashes = <Uint8List>[];
  final raw = (v['membership_log_hashes'] as List<dynamic>? ?? const []);
  for (var i = 0; i < raw.length; i++) {
    hashes.add(arr('membership_log_hashes[$i]', hexOf(raw[i] as String), 32));
  }
  final log = MembershipState(
    workspaceId: ctx.epoch.workspaceId,
    channelId: ctx.epoch.channelId,
    hashes: hashes,
  );
  final err = await capture(
    () async => checkEpochSendable(ctx.epoch, ctx.refs, known, log),
  );
  final got = sendableCategory(err);
  if (got != v['expect']) {
    throw outErr('cần ${v['expect']}, được $got');
  }
}

// ---- Đợt khớp nhật ký thành viên ----
// Thứ tự: applyMemberships → chữ ký đợt → danh sách máy đi kèm → đợt cha →
// checkEpoch → changedSince.

List<SignedRecord> signedLogOf(List<Json> log) => [
  for (final e in log) SignedRecord(hx(e, 'record'), hx(e, 'signature')),
];

Future<void> checkEpochMembershipVector(Json v) async {
  bool? changed;
  final err = await capture(() async {
    final st = await applyMemberships(
      idOf(v, 'workspace_id'),
      idOf(v, 'channel_id'),
      signedLogOf(listOf(v, 'log')),
      keysFrom(listOf(v, 'devices')),
      now: intOf(v, 'now'),
    );
    final pub = arr('creator_dsk_pub', hx(v, 'creator_dsk_pub'), 32);
    final e = await verifyEpoch(
      hx(v, 'epoch_record'),
      hx(v, 'epoch_signature'),
      pub,
    );
    final refs = e.deviceListRefs(hx(v, 'device_lists'));
    final parentRecord = hxOpt(v, 'parent_epoch_record');
    final parent = parentRecord == null ? null : parseEpoch(parentRecord);
    st.checkEpoch(e, refs, parent);
    changed = st.changedSince(e.membershipHead);
  });
  final got = errCategory(err);
  if (got != v['expect']) {
    throw outErr('cần ${v['expect']}, được $got');
  }
  if (got == 'ok' && v['changed_since'] != changed) {
    throw outErr('changed_since = $changed, cần ${v['changed_since']}');
  }
}

// ---- Yêu cầu khoá ----

Future<void> checkKeyRequestVector(Json v) async {
  final ctx = await _verifiedEpochContext(v);
  final known = await knownMapFromVector(listOf(v, 'known_device_lists'));
  final log = MembershipState(
    workspaceId: ctx.epoch.workspaceId,
    channelId: ctx.epoch.channelId,
    members: {
      for (final id in (v['log_members'] as List<dynamic>? ?? const []))
        E2eeId.parse(id as String),
    },
  );
  final err = await capture(
    () async => checkKeyRequest(
      ctx.refs,
      known,
      log,
      idOf(v, 'user_id'),
      idOf(v, 'device_id'),
    ),
  );
  final got = sendableCategory(err);
  if (got != v['expect']) {
    throw outErr('cần ${v['expect']}, được $got');
  }
}

// ---- Khoá ký của máy gửi theo giờ gửi ----

Future<void> checkSenderDeviceVector(Json v) async {
  final KnownDeviceLists k;
  try {
    k = await knownFromVector(listOf(v, 'known_device_lists'));
  } on E2eeException catch (e) {
    throw outErr('danh sách đã biết: $e');
  }
  Device? d;
  final err = await capture(() async {
    d = senderDeviceAt(
      k,
      idOf(v, 'user_id'),
      idOf(v, 'device_id'),
      intOf(v, 'sent_at'),
    );
  });
  final got = sendableCategory(err);
  if (got != v['expect']) {
    throw outErr('cần ${v['expect']}, được $got');
  }
  if (err == null) {
    sameBytes('dsk_pub', d!.dskPub, hx(v, 'dsk_pub'));
  }
}

// ---- Thành viên lúc gửi ----

Future<void> checkMemberAtVector(Json v) async {
  final MembershipState st;
  try {
    st = await applyMemberships(
      idOf(v, 'workspace_id'),
      idOf(v, 'channel_id'),
      signedLogOf(listOf(v, 'log')),
      keysFrom(listOf(v, 'devices')),
      now: intOf(v, 'now'),
    );
  } on E2eeException catch (e) {
    throw outErr('nhật ký: $e');
  }
  final err = await capture(
    () async => st.memberAt(idOf(v, 'user_id'), intOf(v, 'sent_at')),
  );
  final got = errCategory(err);
  if (got != v['expect']) {
    throw outErr('cần ${v['expect']}, được $got');
  }
}

// ---- Bản sửa ----

MessageHeader _header(Json v, String key) {
  try {
    return parseMessageHeader(hx(v, key));
  } on E2eeException catch (e) {
    throw outErr('$key: $e');
  }
}

Future<void> checkEditVector(Json v) async {
  final original = _header(v, 'original_header');
  final edit = _header(v, 'edit_header');
  final got = errCategory(await capture(() async => checkEdit(original, edit)));
  if (got != v['expect']) {
    throw outErr('cần ${v['expect']}, được $got');
  }
}

Future<void> checkEditOrderVector(Json v) async {
  final a = _header(v, 'a_header');
  final b = _header(v, 'b_header');
  final got = compareEdits(a, b) > 0 ? 'a' : 'b';
  if ((compareEdits(b, a) > 0) == (got == 'a')) {
    throw outErr('compareEdits không đối xứng');
  }
  same('thắng', got, v['expect']);
}

Future<void> checkEditApplyVector(Json v) async {
  final edit = _header(v, 'edit_header');
  final current = v['current_header'] == null
      ? null
      : _header(v, 'current_header');
  final got = switch (decideEdit(intOf(v, 'highest_applied'), current, edit)) {
    EditDecision.apply => 'apply',
    EditDecision.wait => 'wait',
    EditDecision.drop => 'drop',
  };
  same('quyết định', got, v['expect']);
}

// ---- Phong bì ----
// Thứ tự (openEnvelope): chữ ký → phần đầu → đúng máy gửi → gửi cho mình → mở
// HPKE → đọc khoá. Sau đó: đúng loại / kênh / ref; khoá đợt khớp commit.

Future<void> checkEnvelopeVector(Json v, {required bool rebuild}) async {
  final dekPriv = arr('recipient_dek_priv', hx(v, 'recipient_dek_priv'), 32);
  final recipientUser = idOf(v, 'recipient_user_id');
  final recipientDevice = idOf(v, 'recipient_device_id');
  final self = DeviceSecrets(
    userId: idOpt(v, 'self_user_id') ?? recipientUser,
    deviceId: idOpt(v, 'self_device_id') ?? recipientDevice,
    dskSeed: zeros(32),
    dekPrivate: dekPriv,
  );
  final senderPub = arr('sender_dsk_pub', hx(v, 'sender_dsk_pub'), 32);
  final senderUser = idOf(v, 'sender_user_id');
  final senderDevice = idOf(v, 'sender_device_id');
  final opened = await openEnvelope(
    self,
    senderUser,
    _lookupDevice(senderDevice, senderPub),
    Envelope(
      header: hx(v, 'header'),
      enc: hx(v, 'enc'),
      ciphertext: hx(v, 'ciphertext'),
      signature: hx(v, 'signature'),
    ),
  );
  final h = opened.header;
  final key = opened.key;
  if (h.kind != intOf(v, 'kind') ||
      h.workspaceId != idOf(v, 'workspace_id') ||
      h.channelId != idOf(v, 'channel_id') ||
      h.refId != idOf(v, 'ref_id')) {
    throw mismatchErr('phong bì không phải khoá đang chờ');
  }
  if (h.kind == envelopeEpochKey) {
    final Epoch e;
    try {
      e = parseEpoch(hx(v, 'epoch_record'));
    } on E2eeException catch (err) {
      throw outErr('epoch_record: $err');
    }
    if (e.epochId != h.refId ||
        e.workspaceId != h.workspaceId ||
        e.channelId != h.channelId) {
      throw outErr('epoch_record không phải đợt của phong bì');
    }
    e.checkKey(key);
  }
  same('recipient_user_id', h.recipientUserId, recipientUser);
  same('recipient_device_id', h.recipientDeviceId, recipientDevice);
  same('created_at', h.createdAt, intOf(v, 'created_at'));
  sameBytes('key', key, hx(v, 'key'));
  sameBytes(
    'recipient_dek_pub',
    await x25519PublicKey(dekPriv),
    hx(v, 'recipient_dek_pub'),
  );
  final seed = hxOpt(v, 'sender_dsk_seed');
  final eph = hxOpt(v, 'eph_priv');
  if (!rebuild || seed == null || eph == null) {
    return;
  }
  final sealed = await sealEnvelopeWithEphemeral(
    DeviceSecrets(
      userId: senderUser,
      deviceId: senderDevice,
      dskSeed: arr('sender_dsk_seed', seed, 32),
      dekPrivate: zeros(32),
    ),
    Device(
      id: recipientDevice,
      dskPub: zeros(32),
      dekPub: arr('recipient_dek_pub', hx(v, 'recipient_dek_pub'), 32),
      platform: 0,
      addedAt: 0,
    ),
    EnvelopeHeader(
      kind: intOf(v, 'kind'),
      workspaceId: idOf(v, 'workspace_id'),
      channelId: idOf(v, 'channel_id'),
      refId: idOf(v, 'ref_id'),
      senderUserId: senderUser,
      senderDeviceId: senderDevice,
      recipientUserId: recipientUser,
      recipientDeviceId: recipientDevice,
      createdAt: intOf(v, 'created_at'),
    ),
    key,
    arr('eph_priv', eph, 32),
  );
  sameBytes('header', sealed.header, hx(v, 'header'));
  sameBytes('enc', sealed.enc, hx(v, 'enc'));
  sameBytes('ciphertext', sealed.ciphertext, hx(v, 'ciphertext'));
  sameBytes('signature', sealed.signature, hx(v, 'signature'));
}

// ---- Tin ----
// Thứ tự: phần đầu → có / không bản xem trước khớp phần đầu → chữ ký → đúng
// workspace / kênh → đợt của đúng kênh → (bản sửa) edit_seq lớn hơn số đã áp →
// hai khoá khớp cam kết → giải nội dung → giải bản xem trước.

MessageRef? _refOf(Json? r) => r == null
    ? null
    : MessageRef(
        senderUserId: idOf(r, 'sender_user_id'),
        messageId: idOf(r, 'message_id'),
      );

MessageHeader messageHeaderFromVector(Json v) {
  final previewNonce = hxOpt(v, 'preview_nonce');
  return MessageHeader(
    workspaceId: idOf(v, 'workspace_id'),
    channelId: idOf(v, 'channel_id'),
    epochId: idOf(v, 'epoch_id'),
    messageId: idOf(v, 'message_id'),
    senderUserId: idOf(v, 'sender_user_id'),
    senderDeviceId: idOf(v, 'sender_device_id'),
    kind: intOf(v, 'kind'),
    ref: _refOf(v['ref'] as Json?),
    threadRoot: _refOf(v['thread_root'] as Json?),
    editSeq: intOf(v, 'edit_seq'),
    sentAt: intOf(v, 'sent_at'),
    expiresAt: intOf(v, 'expires_at'),
    salt: arr('salt', hx(v, 'salt'), 32),
    bodyNonce: arr('body_nonce', hx(v, 'body_nonce'), 12),
    previewNonce: previewNonce == null
        ? null
        : arr('preview_nonce', previewNonce, 12),
    keyCommit: arr('key_commit', hx(v, 'key_commit'), 32),
  );
}

Future<void> checkMessageVector(Json v, {required bool rebuild}) async {
  final senderPub = arr('sender_dsk_pub', hx(v, 'sender_dsk_pub'), 32);
  final header = hx(v, 'header');
  final em = EncryptedMessage(
    header: header,
    signature: hx(v, 'signature'),
    body: hx(v, 'body'),
    preview: hxOpt(v, 'preview'),
  );
  final h = await verifyMessage(senderPub, em);
  if (h.workspaceId != idOf(v, 'workspace_id') ||
      h.channelId != idOf(v, 'channel_id')) {
    throw mismatchErr('tin của kênh khác');
  }
  final Epoch ep;
  try {
    ep = parseEpoch(hx(v, 'epoch_record'));
  } on E2eeException catch (e) {
    throw outErr('epoch_record: $e');
  }
  checkMessageEpoch(h, ep);
  final known = v['known_edit_seq'] as num?;
  if (h.kind == kindEdit && known != null && h.editSeq <= known.toInt()) {
    throw mismatchErr('bản sửa cũ hơn bản đã áp dụng');
  }
  final gk = arr('gk', hx(v, 'gk'), 32);
  final body = await decryptMessageBody(gk, h, header, em.body);
  Uint8List? preview;
  if (h.previewNonce != null) {
    preview = await decryptMessagePreview(gk, h, header, em.preview ?? []);
  }
  final want = messageHeaderFromVector(v);
  same('epoch_id', h.epochId, want.epochId);
  same('message_id', h.messageId, want.messageId);
  same('sender_user_id', h.senderUserId, want.senderUserId);
  same('sender_device_id', h.senderDeviceId, want.senderDeviceId);
  same('kind', h.kind, want.kind);
  same('ref', h.ref, want.ref);
  same('thread_root', h.threadRoot, want.threadRoot);
  same('edit_seq', h.editSeq, want.editSeq);
  same('sent_at', h.sentAt, want.sentAt);
  same('expires_at', h.expiresAt, want.expiresAt);
  sameBytes('salt', h.salt, want.salt);
  sameBytes('body_nonce', h.bodyNonce, want.bodyNonce);
  sameBytes('key_commit', h.keyCommit, want.keyCommit);
  same('có preview_nonce', h.previewNonce != null, want.previewNonce != null);
  final bodyPlain = strOf(v, 'body_plaintext');
  sameBytes('body_plaintext', body, utf8.encode(bodyPlain));
  final previewPlain = v['preview_plaintext'] as String?;
  same('có preview_plaintext', previewPlain != null, h.previewNonce != null);
  if (h.previewNonce != null) {
    sameBytes('preview_nonce', h.previewNonce, want.previewNonce);
    sameBytes('preview_plaintext', preview, utf8.encode(previewPlain!));
  }
  final keys = messageKeys(gk, h);
  sameBytes('body_key', keys.body, hx(v, 'body_key'));
  sameBytes('preview_key', keys.preview, hx(v, 'preview_key'));
  sameBytes('body_hash', sha256Of(em.body), hx(v, 'body_hash'));
  // Thông báo đẩy chỉ chở phần đầu, chữ ký, băm nội dung và bản xem trước.
  try {
    await verifyMessageSummary(
      senderPub,
      header,
      em.signature,
      hx(v, 'body_hash'),
      em.preview,
    );
  } on E2eeException catch (e) {
    throw outErr('kiểm tóm tắt cho thông báo đẩy: $e');
  }
  // Báo cáo vi phạm: hai khoá của tin mở được đúng tin này.
  try {
    final reported = await openReportedMessage(
      senderPub,
      em,
      keys.body,
      keys.preview,
    );
    if (!_eq(reported.body, utf8.encode(bodyPlain)) ||
        !_eq(reported.preview ?? const [], preview ?? const [])) {
      throw outErr('mở tin báo cáo vi phạm ra nội dung khác');
    }
  } on E2eeException catch (e) {
    throw outErr('mở tin báo cáo vi phạm: $e');
  }
  final seed = hxOpt(v, 'sender_dsk_seed');
  if (!rebuild || seed == null) {
    return;
  }
  final sealed = await encryptMessageWithHeader(
    gk,
    DeviceSecrets(
      userId: want.senderUserId,
      deviceId: want.senderDeviceId,
      dskSeed: arr('sender_dsk_seed', seed, 32),
      dekPrivate: zeros(32),
    ),
    want,
    utf8.encode(bodyPlain),
    preview: previewPlain == null ? null : utf8.encode(previewPlain),
  );
  sameBytes('header', sealed.message.header, header);
  sameBytes('body', sealed.message.body, em.body);
  sameBytes('preview', sealed.message.preview, em.preview);
  sameBytes('signature', sealed.message.signature, em.signature);
}

/// SHA-256 cho phần so sánh của test (dùng đúng hàm của lõi qua băm danh sách
/// máy: SHA-256 thuần của bản ghi).
Uint8List sha256Of(List<int> b) => deviceListHash(b);

// ---- Tệp ----

Uint8List filePattern(int n) {
  final b = Uint8List(n);
  for (var i = 0; i < n; i++) {
    b[i] = i % 251;
  }
  return b;
}

/// Làm hỏng bản mã theo tên trong ca tấn công. "Khối" = 65552 byte.
Uint8List mutateFile(Uint8List ct, String mutation) {
  const piece = fileChunkSize + 16;
  final out = Uint8List.fromList(ct);
  switch (mutation) {
    case '':
      return out;
    case 'drop_last_chunk':
      var last = out.length % piece;
      if (last == 0) {
        last = piece;
      }
      if (out.length <= last) {
        throw outErr('tệp chỉ có một khối');
      }
      return out.sublist(0, out.length - last);
    case 'swap_chunks_0_1':
      if (out.length < 2 * piece) {
        throw outErr('cần ít nhất 2 khối đầy');
      }
      final first = out.sublist(0, piece);
      out
        ..setRange(0, piece, ct.sublist(piece, 2 * piece))
        ..setRange(piece, 2 * piece, first);
      return out;
    case 'append_byte':
      return Uint8List.fromList([...out, 0]);
    case 'truncate_byte':
      return out.sublist(0, out.length - 1);
    case 'flip_byte_0':
      out[0] ^= 0x01;
      return out;
  }
  throw outErr('không biết cách làm hỏng "$mutation"');
}

Future<void> checkFileVector(Json v, {required bool rebuild}) async {
  final fk = FileKey(
    key: arr('key', hx(v, 'key'), 32),
    noncePrefix: arr('nonce_prefix', hx(v, 'nonce_prefix'), 7),
  );
  final plain = filePattern(intOf(v, 'plaintext_len'));
  final given = hxOpt(v, 'ciphertext');
  var ct = given;
  if (ct == null || rebuild) {
    final mine = await encryptFileWithKey(fk, plain);
    if (rebuild) {
      same('ciphertext_len', mine.length, intOf(v, 'ciphertext_len'));
      same(
        'ciphertext_len (tính trước)',
        encryptedFileSize(plain.length),
        intOf(v, 'ciphertext_len'),
      );
      sameBytes(
        'ciphertext_sha256',
        sha256Of(mine),
        hx(v, 'ciphertext_sha256'),
      );
      if (given != null) {
        sameBytes('ciphertext', mine, given);
      }
    }
    ct ??= mine;
  }
  final got = await decryptFile(fk, mutateFile(ct, strOf(v, 'mutation')));
  sameBytes('nội dung tệp', got, plain);
}

// ---- Sao lưu khoá ----
// Thứ tự (openBackup): phần đầu → đúng người → đúng bk_id → AES-GCM → nội dung
// → bản ghi đợt khớp phần đầu → chữ ký đợt (tra cả máy đã gỡ) → khớp commit.

Future<void> checkBackupVector(Json v, {required bool rebuild}) async {
  final bk = arr('bk', hx(v, 'bk'), 32);
  final user = idOpt(v, 'open_as_user_id') ?? idOf(v, 'user_id');
  final bkId = idOpt(v, 'current_bk_id') ?? idOf(v, 'bk_id');
  final opened = await openBackup(
    bk,
    bkId,
    user,
    BackupEntry(
      header: hx(v, 'header'),
      nonce: hx(v, 'nonce'),
      ciphertext: hx(v, 'ciphertext'),
    ),
    lookupFrom(listOf(v, 'devices'), withRemoved: true),
  );
  final h = opened.header;
  final c = opened.content;
  sameBytes('backup_key', backupKey(bk), hx(v, 'backup_key'));
  same('user_id', h.userId, idOf(v, 'user_id'));
  same('bk_id', h.bkId, idOf(v, 'bk_id'));
  same('workspace_id', h.workspaceId, idOf(v, 'workspace_id'));
  same('channel_id', h.channelId, idOf(v, 'channel_id'));
  same('epoch_id', h.epochId, idOf(v, 'epoch_id'));
  sameBytes('gk', c.gk, hx(v, 'gk'));
  sameBytes('epoch_record', c.epochRecord, hx(v, 'epoch_record'));
  sameBytes('epoch_signature', c.epochSignature, hx(v, 'epoch_signature'));
  if (!rebuild) {
    return;
  }
  final entry = await sealBackupWithNonce(
    bk,
    h,
    c,
    arr('nonce', hx(v, 'nonce'), 12),
  );
  sameBytes('header', entry.header, hx(v, 'header'));
  sameBytes('ciphertext', entry.ciphertext, hx(v, 'ciphertext'));
}

// ---- Gói lịch sử ----
// Thứ tự (openHistory): phần đầu → gửi cho mình → AES-GCM → từng khoá (đúng
// kênh, chữ ký đợt, commit). Sau đó: phần đầu khớp phong bì loại 2.

Future<void> checkHistoryVector(Json v, {required bool rebuild}) async {
  final hk = arr('hk', hx(v, 'hk'), 32);
  final opened = await openHistory(
    hk,
    idOf(v, 'recipient_user_id'),
    HistoryBundle(
      header: hx(v, 'header'),
      nonce: hx(v, 'nonce'),
      ciphertext: hx(v, 'ciphertext'),
    ),
    lookupFrom(listOf(v, 'devices'), withRemoved: true),
  );
  final h = opened.header;
  if (h.workspaceId != idOf(v, 'workspace_id') ||
      h.channelId != idOf(v, 'channel_id') ||
      h.bundleId != idOf(v, 'bundle_id') ||
      h.senderUserId != idOf(v, 'sender_user_id') ||
      h.senderDeviceId != idOf(v, 'sender_device_id')) {
    throw mismatchErr('gói lịch sử không khớp phong bì');
  }
  same('created_at', h.createdAt, intOf(v, 'created_at'));
  final wantItems = listOf(v, 'items');
  same('số khoá', opened.items.length, wantItems.length);
  for (var i = 0; i < opened.items.length; i++) {
    final it = opened.items[i];
    sameBytes(
      'items[$i].epoch_record',
      it.epochRecord,
      hx(wantItems[i], 'epoch_record'),
    );
    sameBytes(
      'items[$i].epoch_signature',
      it.epochSignature,
      hx(wantItems[i], 'epoch_signature'),
    );
    sameBytes('items[$i].gk', it.gk, hx(wantItems[i], 'gk'));
  }
  if (!rebuild) {
    return;
  }
  final sealed = await sealHistoryWithKey(
    h,
    opened.items,
    hk,
    arr('nonce', hx(v, 'nonce'), 12),
  );
  sameBytes('header', sealed.bundle.header, hx(v, 'header'));
  sameBytes('ciphertext', sealed.bundle.ciphertext, hx(v, 'ciphertext'));
}

// ---- Nhật ký thành viên ----

Future<void> checkMembershipVector(Json v, {required bool rebuild}) async {
  final logV = listOf(v, 'log');
  MembershipPin? pin;
  if (v['pin_length'] != null) {
    pin = MembershipPin(
      length: intOf(v, 'pin_length'),
      head: arr('pin_head', hx(v, 'pin_head'), 32),
    );
  }
  final rawAnchors = v['anchor_heads'] as List<dynamic>? ?? const [];
  final anchors = [
    for (var i = 0; i < rawAnchors.length; i++)
      arr('anchor_heads[$i]', hexOf(rawAnchors[i] as String), 32),
  ];
  final st = await applyMemberships(
    idOf(v, 'workspace_id'),
    idOf(v, 'channel_id'),
    signedLogOf(logV),
    keysFrom(listOf(v, 'devices')),
    pin: pin,
    now: intOf(v, 'now'),
    anchors: anchors,
  );
  final self = idOpt(v, 'self_user_id');
  final peer = idOpt(v, 'peer_user_id');
  if ((self == null) != (peer == null)) {
    throw outErr('self_user_id và peer_user_id phải đi cùng nhau');
  }
  if (self != null) {
    st.checkDirect(self, peer!);
  }
  for (var i = 0; i < logV.length; i++) {
    final ev = logV[i];
    final m = st.records[i];
    same('log[$i].op', m.op, intOf(ev, 'op'));
    same('log[$i].channel_kind', m.channelKind, intOf(ev, 'channel_kind'));
    sameBytes('log[$i].prev_hash', m.prevHash, hx(ev, 'prev_hash'));
    same(
      'log[$i].subjects',
      m.subjects.join(','),
      (ev['subjects'] as List<dynamic>).join(','),
    );
    same('log[$i].actor_user_id', m.actorUserId, idOf(ev, 'actor_user_id'));
    same(
      'log[$i].actor_device_id',
      m.actorDeviceId,
      idOf(ev, 'actor_device_id'),
    );
    same('log[$i].created_at', m.createdAt, intOf(ev, 'created_at'));
    sameBytes('log[$i].hash', st.hashes[i], hx(ev, 'hash'));
    final seed = hxOpt(ev, 'actor_dsk_seed');
    if (rebuild && seed != null) {
      final signed = await signMembership(
        arr('log[$i].actor_dsk_seed', seed, 32),
        m,
      );
      sameBytes('log[$i].record', signed.record, hx(ev, 'record'));
      sameBytes('log[$i].signature', signed.signature, hx(ev, 'signature'));
    }
  }
  final got = st.members.toList()..sort();
  same(
    'members',
    got.join(','),
    (v['members'] as List<dynamic>? ?? const []).join(','),
  );
  same('channel_kind', st.kind, intOf(v, 'channel_kind'));
}

// ---- Ghép máy ----

LinkDevice linkDeviceFromVector(Json v) => LinkDevice(
  userId: idOf(v, 'user_id'),
  deviceId: idOf(v, 'new_device_id'),
  dskPub: arr('new_dsk_pub', hx(v, 'new_dsk_pub'), 32),
  dekPub: arr('new_dek_pub', hx(v, 'new_dek_pub'), 32),
  platform: intOf(v, 'new_platform'),
  createdAt: intOf(v, 'new_created_at'),
  name: strOf(v, 'new_name'),
);

/// Máy cũ vừa quét QR: đọc QR → đúng máy chủ → đọc bộ khoá máy mới → đúng
/// người → băm bộ khoá khớp QR.
Future<void> checkLinkScan(Json v) async {
  final qr = parseLinkQr(strOf(v, 'qr'));
  if (qr.origin != strOf(v, 'origin')) {
    throw mismatchErr('QR của máy chủ khác');
  }
  final record = hx(v, 'device_record');
  final d = parseLinkDevice(record);
  if (d.userId != idOf(v, 'user_id')) {
    throw mismatchErr('bộ khoá máy mới của người khác');
  }
  if (!_eq(linkBundleHash(record), qr.bundleHash)) {
    throw mismatchErr('bộ khoá máy mới không khớp QR');
  }
  final want = linkDeviceFromVector(v);
  same('session_id', qr.sessionId, idOf(v, 'session_id'));
  sameBytes('psk', qr.psk, hx(v, 'psk'));
  sameBytes('bundle_hash', qr.bundleHash, hx(v, 'bundle_hash'));
  same('bộ khoá máy mới', d, want);
}

/// Máy mới nhận câu trả lời: openLinkResponse.
Future<void> checkLinkVector(Json v, {required bool rebuild}) async {
  final qr = parseLinkQr(strOf(v, 'qr'));
  final own = parseLinkDevice(hx(v, 'device_record'));
  final dskSeed = arr('new_dsk_seed', hx(v, 'new_dsk_seed'), 32);
  final dekPriv = arr('new_dek_priv', hx(v, 'new_dek_priv'), 32);
  final self = DeviceSecrets(
    userId: idOf(v, 'user_id'),
    deviceId: idOf(v, 'new_device_id'),
    dskSeed: dskSeed,
    dekPrivate: dekPriv,
  );
  final opened = await openLinkResponse(
    self,
    qr,
    own,
    LinkResponse(
      header: hx(v, 'header'),
      enc: hx(v, 'enc'),
      ciphertext: hx(v, 'ciphertext'),
    ),
  );
  final h = opened.header;
  final s = opened.secrets;
  sameBytes(
    'new_dsk_pub',
    await ed25519PublicKey(dskSeed),
    hx(v, 'new_dsk_pub'),
  );
  sameBytes(
    'new_dek_pub',
    await x25519PublicKey(dekPriv),
    hx(v, 'new_dek_pub'),
  );
  same('old_device_id', h.senderDeviceId, idOf(v, 'old_device_id'));
  same('created_at', h.createdAt, intOf(v, 'created_at'));
  sameBytes('umk_pub', s.umkPub, hx(v, 'umk_pub'));
  same('có umk_seed', s.umkSeed != null, v['umk_seed'] != null);
  sameBytes('bk', s.bk, hx(v, 'bk'));
  same('bk_id', s.bkId, idOf(v, 'bk_id'));
  sameBytes('device_list', s.deviceList, hx(v, 'device_list'));
  sameBytes(
    'device_list_signature',
    s.deviceListSignature,
    hx(v, 'device_list_signature'),
  );
  same('user trong danh sách', opened.deviceList.userId, idOf(v, 'user_id'));
  if (s.umkSeed != null) {
    sameBytes('umk_seed', s.umkSeed, hx(v, 'umk_seed'));
  }
  final eph = hxOpt(v, 'eph_priv');
  if (!rebuild || eph == null) {
    return;
  }
  final resp = await sealLinkResponseWithEphemeral(
    qr,
    own,
    h,
    s,
    arr('eph_priv', eph, 32),
  );
  same('qr', qr.encode(), strOf(v, 'qr'));
  sameBytes('device_record', own.encode(), hx(v, 'device_record'));
  sameBytes('header', resp.header, hx(v, 'header'));
  sameBytes('enc', resp.enc, hx(v, 'enc'));
  sameBytes('ciphertext', resp.ciphertext, hx(v, 'ciphertext'));
}

// ---- Mã an toàn ----

Future<void> checkSafetyVector(Json v) async {
  final umkA = arr('umk_a', hx(v, 'umk_a'), 32);
  final umkB = arr('umk_b', hx(v, 'umk_b'), 32);
  final userA = idOf(v, 'user_a');
  final userB = idOf(v, 'user_b');
  final fpA = fingerprint(userA, umkA);
  final fpB = fingerprint(userB, umkB);
  final sn = safetyNumber(userA, umkA, userB, umkB);
  final String qr;
  try {
    qr = safetyQr(userA, umkA, userB, umkB);
  } on E2eeException catch (e) {
    throw outErr('tạo QR: $e');
  }
  sameBytes('fingerprint_a', fpA, hx(v, 'fingerprint_a'));
  sameBytes('fingerprint_b', fpB, hx(v, 'fingerprint_b'));
  same('digits_a', fingerprintDigits(fpA), v['digits_a']);
  same('digits_b', fingerprintDigits(fpB), v['digits_b']);
  same('safety_number', sn, v['safety_number']);
  same('formatted', formatSafetyNumber(sn), v['formatted']);
  same('qr', qr, v['qr']);
  final scanned = strOf(v, 'scanned_qr').isEmpty
      ? strOf(v, 'qr')
      : strOf(v, 'scanned_qr');
  var match = true;
  try {
    checkSafetyQr(scanned, userA, umkA, userB, umkB);
  } on E2eeException catch (e) {
    if (e.kind != E2eeErrorKind.mismatch) {
      rethrow;
    }
    match = false;
  }
  same('expect_qr_match', match, v['expect_qr_match'] == true);
}

/// Chạy bước kiểm của một ca tấn công (chỉ chiều nhận).
Future<void> runInvalid(Json iv) {
  final input = iv['input'];
  final check = iv['check'] as String;
  if (check == 'recovery_code_parse') {
    return checkRecoveryParse(input as String);
  }
  final v = input as Json;
  try {
    checkKnownFields(check, v);
  } on VectorOutputError catch (e) {
    return Future.error(e);
  }
  return switch (check) {
    'secret_storage' => checkSecretStorageVector(v, rebuild: false),
    'device_list' => checkDeviceListVector(v, rebuild: false),
    'epoch' => checkEpochVector(v, rebuild: false),
    'envelope' => checkEnvelopeVector(v, rebuild: false),
    'message' => checkMessageVector(v, rebuild: false),
    'file' => checkFileVector(v, rebuild: false),
    'backup' => checkBackupVector(v, rebuild: false),
    'history' => checkHistoryVector(v, rebuild: false),
    'membership' => checkMembershipVector(v, rebuild: false),
    'link_scan' => checkLinkScan(v),
    'link' => checkLinkVector(v, rebuild: false),
    'safety_number' => checkSafetyVector(v),
    _ => Future.error(outErr('bước kiểm lạ "$check"')),
  };
}

// ---- Chặn trường JSON lạ ----
// Như `DisallowUnknownFields` của bản Go: mỗi mục dữ liệu thử chỉ được có các
// trường đã biết. Trường lạ (gõ nhầm tên, trường mới chưa cài) mà bị bỏ qua
// thì ca thử có thể "đạt" mà không kiểm điều nó định kiểm.

/// Trường là danh sách các object cùng dạng [schema].
final class _ListOf {
  const _ListOf(this.schema);

  final Map<String, Object?> schema;
}

// Giá trị null = trường đơn (chuỗi, số, bool, danh sách chuỗi); Map = object
// lồng; _ListOf = danh sách object.
const Map<String, Object?> _signedSchema = {'record': null, 'signature': null};

const Map<String, Object?> _deviceSchema = {
  'id': null,
  'dsk_pub': null,
  'dek_pub': null,
  'platform': null,
  'added_at': null,
};

const Map<String, Object?> _directoryDeviceSchema = {
  'user_id': null,
  'device_id': null,
  'dsk_pub': null,
  'removed': null,
};

const Map<String, Object?> _knownListsSchema = {
  'user_id': null,
  'lists': _ListOf(_signedSchema),
};

const Map<String, Object?> _membershipEntrySchema = {
  'op': null,
  'channel_kind': null,
  'prev_hash': null,
  'subjects': null,
  'actor_user_id': null,
  'actor_device_id': null,
  'actor_dsk_seed': null,
  'created_at': null,
  'record': null,
  'signature': null,
  'hash': null,
};

const Map<String, Object?> _messageRefSchema = {
  'sender_user_id': null,
  'message_id': null,
};

/// Trường đã biết của từng nhóm (cùng tên với bước kiểm `check` của ca tấn
/// công), theo các struct `*Vector` của bản Go.
const Map<String, Map<String, Object?>> vectorSchemas = {
  'recovery_code': {
    'name': null,
    'recovery_code': null,
    'user_id': null,
    'display': null,
    'accepted_inputs': null,
    'recovery_key': null,
  },
  'secret_storage': {
    'name': null,
    'recovery_code': null,
    'user_id': null,
    'storage_id': null,
    'created_at': null,
    'umk_seed': null,
    'umk_pub': null,
    'bk': null,
    'bk_id': null,
    'nonce': null,
    'recovery_key': null,
    'header': null,
    'ciphertext': null,
    'list_umk_pub': null,
    'list_bk_id': null,
  },
  'device_list': {
    'name': null,
    'user_id': null,
    'umk_seed': null,
    'umk_pub': null,
    'seq': null,
    'issued_at': null,
    'devices': _ListOf(_deviceSchema),
    'bk_id': null,
    'prev_hash': null,
    'record': null,
    'signature': null,
    'previous': _signedSchema,
    'chain': _ListOf(_signedSchema),
    'expect_update': null,
  },
  'epoch': {
    'name': null,
    'gk': null,
    'creator_dsk_seed': null,
    'creator_dsk_pub': null,
    'workspace_id': null,
    'channel_id': null,
    'epoch_id': null,
    'parent_id': null,
    'creator_user_id': null,
    'creator_device_id': null,
    'created_at': null,
    'commit': null,
    'membership_head': null,
    'device_lists_hash': null,
    'record': null,
    'signature': null,
    'device_lists': null,
    'device_list_refs': _ListOf({'user_id': null, 'seq': null, 'hash': null}),
  },
  'epoch_sendable': {
    'name': null,
    'epoch_record': null,
    'epoch_signature': null,
    'creator_dsk_pub': null,
    'device_lists': null,
    'known_device_lists': _ListOf(_knownListsSchema),
    'membership_log_hashes': null,
    'expect': null,
  },
  'epoch_membership': {
    'name': null,
    'workspace_id': null,
    'channel_id': null,
    'devices': _ListOf(_directoryDeviceSchema),
    'log': _ListOf(_membershipEntrySchema),
    'now': null,
    'epoch_record': null,
    'epoch_signature': null,
    'creator_dsk_pub': null,
    'device_lists': null,
    'parent_epoch_record': null,
    'expect': null,
    'changed_since': null,
  },
  'key_request': {
    'name': null,
    'epoch_record': null,
    'epoch_signature': null,
    'creator_dsk_pub': null,
    'device_lists': null,
    'known_device_lists': _ListOf(_knownListsSchema),
    'log_members': null,
    'user_id': null,
    'device_id': null,
    'expect': null,
  },
  'sender_device': {
    'name': null,
    'user_id': null,
    'device_id': null,
    'sent_at': null,
    'known_device_lists': _ListOf(_signedSchema),
    'expect': null,
    'dsk_pub': null,
  },
  'member_at': {
    'name': null,
    'workspace_id': null,
    'channel_id': null,
    'devices': _ListOf(_directoryDeviceSchema),
    'log': _ListOf(_membershipEntrySchema),
    'now': null,
    'user_id': null,
    'sent_at': null,
    'expect': null,
  },
  'edit': {
    'name': null,
    'original_header': null,
    'edit_header': null,
    'expect': null,
  },
  'edit_order': {
    'name': null,
    'a_header': null,
    'b_header': null,
    'expect': null,
  },
  'edit_apply': {
    'name': null,
    'highest_applied': null,
    'current_header': null,
    'edit_header': null,
    'expect': null,
  },
  'envelope': {
    'name': null,
    'kind': null,
    'sender_dsk_seed': null,
    'sender_dsk_pub': null,
    'recipient_dek_priv': null,
    'recipient_dek_pub': null,
    'eph_priv': null,
    'workspace_id': null,
    'channel_id': null,
    'ref_id': null,
    'sender_user_id': null,
    'sender_device_id': null,
    'recipient_user_id': null,
    'recipient_device_id': null,
    'created_at': null,
    'key': null,
    'epoch_record': null,
    'header': null,
    'enc': null,
    'ciphertext': null,
    'signature': null,
    'self_user_id': null,
    'self_device_id': null,
  },
  'message': {
    'name': null,
    'gk': null,
    'sender_dsk_seed': null,
    'sender_dsk_pub': null,
    'workspace_id': null,
    'channel_id': null,
    'epoch_id': null,
    'message_id': null,
    'sender_user_id': null,
    'sender_device_id': null,
    'kind': null,
    'ref': _messageRefSchema,
    'thread_root': _messageRefSchema,
    'edit_seq': null,
    'sent_at': null,
    'expires_at': null,
    'salt': null,
    'body_nonce': null,
    'preview_nonce': null,
    'key_commit': null,
    'epoch_record': null,
    'known_edit_seq': null,
    'body_plaintext': null,
    'preview_plaintext': null,
    'body_key': null,
    'preview_key': null,
    'header': null,
    'body': null,
    'body_hash': null,
    'preview': null,
    'signature': null,
  },
  'file': {
    'name': null,
    'key': null,
    'nonce_prefix': null,
    'plaintext_len': null,
    'ciphertext_len': null,
    'ciphertext_sha256': null,
    'ciphertext': null,
    'mutation': null,
  },
  'backup': {
    'name': null,
    'bk': null,
    'backup_key': null,
    'user_id': null,
    'bk_id': null,
    'workspace_id': null,
    'channel_id': null,
    'epoch_id': null,
    'gk': null,
    'epoch_record': null,
    'epoch_signature': null,
    'nonce': null,
    'header': null,
    'ciphertext': null,
    'open_as_user_id': null,
    'current_bk_id': null,
    'devices': _ListOf(_directoryDeviceSchema),
  },
  'history': {
    'name': null,
    'hk': null,
    'workspace_id': null,
    'channel_id': null,
    'bundle_id': null,
    'sender_user_id': null,
    'sender_device_id': null,
    'recipient_user_id': null,
    'created_at': null,
    'items': _ListOf({
      'epoch_record': null,
      'epoch_signature': null,
      'gk': null,
    }),
    'nonce': null,
    'header': null,
    'ciphertext': null,
    'devices': _ListOf(_directoryDeviceSchema),
  },
  'membership': {
    'name': null,
    'workspace_id': null,
    'channel_id': null,
    'devices': _ListOf(_directoryDeviceSchema),
    'log': _ListOf(_membershipEntrySchema),
    'now': null,
    'members': null,
    'channel_kind': null,
    'pin_length': null,
    'pin_head': null,
    'anchor_heads': null,
    'self_user_id': null,
    'peer_user_id': null,
  },
  'link': {
    'name': null,
    'qr': null,
    'origin': null,
    'user_id': null,
    'session_id': null,
    'psk': null,
    'bundle_hash': null,
    'new_device_id': null,
    'new_dsk_seed': null,
    'new_dsk_pub': null,
    'new_dek_priv': null,
    'new_dek_pub': null,
    'new_platform': null,
    'new_created_at': null,
    'new_name': null,
    'device_record': null,
    'old_device_id': null,
    'umk_pub': null,
    'umk_seed': null,
    'bk': null,
    'bk_id': null,
    'device_list': null,
    'device_list_signature': null,
    'created_at': null,
    'eph_priv': null,
    'header': null,
    'enc': null,
    'ciphertext': null,
  },
  'safety_number': {
    'name': null,
    'user_a': null,
    'umk_a': null,
    'user_b': null,
    'umk_b': null,
    'fingerprint_a': null,
    'fingerprint_b': null,
    'digits_a': null,
    'digits_b': null,
    'safety_number': null,
    'formatted': null,
    'qr': null,
    'scanned_qr': null,
    'expect_qr_match': null,
  },
};

/// Trường cấp gốc của tệp dữ liệu thử.
const Set<String> vectorDocFields = {
  'format',
  'version',
  'note',
  'hpke_rfc9180',
  'ed25519_rfc8032',
  'invalid',
  ...[
    'recovery_code',
    'secret_storage',
    'device_list',
    'epoch',
    'epoch_sendable',
    'epoch_membership',
    'key_request',
    'sender_device',
    'member_at',
    'edit',
    'edit_order',
    'edit_apply',
    'envelope',
    'message',
    'file',
    'backup',
    'history',
    'membership',
    'link',
    'safety_number',
  ],
};

/// Trường của một ca tấn công.
const Set<String> invalidVectorFields = {
  'name',
  'check',
  'expect',
  'reason',
  'input',
};

void _checkFields(Object? value, Map<String, Object?> schema, String path) {
  if (value is! Map) {
    throw outErr('$path phải là object');
  }
  for (final key in value.keys) {
    if (!schema.containsKey(key)) {
      throw outErr('trường lạ "$path.$key"');
    }
    final sub = schema[key];
    final child = value[key];
    if (child == null) {
      continue;
    }
    if (sub is Map<String, Object?>) {
      _checkFields(child, sub, '$path.$key');
    } else if (sub is _ListOf) {
      if (child is! List) {
        throw outErr('$path.$key phải là danh sách');
      }
      for (var i = 0; i < child.length; i++) {
        _checkFields(child[i], sub.schema, '$path.$key[$i]');
      }
    }
  }
}

/// Ném lỗi "kết quả khác" nếu mục [v] của nhóm [group] có trường lạ.
void checkKnownFields(String group, Object? v) {
  final source = group == 'link_scan' ? 'link' : group;
  final schema = vectorSchemas[source];
  if (schema == null) {
    throw outErr('nhóm dữ liệu thử lạ "$group"');
  }
  _checkFields(v, schema, group);
}

/// Các trường lạ ở cấp gốc và ở phần vỏ của ca tấn công.
List<String> unknownTopLevelFields(Json doc) => [
  for (final k in doc.keys)
    if (!vectorDocFields.contains(k)) k,
  for (final iv in listOf(doc, 'invalid'))
    for (final k in iv.keys)
      if (!invalidVectorFields.contains(k)) 'invalid/${iv['name']}.$k',
];
