// Nhãn dán (`metadata.sticker`) và danh mục gói "Mèo Cam" app giữ bản chép
// (máy chủ là nguồn đúng; mã lạ thì app vẽ chữ `body` như tin thường).

const stickerPackCatFox = 'meo-cam';

final class StickerDefinition {
  const StickerDefinition({
    required this.pack,
    required this.id,
    required this.viLabel,
    required this.enLabel,
  });

  final String pack;
  final String id;

  /// Tên tiếng Việt: trùng danh mục máy chủ, dùng làm `body` và nhãn trợ năng.
  final String viLabel;
  final String enLabel;

  String get assetPath => 'assets/stickers/$pack/$id.webp';
}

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

/// Tìm nhãn trong danh mục của app; không có thì `null` (máy chủ mới hơn app).
StickerDefinition? findSticker(String pack, String id) {
  for (final sticker in catFoxStickers) {
    if (sticker.pack == pack && sticker.id == id) return sticker;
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
