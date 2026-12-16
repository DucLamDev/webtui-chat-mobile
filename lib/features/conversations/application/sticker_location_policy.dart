import '../../../core/error/failure.dart';
import '../../../l10n/app_strings.dart';

/// Nhãn dán / vị trí chỉ có khi máy chủ báo cờ tương ứng và kênh không mã hoá
/// đầu cuối; máy chủ vẫn trả 400 nếu gửi vào kênh E2EE hoặc tin bí mật.
bool stickerLocationAvailable({
  required bool serverFlag,
  bool encryptedChannel = false,
  bool secretMode = false,
}) => serverFlag && !encryptedChannel && !secretMode;

/// Đang gửi tin khác (chữ / nhãn dán / vị trí): báo ngắn, không bỏ lặng lẽ.
String richMessageBusyText() => tr(
  'Đang gửi tin khác. Hãy thử lại sau giây lát.',
  'Another message is being sent. Try again in a moment.',
);

/// Lời báo khi gửi nhãn dán / vị trí thất bại. Hai loại tin này không vào hàng
/// chờ gửi lại, nên mất mạng thì báo thẳng; 400 từ máy chủ không tự thử lại.
String richMessageSendFailureText(Failure failure) {
  switch (failure.kind) {
    case FailureKind.timeout:
      // Máy chủ có thể đã nhận tin: không nói "mất mạng", dặn kiểm tra trước.
      return tr(
        'Chưa chắc tin đã gửi được. Kiểm tra lại trong cuộc trò chuyện trước khi gửi lại.',
        'Not sure the message was sent. Check the conversation before sending again.',
      );
    case FailureKind.network:
      return tr('Không gửi được khi mất mạng.', 'Cannot send while offline.');
    case FailureKind.validation:
      return tr(
        'Máy chủ không nhận tin này. Hãy kiểm tra lại hoặc cập nhật ứng dụng.',
        'The server did not accept this message. Check it or update the app.',
      );
    default:
      return failure.message;
  }
}
