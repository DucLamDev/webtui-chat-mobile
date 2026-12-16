// Nhãn dán (`metadata.sticker`) và danh mục các bộ app giữ bản chép (máy chủ
// là nguồn đúng; mã lạ thì app vẽ chữ `body` như tin thường).

const stickerPackCatFox = 'meo-cam';
const stickerPackCotton = 'bong';
const stickerPackTunCat = 'meo-tun';

final class StickerDefinition {
  const StickerDefinition({
    required this.pack,
    required this.id,
    required this.viLabel,
    required this.enLabel,
  }) : animated = false;

  /// Nhãn động, chữ đã vẽ sẵn trong hình; có thêm ảnh đứng yên trong `tinh/`.
  const StickerDefinition.animated(
    this.pack,
    this.id,
    this.viLabel,
    this.enLabel,
  ) : animated = true;

  final String pack;
  final String id;

  /// Tên tiếng Việt: trùng danh mục máy chủ, dùng làm `body` và nhãn trợ năng.
  final String viLabel;
  final String enLabel;
  final bool animated;

  String get assetPath => 'assets/stickers/$pack/$id.webp';

  /// Ảnh đứng yên: dùng khi máy bật giảm chuyển động.
  String get stillAssetPath =>
      animated ? 'assets/stickers/$pack/tinh/$id.webp' : assetPath;
}

/// Một bộ nhãn dán trong bảng chọn.
final class StickerPack {
  const StickerPack({
    required this.id,
    required this.viName,
    required this.enName,
    required this.stickers,
  });

  final String id;
  final String viName;
  final String enName;
  final List<StickerDefinition> stickers;
}

/// Các bộ, đúng thứ tự máy chủ.
const stickerPacks = <StickerPack>[
  StickerPack(
    id: stickerPackCatFox,
    viName: 'Mèo Cam',
    enName: 'Orange Cat',
    stickers: catFoxStickers,
  ),
  StickerPack(
    id: stickerPackCotton,
    viName: 'Bông',
    enName: 'Cotton',
    stickers: cottonStickers,
  ),
  StickerPack(
    id: stickerPackTunCat,
    viName: 'Mèo Tũn',
    enName: 'Tun Cat',
    stickers: tunCatStickers,
  ),
];

/// Đúng thứ tự máy chủ; test đối chiếu đủ ảnh trong `assets/stickers/meo-cam/`.
const catFoxStickers = <StickerDefinition>[
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'xin-chao',
    viLabel: 'Xin chào',
    enLabel: 'Hello',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'ok',
    viLabel: 'OK',
    enLabel: 'OK',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'cam-on',
    viLabel: 'Cảm ơn',
    enLabel: 'Thank you',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'xin-loi',
    viLabel: 'Xin lỗi',
    enLabel: 'Sorry',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'tuyet-voi',
    viLabel: 'Tuyệt vời',
    enLabel: 'Awesome',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'co-len',
    viLabel: 'Cố lên',
    enLabel: 'You can do it',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'haha',
    viLabel: 'Haha',
    enLabel: 'Haha',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'khoc',
    viLabel: 'Buồn quá',
    enLabel: 'So sad',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'yeu-thuong',
    viLabel: 'Yêu thương',
    enLabel: 'Love',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'gian',
    viLabel: 'Giận rồi',
    enLabel: 'Angry',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'ngac-nhien',
    viLabel: 'Ngạc nhiên',
    enLabel: 'Surprised',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'ngu-ngon',
    viLabel: 'Ngủ ngon',
    enLabel: 'Good night',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'dang-lam-viec',
    viLabel: 'Đang làm việc',
    enLabel: 'Working',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'ca-phe',
    viLabel: 'Cà phê nhé',
    enLabel: 'Coffee?',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'chuc-mung',
    viLabel: 'Chúc mừng',
    enLabel: 'Congratulations',
  ),
  StickerDefinition(
    pack: stickerPackCatFox,
    id: 'cho-chut',
    viLabel: 'Chờ chút',
    enLabel: 'One moment',
  ),
];

/// Bộ "Bông": nhãn động có chữ.
const cottonStickers = <StickerDefinition>[
  StickerDefinition.animated(
    stickerPackCotton,
    'ua-alo',
    'Ủa alo?',
    'Huh, hello?',
  ),
  StickerDefinition.animated(
    stickerPackCotton,
    'toi-on-ma',
    'Tôi ổn mà',
    "I'm fine",
  ),
  StickerDefinition.animated(
    stickerPackCotton,
    'hong',
    'Hóng',
    'Spill the tea',
  ),
  StickerDefinition.animated(
    stickerPackCotton,
    'xiu-ngang',
    'Xỉu ngang',
    'Fainted',
  ),
  StickerDefinition.animated(stickerPackCotton, 'dinh-noc', 'Đỉnh nóc', 'Slay'),
  StickerDefinition.animated(
    stickerPackCotton,
    'toang-roi',
    'Toang rồi',
    "It's over",
  ),
  StickerDefinition.animated(
    stickerPackCotton,
    'chao-ca-nha',
    'Chào cả nhà',
    'Hi everyone',
  ),
  StickerDefinition.animated(stickerPackCotton, 'oke-luon', 'Oke luôn', 'Okay'),
  StickerDefinition.animated(
    stickerPackCotton,
    'cam-on-nha',
    'Cảm ơn nha',
    'Thanks',
  ),
  StickerDefinition.animated(stickerPackCotton, 'haha', 'Haha', 'Haha'),
  StickerDefinition.animated(
    stickerPackCotton,
    'xin-loi-ma',
    'Xin lỗi mà',
    "I'm sorry",
  ),
  StickerDefinition.animated(
    stickerPackCotton,
    'co-len',
    'Cố lên',
    'You can do it',
  ),
  StickerDefinition.animated(stickerPackCotton, 'da-nhan', 'Đã nhận', 'Got it'),
  StickerDefinition.animated(
    stickerPackCotton,
    'dang-lam-ne',
    'Đang làm nè',
    'On it',
  ),
  StickerDefinition.animated(stickerPackCotton, 'xong-roi', 'Xong rồi', 'Done'),
  StickerDefinition.animated(
    stickerPackCotton,
    'cho-xiu',
    'Chờ xíu',
    'Wait a sec',
  ),
  StickerDefinition.animated(stickerPackCotton, 'gap-gap', 'Gấp gấp', 'Hurry'),
  StickerDefinition.animated(
    stickerPackCotton,
    'hop-thoi',
    'Họp thôi',
    'Meeting time',
  ),
  StickerDefinition.animated(
    stickerPackCotton,
    'thuong-ne',
    'Thương nè',
    'Love ya',
  ),
  StickerDefinition.animated(stickerPackCotton, 'khum', 'Khum', 'Nope'),
  StickerDefinition.animated(stickerPackCotton, 'ciu', 'Cíu', 'Help'),
  StickerDefinition.animated(stickerPackCotton, 'ngu-day', 'Ngủ đây', 'Sleepy'),
  StickerDefinition.animated(
    stickerPackCotton,
    'doi-qua',
    'Đói quá',
    'So hungry',
  ),
  StickerDefinition.animated(stickerPackCotton, 'qua-da', 'Quá đã', 'So good'),
];

/// Bộ "Mèo Tũn": nhãn động có chữ.
const tunCatStickers = <StickerDefinition>[
  StickerDefinition.animated(
    stickerPackTunCat,
    'nan-ni-ma',
    'Năn nỉ mà',
    'Pretty please',
  ),
  StickerDefinition.animated(
    stickerPackTunCat,
    'can-loi',
    'Cạn lời',
    'Speechless',
  ),
  StickerDefinition.animated(stickerPackTunCat, 'da-xem', 'Đã xem', 'Seen'),
  StickerDefinition.animated(stickerPackTunCat, 'et-o-et', 'Ét o ét', 'SOS'),
  StickerDefinition.animated(
    stickerPackTunCat,
    'chill-thoi',
    'Chill thôi',
    'Just chill',
  ),
  StickerDefinition.animated(stickerPackTunCat, 'get-go', 'Gét gô', "Let's go"),
  StickerDefinition.animated(stickerPackTunCat, 'hello', 'Hello', 'Hello'),
  StickerDefinition.animated(stickerPackTunCat, 'ok-sep', 'Ok sếp', 'Yes boss'),
  StickerDefinition.animated(
    stickerPackTunCat,
    'cam-on-a',
    'Cảm ơn ạ',
    'Thank you',
  ),
  StickerDefinition.animated(stickerPackTunCat, 'hihi', 'Hihi', 'Hihi'),
  StickerDefinition.animated(
    stickerPackTunCat,
    'hong-chiu-dau',
    'Hông chịu đâu',
    "Don't wanna",
  ),
  StickerDefinition.animated(
    stickerPackTunCat,
    'hong-sao',
    'Hổng sao',
    'No worries',
  ),
  StickerDefinition.animated(stickerPackTunCat, 'dang-ban', 'Đang bận', 'Busy'),
  StickerDefinition.animated(
    stickerPackTunCat,
    'deadline-di',
    'Deadline dí',
    'Deadline chasing',
  ),
  StickerDefinition.animated(
    stickerPackTunCat,
    'tan-lam',
    'Tan làm',
    'Off work',
  ),
  StickerDefinition.animated(
    stickerPackTunCat,
    'luong-ve',
    'Lương về',
    'Payday',
  ),
  StickerDefinition.animated(
    stickerPackTunCat,
    'met-xiu',
    'Mệt xỉu',
    'Exhausted',
  ),
  StickerDefinition.animated(stickerPackTunCat, 'duyet', 'Duyệt', 'Approved'),
  StickerDefinition.animated(stickerPackTunCat, 'gian-a', 'Giận á', 'Angry'),
  StickerDefinition.animated(
    stickerPackTunCat,
    'nguong-ghe',
    'Ngượng ghê',
    'So shy',
  ),
  StickerDefinition.animated(
    stickerPackTunCat,
    'mlem-mlem',
    'Mlem mlem',
    'Yummy',
  ),
  StickerDefinition.animated(stickerPackTunCat, 'o-kia', 'Ơ kìa', 'Oh my'),
  StickerDefinition.animated(
    stickerPackTunCat,
    'ngu-ngon',
    'Ngủ ngon',
    'Good night',
  ),
  StickerDefinition.animated(
    stickerPackTunCat,
    'yeu-ca-nha',
    'Yêu cả nhà',
    'Love you all',
  ),
];

/// Tìm nhãn trong danh mục của app; không có thì `null` (máy chủ mới hơn app).
StickerDefinition? findSticker(String pack, String id) {
  for (final item in stickerPacks) {
    if (item.id != pack) continue;
    for (final sticker in item.stickers) {
      if (sticker.id == id) return sticker;
    }
  }
  return null;
}

/// `metadata.sticker` của một tin.
final class MessageSticker {
  const MessageSticker({required this.pack, required this.id, this.label = ''});

  final String pack;
  final String id;
  final String label;

  /// Ảnh trong app; `null` = gói / mã lạ.
  StickerDefinition? get definition => findSticker(pack, id);

  /// Đọc `metadata['sticker']`; thiếu / sai kiểu / thiếu pack hoặc id → `null`.
  static MessageSticker? fromMetadata(Map<String, Object?> metadata) {
    final raw = metadata['sticker'];
    if (raw is! Map) return null;
    final pack = raw['pack'];
    final id = raw['id'];
    if (pack is! String || id is! String) return null;
    if (pack.trim().isEmpty || id.trim().isEmpty) return null;
    final label = raw['label'];
    return MessageSticker(
      pack: pack.trim(),
      id: id.trim(),
      label: label is String ? label.trim() : '',
    );
  }
}

/// Metadata gửi đi cho một nhãn dán.
Map<String, Object?> stickerSendMetadata(StickerDefinition sticker) => {
  'sticker': {'pack': sticker.pack, 'id': sticker.id},
};
