# Hội thoại và kênh mobile

Phase M4 triển khai feature-first Clean Architecture cho màn Tin nhắn, Danh bạ, Kênh và phòng chat.

## Ranh giới

- `domain`: `ConversationSummary`, `ChatMessage`, `ChannelMember`, `ChannelFile`, repository contract.
- `application`: load home, mở direct conversation không tạo trùng, tạo/join/invite kênh, load timeline, gửi tin, mark read, lưu draft.
- `data`: REST data source qua `ApiTransport`, mapper DTO nội bộ, draft local qua `AppDatabase` key-value scoped theo `workspace:{id}:drafts`.
- `presentation`: controller Riverpod và screen/widget Flutter. Widget không import Dio, Drift, secure storage, Firebase hoặc DTO.

## API đang dùng

- `GET/POST /api/v1/workspaces/{workspace_id}/direct-conversations`
- `GET/POST /api/v1/workspaces/{workspace_id}/channels`
- `GET /api/v1/workspaces/{workspace_id}/channels/{channel_id}`
- `GET/POST /api/v1/workspaces/{workspace_id}/channels/{channel_id}/members`
- `POST /api/v1/workspaces/{workspace_id}/channels/{channel_id}/join-requests`
- `GET/POST/DELETE /api/v1/workspaces/{workspace_id}/channels/{channel_id}/join-requests`
- `PUT /api/v1/workspaces/{workspace_id}/channels/{channel_id}/read-state`
- `GET/POST /api/v1/workspaces/{workspace_id}/channels/{channel_id}/messages`
- `GET /api/v1/workspaces/{workspace_id}/channels/{channel_id}/pins`
- `PATCH /api/v1/workspaces/{workspace_id}/channels/{channel_id}` (`name`, `posting_mode`)
- `PUT /api/v1/workspaces/{workspace_id}/channels/{channel_id}/members/{user_id}/role`
- `PATCH /api/v1/workspaces/{workspace_id}/channels/{channel_id}/members/{user_id}` (`status: removed`)
- `GET /api/v1/workspaces/{workspace_id}/calls/history` (tab Cuộc gọi, `features/call_history`)
- `GET /api/v1/contacts`
- `GET /api/v1/workspaces/{workspace_id}/members`

## Ghi chú tích hợp

- Media/tệp theo kênh dùng API thật `GET /api/v1/workspaces/{workspace_id}/channels/{channel_id}/media` và các attachment endpoint theo channel/message.
- Gửi tệp: tệp ≥ 8 MB tải từng phần qua `POST /files/uploads`, `PUT /files/uploads/{upload_id}/parts/{n}` (3 mảnh 5 MB
  cùng lúc, mảnh lỗi mạng thử lại), `POST /files/uploads/{upload_id}/complete`; tệp nhỏ hơn dùng `POST /files`.
- Video chọn từ mục Video được nén trên máy trước khi tải (kênh native `webtui/video_compress`): Android Media3
  Transformer (cạnh ngắn 720 px, H.264 ~2,5 Mbps, AAC 128 kbps); iOS `AVAssetExportSession` preset 1280x720 (không
  đặt được bitrate). Video < 4 MB, nén lỗi hoặc bản nén không nhỏ hơn 15 % thì gửi bản gốc; gửi qua mục Tệp luôn
  giữ bản gốc.
- "Nén + tải lên" chạy trong `MessageMediaUploader` dùng chung toàn app (không tải trùng một tệp, thoát phòng vẫn
  tải tiếp). Bấm Gửi khi tệp chưa tải xong: tin vào hàng chờ với `pending_uploads`, bộ gửi tin chờ tải nốt ở nền
  (không chặn tin chữ gửi sau) rồi mới gửi tin.
- Tin nhắn gộp chat 1-1 và kênh (`domain/entities/inbox_channel_rules.dart`): kênh nội bộ (`slug` general /
  announcements / random / chung / thong-bao / tro-chuyen) luôn có; kênh khác đã tham gia chỉ khi có
  `last_message_at` (trường tuỳ chọn của danh sách kênh), còn tin chưa đọc hoặc đang mở. Mọi kênh đã tham gia và
  kênh công khai có thể tham gia nằm ở Danh bạ > Kênh.
- Dòng bot thông báo (kênh `notice_bot`, loại `direct`): giờ và dòng xem trước lấy từ `last_message` /
  `last_message_at` máy chủ trả trong danh sách kênh; máy chủ cũ không trả thì dùng giờ sửa kênh và mô tả kênh.
- Dòng Bot Kế toán (kênh phiên riêng có `session_channel_id`): số chưa đọc, giờ và câu cuối là của phòng riêng giữa
  mình với bot; mở dòng là hết số. Kênh phiên riêng không có trường này luôn hiện 0 tin chưa đọc.
- Chấm trực tuyến: danh sách hội thoại, Danh bạ và danh sách thành viên nhóm cùng đọc `workspacePresenceProvider`
  (`GET /presence`, gộp nhiều thiết bị theo người, tải lại mỗi 30 giây). Không vẽ chấm theo trạng thái thành viên
  nhóm (`active` chỉ nghĩa là còn ở trong nhóm).
- Tìm kiếm nhanh trong danh sách hiện tại chạy trên dữ liệu API đã tải; tìm kiếm nội dung đầy đủ dùng endpoint search phía server.
- Quản lý nhóm (chỉ khi discovery có `group_management`): kênh trả `my_role`, `posting_mode`, `can_post`,
  `can_manage_group`, `can_assign_admins` (thiếu = như trước: ai cũng nhắn được, không quyền quản lý). Màn thông tin
  nhóm có Đổi tên (1–100 ký tự, quá dài báo ngay ở ô) và công tắc "Chỉ trưởng nhóm, phó nhóm được nhắn"; bấm thành
  viên để đặt / bỏ phó nhóm, mời ra (luật hiện mục: `domain/entities/group_management_policy.dart`, máy chủ kiểm lại).
- Nhóm ở chế độ chỉ trưởng / phó nhóm được nhắn mà `can_post = false`: ô soạn thay bằng dải chữ, ẩn Trả lời / Sửa,
  gọi, mở phòng thoại, tạo lịch họp, gọi cả nhóm, đổi ảnh nhóm; nhóm không có trong danh sách chia sẻ / chuyển tiếp /
  chọn nhóm khi tạo họp. Lỗi 403 `CHANNEL_POSTING_RESTRICTED` lọt qua luôn báo cùng một câu; tin chờ gửi bị từ chối
  không tự gửi lại, chỉ gửi khi người dùng bấm. Đầu phòng theo tên / quyền nhắn mới nhất của danh sách hội thoại
  (`groupLiveInfoProvider`, theo dõi cả khi danh sách được tạo sau phòng chat).
- Sự kiện realtime: `ChannelUpdated` (tên, chế độ nhắn), `ChannelMemberUpdated` (vai trò; là mình thì tải lại danh
  sách), `ChannelMemberLeft` kèm `reason: removed` (mình bị mời ra: bỏ nhóm, đóng phòng, báo kèm tên nhóm).
- Tab Cuộc gọi ở Danh bạ (chỉ khi discovery có `call_history`): lọc Tất cả / Gọi nhỡ, phân trang bằng con trỏ, kéo để
  làm mới, tự làm mới khi một cuộc gọi vừa kết thúc. Ô tìm lọc các dòng đã tải; đang tìm thì không tự tải trang sau,
  có nút "Tải thêm". Gọi lại chỉ với cuộc gọi 1-1 khi người kia còn tài khoản (`peer.deleted`).
