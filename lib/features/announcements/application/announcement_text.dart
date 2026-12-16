import '../../../core/error/error_mapper.dart';
import '../../../core/error/failure.dart';
import '../../../l10n/app_strings.dart';

/// Câu báo lỗi dễ hiểu cho Thông báo công ty (mã lỗi riêng của máy chủ được
/// đổi thành câu cụ thể; còn lại dùng câu chung của app). [action]: lỗi của
/// một thao tác (xác nhận, nhắc, thu hồi) chứ không phải lúc xem.
String announcementFailureText(Object error, {bool action = false}) {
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
        'Thông báo này vừa được nhắc. Mỗi giờ chỉ nhắc được một lần, hãy thử lại sau.',
        'A reminder was just sent. This announcement can be reminded once an hour, please try again later.',
      );
    }
    if (failure.kind == FailureKind.forbidden) {
      return action
          ? tr(
              'Bạn không có quyền làm việc này.',
              'You don\'t have permission to do this.',
            )
          : tr(
              'Bạn không có quyền xem mục này.',
              'You don\'t have permission to view this.',
            );
    }
  }
  return userFacingErrorMessage(error);
}
