// Vị trí chia sẻ (`metadata.location`). App dựng đường dẫn bản đồ từ toạ độ
// trong metadata, không lấy từ `body` (máy chủ ghi đè body).

import '../../../../l10n/app_strings.dart';

const maxLocationLabelLength = 120;
const maxLocationAccuracyMeters = 100000;

final class MessageLocation {
  const MessageLocation({
    required this.latitude,
    required this.longitude,
    this.accuracyMeters,
    this.label = '',
  });

  final double latitude;
  final double longitude;
  final double? accuracyMeters;
  final String label;

  /// Đọc `metadata['location']`; thiếu / sai kiểu / toạ độ hỏng hoặc ngoài
  /// khoảng → `null` (app hiện `body` như tin thường). Trường lạ bị bỏ qua.
  static MessageLocation? fromMetadata(Map<String, Object?> metadata) {
    final raw = metadata['location'];
    if (raw is! Map) return null;
    final lat = raw['lat'];
    final lng = raw['lng'];
    if (lat is! num || lng is! num) return null;
    final latitude = lat.toDouble();
    final longitude = lng.toDouble();
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      return null;
    }
    final accuracy = raw['accuracy_m'];
    final label = raw['label'];
    return MessageLocation(
      latitude: latitude,
      longitude: longitude,
      accuracyMeters:
          accuracy is num &&
              accuracy.isFinite &&
              accuracy >= 0 &&
              accuracy <= maxLocationAccuracyMeters
          ? accuracy.toDouble()
          : null,
      label: label is String ? label.trim() : '',
    );
  }

  /// "21.02850, 105.80480": rút gọn 5 chữ số thập phân.
  String get shortCoordinates =>
      '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';

  /// "± 15 m"; `null` khi không biết độ chính xác.
  String? get accuracyText {
    final value = accuracyMeters;
    if (value == null) return null;
    return '± ${value.round()} m';
  }

  /// Đường dẫn Google Maps dựng từ toạ độ (không từ `body`).
  Uri get mapUri => Uri.https('www.google.com', '/maps', {
    'q': '${_coordinate(latitude)},${_coordinate(longitude)}',
  });

  Map<String, Object?> toSendMetadata() => {
    'location': {
      'lat': latitude,
      'lng': longitude,
      if (accuracyMeters != null)
        'accuracy_m': accuracyMeters!.clamp(0, maxLocationAccuracyMeters),
      if (label.isNotEmpty)
        'label': label.length > maxLocationLabelLength
            ? label.substring(0, maxLocationLabelLength)
            : label,
    },
  };

  /// `body` app gửi kèm (máy chủ ghi đè bằng đường dẫn của nó).
  String get sendBody => 'Vị trí: ${mapUri.toString().replaceAll('%2C', ',')}';
}

/// Đúng dạng chữ máy chủ ghi vào `body` của tin vị trí
/// (`Vị trí: https://www.google.com/maps?q=<vĩ độ>,<kinh độ>`).
final _serverLocationBody = RegExp(
  r'^Vị trí: https://www\.google\.com/maps\?q=-?\d+(?:\.\d+)?,-?\d+(?:\.\d+)?$',
);

/// Chữ một dòng của tin (danh sách hội thoại, đang trả lời, thread, tin ghim):
/// tin vị trí thành "Vị trí" thay cho liên kết bản đồ dài. Nhận cả qua đúng
/// dạng chữ máy chủ ghi vào `body`, vì nhiều nơi không có metadata (tin cuối
/// trong danh sách hội thoại). Tin khác (kể cả nhãn dán: `body` đã là
/// "[Nhãn dán] …") giữ nguyên [body].
String messagePreviewText(
  String body, {
  Map<String, Object?> metadata = const {},
}) {
  if (MessageLocation.fromMetadata(metadata) != null ||
      _serverLocationBody.hasMatch(body.trim())) {
    return tr('Vị trí', 'Location');
  }
  return body;
}

String _coordinate(double value) {
  final text = value.toStringAsFixed(6);
  return text.contains('.')
      ? text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
      : text;
}
