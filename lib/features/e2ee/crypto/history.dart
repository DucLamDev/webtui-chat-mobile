part of 'e2ee_core.dart';

// Gói lịch sử (đặc tả E2EE v1, mục 5.8): khi thêm người, máy của người thêm gom
// mọi GK cũ của kênh (kèm bản ghi đợt) vào một gói mã hoá bằng khoá gói ngẫu
// nhiên, gửi khoá gói cho từng máy người mới bằng phong bì loại 2.

const _tagHiWorkspace = 0x03;
const _tagHiChannel = 0x04;
const _tagHiBundle = 0x05;
const _tagHiSenderUser = 0x06;
const _tagHiSenderDevice = 0x07;
const _tagHiRecipient = 0x08;
const _tagHiCreatedAt = 0x09;

const _tagHiItemEpochRecord = 0x01;
const _tagHiItemEpochSig = 0x02;
const _tagHiItemGk = 0x03;

const _maxHistoryItems = 100000;
const _maxHistoryItem = 1024;

/// Khoá nhỏ nhất: u32 độ dài + ba phần đầu trường + chữ ký 64 + khoá 32. Dùng
/// để kiểm số khoá khai báo trước khi cấp phát.
const _minHistoryItem = 4 + 3 * 5 + e2eeSignatureSize + e2eeKeySize;

/// Phần đầu (AAD) của gói lịch sử.
final class HistoryHeader {
  HistoryHeader({
    required this.workspaceId,
    required this.channelId,
    required this.bundleId,
    required this.senderUserId,
    required this.senderDeviceId,
    required this.recipientUserId,
    required this.createdAt,
  });

  final E2eeId workspaceId;
  final E2eeId channelId;
  final E2eeId bundleId;
  final E2eeId senderUserId;
  final E2eeId senderDeviceId;
  final E2eeId recipientUserId;
  final int createdAt;

  Uint8List _encode() {
    for (final id in [
      workspaceId,
      channelId,
      bundleId,
      senderUserId,
      senderDeviceId,
      recipientUserId,
    ]) {
      if (id.isZero) {
        throw _malformed('gói lịch sử thiếu mã');
      }
    }
    return encodeTlv([
      ..._versionFields(),
      _idField(_tagHiWorkspace, workspaceId),
      _idField(_tagHiChannel, channelId),
      _idField(_tagHiBundle, bundleId),
      _idField(_tagHiSenderUser, senderUserId),
      _idField(_tagHiSenderDevice, senderDeviceId),
      _idField(_tagHiRecipient, recipientUserId),
      _u64Field(_tagHiCreatedAt, createdAt),
    ]);
  }
}

/// Một khoá nhóm cũ.
final class HistoryItem {
  HistoryItem({
    required List<int> epochRecord,
    required List<int> epochSignature,
    required List<int> gk,
  }) : epochRecord = Uint8List.fromList(epochRecord),
       epochSignature = Uint8List.fromList(epochSignature),
       gk = Uint8List.fromList(gk) {
    _checkLength('khoá nhóm', this.gk, e2eeKeySize);
  }

  final Uint8List epochRecord;
  final Uint8List epochSignature;

  /// Khoá nhóm, đúng 32 byte (sai là `malformed` ngay khi tạo).
  final Uint8List gk;
}

/// Gói lưu trên máy chủ.
final class HistoryBundle {
  HistoryBundle({
    required List<int> header,
    required List<int> nonce,
    required List<int> ciphertext,
  }) : header = Uint8List.fromList(header),
       nonce = Uint8List.fromList(nonce),
       ciphertext = Uint8List.fromList(ciphertext);

  final Uint8List header;
  final Uint8List nonce;
  final Uint8List ciphertext;
}

/// Đọc phần đầu gói lịch sử.
HistoryHeader parseHistoryHeader(List<int> b) {
  final r = _decodeTlv(b, 256, [
    ..._versionSpecs,
    const _FieldSpec(_tagHiWorkspace, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagHiChannel, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagHiBundle, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagHiSenderUser, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagHiSenderDevice, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagHiRecipient, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagHiCreatedAt, required: true, size: 8),
  ]);
  _checkVersion(r);
  final h = HistoryHeader(
    workspaceId: r.id(_tagHiWorkspace),
    channelId: r.id(_tagHiChannel),
    bundleId: r.id(_tagHiBundle),
    senderUserId: r.id(_tagHiSenderUser),
    senderDeviceId: r.id(_tagHiSenderDevice),
    recipientUserId: r.id(_tagHiRecipient),
    createdAt: r.u64(_tagHiCreatedAt),
  );
  h._encode();
  return h;
}

/// Đọc bản ghi đợt → đúng kênh của gói → (khi mở) chữ ký đúng của máy tạo →
/// khoá khớp commit. [lookup] null chỉ khi tạo gói (khoá đã kiểm lúc nhận).
Future<void> _checkHistoryItem(
  HistoryHeader h,
  HistoryItem it,
  DeviceKeyLookup? lookup,
) async {
  final e = parseEpoch(it.epochRecord);
  if (e.workspaceId != h.workspaceId || e.channelId != h.channelId) {
    throw _mismatch('khoá của kênh khác lọt vào gói lịch sử');
  }
  if (it.epochSignature.length != e2eeSignatureSize) {
    throw _malformed('chữ ký đợt sai độ dài');
  }
  if (lookup != null) {
    await _verifyEpochFor(e, it.epochRecord, it.epochSignature, lookup);
  }
  e.checkKey(it.gk);
}

/// Tạo gói lịch sử, trả kèm khoá gói (gửi bằng phong bì loại 2, ref = bundle_id).
/// Khoá gói và nonce sinh ngẫu nhiên.
Future<({HistoryBundle bundle, Uint8List key})> sealHistory(
  HistoryHeader h,
  List<HistoryItem> items,
) => _sealHistory(
  h,
  items,
  secureRandomBytes(e2eeKeySize),
  secureRandomBytes(e2eeNonceSize),
);

/// Như [sealHistory] với khoá gói [hk] và [nonce] cho trước. CHỈ cho dữ liệu
/// thử: dùng lại cặp khoá / nonce là lộ nội dung.
@visibleForTesting
Future<({HistoryBundle bundle, Uint8List key})> sealHistoryWithKey(
  HistoryHeader h,
  List<HistoryItem> items,
  List<int> hk,
  List<int> nonce,
) => _sealHistory(h, items, hk, nonce);

Future<({HistoryBundle bundle, Uint8List key})> _sealHistory(
  HistoryHeader h,
  List<HistoryItem> items,
  List<int> hk,
  List<int> nonce,
) async {
  _checkLength('khoá gói lịch sử', hk, e2eeKeySize);
  _checkLength('nonce', nonce, e2eeNonceSize);
  if (items.isEmpty || items.length > _maxHistoryItems) {
    throw _malformed('gói lịch sử cần 1..$_maxHistoryItems khoá');
  }
  final header = h._encode();
  final plain = BytesBuilder(copy: false)..add(_u32be(items.length));
  for (final it in items) {
    await _checkHistoryItem(h, it, null);
    final item = encodeTlv([
      _bytesField(_tagHiItemEpochRecord, it.epochRecord),
      _bytesField(_tagHiItemEpochSig, it.epochSignature),
      _bytesField(_tagHiItemGk, it.gk),
    ]);
    plain
      ..add(_u32be(item.length))
      ..add(item);
  }
  return (
    bundle: HistoryBundle(
      header: header,
      nonce: nonce,
      ciphertext: await _aesGcmSeal(hk, nonce, plain.toBytes(), header),
    ),
    key: Uint8List.fromList(hk),
  );
}

/// Mở gói gửi cho [recipientUserId]; mỗi khoá phải thuộc đúng kênh, bản ghi
/// đợt có chữ ký đúng của máy tạo (tra [creatorKey]) và khớp commit. Bên gọi
/// còn phải so phần đầu với phong bì loại 2 đã mở. Khoá gói [hk] không đủ 32
/// byte là `decrypt` (như sai khoá; AES-128 không bao giờ được dùng).
Future<({HistoryHeader header, List<HistoryItem> items})> openHistory(
  List<int> hk,
  E2eeId recipientUserId,
  HistoryBundle b,
  DeviceKeyLookup creatorKey,
) async {
  final h = parseHistoryHeader(b.header);
  if (h.recipientUserId != recipientUserId) {
    throw _mismatch('gói lịch sử của người khác');
  }
  if (hk.length != e2eeKeySize) {
    throw _decryptError();
  }
  final plain = await _aesGcmOpen(hk, b.nonce, b.ciphertext, b.header);
  if (plain.length < 4) {
    throw _malformed('gói lịch sử quá ngắn');
  }
  final count = _readU32(plain, 0);
  if (count == 0 ||
      count > _maxHistoryItems ||
      count * _minHistoryItem > plain.length - 4) {
    throw _malformed('số khoá trong gói sai');
  }
  final items = <HistoryItem>[];
  var pos = 4;
  for (var i = 0; i < count; i++) {
    if (plain.length - pos < 4) {
      throw _malformed('gói lịch sử bị cắt');
    }
    final n = _readU32(plain, pos);
    pos += 4;
    if (n > _maxHistoryItem || n > plain.length - pos) {
      throw _malformed('khoá trong gói lịch sử sai độ dài');
    }
    final r = _decodeTlv(plain.sublist(pos, pos + n), _maxHistoryItem, const [
      _FieldSpec(_tagHiItemEpochRecord, required: true, max: _maxEpochRecord),
      _FieldSpec(_tagHiItemEpochSig, required: true, size: e2eeSignatureSize),
      _FieldSpec(_tagHiItemGk, required: true, size: e2eeKeySize),
    ]);
    pos += n;
    final it = HistoryItem(
      epochRecord: r.raw(_tagHiItemEpochRecord),
      epochSignature: r.raw(_tagHiItemEpochSig),
      gk: r.raw(_tagHiItemGk),
    );
    await _checkHistoryItem(h, it, creatorKey);
    items.add(it);
  }
  if (pos != plain.length) {
    throw _malformed('thừa dữ liệu sau gói lịch sử');
  }
  return (header: h, items: items);
}
