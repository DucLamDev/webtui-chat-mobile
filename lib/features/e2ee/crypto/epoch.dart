part of 'e2ee_core.dart';

// Đợt khoá của một kênh (đặc tả E2EE v1, mục 5.2): khoá nhóm GK dùng cho mọi
// tin của đợt; commit = HMAC(GK, …) để ai nhận GK cũng kiểm được mình nhận đúng
// khoá như mọi người, máy chủ không phát khoá khác nhau cho từng người.

const _tagEpWorkspace = 0x03;
const _tagEpChannel = 0x04;
const _tagEpEpoch = 0x05;
const _tagEpParent = 0x06;
const _tagEpCreatorUser = 0x07;
const _tagEpCreatorDevice = 0x08;
const _tagEpCreatedAt = 0x09;
const _tagEpCommit = 0x0A;
const _tagEpMembership = 0x0B;
const _tagEpDeviceLists = 0x0C;

const _maxEpochRecord = 512;

/// Số người tối đa của một kênh mã hoá.
const int maxGroupMembers = 1000;
const _deviceListRefSize = e2eeIdSize + 8 + e2eeHashSize; // 56 byte

/// Bản ghi đợt khoá.
final class Epoch {
  Epoch({
    required this.workspaceId,
    required this.channelId,
    required this.epochId,
    required this.parentId,
    required this.creatorUserId,
    required this.creatorDeviceId,
    required this.createdAt,
    List<int>? commit,
    required List<int> membershipHead,
    required List<int> deviceListsHash,
  }) : commit = Uint8List.fromList(commit ?? Uint8List(32)),
       membershipHead = Uint8List.fromList(membershipHead),
       deviceListsHash = Uint8List.fromList(deviceListsHash);

  final E2eeId workspaceId;
  final E2eeId channelId;
  final E2eeId epochId;

  /// Đợt trước; toàn 0 với đợt đầu tiên của kênh.
  final E2eeId parentId;
  final E2eeId creatorUserId;
  final E2eeId creatorDeviceId;
  final int createdAt;
  final Uint8List commit;

  /// Băm bản ghi cuối của nhật ký thành viên máy tạo đã thấy.
  final Uint8List membershipHead;

  /// [deviceListRefsHash] của bản danh sách máy đi kèm đợt.
  final Uint8List deviceListsHash;

  Epoch _withCommit(List<int> c) => Epoch(
    workspaceId: workspaceId,
    channelId: channelId,
    epochId: epochId,
    parentId: parentId,
    creatorUserId: creatorUserId,
    creatorDeviceId: creatorDeviceId,
    createdAt: createdAt,
    commit: c,
    membershipHead: membershipHead,
    deviceListsHash: deviceListsHash,
  );

  /// Byte chuẩn của bản ghi đợt.
  Uint8List encode() {
    if (epochId.isZero ||
        epochId == parentId ||
        workspaceId.isZero ||
        channelId.isZero ||
        creatorUserId.isZero ||
        creatorDeviceId.isZero ||
        membershipHead.length != e2eeHashSize ||
        _isZeroBytes(membershipHead) ||
        deviceListsHash.length != e2eeHashSize ||
        _isZeroBytes(deviceListsHash) ||
        commit.length != e2eeHashSize) {
      throw _malformed('bản ghi đợt thiếu mã');
    }
    return encodeTlv([
      ..._versionFields(),
      _idField(_tagEpWorkspace, workspaceId),
      _idField(_tagEpChannel, channelId),
      _idField(_tagEpEpoch, epochId),
      _idField(_tagEpParent, parentId),
      _idField(_tagEpCreatorUser, creatorUserId),
      _idField(_tagEpCreatorDevice, creatorDeviceId),
      _u64Field(_tagEpCreatedAt, createdAt),
      _bytesField(_tagEpCommit, commit),
      _bytesField(_tagEpMembership, membershipHead),
      _bytesField(_tagEpDeviceLists, deviceListsHash),
    ]);
  }

  /// Đọc bản danh sách máy đi kèm đợt (`Epoch.DeviceListRefs`): băm phải khớp
  /// [deviceListsHash] trước (khác → `mismatch`), rồi mới kiểm dạng chuẩn.
  List<DeviceListRef> deviceListRefs(List<int> encoded) {
    if (!_constantTimeEquals(deviceListRefsHash(encoded), deviceListsHash)) {
      throw _mismatch('danh sách máy đi kèm không khớp bản ghi đợt');
    }
    if (encoded.isEmpty ||
        encoded.length % _deviceListRefSize != 0 ||
        encoded.length > maxGroupMembers * _deviceListRefSize) {
      throw _malformed('danh sách máy của đợt sai độ dài');
    }
    final refs = <DeviceListRef>[];
    for (var off = 0; off < encoded.length; off += _deviceListRefSize) {
      refs.add(
        DeviceListRef(
          userId: E2eeId(encoded.sublist(off, off + 16)),
          seq: _readU64(encoded, off + 16),
          hash: encoded.sublist(off + 24, off + _deviceListRefSize),
        ),
      );
    }
    if (!_bytesEqual(encodeDeviceListRefs(refs), encoded)) {
      throw _malformed('danh sách máy của đợt không ở dạng chuẩn');
    }
    return refs;
  }

  /// Kiểm [gk] đúng là khoá của đợt này (so mã cam kết, thời gian hằng định).
  /// Khoá sai độ dài cũng là không khớp (`mismatch`), như bản web.
  void checkKey(List<int> gk) {
    if (gk.length != e2eeKeySize) {
      throw _mismatch('khoá nhóm sai độ dài');
    }
    if (!_constantTimeEquals(
      epochCommit(gk, workspaceId, channelId, epochId),
      commit,
    )) {
      throw _mismatch('khoá nhóm không khớp mã cam kết của đợt');
    }
  }
}

/// Danh sách máy của một thành viên mà máy tạo đợt đã dùng.
final class DeviceListRef {
  DeviceListRef({
    required this.userId,
    required this.seq,
    required List<int> hash,
  }) : hash = Uint8List.fromList(hash);

  final E2eeId userId;
  final int seq;

  /// [deviceListHash] của danh sách đó.
  final Uint8List hash;
}

/// Byte chuẩn của bản danh sách máy: mục 56 byte (user_id ‖ seq ‖ băm) xếp
/// tăng dần chặt theo user_id, 1..[maxGroupMembers] mục, seq từ 1, băm khác 0.
Uint8List encodeDeviceListRefs(List<DeviceListRef> refs) {
  if (refs.isEmpty || refs.length > maxGroupMembers) {
    throw _malformed('cần 1..$maxGroupMembers danh sách máy');
  }
  final sorted = [...refs]..sort((a, b) => a.userId.compareTo(b.userId));
  final out = BytesBuilder(copy: false);
  for (var i = 0; i < sorted.length; i++) {
    final r = sorted[i];
    if (r.userId.isZero ||
        r.seq == 0 ||
        r.hash.length != e2eeHashSize ||
        _isZeroBytes(r.hash) ||
        (i > 0 && sorted[i - 1].userId == r.userId)) {
      throw _malformed('mục danh sách máy rỗng hoặc trùng người');
    }
    out
      ..add(r.userId.bytes)
      ..add(_u64be(r.seq))
      ..add(r.hash);
  }
  return out.toBytes();
}

/// SHA-256(labeled(epoch-device-lists, byte chuẩn)).
Uint8List deviceListRefsHash(List<int> encoded) => _sha256Of([
  _labeled(_labelEpochDeviceLists, [encoded]),
]);

/// Mã cam kết của khoá nhóm [gk] (đúng 32 byte, sai là `malformed`).
Uint8List epochCommit(
  List<int> gk,
  E2eeId workspaceId,
  E2eeId channelId,
  E2eeId epochId,
) {
  _checkLength('khoá nhóm', gk, e2eeKeySize);
  return _hmacSha256Of(
    gk,
    _labeled(_labelEpochCommit, [
      workspaceId.bytes,
      channelId.bytes,
      epochId.bytes,
    ]),
  );
}

/// Sinh khoá nhóm mới.
Uint8List newGroupKey() => secureRandomBytes(e2eeKeySize);

/// Đọc bản ghi đợt (chưa kiểm chữ ký).
Epoch parseEpoch(List<int> b) {
  final r = _decodeTlv(b, _maxEpochRecord, [
    ..._versionSpecs,
    const _FieldSpec(_tagEpWorkspace, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEpChannel, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEpEpoch, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEpParent, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEpCreatorUser, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEpCreatorDevice, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEpCreatedAt, required: true, size: 8),
    const _FieldSpec(_tagEpCommit, required: true, size: e2eeHashSize),
    const _FieldSpec(_tagEpMembership, required: true, size: e2eeHashSize),
    const _FieldSpec(_tagEpDeviceLists, required: true, size: e2eeHashSize),
  ]);
  _checkVersion(r);
  final e = Epoch(
    workspaceId: r.id(_tagEpWorkspace),
    channelId: r.id(_tagEpChannel),
    epochId: r.id(_tagEpEpoch),
    parentId: r.id(_tagEpParent),
    creatorUserId: r.id(_tagEpCreatorUser),
    creatorDeviceId: r.id(_tagEpCreatorDevice),
    createdAt: r.u64(_tagEpCreatedAt),
    commit: r.raw(_tagEpCommit),
    membershipHead: r.raw(_tagEpMembership),
    deviceListsHash: r.raw(_tagEpDeviceLists),
  );
  e.encode();
  return e;
}

/// Dựng và ký bản ghi đợt cho khoá nhóm [gk] bằng khoá ký của máy tạo. Commit
/// tính từ [gk] (trường commit của [e] bị bỏ qua).
Future<SignedRecord> signEpoch(List<int> dskSeed, List<int> gk, Epoch e) async {
  final record = e
      ._withCommit(epochCommit(gk, e.workspaceId, e.channelId, e.epochId))
      .encode();
  return SignedRecord(
    record,
    await _signLabeled(dskSeed, _labelSigEpoch, record),
  );
}

/// Đọc bản ghi đợt và kiểm chữ ký bằng khoá ký của máy tạo.
Future<Epoch> verifyEpoch(
  List<int> record,
  List<int> sig,
  List<int> creatorDskPub,
) async {
  final e = parseEpoch(record);
  await _verifyLabeled(creatorDskPub, _labelSigEpoch, record, sig);
  return e;
}

/// Kiểm bản ghi đợt (đã đọc) bằng khoá máy tạo tra qua [lookup] (thường là
/// [DeviceKeys.any]: đợt cũ có thể do máy đã gỡ tạo). Đợt lấy theo đường này
/// (sao lưu, gói lịch sử) chỉ để đọc.
Future<void> _verifyEpochFor(
  Epoch e,
  List<int> record,
  List<int> sig,
  DeviceKeyLookup lookup,
) async {
  final creator = _lookupDevice(lookup, e.creatorUserId, e.creatorDeviceId);
  if (creator == null) {
    throw _mismatch('không tìm thấy máy tạo đợt trong danh sách máy đã kiểm');
  }
  if (creator.id != e.creatorDeviceId) {
    throw _mismatch('tra nhầm máy tạo đợt');
  }
  await _verifyLabeled(creator.dskPub, _labelSigEpoch, record, sig);
}
