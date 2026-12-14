part of 'e2ee_core.dart';

// Sao lưu khoá nhóm (đặc tả E2EE v1, mục 5.7): mỗi GK mã hoá bằng khoá rút từ
// khoá sao lưu BK của chính người dùng, máy chủ giữ hộ. Máy mới có BK tải về để
// đọc lại lịch sử.

const _tagBkUser = 0x03;
const _tagBkBkId = 0x04;
const _tagBkWorkspace = 0x05;
const _tagBkChannel = 0x06;
const _tagBkEpoch = 0x07;

const _tagBkcGk = 0x01;
const _tagBkcEpochRecord = 0x02;
const _tagBkcEpochSig = 0x03;

/// Phần đầu (AAD) của một mục sao lưu.
final class BackupHeader {
  BackupHeader({
    required this.userId,
    required this.bkId,
    required this.workspaceId,
    required this.channelId,
    required this.epochId,
  });

  final E2eeId userId;
  final E2eeId bkId;
  final E2eeId workspaceId;
  final E2eeId channelId;
  final E2eeId epochId;

  Uint8List _encode() => encodeTlv([
    ..._versionFields(),
    _idField(_tagBkUser, userId),
    _idField(_tagBkBkId, bkId),
    _idField(_tagBkWorkspace, workspaceId),
    _idField(_tagBkChannel, channelId),
    _idField(_tagBkEpoch, epochId),
  ]);
}

/// Nội dung đã khoá: khoá nhóm kèm bản ghi đợt và chữ ký của nó.
final class BackupContent {
  BackupContent({
    required List<int> gk,
    required List<int> epochRecord,
    required List<int> epochSignature,
  }) : gk = Uint8List.fromList(gk),
       epochRecord = Uint8List.fromList(epochRecord),
       epochSignature = Uint8List.fromList(epochSignature) {
    _checkLength('khoá nhóm', this.gk, e2eeKeySize);
  }

  /// Khoá nhóm, đúng 32 byte (sai là `malformed` ngay khi tạo).
  final Uint8List gk;
  final Uint8List epochRecord;
  final Uint8List epochSignature;
}

/// Mục lưu trên máy chủ.
final class BackupEntry {
  BackupEntry({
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

/// Khoá AES rút từ khoá sao lưu (32 byte): BK không dùng thẳng cho AES.
Uint8List backupKey(List<int> bk) {
  _checkLength('khoá sao lưu', bk, e2eeKeySize);
  return _hkdfSha256(bk, const [], _labeled(_labelBackupKey), e2eeKeySize);
}

/// Đọc phần đầu mục sao lưu.
BackupHeader parseBackupHeader(List<int> b) {
  final r = _decodeTlv(b, 256, [
    ..._versionSpecs,
    const _FieldSpec(_tagBkUser, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagBkBkId, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagBkWorkspace, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagBkChannel, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagBkEpoch, required: true, size: e2eeIdSize),
  ]);
  _checkVersion(r);
  return BackupHeader(
    userId: r.id(_tagBkUser),
    bkId: r.id(_tagBkBkId),
    workspaceId: r.id(_tagBkWorkspace),
    channelId: r.id(_tagBkChannel),
    epochId: r.id(_tagBkEpoch),
  );
}

void _checkEpochMatchesBackup(Epoch e, BackupHeader h) {
  if (e.workspaceId != h.workspaceId ||
      e.channelId != h.channelId ||
      e.epochId != h.epochId) {
    throw _mismatch('bản ghi đợt không khớp phần đầu sao lưu');
  }
}

/// Khoá một khoá nhóm bằng khoá sao lưu [bk] (32 byte); nonce sinh ngẫu nhiên.
Future<BackupEntry> sealBackup(List<int> bk, BackupHeader h, BackupContent c) =>
    _sealBackup(bk, h, c, secureRandomBytes(e2eeNonceSize));

/// Như [sealBackup] với [nonce] cho trước. CHỈ cho dữ liệu thử: dùng lại nonce
/// với cùng khoá sao lưu là lộ nội dung.
@visibleForTesting
Future<BackupEntry> sealBackupWithNonce(
  List<int> bk,
  BackupHeader h,
  BackupContent c,
  List<int> nonce,
) => _sealBackup(bk, h, c, nonce);

Future<BackupEntry> _sealBackup(
  List<int> bk,
  BackupHeader h,
  BackupContent c,
  List<int> nonce,
) async {
  _checkLength('khoá sao lưu', bk, e2eeKeySize);
  _checkLength('nonce', nonce, e2eeNonceSize);
  _checkLength('khoá nhóm', c.gk, e2eeKeySize);
  final e = parseEpoch(c.epochRecord);
  _checkEpochMatchesBackup(e, h);
  e.checkKey(c.gk);
  if (c.epochSignature.length != e2eeSignatureSize) {
    throw _malformed('chữ ký đợt sai độ dài');
  }
  final header = h._encode();
  final content = encodeTlv([
    _bytesField(_tagBkcGk, c.gk),
    _bytesField(_tagBkcEpochRecord, c.epochRecord),
    _bytesField(_tagBkcEpochSig, c.epochSignature),
  ]);
  return BackupEntry(
    header: header,
    nonce: nonce,
    ciphertext: await _aesGcmSeal(backupKey(bk), nonce, content, header),
  );
}

/// Mở mục sao lưu của [userId] bằng khoá sao lưu hiện hành ([bkId] = bk_id
/// của danh sách máy mới nhất đã kiểm của chính mình). Thứ tự (`OpenBackup`):
/// phần đầu → đúng người → đúng bk_id → AES-GCM → nội dung → bản ghi đợt khớp
/// phần đầu → chữ ký đợt (tra [creatorKey] = [DeviceKeys.any]) → GK khớp commit.
Future<({BackupHeader header, BackupContent content})> openBackup(
  List<int> bk,
  E2eeId bkId,
  E2eeId userId,
  BackupEntry entry,
  DeviceKeyLookup creatorKey,
) async {
  final h = parseBackupHeader(entry.header);
  if (h.userId != userId) {
    throw _mismatch('mục sao lưu của người khác');
  }
  if (h.bkId != bkId) {
    throw _mismatch('mục sao lưu bằng khoá sao lưu cũ');
  }
  final plain = await _aesGcmOpen(
    backupKey(bk),
    entry.nonce,
    entry.ciphertext,
    entry.header,
  );
  final r = _decodeTlv(plain, 1024, const [
    _FieldSpec(_tagBkcGk, required: true, size: e2eeKeySize),
    _FieldSpec(_tagBkcEpochRecord, required: true, max: _maxEpochRecord),
    _FieldSpec(_tagBkcEpochSig, required: true, size: e2eeSignatureSize),
  ]);
  final c = BackupContent(
    gk: r.raw(_tagBkcGk),
    epochRecord: r.raw(_tagBkcEpochRecord),
    epochSignature: r.raw(_tagBkcEpochSig),
  );
  final e = parseEpoch(c.epochRecord);
  _checkEpochMatchesBackup(e, h);
  await _verifyEpochFor(e, c.epochRecord, c.epochSignature, creatorKey);
  e.checkKey(c.gk);
  return (header: h, content: c);
}
