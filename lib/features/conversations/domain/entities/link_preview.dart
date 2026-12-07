import 'chat_message.dart';

/// Xem trước một liên kết (tiêu đề, mô tả, tên trang, ảnh nhỏ) do máy chủ lấy.
/// Có trong `metadata.link_preview` của tin và trong `POST /link-previews`.
/// Ảnh nhỏ tải qua `GET /link-previews/{id}/image` kèm xác thực.
final class LinkPreview {
  const LinkPreview({
    required this.id,
    required this.url,
    this.title = '',
    this.description = '',
    this.siteName = '',
    this.hasImage = false,
  });

  final String id;
  final String url;
  final String title;
  final String description;
  final String siteName;
  final bool hasImage;

  /// Đọc từ JSON máy chủ; thiếu `url` (hoặc không phải http/https) thì `null`.
  static LinkPreview? fromJson(Object? value) {
    if (value is! Map) return null;
    String text(List<String> keys) {
      for (final key in keys) {
        final raw = value[key];
        if (raw is String && raw.trim().isNotEmpty) return raw.trim();
      }
      return '';
    }

    final url = text(const ['url']);
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return null;
    }
    final hasImage = value['has_image'] ?? value['hasImage'];
    final id = text(const ['id']);
    return LinkPreview(
      id: id,
      url: url,
      title: text(const ['title']),
      description: text(const ['description']),
      siteName: text(const ['site_name', 'siteName']),
      // Không có mã thì không tải được ảnh.
      hasImage: hasImage == true && id.isNotEmpty,
    );
  }

  /// Tên miền hiện dưới thẻ (bỏ `www.`).
  String get domain {
    final host = Uri.tryParse(url)?.host ?? '';
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  /// Có gì để hiện ngoài tên miền không.
  bool get hasContent =>
      title.isNotEmpty || description.isNotEmpty || siteName.isNotEmpty;
}

extension ChatMessageLinkPreview on ChatMessage {
  /// `metadata.link_preview` (chỉ máy chủ đặt). Tin đã xoá / tin bí mật không có.
  LinkPreview? get linkPreview {
    if (isDeleted || isSecret) return null;
    return LinkPreview.fromJson(metadata['link_preview']);
  }
}
