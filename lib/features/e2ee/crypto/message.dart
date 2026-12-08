part of 'e2ee_core.dart';

// Tin mã hoá (đặc tả E2EE v1, mục 5.4). Mỗi sự kiện (tin mới, bản sửa, cảm
// xúc, phiếu bầu) có phần đầu nhị phân vừa là AAD vừa được ký. Khoá của từng
// tin rút từ khoá nhóm bằng HKDF với salt ngẫu nhiên, cho hai khoá: nội dung và
// bản xem trước.

/// Loại sự kiện.
const int kindMessage = 1;
const int kindEdit = 2;
const int kindReaction = 3;
const int kindVote = 4;

const _tagMsgWorkspace = 0x03;
const _tagMsgChannel = 0x04;
const _tagMsgEpoch = 0x05;
const _tagMsgMessage = 0x06;
const _tagMsgSenderUser = 0x07;
const _tagMsgSenderDevice = 0x08;
const _tagMsgKind = 0x09;
const _tagMsgRef = 0x0A;
const _tagMsgThreadRoot = 0x0B;
const _tagMsgEditSeq = 0x0C;
const _tagMsgSentAt = 0x0D;
const _tagMsgExpiresAt = 0x0E;
const _tagMsgSalt = 0x0F;
const _tagMsgBodyNonce = 0x10;
const _tagMsgPreviewNonce = 0x11;
const _tagMsgKeyCommit = 0x12;

const _tagMsgSigHeader = 0x01;
const _tagMsgSigBodyHash = 0x02;
const _tagMsgSigPreviewHash = 0x03;

const _maxMessageHeader = 512;
const _bodyPadBlock = 64;

/// Nội dung sau khi đệm tối đa 64 KiB.
const int maxPaddedBody = 65536;

/// Bản xem trước luôn đệm đủ 256 byte để không lộ độ dài.
const int paddedPreviewSize = 256;

/// Số bản sửa tối đa giữ chờ cho một tin, cũng là khoảng nhảy tối đa.
const int maxPendingEdits = 16;

/// Trỏ tới một tin bằng (người gửi, message_id do máy gửi sinh): máy chủ không
/// đổi được tin được trả lời / sửa, hai người sinh trùng mã cũng không trỏ nhầm.
final class MessageRef {
  const MessageRef({required this.senderUserId, required this.messageId});

  final E2eeId senderUserId;
  final E2eeId messageId;

  bool get _valid => !senderUserId.isZero && !messageId.isZero;

  Uint8List get _bytes => _concat([senderUserId.bytes, messageId.bytes]);

  static MessageRef _from(List<int> b) => MessageRef(
    senderUserId: E2eeId(b.sublist(0, 16)),
    messageId: E2eeId(b.sublist(16, 32)),
  );

  @override
  bool operator ==(Object other) =>
      other is MessageRef &&
      other.senderUserId == senderUserId &&
      other.messageId == messageId;

  @override
  int get hashCode => Object.hash(senderUserId, messageId);
}

/// Phần đầu của một sự kiện tin.
final class MessageHeader {
  MessageHeader({
    required this.workspaceId,
    required this.channelId,
    required this.epochId,
    required this.messageId,
    required this.senderUserId,
    required this.senderDeviceId,
    required this.kind,
    this.ref,
    this.threadRoot,
    this.editSeq = 0,
    required this.sentAt,
    this.expiresAt = 0,
    List<int>? salt,
    List<int>? bodyNonce,
    List<int>? previewNonce,
    List<int>? keyCommit,
  }) : salt = Uint8List.fromList(salt ?? Uint8List(32)),
       bodyNonce = Uint8List.fromList(bodyNonce ?? Uint8List(12)),
       previewNonce = previewNonce == null
           ? null
           : Uint8List.fromList(previewNonce),
       keyCommit = Uint8List.fromList(keyCommit ?? Uint8List(32));

  final E2eeId workspaceId;
  final E2eeId channelId;
  final E2eeId epochId;

  /// Mã do máy gửi sinh, duy nhất (khoá chống gửi trùng).
  final E2eeId messageId;
  final E2eeId senderUserId;
  final E2eeId senderDeviceId;
  final int kind;

  /// Bắt buộc với bản sửa / cảm xúc / phiếu bầu, không có với tin mới.
  final MessageRef? ref;
  final MessageRef? threadRoot;

  /// Số lần sửa (u32), chỉ ở bản sửa, từ 1.
  final int editSeq;
  final int sentAt;

  /// 0 = không tự huỷ.
  final int expiresAt;
  final Uint8List salt;
  final Uint8List bodyNonce;

  /// Có khi và chỉ khi có bản xem trước.
  final Uint8List? previewNonce;

  /// Cam kết hai khoá của tin (AES-GCM không cam kết khoá).
  final Uint8List keyCommit;

  MessageHeader _copyWith({
    List<int>? salt,
    List<int>? bodyNonce,
    List<int>? previewNonce,
    bool clearPreviewNonce = false,
    List<int>? keyCommit,
  }) => MessageHeader(
    workspaceId: workspaceId,
    channelId: channelId,
    epochId: epochId,
    messageId: messageId,
    senderUserId: senderUserId,
    senderDeviceId: senderDeviceId,
    kind: kind,
    ref: ref,
    threadRoot: threadRoot,
    editSeq: editSeq,
    sentAt: sentAt,
    expiresAt: expiresAt,
    salt: salt ?? this.salt,
    bodyNonce: bodyNonce ?? this.bodyNonce,
    previewNonce: clearPreviewNonce
        ? previewNonce
        : (previewNonce ?? this.previewNonce),
    keyCommit: keyCommit ?? this.keyCommit,
  );

  void _validate() {
    for (final id in [
      workspaceId,
      channelId,
      epochId,
      messageId,
      senderUserId,
      senderDeviceId,
    ]) {
      if (id.isZero) {
        throw _malformed('phần đầu tin thiếu mã');
      }
    }
    switch (kind) {
      case kindMessage:
        if (ref != null) {
          throw _malformed('tin mới không có tin gốc');
        }
      case kindEdit:
      case kindReaction:
      case kindVote:
        final r = ref;
        if (r == null ||
            !r._valid ||
            r == MessageRef(senderUserId: senderUserId, messageId: messageId)) {
          throw _malformed('sự kiện thiếu tin gốc');
        }
        if (kind == kindEdit && r.senderUserId != senderUserId) {
          throw _malformed('chỉ người gửi tin gốc được sửa tin');
        }
      default:
        throw _malformed('loại tin lạ $kind');
    }
    if ((kind == kindEdit) != (editSeq > 0)) {
      throw _malformed('số lần sửa chỉ có ở bản sửa và phải từ 1');
    }
    if (threadRoot != null && !threadRoot!._valid) {
      throw _malformed('tin gốc của luồng rỗng');
    }
    if (expiresAt != 0 && !_u64Less(sentAt, expiresAt)) {
      throw _malformed('giờ tự huỷ phải sau giờ gửi');
    }
    if (salt.length != 32 ||
        bodyNonce.length != e2eeNonceSize ||
        (previewNonce != null && previewNonce!.length != e2eeNonceSize) ||
        keyCommit.length != e2eeHashSize) {
      throw _malformed('salt / nonce / cam kết sai độ dài');
    }
  }

  /// Byte chuẩn của phần đầu.
  Uint8List encode() {
    _validate();
    return encodeTlv([
      ..._versionFields(),
      _idField(_tagMsgWorkspace, workspaceId),
      _idField(_tagMsgChannel, channelId),
      _idField(_tagMsgEpoch, epochId),
      _idField(_tagMsgMessage, messageId),
      _idField(_tagMsgSenderUser, senderUserId),
      _idField(_tagMsgSenderDevice, senderDeviceId),
      _u8Field(_tagMsgKind, kind),
      if (ref != null) _bytesField(_tagMsgRef, ref!._bytes),
      if (threadRoot != null)
        _bytesField(_tagMsgThreadRoot, threadRoot!._bytes),
      if (kind == kindEdit) _u32Field(_tagMsgEditSeq, editSeq),
      _u64Field(_tagMsgSentAt, sentAt),
      if (expiresAt != 0) _u64Field(_tagMsgExpiresAt, expiresAt),
      _bytesField(_tagMsgSalt, salt),
      _bytesField(_tagMsgBodyNonce, bodyNonce),
      if (previewNonce != null) _bytesField(_tagMsgPreviewNonce, previewNonce!),
      _bytesField(_tagMsgKeyCommit, keyCommit),
    ]);
  }
}

/// Dạng gửi qua máy chủ.
final class EncryptedMessage {
  EncryptedMessage({
    required List<int> header,
    required List<int> signature,
    required List<int> body,
    List<int>? preview,
  }) : header = Uint8List.fromList(header),
       signature = Uint8List.fromList(signature),
       body = Uint8List.fromList(body),
       preview = preview == null ? null : Uint8List.fromList(preview);

  final Uint8List header;
  final Uint8List signature;
  final Uint8List body;

  /// null nếu không có bản xem trước.
  final Uint8List? preview;
}

/// Đọc phần đầu (chưa kiểm chữ ký).
MessageHeader parseMessageHeader(List<int> b) {
  final r = _decodeTlv(b, _maxMessageHeader, [
    ..._versionSpecs,
    const _FieldSpec(_tagMsgWorkspace, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagMsgChannel, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagMsgEpoch, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagMsgMessage, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagMsgSenderUser, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagMsgSenderDevice, required: true, size: e2eeIdSize),
    const _FieldSpec(_tagMsgKind, required: true, size: 1),
    const _FieldSpec(_tagMsgRef, size: 32),
    const _FieldSpec(_tagMsgThreadRoot, size: 32),
    const _FieldSpec(_tagMsgEditSeq, size: 4),
    const _FieldSpec(_tagMsgSentAt, required: true, size: 8),
    const _FieldSpec(_tagMsgExpiresAt, size: 8),
    const _FieldSpec(_tagMsgSalt, required: true, size: 32),
    const _FieldSpec(_tagMsgBodyNonce, required: true, size: e2eeNonceSize),
    const _FieldSpec(_tagMsgPreviewNonce, size: e2eeNonceSize),
    const _FieldSpec(_tagMsgKeyCommit, required: true, size: e2eeHashSize),
  ]);
  _checkVersion(r);
  final kind = r.u8(_tagMsgKind);
  var editSeq = 0;
  if (r.has(_tagMsgEditSeq)) {
    editSeq = r.u32(_tagMsgEditSeq);
    if (kind != kindEdit) {
      throw _malformed('số lần sửa ở tin không phải bản sửa');
    }
  }
  var expiresAt = 0;
  if (r.has(_tagMsgExpiresAt)) {
    expiresAt = r.u64(_tagMsgExpiresAt);
    if (expiresAt == 0) {
      throw _malformed('giờ tự huỷ bằng 0');
    }
  }
  final h = MessageHeader(
    workspaceId: r.id(_tagMsgWorkspace),
    channelId: r.id(_tagMsgChannel),
    epochId: r.id(_tagMsgEpoch),
    messageId: r.id(_tagMsgMessage),
    senderUserId: r.id(_tagMsgSenderUser),
    senderDeviceId: r.id(_tagMsgSenderDevice),
    kind: kind,
    ref: r.has(_tagMsgRef) ? MessageRef._from(r.raw(_tagMsgRef)) : null,
    threadRoot: r.has(_tagMsgThreadRoot)
        ? MessageRef._from(r.raw(_tagMsgThreadRoot))
        : null,
    editSeq: editSeq,
    sentAt: r.u64(_tagMsgSentAt),
    expiresAt: expiresAt,
    salt: r.raw(_tagMsgSalt),
    bodyNonce: r.raw(_tagMsgBodyNonce),
    previewNonce: r.has(_tagMsgPreviewNonce)
        ? r.raw(_tagMsgPreviewNonce)
        : null,
    keyCommit: r.raw(_tagMsgKeyCommit),
  );
  h._validate();
  return h;
}

/// Hai khoá của tin: k_body ‖ k_preview = HKDF(GK, salt, labeled(message-keys,
/// workspace ‖ kênh ‖ epoch_id ‖ message_id), 64).
({Uint8List body, Uint8List preview}) messageKeys(
  List<int> gk,
  MessageHeader h,
) {
  _checkLength('khoá nhóm', gk, e2eeKeySize);
  final okm = _hkdfSha256(
    gk,
    h.salt,
    _labeled(_labelMessageKeys, [
      h.workspaceId.bytes,
      h.channelId.bytes,
      h.epochId.bytes,
      h.messageId.bytes,
    ]),
    64,
  );
  return (body: okm.sublist(0, 32), preview: okm.sublist(32));
}

/// SHA-256(labeled(message-key-commit, k_body ‖ k_preview)). Mỗi khoá đúng 32
/// byte (sai là `malformed`): ghép 16 + 48 byte cũng ra cùng chuỗi byte.
Uint8List messageKeyCommit(List<int> kBody, List<int> kPreview) {
  _checkLength('khoá nội dung', kBody, e2eeKeySize);
  _checkLength('khoá bản xem trước', kPreview, e2eeKeySize);
  return _sha256Of([
    _labeled(_labelMessageKeyCommit, [kBody, kPreview]),
  ]);
}

void _checkKeyCommit(MessageHeader h, List<int> kBody, List<int> kPreview) {
  // Khoá nhận từ ngoài (báo cáo vi phạm) sai độ dài là không khớp cam kết,
  // như Go (mảng [32]byte) và bản web.
  if (kBody.length != e2eeKeySize || kPreview.length != e2eeKeySize) {
    throw _mismatch('khoá tin sai độ dài');
  }
  if (!_constantTimeEquals(messageKeyCommit(kBody, kPreview), h.keyCommit)) {
    throw _mismatch('khoá tin không khớp cam kết trong phần đầu');
  }
}

/// Thêm 0x80 rồi các byte 0 tới bội số 64 byte.
Uint8List _padBody(List<int> p) {
  final n = (p.length + 1 + _bodyPadBlock - 1) ~/ _bodyPadBlock * _bodyPadBlock;
  if (n > maxPaddedBody) {
    throw _malformed('nội dung tin quá dài');
  }
  return Uint8List(n)
    ..setAll(0, p)
    ..[p.length] = 0x80;
}

/// Thêm 0x80 rồi các byte 0 tới đúng 256 byte.
Uint8List _padPreview(List<int> p) {
  if (p.length + 1 > paddedPreviewSize) {
    throw _malformed('bản xem trước quá 255 byte');
  }
  return Uint8List(paddedPreviewSize)
    ..setAll(0, p)
    ..[p.length] = 0x80;
}

/// Bỏ phần đệm: byte khác 0 cuối cùng phải là 0x80.
Uint8List _unpad(Uint8List p) {
  for (var i = p.length - 1; i >= 0; i--) {
    if (p[i] == 0) {
      continue;
    }
    if (p[i] == 0x80) {
      return p.sublist(0, i);
    }
    throw _malformed('phần đệm sai');
  }
  throw _malformed('thiếu phần đệm');
}

Uint8List _messageSigData(
  List<int> header,
  List<int> bodyHash,
  List<int>? previewHash,
) => encodeTlv([
  TlvField(_tagMsgSigHeader, header),
  TlvField(_tagMsgSigBodyHash, bodyHash),
  if (previewHash != null) TlvField(_tagMsgSigPreviewHash, previewHash),
]);

/// Mã hoá và ký một sự kiện tin. Salt và nonce trong [h] bị thay bằng giá trị
/// ngẫu nhiên mới; key_commit luôn tính lại. [preview] null = không có bản xem
/// trước. Trả kèm phần đầu đã điền.
Future<({EncryptedMessage message, MessageHeader header})> encryptMessage(
  List<int> gk,
  DeviceSecrets sender,
  MessageHeader h,
  List<int> body, {
  List<int>? preview,
}) => _encryptMessage(
  gk,
  sender,
  h._copyWith(
    salt: secureRandomBytes(32),
    bodyNonce: secureRandomBytes(e2eeNonceSize),
    previewNonce: preview == null ? null : secureRandomBytes(e2eeNonceSize),
    clearPreviewNonce: true,
  ),
  body,
  preview,
);

/// Như [encryptMessage] nhưng giữ nguyên salt và nonce có sẵn trong [h] (nonce
/// bản xem trước có khi và chỉ khi có [preview]). CHỈ cho dữ liệu thử: dùng lại
/// salt / nonce là trùng nonce AES-GCM.
@visibleForTesting
Future<({EncryptedMessage message, MessageHeader header})>
encryptMessageWithHeader(
  List<int> gk,
  DeviceSecrets sender,
  MessageHeader h,
  List<int> body, {
  List<int>? preview,
}) {
  if ((preview == null) != (h.previewNonce == null)) {
    throw _malformed('nonce bản xem trước không khớp bản xem trước');
  }
  return _encryptMessage(gk, sender, h, body, preview);
}

Future<({EncryptedMessage message, MessageHeader header})> _encryptMessage(
  List<int> gk,
  DeviceSecrets sender,
  MessageHeader filled,
  List<int> body,
  List<int>? preview,
) async {
  var header = filled;
  if (header.senderUserId != sender.userId ||
      header.senderDeviceId != sender.deviceId) {
    throw _mismatch('phần đầu tin không khớp máy gửi');
  }
  final keys = messageKeys(gk, header);
  header = header._copyWith(
    keyCommit: messageKeyCommit(keys.body, keys.preview),
  );
  final headerBytes = header.encode();
  final paddedBody = _padBody(body);
  final bodyCt = await _aesGcmSeal(
    keys.body,
    header.bodyNonce,
    paddedBody,
    headerBytes,
  );
  Uint8List? previewCt;
  Uint8List? previewHash;
  if (preview != null) {
    previewCt = await _aesGcmSeal(
      keys.preview,
      header.previewNonce!,
      _padPreview(preview),
      headerBytes,
    );
    previewHash = _sha256Of([previewCt]);
  }
  final sig = await _signLabeled(
    sender.dskSeed,
    _labelSigMessage,
    _messageSigData(headerBytes, _sha256Of([bodyCt]), previewHash),
  );
  return (
    message: EncryptedMessage(
      header: headerBytes,
      signature: sig,
      body: bodyCt,
      preview: previewCt,
    ),
    header: header,
  );
}

/// Đọc phần đầu và kiểm chữ ký của tin đầy đủ bằng khoá ký máy gửi. Có bản xem
/// trước khi và chỉ khi phần đầu có nonce bản xem trước.
Future<MessageHeader> verifyMessage(
  List<int> senderDskPub,
  EncryptedMessage em,
) => _verifyMessage(
  senderDskPub,
  em.header,
  em.signature,
  _sha256Of([em.body]),
  em.preview == null ? null : _sha256Of([em.preview!]),
);

/// Kiểm chữ ký khi chỉ có phần đầu, băm nội dung và bản xem trước (thông báo
/// đẩy). Khi tải nội dung sau đó phải kiểm SHA-256 đúng bằng [bodyHash].
Future<MessageHeader> verifyMessageSummary(
  List<int> senderDskPub,
  List<int> header,
  List<int> sig,
  List<int> bodyHash,
  List<int>? preview,
) async {
  if (bodyHash.length != e2eeHashSize) {
    throw _malformed('băm nội dung sai độ dài');
  }
  return _verifyMessage(
    senderDskPub,
    header,
    sig,
    bodyHash,
    preview == null ? null : _sha256Of([preview]),
  );
}

Future<MessageHeader> _verifyMessage(
  List<int> senderDskPub,
  List<int> header,
  List<int> sig,
  List<int> bodyHash,
  List<int>? previewHash,
) async {
  final h = parseMessageHeader(header);
  if ((previewHash != null) != (h.previewNonce != null)) {
    throw _mismatch('bản xem trước không khớp phần đầu');
  }
  await _verifyLabeled(
    senderDskPub,
    _labelSigMessage,
    _messageSigData(header, bodyHash, previewHash),
    sig,
  );
  return h;
}

/// Giải mã nội dung (sau [verifyMessage]); hai khoá rút từ [gk] phải khớp cam kết.
Future<Uint8List> decryptMessageBody(
  List<int> gk,
  MessageHeader h,
  List<int> header,
  List<int> body,
) async {
  final keys = messageKeys(gk, h);
  _checkKeyCommit(h, keys.body, keys.preview);
  return _unpad(await _aesGcmOpen(keys.body, h.bodyNonce, body, header));
}

/// Giải mã bản xem trước; cũng kiểm cam kết khoá như nội dung.
Future<Uint8List> decryptMessagePreview(
  List<int> gk,
  MessageHeader h,
  List<int> header,
  List<int> preview,
) async {
  final nonce = h.previewNonce;
  if (nonce == null) {
    throw _mismatch('tin không có bản xem trước');
  }
  final keys = messageKeys(gk, h);
  _checkKeyCommit(h, keys.body, keys.preview);
  return _unpad(await _aesGcmOpen(keys.preview, nonce, preview, header));
}

/// Hai khoá của đúng một tin để gửi kèm báo cáo vi phạm.
({Uint8List body, Uint8List preview}) messageReportKeys(
  List<int> gk,
  MessageHeader h,
) => messageKeys(gk, h);

/// Mở tin bị báo cáo: kiểm chữ ký, hai khoá khớp cam kết, rồi mở nội dung và
/// bản xem trước (null nếu tin không có).
Future<({MessageHeader header, Uint8List body, Uint8List? preview})>
openReportedMessage(
  List<int> senderDskPub,
  EncryptedMessage em,
  List<int> kBody,
  List<int> kPreview,
) async {
  final h = await verifyMessage(senderDskPub, em);
  _checkKeyCommit(h, kBody, kPreview);
  final body = _unpad(
    await _aesGcmOpen(kBody, h.bodyNonce, em.body, em.header),
  );
  Uint8List? preview;
  if (h.previewNonce != null) {
    preview = _unpad(
      await _aesGcmOpen(kPreview, h.previewNonce!, em.preview ?? [], em.header),
    );
  }
  return (header: h, body: body, preview: preview);
}

/// Đợt [e] (đã kiểm, tra theo epoch_id) đúng là đợt của kênh trong phần đầu tin.
void checkMessageEpoch(MessageHeader h, Epoch e) {
  if (e.epochId != h.epochId ||
      e.workspaceId != h.workspaceId ||
      e.channelId != h.channelId) {
    throw _mismatch('đợt khoá của tin không thuộc kênh ghi trong phần đầu');
  }
}

/// Bản sửa [edit] khớp tin gốc [original] (`CheckEdit`): đúng tin gốc, cùng
/// kênh, cùng người gửi, giờ gửi bản sửa không trước giờ gửi tin gốc.
void checkEdit(MessageHeader original, MessageHeader edit) {
  if (edit.kind != kindEdit ||
      original.kind != kindMessage ||
      edit.ref == null ||
      edit.ref !=
          MessageRef(
            senderUserId: original.senderUserId,
            messageId: original.messageId,
          )) {
    throw _mismatch('bản sửa không trỏ tới tin gốc này');
  }
  if (edit.workspaceId != original.workspaceId ||
      edit.channelId != original.channelId ||
      edit.senderUserId != original.senderUserId) {
    throw _mismatch('bản sửa khác kênh hoặc khác người gửi tin gốc');
  }
  if (_u64Less(edit.sentAt, original.sentAt)) {
    throw _mismatch('bản sửa ghi giờ trước tin gốc');
  }
}

/// So hai bản sửa của cùng một tin (`CompareEdits`): edit_seq lớn hơn thắng;
/// bằng thì sent_at lớn hơn; bằng nữa thì message_id lớn hơn theo byte. > 0 khi
/// [a] thắng, < 0 khi [b] thắng, 0 khi là cùng một sự kiện.
int compareEdits(MessageHeader a, MessageHeader b) {
  if (a.editSeq != b.editSeq) {
    return a.editSeq > b.editSeq ? 1 : -1;
  }
  if (a.sentAt != b.sentAt) {
    return _u64Less(b.sentAt, a.sentAt) ? 1 : -1;
  }
  return _compareBytes(a.messageId.bytes, b.messageId.bytes);
}

/// Việc máy làm với một bản sửa vừa nhận.
enum EditDecision { apply, wait, drop }

/// Quyết định với bản sửa [edit] (`DecideEdit`, đặc tả E2EE v1, mục 7):
/// [highest] là edit_seq cao nhất đã áp, [current] là bản đang áp.
EditDecision decideEdit(
  int highest,
  MessageHeader? current,
  MessageHeader edit,
) {
  if (current != null && _u64Less(edit.sentAt, current.sentAt)) {
    return EditDecision.drop;
  }
  final next = highest + 1;
  if (edit.editSeq == next) {
    return EditDecision.apply;
  }
  if (edit.editSeq > next + maxPendingEdits) {
    return EditDecision.drop;
  }
  if (edit.editSeq > next) {
    return EditDecision.wait;
  }
  if (edit.editSeq == highest &&
      current != null &&
      current.editSeq == highest &&
      compareEdits(edit, current) > 0) {
    return EditDecision.apply;
  }
  return EditDecision.drop;
}
