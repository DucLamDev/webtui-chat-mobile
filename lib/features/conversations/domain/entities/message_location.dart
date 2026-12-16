// Vị trí chia sẻ (`metadata.location`). App dựng đường dẫn bản đồ từ toạ độ
// trong metadata, không lấy từ `body` (máy chủ ghi đè body).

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

String _coordinate(double value) {
  final text = value.toStringAsFixed(6);
  return text.contains('.')
      ? text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
      : text;
}
