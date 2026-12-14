# Trạng thái Mobile App Flutter

Ngày cập nhật: 2026-12-08

Bản ghi chi tiết theo từng phase M0-M12 trước đây đã lỗi thời và được thay bằng
tóm tắt này. Lịch sử thay đổi theo phiên bản nằm ở `CHANGELOG.md`; kế hoạch gốc
ở `docs/planning/mobile-flutter-roadmap.md` (tài liệu lưu trữ, không còn phản ánh
đầy đủ trạng thái hiện tại).

## Tính năng đã có trong app

| Nhóm | Trạng thái |
|---|---|
| Kết nối máy chủ tự host, đăng nhập, phiên, nhiều tài khoản | Có |
| Workspace, phân quyền, hồ sơ, cài đặt, khoá ứng dụng | Có |
| Hội thoại, kênh, tin nhắn realtime, tệp, ảnh, ghi âm, gửi video nhanh | Có |
| Gọi 1-1 âm thanh / video, CallKit và thông báo cuộc gọi Android | Có |
| Đăng nhập bằng mã QR, duyệt thiết bị mới | Có |
| Tin nhắn bí mật 24h (máy chủ giữ nội dung, **chưa** mã hoá đầu cuối), My Note | Có |
| Mã hoá đầu cuối (E2EE) | Chưa có |
| Mã hoá dữ liệu trên máy: kho tin, nháp, hàng chờ gửi, tệp đã tải | Có, xem mục dưới |
| Biểu mẫu, biểu đồ, phê duyệt | Có |
| Hộp thư khách đa kênh | Có |
| Họp video LiveKit trong kênh | Có |
| Gọi cả nhóm có đổ chuông (nhận / từ chối, dừng chuông máy khác, hiện lại khi mở app) | Có |
| Push FCM / APNs, trung tâm thông báo, deep link | Có |
| Cache, hàng đợi gửi, đồng bộ lại sau khi mất mạng | Có |
| Phát hành Android (AAB, tuỳ chọn đẩy lên kênh thử nội bộ Google Play), iOS TestFlight | Có, xem tài liệu phát hành trong `docs/` |

## Dữ liệu lưu trên máy

App chưa có mã hoá đầu cuối: máy chủ đọc được nội dung tin. Phần dưới chỉ bảo vệ dữ liệu
nằm trên điện thoại (máy bị lấy, sao chép thư mục app).

- Kho tin (Drift, một tệp SQLite dùng chung cho mọi máy chủ / tài khoản, dữ liệu tách theo
  `InstanceScope`) mở bằng SQLite3MultipleCiphers (`hooks: user_defines: sqlite3: source:
  sqlite3mc` trong `pubspec.yaml`), thuật toán ChaCha20-Poly1305: có xác thực từng trang, nhanh
  trên máy không có AES phần cứng, không cần OpenSSL. Mã: `lib/core/database/encrypted_database.dart`.
- Khoá DB 32 byte ngẫu nhiên trong `flutter_secure_storage` (`SecureStoreKey.localDatabaseKey`), ở
  kho riêng `localDatabaseKeySecureStorage`: Android vùng tên riêng + `resetOnError: false` (lỗi
  giải mã là ngoại lệ, plugin không tự xoá sạch kho); iPhone "sau lần mở khoá đầu, chỉ máy này" để
  app được push đánh thức lúc máy khoá vẫn mở được DB. Đọc kho khoá lỗi: báo lỗi, không tạo khoá
  mới, không đụng DB. Riêng Android: đọc lỗi ở 3 lần mở app liên tiếp (mỗi lần đã thử lại; bộ đếm
  ở tệp `<DB>.key-read-failures`) thì coi là mất khoá: cất DB, xoá mục khoá hỏng, tạo khoá mới.
  Đăng xuất / xoá tài khoản không xoá khoá (DB dùng chung; dữ liệu của máy chủ đó bị xoá khỏi DB).
- Android 12+: `data_extraction_rules.xml` loại toàn bộ dữ liệu app khỏi sao lưu đám mây và chuyển
  máy (device-to-device), vì khoá Keystore không theo sang máy mới.
- Thuật toán và tham số sqlite3mc (`kdf_iter`, `legacy`, `legacy_page_size`, `plaintext_header_size`)
  ghi rõ trong `databaseCipherParameters`, bằng mặc định hiện tại; không được đổi. Câu lệnh chứa khoá
  lỗi thì chỉ báo mã lỗi SQLite (không in câu lệnh / khoá).
- Mở DB lỗi thì mở lại sau thời gian chờ tăng dần 5 s, 10 s, 20 s, 40 s, tối đa 60 s
  (`RetryingLazyDatabase`; trong lúc chờ lệnh gọi DB báo lỗi tạm ngay), không hỏng suốt lần chạy.
- Bản cũ (DB chữ thường) được chuyển một lần: chép sang tệp mới đã mã hoá, kiểm `quick_check` và
  số dòng, rồi mới đổi tên thay tệp cũ; bị tắt giữa chừng hoặc lỗi tạm (bận, I/O, đầy bộ nhớ) thì
  lần sau làm lại. Lỗi không tự hết (tệp hỏng, sai số dòng, lỗi SQL khi chép) thì DB cũ được cất
  (vẫn ở dạng chữ thường) và app tạo DB mới. Lượt chuyển chỉ đúng với bảng thường: lược đồ có bảng
  ảo / AUTOINCREMENT / cột generated thì test `encrypted_database_test.dart` đỏ, phải sửa lượt chuyển.
- Cất DB (khoá trống mà DB mã hoá còn, khoá không mở được DB, DB cũ không chuyển được): đổi tên DB
  (tệp chính trước) rồi `-wal` / `-shm` / `-journal` sang `*.unreadable-<thời điểm>`, giữ tối đa 2
  bản kèm tệp phụ, tệp phụ mồ côi bị xoá. Tệp tạm vừa chép của lượt chuyển không mở lại được thì
  là lỗi tạm: giữ DB cũ, xoá tệp tạm, làm lại lần sau.
- Tệp đã tải (`webtui-attachments-v2`) lưu bản mã ChaCha20-Poly1305 theo khối 64 KiB, khoá từng
  tệp suy từ khoá gốc nằm trong DB đã mã hoá + muối riêng của tệp
  (`lib/core/storage/encrypted_media_file.dart`). Chưa có khoá (DB chưa mở được) thì tải thẳng,
  không lưu kho.
- Bản rõ để phát / mở bằng app khác, WAV giải từ ghi âm, tệp chia sẻ nằm ở thư mục tạm riêng
  `webtui-open-v1`: trong lúc app chạy chúng ở dạng thường; xoá sau 1 giờ không dùng và khi tổng
  vượt 512 MB (xoá cũ nhất, trừ bản vừa dùng trong 15 phút: tệp lớn hơn 512 MB vừa mở vẫn còn) — kiểm mỗi 15 phút khi app đang mở và khi app trở lại từ nền (không xoá
  lúc vào nền, vì mở tệp bằng app khác cũng làm app vào nền); tệp kho bị dọn thì bản rõ đi theo;
  xoá hết khi mở app, khi đóng app (nếu hệ điều hành báo) và theo máy chủ khi đăng xuất. Tải sẵn
  video ở nền (`ensureFile(keepPlainCopy: false)`) không để lại bản rõ. Tệp chữ thường của bản cũ
  bị xoá ở lần dọn đầu mỗi lần chạy (tải lại khi cần).
- Tệp gửi đi: ảnh đại diện đã cắt xoá sau khi tải lên; `webtui-video-upload` xoá khi mở app
  (`lib/core/storage/outgoing_temp_files.dart`). Giới hạn: ghi âm vừa thu (`voice_*.m4a` trong thư
  mục tạm) không bị xoá vì hàng chờ gửi giữ đường dẫn để gửi lại; xoá đúng lúc cần nối vào chỗ gửi
  xong của hàng chờ, chưa làm.

## Kiểm tra

- `flutter analyze`, `flutter test`.
- Smoke test: `flutter test integration_test/app_smoke_test.dart -d flutter-tester`
  (không cần thiết bị; CI chạy trong job `verify`).
