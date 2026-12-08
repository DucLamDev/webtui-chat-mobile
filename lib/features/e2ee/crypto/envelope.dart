part of 'e2ee_core.dart';

// Phong bì (đặc tả E2EE v1, mục 5.3): gửi một khoá 32 byte tới đúng một máy
// bằng HPKE base tới khoá nhận (DEK), kèm chữ ký của máy gửi. Chữ ký bắt buộc:
// HPKE base ai cũng tạo được, thiếu chữ ký thì máy chủ nhét được khoá nó chọn.

/// Loại phong bì.
const int envelopeEpochKey = 1;
const int envelopeHistoryKey = 2;

/// Khoá sao lưu mới: chỉ giữa các máy của cùng một người, không gắn kênh.
const int envelopeBackupKey = 3;

const _tagEnvKind = 0x03;
const _tagEnvWorkspace = 0x04;
const _tagEnvChannel = 0x05;
const _tagEnvRef = 0x06;
const _tagEnvSenderUser = 0x07;
const _tagEnvSenderDevice = 0x08;
const _tagEnvRecipientUser = 0x09;
const _tagEnvRecipientDevice = 0x0A;
const _tagEnvCreatedAt = 0x0B;

const _tagEnvPayloadKey = 0x01;

const _tagEnvSigHeader = 0x01;
const _tagEnvSigEnc = 0x02;
const _tagEnvSigCt = 0x03;

const _maxEnvelopeHeader = 512;

/// Phần đầu (AAD) của phong bì.
final class EnvelopeHeader {
  EnvelopeHeader({
    required this.kind,
    required this.workspaceId,
    required this.channelId,
    required this.refId,
    required this.senderUserId,
    required this.senderDeviceId,
    required this.recipientUserId,
    required this.recipientDeviceId,
    required this.createdAt,
  });

  final int kind;
  final E2eeId workspaceId;
  final E2eeId channelId;
  final E2eeId refId;
  final E2eeId senderUserId;
  final E2eeId senderDeviceId;
  final E2eeId recipientUserId;
  final E2eeId recipientDeviceId;
  final int createdAt;

  Uint8List _encode() {
    switch (kind) {
      case envelopeEpochKey:
      case envelopeHistoryKey:
        if (workspaceId.isZero || channelId.isZero) {
          throw _malformed('phong bì thiếu workspace / kênh');
        }
      case envelopeBackupKey:
        if (!workspaceId.isZero ||
            !channelId.isZero ||
            senderUserId != recipientUserId) {
          throw _malformed(
            'khoá sao lưu chỉ gửi giữa các máy của cùng một người, '
            'không gắn kênh',
          );
        }
      default:
        throw _malformed('loại phong bì lạ');
    }
    for (final id in [
      refId,
      senderUserId,
      senderDeviceId,
      recipientUserId,
      recipientDeviceId,
    ]) {
      if (id.isZero) {
        throw _malformed('phong bì thiếu mã');
      }
    }
    return encodeTlv([
      ..._versionFields(),
      _u8Field(_tagEnvKind, kind),
      _idField(_tagEnvWorkspace, workspaceId),
      _idField(_tagEnvChannel, channelId),
      _idField(_tagEnvRef, refId),
      _idField(_tagEnvSenderUser, senderUserId),
      _idField(_tagEnvSenderDevice, senderDeviceId),
      _idField(_tagEnvRecipientUser, recipientUserId),
      _idField(_tagEnvRecipientDevice, recipientDeviceId),
      _u64Field(_tagEnvCreatedAt, createdAt),
    ]);
  }
}

/// Phong bì gửi qua máy chủ.
final class Envelope {
  Envelope({
    required List<int> header,
    required List<int> enc,
    required List<int> ciphertext,
    required List<int> signature,
  }) : header = Uint8List.fromList(header),
       enc = Uint8List.fromList(enc),
       ciphertext = Uint8List.fromList(ciphertext),
       signature = Uint8List.fromList(signature);

  final Uint8List header;

  /// Khoá tạm HPKE (32 byte).
  final Uint8List enc;
  final Uint8List ciphertext;
  final Uint8List signature;
}

/// Đọc phần đầu phong bì (chưa kiểm chữ ký): để biết cần khoá ký máy gửi nào.
EnvelopeHeader parseEnvelopeHeader(List<int> b) {
  final r = _decodeTlv(b, _maxEnvelopeHeader, [
    ..._versionSpecs,
    const _FieldSpec(_tagEnvKind, required: true, size: 1),
    const _FieldSpec(_tagEnvWorkspace, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEnvChannel, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEnvRef, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEnvSenderUser, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEnvSenderDevice, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEnvRecipientUser, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEnvRecipientDevice, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagEnvCreatedAt, required: true, size: 8),
  ]);
  _checkVersion(r);
  final h = EnvelopeHeader(
    kind: r.u8(_tagEnvKind),
    workspaceId: r.id(_tagEnvWorkspace),
    channelId: r.id(_tagEnvChannel),
    refId: r.id(_tagEnvRef),
    senderUserId: r.id(_tagEnvSenderUser),
    senderDeviceId: r.id(_tagEnvSenderDevice),
    recipientUserId: r.id(_tagEnvRecipientUser),
    recipientDeviceId: r.id(_tagEnvRecipientDevice),
    createdAt: r.u64(_tagEnvCreatedAt),
  );
  h._encode();
  return h;
}

Uint8List _envelopeInfo(E2eeId recipientDeviceId) =>
    _labeled(_labelEnvelopeInfo, [recipientDeviceId.bytes]);

Uint8List _envelopeSigData(List<int> header, List<int> enc, List<int> ct) =>
    encodeTlv([
      TlvField(_tagEnvSigHeader, header),
      TlvField(_tagEnvSigEnc, enc),
      TlvField(_tagEnvSigCt, ct),
    ]);

/// Gửi [key] tới máy [recipient] (lấy từ danh sách máy đã kiểm của người nhận).
/// Khoá tạm X25519 sinh ngẫu nhiên.
Future<Envelope> sealEnvelope(
  DeviceSecrets sender,
  Device recipient,
  EnvelopeHeader h,
  List<int> key,
) => _sealEnvelope(sender, recipient, h, key, secureRandomBytes(32));

/// Như [sealEnvelope] với khoá tạm X25519 [ephemeralPrivate] cho trước. CHỈ cho
/// dữ liệu thử: dùng lại khoá tạm là trùng khoá / nonce HPKE.
@visibleForTesting
Future<Envelope> sealEnvelopeWithEphemeral(
  DeviceSecrets sender,
  Device recipient,
  EnvelopeHeader h,
  List<int> key,
  List<int> ephemeralPrivate,
) => _sealEnvelope(sender, recipient, h, key, ephemeralPrivate);

Future<Envelope> _sealEnvelope(
  DeviceSecrets sender,
  Device recipient,
  EnvelopeHeader h,
  List<int> key,
  List<int> ephemeral,
) async {
  if (h.senderUserId != sender.userId ||
      h.senderDeviceId != sender.deviceId ||
      h.recipientDeviceId != recipient.id) {
    throw _mismatch('phần đầu phong bì không khớp máy gửi / máy nhận');
  }
  if (key.length != e2eeKeySize) {
    throw _malformed('khoá trong phong bì phải dài 32 byte');
  }
  final header = h._encode();
  if (recipient.dekPub.length != 32) {
    throw _malformed('khoá nhận sai');
  }
  final payload = encodeTlv([_bytesField(_tagEnvPayloadKey, key)]);
  final sealed = await HpkeSuite.v1.sealWithEphemeral(
    hpkeModeBase,
    ephemeral,
    recipient.dekPub,
    _envelopeInfo(recipient.id),
    header,
    payload,
  );
  final sig = await _signLabeled(
    sender.dskSeed,
    _labelSigEnvelope,
    _envelopeSigData(header, sealed.enc, sealed.ciphertext),
  );
  return Envelope(
    header: header,
    enc: sealed.enc,
    ciphertext: sealed.ciphertext,
    signature: sig,
  );
}

/// Kiểm chữ ký bằng khoá ký máy gửi rồi mở phong bì gửi cho chính máy [self].
/// [senderDevice] lấy bằng [DeviceKeys.current] (máy đã gỡ không gửi khoá được
/// nữa). Bên gọi vẫn phải kiểm loại / kênh / ref đang chờ và commit của đợt.
Future<({EnvelopeHeader header, Uint8List key})> openEnvelope(
  DeviceSecrets self,
  E2eeId senderUserId,
  Device senderDevice,
  Envelope env,
) async {
  await _verifyLabeled(
    senderDevice.dskPub,
    _labelSigEnvelope,
    _envelopeSigData(env.header, env.enc, env.ciphertext),
    env.signature,
  );
  final h = parseEnvelopeHeader(env.header);
  if (h.senderUserId != senderUserId || h.senderDeviceId != senderDevice.id) {
    throw _mismatch('phong bì ghi máy gửi khác');
  }
  if (h.recipientUserId != self.userId ||
      h.recipientDeviceId != self.deviceId) {
    throw _mismatch('phong bì gửi cho máy khác');
  }
  final plain = await HpkeSuite.v1.open(
    hpkeModeBase,
    self.dekPrivate,
    env.enc,
    _envelopeInfo(self.deviceId),
    env.header,
    env.ciphertext,
  );
  final r = _decodeTlv(plain, 64, const [
    _FieldSpec(_tagEnvPayloadKey, required: true, size: e2eeKeySize),
  ]);
  return (header: h, key: r.bytes(_tagEnvPayloadKey));
}
