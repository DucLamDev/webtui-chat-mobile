part of 'e2ee_core.dart';

// Nhật ký thành viên đã ký của một kênh mã hoá (đặc tả E2EE v1, mục 5.9). Mỗi
// bản ghi chứa băm bản ghi trước nên máy chủ không đảo thứ tự được; bản ghi
// thêm người phải do máy của một thành viên ký nên máy chủ không tự thêm người.

/// Thao tác.
const int membershipGenesis = 1;
const int membershipAdd = 2;
const int membershipRemove = 3;

/// Kiểu kênh (chỉ ghi ở bản ghi đầu).
const int channelDirect = 1;
const int channelGroup = 2;

const _tagMbWorkspace = 0x03;
const _tagMbChannel = 0x04;
const _tagMbPrev = 0x05;
const _tagMbOp = 0x06;
const _tagMbChannelKind = 0x07;
const _tagMbSubjects = 0x08;
const _tagMbActorUser = 0x09;
const _tagMbActorDevice = 0x0A;
const _tagMbCreatedAt = 0x0B;

const _maxMembershipSubjects = 1000;

/// Độ lệch đồng hồ cho phép (mili giây) khi so giờ gửi với giờ thêm / bớt
/// người, và giờ bản ghi thành viên với giờ máy đang kiểm.
const int membershipClockSkew = 2 * 60 * 1000;

/// Một bản ghi của nhật ký.
final class Membership {
  Membership({
    required this.workspaceId,
    required this.channelId,
    required List<int> prevHash,
    required this.op,
    this.channelKind = 0,
    required List<E2eeId> subjects,
    required this.actorUserId,
    required this.actorDeviceId,
    required this.createdAt,
  }) : prevHash = Uint8List.fromList(prevHash),
       subjects = List.unmodifiable(subjects);

  final E2eeId workspaceId;
  final E2eeId channelId;

  /// Băm bản ghi trước; toàn 0 với bản ghi đầu.
  final Uint8List prevHash;
  final int op;

  /// Chỉ có ở bản ghi đầu (0 = không có).
  final int channelKind;

  /// Người được thêm / bớt (bản ghi đầu: mọi thành viên), xếp tăng dần.
  final List<E2eeId> subjects;
  final E2eeId actorUserId;
  final E2eeId actorDeviceId;
  final int createdAt;

  /// Byte chuẩn (subjects được xếp tăng dần; trùng người là `malformed`).
  Uint8List encode() {
    if (workspaceId.isZero ||
        channelId.isZero ||
        actorUserId.isZero ||
        actorDeviceId.isZero) {
      throw _malformed('bản ghi thành viên thiếu mã');
    }
    if (prevHash.length != e2eeHashSize) {
      throw _malformed('băm bản ghi trước sai độ dài');
    }
    switch (op) {
      case membershipGenesis:
        if (channelKind != channelDirect && channelKind != channelGroup) {
          throw _malformed('bản ghi đầu thiếu kiểu kênh');
        }
        if (!_isZeroBytes(prevHash)) {
          throw _malformed('bản ghi đầu không có bản ghi trước');
        }
      case membershipAdd:
      case membershipRemove:
        if (channelKind != 0) {
          throw _malformed('chỉ bản ghi đầu có kiểu kênh');
        }
        if (_isZeroBytes(prevHash)) {
          throw _malformed('thiếu băm bản ghi trước');
        }
      default:
        throw _malformed('thao tác lạ');
    }
    if (subjects.isEmpty || subjects.length > _maxMembershipSubjects) {
      throw _malformed('cần 1..$_maxMembershipSubjects người');
    }
    final sorted = [...subjects]..sort();
    final raw = BytesBuilder(copy: false);
    for (var i = 0; i < sorted.length; i++) {
      final s = sorted[i];
      if (s.isZero || (i > 0 && sorted[i - 1] == s)) {
        throw _malformed('người trùng hoặc rỗng');
      }
      raw.add(s.bytes);
    }
    return encodeTlv([
      ..._versionFields(),
      _idField(_tagMbWorkspace, workspaceId),
      _idField(_tagMbChannel, channelId),
      _bytesField(_tagMbPrev, prevHash),
      _u8Field(_tagMbOp, op),
      if (op == membershipGenesis) _u8Field(_tagMbChannelKind, channelKind),
      TlvField(_tagMbSubjects, raw.toBytes()),
      _idField(_tagMbActorUser, actorUserId),
      _idField(_tagMbActorDevice, actorDeviceId),
      _u64Field(_tagMbCreatedAt, createdAt),
    ]);
  }
}

/// Đọc bản ghi (chưa kiểm chữ ký).
Membership parseMembership(List<int> b) {
  final r = _decodeTlv(b, 32 * 1024, [
    ..._versionSpecs,
    const _FieldSpec(_tagMbWorkspace, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagMbChannel, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagMbPrev, required: true, size: e2eeHashSize),
    const _FieldSpec(_tagMbOp, required: true, size: 1),
    const _FieldSpec(_tagMbChannelKind, size: 1),
    const _FieldSpec(
      _tagMbSubjects,
      required: true,
      max: _maxMembershipSubjects * e2eeIdSize,
    ),
    const _FieldSpec(_tagMbActorUser, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagMbActorDevice, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagMbCreatedAt, required: true, size: 8),
  ]);
  _checkVersion(r);
  final raw = r.raw(_tagMbSubjects);
  if (raw.length % e2eeIdSize != 0) {
    throw _malformed('danh sách người sai độ dài');
  }
  final m = Membership(
    workspaceId: r.id(_tagMbWorkspace),
    channelId: r.id(_tagMbChannel),
    prevHash: r.raw(_tagMbPrev),
    op: r.u8(_tagMbOp),
    channelKind: r.has(_tagMbChannelKind) ? r.u8(_tagMbChannelKind) : 0,
    subjects: [
      for (var off = 0; off < raw.length; off += e2eeIdSize)
        E2eeId(raw.sublist(off, off + e2eeIdSize)),
    ],
    actorUserId: r.id(_tagMbActorUser),
    actorDeviceId: r.id(_tagMbActorDevice),
    createdAt: r.u64(_tagMbCreatedAt),
  );
  if (!_bytesEqual(m.encode(), b)) {
    throw _malformed('bản ghi thành viên không ở dạng chuẩn');
  }
  return m;
}

/// Ký bản ghi bằng khoá ký của máy thực hiện.
Future<SignedRecord> signMembership(List<int> dskSeed, Membership m) async {
  final record = m.encode();
  return SignedRecord(
    record,
    await _signLabeled(dskSeed, _labelSigMembership, record),
  );
}

/// Đọc bản ghi và kiểm chữ ký bằng khoá ký của máy thực hiện.
Future<Membership> verifyMembership(
  List<int> record,
  List<int> sig,
  List<int> actorDskPub,
) async {
  final m = parseMembership(record);
  await _verifyLabeled(actorDskPub, _labelSigMembership, record, sig);
  return m;
}

/// SHA-256(bản ghi chuẩn), không gồm chữ ký: prev_hash của bản ghi kế tiếp,
/// phần ghim và membership_head của đợt.
Uint8List membershipHash(List<int> record) => _sha256Of([record]);

/// Phần nhật ký máy đã kiểm lần trước: số bản ghi và băm bản ghi cuối.
final class MembershipPin {
  MembershipPin({required this.length, required List<int> head})
    : head = Uint8List.fromList(head);

  final int length;
  final Uint8List head;
}

/// Nhật ký thành viên đã kiểm của một kênh.
final class MembershipState {
  MembershipState({
    required this.workspaceId,
    required this.channelId,
    this.kind = 0,
    Set<E2eeId>? members,
    List<Membership>? records,
    List<Uint8List>? hashes,
  }) : members = members ?? <E2eeId>{},
       records = records ?? <Membership>[],
       hashes = hashes ?? <Uint8List>[];

  final E2eeId workspaceId;
  final E2eeId channelId;
  final int kind;

  /// Thành viên sau bản ghi cuối.
  final Set<E2eeId> members;
  final List<Membership> records;

  /// [membershipHash] của từng bản ghi, cùng thứ tự [records].
  final List<Uint8List> hashes;

  /// Băm bản ghi cuối; trạng thái rỗng trả toàn 0 (không khớp đợt nào).
  Uint8List get head => hashes.isEmpty ? Uint8List(32) : hashes.last;

  /// Phần nhật ký cần lưu cho lần kiểm sau.
  MembershipPin get pin => MembershipPin(length: hashes.length, head: head);

  int _indexOf(List<int> h) {
    for (var i = 0; i < hashes.length; i++) {
      if (_bytesEqual(hashes[i], h)) {
        return i;
      }
    }
    return -1;
  }

  Set<E2eeId> _membersAt(int last) {
    final out = <E2eeId>{};
    for (final m in records.sublist(0, last + 1)) {
      for (final id in m.subjects) {
        if (m.op == membershipRemove) {
          out.remove(id);
        } else {
          out.add(id);
        }
      }
    }
    return out;
  }

  /// Kiểm đợt [e] (đã kiểm chữ ký) khớp nhật ký (`CheckEpoch`): đầu nhật ký có
  /// trong nhật ký, người tạo là thành viên tại đó, bản danh sách máy chỉ gồm
  /// thành viên và có người tạo, không lùi so với đợt cha (nếu biết).
  void checkEpoch(Epoch e, List<DeviceListRef> refs, Epoch? parent) {
    if (e.workspaceId != workspaceId || e.channelId != channelId) {
      throw _mismatch('đợt của kênh khác');
    }
    final i = _indexOf(e.membershipHead);
    if (i < 0) {
      throw _mismatch('đợt trỏ tới bản ghi thành viên máy chưa có');
    }
    final at = _membersAt(i);
    if (!at.contains(e.creatorUserId)) {
      throw _mismatch('người tạo đợt không phải thành viên lúc tạo');
    }
    var creatorListed = false;
    for (final r in refs) {
      if (!at.contains(r.userId)) {
        throw _mismatch('đợt gửi khoá cho người không phải thành viên');
      }
      creatorListed = creatorListed || r.userId == e.creatorUserId;
    }
    if (!creatorListed) {
      throw _mismatch('đợt không ghi danh sách máy của người tạo');
    }
    if (parent != null) {
      if (parent.epochId != e.parentId) {
        throw _mismatch('đợt cha không đúng');
      }
      final j = _indexOf(parent.membershipHead);
      if (j < 0 || j > i) {
        throw _mismatch('đợt mới trỏ tới nhật ký cũ hơn đợt cha');
      }
    }
  }

  /// Sau bản ghi [h] còn bản ghi nào không (thêm hay bớt người).
  bool changedSince(List<int> h) {
    final i = _indexOf(h);
    if (i < 0) {
      throw _mismatch('bản ghi thành viên máy chưa có');
    }
    return i < hashes.length - 1;
  }

  /// [userId] là thành viên lúc [sentAt] (`MemberAt`): nằm trong một khoảng từ
  /// bản ghi lập nhóm / thêm tới bản ghi bớt (hoặc tới nay), nới
  /// [membershipClockSkew] ở hai đầu. Không thì `mismatch`.
  void memberAt(E2eeId userId, int sentAt) {
    var start = 0;
    var inside = false;
    bool within(int from, int to, {required bool open}) {
      final lo = _u64Less(membershipClockSkew, from)
          ? from - membershipClockSkew
          : 0;
      return !_u64Less(sentAt, lo) &&
          (open || !_u64Less(to + membershipClockSkew, sentAt));
    }

    for (final m in records) {
      if (!m.subjects.contains(userId)) {
        continue;
      }
      if (m.op == membershipRemove && inside) {
        if (within(start, m.createdAt, open: false)) {
          return;
        }
        inside = false;
      } else if (m.op != membershipRemove && !inside) {
        start = m.createdAt;
        inside = true;
      }
    }
    if (inside && within(start, 0, open: true)) {
      return;
    }
    throw _mismatch('người gửi không là thành viên lúc gửi');
  }

  /// Chat 1-1 đúng là giữa [self] và [peer] (`CheckDirect`).
  void checkDirect(E2eeId self, E2eeId peer) {
    if (kind != channelDirect ||
        self == peer ||
        members.length != 2 ||
        !members.contains(self) ||
        !members.contains(peer)) {
      throw _mismatch('chat 1-1 không phải giữa đúng hai người này');
    }
  }
}

/// Kiểm và dựng nhật ký thành viên của kênh theo thứ tự máy chủ trả
/// (`ApplyMemberships`, đặc tả E2EE v1, mục 5.9). [pin] là phần đã kiểm lần
/// trước, [anchors] là membership_head của các đợt máy đã tin; bản ghi trong
/// phần đã ghim / đã neo tra máy ký bằng [DeviceKeys.any], sau đó bằng
/// [DeviceKeys.current] (máy đã gỡ → `mismatch` lý do `recordByRemovedDevice`).
/// [now] là giờ máy đang kiểm (mili giây Unix).
Future<MembershipState> applyMemberships(
  E2eeId workspaceId,
  E2eeId channelId,
  List<SignedRecord> log,
  DeviceKeys keys, {
  MembershipPin? pin,
  required int now,
  List<List<int>> anchors = const [],
}) async {
  if (log.isEmpty) {
    throw _malformed('nhật ký rỗng');
  }
  // Băm từng bản ghi không cần kiểm chữ ký trước: tính hết để biết phần đã neo.
  final hashes = [for (final entry in log) membershipHash(entry.record)];
  var anchored = 0;
  if (pin != null) {
    if (pin.length < 1 ||
        pin.length > hashes.length ||
        !_bytesEqual(hashes[pin.length - 1], pin.head)) {
      throw _mismatch(
        'nhật ký thành viên bị cắt bớt hoặc khác nhật ký đã kiểm',
      );
    }
    anchored = pin.length;
  }
  for (final a in anchors) {
    final i = hashes.indexWhere((h) => _bytesEqual(h, a));
    if (i < 0) {
      throw _mismatch(
        'đợt đã tin trỏ tới bản ghi thành viên không có trong nhật ký',
      );
    }
    anchored = max(anchored, i + 1);
  }
  final records = <Membership>[];
  final kept = <Uint8List>[];
  final members = <E2eeId>{};
  var kind = 0;
  Uint8List? prev;
  for (var i = 0; i < log.length; i++) {
    final entry = log[i];
    final m = parseMembership(entry.record);
    final Device? actor;
    if (i < anchored) {
      actor = _lookupDevice(keys.any, m.actorUserId, m.actorDeviceId);
    } else {
      // `current` ném lỗi cũng coi như không có, rồi mới tra `any`: giữ được
      // phân loại `recordByRemovedDevice`.
      actor = _lookupDevice(keys.current, m.actorUserId, m.actorDeviceId);
      if (actor == null &&
          _lookupDevice(keys.any, m.actorUserId, m.actorDeviceId) != null) {
        throw _mismatch(
          'bản ghi thành viên do máy đã gỡ ký',
          E2eeMismatchReason.recordByRemovedDevice,
        );
      }
    }
    if (actor == null) {
      throw _mismatch(
        'không tìm thấy máy ký bản ghi thành viên trong danh sách máy đã kiểm',
      );
    }
    if (actor.id != m.actorDeviceId) {
      throw _mismatch('tra nhầm máy ký');
    }
    await _verifyLabeled(
      actor.dskPub,
      _labelSigMembership,
      entry.record,
      entry.signature,
    );
    if (m.workspaceId != workspaceId || m.channelId != channelId) {
      throw _mismatch('bản ghi thành viên của kênh khác');
    }
    if (_u64Less(now, m.createdAt) &&
        _u64Less(membershipClockSkew, m.createdAt - now)) {
      throw _mismatch('bản ghi thành viên ghi giờ ở tương lai');
    }
    if (i == 0) {
      if (m.op != membershipGenesis) {
        throw _mismatch('bản ghi đầu không phải bản ghi lập nhóm');
      }
      members.addAll(m.subjects);
      if (!members.contains(m.actorUserId)) {
        throw _mismatch('người lập nhóm không nằm trong nhóm');
      }
      if (m.channelKind == channelDirect && m.subjects.length != 2) {
        throw _mismatch('chat 1-1 phải đúng 2 người');
      }
      kind = m.channelKind;
    } else {
      if (!_bytesEqual(m.prevHash, prev!)) {
        throw _mismatch('nhật ký bị đứt hoặc đảo thứ tự');
      }
      // Giờ ghi không lùi: không thì người ký ghi lùi giờ bản ghi bớt người để
      // biến tin thật của người đó thành "Không xác minh được".
      if (_u64Less(m.createdAt, records[i - 1].createdAt)) {
        throw _mismatch('giờ của bản ghi thành viên lùi so với bản ghi trước');
      }
      if (kind == channelDirect) {
        throw _mismatch('chat 1-1 không thêm / bớt người');
      }
      if (!members.contains(m.actorUserId)) {
        throw _mismatch('người không còn trong nhóm ký bản ghi');
      }
      for (final s in m.subjects) {
        switch (m.op) {
          case membershipAdd:
            members.add(s);
          case membershipRemove:
            if (!members.remove(s)) {
              throw _mismatch('bớt người không có trong nhóm');
            }
          default:
            throw _mismatch('bản ghi lập nhóm ở giữa nhật ký');
        }
      }
    }
    if (members.length > maxGroupMembers) {
      throw _mismatch('nhóm mã hoá quá $maxGroupMembers người');
    }
    prev = hashes[i];
    records.add(m);
    kept.add(prev);
  }
  return MembershipState(
    workspaceId: workspaceId,
    channelId: channelId,
    kind: kind,
    members: members,
    records: records,
    hashes: kept,
  );
}
