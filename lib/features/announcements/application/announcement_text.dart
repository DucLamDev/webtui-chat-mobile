import '../../../core/error/error_mapper.dart';
import '../../../core/error/failure.dart';
import '../../../l10n/app_strings.dart';

/// Câu báo lỗi dễ hiểu cho Thông báo công ty (mã lỗi riêng của máy chủ được
/// đổi thành câu cụ thể; còn lại dùng câu chung của app).
String announcementFailureText(Object error) {
  final failure = error is FailureException ? error.failure : error;
  if (failure is Failure) {
    if (failure.hasCode('ANNOUNCEMENT_NOT_FOUND')) {
      return tr(
        'Thông báo này không còn nữa.',
        'This announcement no longer exists.',
      );
    }
    if (failure.hasCode('ANNOUNCEMENT_WITHDRAWN')) {
      return tr(
        'Thông báo này đã được thu hồi.',
        'This announcement has been withdrawn.',
      );
    }
    if (failure.hasCode('ANNOUNCEMENT_ACK_NOT_REQUIRED')) {
      return tr(
        'Thông báo này không cần xác nhận.',
        'This announcement doesn\'t need confirmation.',
      );
    }
    if (failure.hasCode('ANNOUNCEMENT_REMIND_TOO_SOON')) {
      return tr(
        'Bạn vừa nhắc xong. Mỗi giờ chỉ nhắc được một lần, hãy thử lại sau.',
        'You just sent a reminder. You can remind once an hour, please try again later.',
      );
    }
    if (failure.kind == FailureKind.forbidden) {
      return tr(
        'Bạn không có quyền xem mục này.',
        'You don\'t have permission to view this.',
      );
    }
  }
  return userFacingErrorMessage(error);
}
