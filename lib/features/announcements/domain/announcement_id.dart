/// Mã thông báo hợp lệ: chữ, số, gạch ngang / gạch dưới, tối đa 64 ký tự. Mã
/// lạ (từ liên kết hoặc thông báo đẩy bị sửa) không bao giờ thành đường dẫn.
final _announcementIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

bool isValidAnnouncementId(String? value) =>
    value != null && _announcementIdPattern.hasMatch(value.trim());
