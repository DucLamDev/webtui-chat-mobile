# WebTui Chat Mobile

Đây là repository độc lập của ứng dụng Flutter WebTui Chat cho Android và iOS.
Source đi theo feature-first Clean Architecture:

```text
Presentation -> Application -> Domain <- Data
```

## Phase M1 Foundation

- `lib/app`: bootstrap, flavor config, router và root app.
- `lib/core`: Result/Failure, error mapper, request ID, Dio boundary, OpenAPI boundary, Drift database foundation, secure storage abstraction và logger redaction.
- `lib/design_system`: token màu, typography, spacing, radius, shadow, list density, bottom tab và segmented control theo reference Zalo-like/WebTui.
- `lib/features/<feature>`: mỗi feature tự chia `domain`, `application`, `data`, `presentation` khi bắt đầu có nghiệp vụ.

## Phase M2 Auth/Session

- `features/auth/domain`: entity và repository interface thuần Dart, không biết Dio, Flutter secure storage, Drift hay DTO.
- `features/auth/application`: login, refresh, logout, session revoke/list và app-lock PIN use case.
- `features/auth/data`: remote datasource, DTO mapper, repository implementation, token source và interceptor refresh.
- `features/auth/presentation`: login controller/screen; widget chỉ gọi controller/use case.

Token policy:

- Access token chỉ nằm trong memory của `SecureAuthTokenRepository`.
- Refresh token lưu qua `SecureKeyValueStore`, tương ứng Keychain/Keystore khi chạy mobile.
- Login/refresh/logout dùng `authDioProvider` không gắn auth interceptor; request nghiệp vụ dùng `dioProvider` có `AuthRefreshInterceptor`.
- Nhiều request 401 đồng thời đi qua `RefreshAccessTokenUseCase` single-flight, chỉ gọi `/auth/refresh` một lần.
- Logout luôn clear access token, refresh token, active workspace id và các key-value scope `session`/`workspace:*`.
- Device identity là UUID ngẫu nhiên do app tạo và lưu secure; không đọc hardware identifier nhạy cảm.
- Xác thực hai lớp khi đăng nhập: mật khẩu, SSO hoặc xác minh email gặp `403 MFA_REQUIRED` thì mở màn
  `/login-mfa` (mã 6 số từ ứng dụng xác thực hoặc mã khôi phục) và gửi `POST /api/v1/auth/login/mfa`. `mfa_token`
  chỉ giữ trong bộ nhớ (`pendingLoginMfaChallengeProvider`), gắn với máy chủ đang hoạt động, không nằm trên đường
  dẫn. Hết hạn / quá số lần thì quay lại bước mật khẩu. App chưa hỗ trợ passkey: tài khoản chỉ có passkey được
  hướng dẫn đăng nhập trên web.
- SSO dùng PKCE S256: verifier sinh ngẫu nhiên lúc bắt đầu, chỉ giữ trong bộ nhớ của lượt đang chờ (tối đa 10 phút,
  bằng hạn `state` của máy chủ), gửi một lần khi hoàn tất rồi xoá.

App lock/privacy:

- PIN app-lock lưu PBKDF2-HMAC-SHA256 với salt ngẫu nhiên và 120.000 vòng trong secure storage; hash SHA-256 cũ được migrate sau lần mở khóa thành công.
- `BiometricAuthService` đã kết nối native biometric qua MethodChannel
  `webtui/biometric` (Android BiometricPrompt và iOS LocalAuthentication). Sau 5
  lần nhập PIN sai, form khóa 30 giây rồi tự mở lại; timer được hủy khi widget
  dispose.
- `PrivacyGuard` phủ nội dung khi app inactive/paused; Android `MainActivity` bật `FLAG_SECURE` qua MethodChannel `webtui/privacy`.
- `AppLockGate` là lớp phủ nằm trên router: khi khóa, nội dung bên dưới (màn gọi, phòng chat, chữ đang soạn) vẫn được
  giữ, chỉ bị che và chặn chạm. App tự khóa khi không chạm vào app hoặc chạy nền quá N phút
  (`effectiveAppLockMinutesProvider`: mức người dùng chọn, không vượt `privacy_policy.idle_lock_minutes` của máy chủ;
  mặc định 30 phút). Trạng thái `inactive` (kéo thanh thông báo, trình chuyển app) không làm khóa. Màn gọi ghi vào
  `activeCallTrackerProvider` nên đang gọi thì không tự khóa.

## Quyền riêng tư lõi 3

- Cài đặt → Xác thực TOTP: xác thực lại, lấy khoá để nhập vào ứng dụng xác thực, xác nhận bằng mã 6 số,
  nhận mã khôi phục một lần; tắt TOTP phải xác thực lại bằng mã (OTP / mã khôi phục), máy chủ báo
  `REAUTH_SECOND_FACTOR_REQUIRED` thì app hỏi lại bằng yếu tố thứ hai. Vân tay chỉ hỗ trợ mở ô nhập, không thay cho
  xác thực lại phía máy chủ. Token chỉ sống trong thao tác hiện tại, không ghi xuống ổ.
- Xóa tài khoản (Quyền riêng tư) phải xác thực lại; token gửi ở `X-Reauth-Token` kèm `X-Device-ID`. Huỷ xác thực
  thì không gọi API xóa.
- Nút **Bí mật 24h** trong phòng mở ô soạn riêng (chỉ chữ); không đi qua draft/outbox. Nhấn **Xem** để
  xác thực lại, mở nội dung tối đa 60 giây hoặc tới hạn máy chủ. Chạy nền đóng nội dung; Android bật
  `FLAG_SECURE` trong lúc xem. Nội dung reveal không đưa vào `ChatMessage` hoặc Drift.
- My Note có cache offline theo tài khoản/máy chủ; máy chủ kiểm chủ sở hữu trên mọi thao tác. Không cho lưu
  tin bí mật vào My Note. Chính sách `who_can_call_me` được lưu và kiểm ở máy chủ.
- Cờ `my_notes`, `secret_messages`, `mfa` từ discovery điều khiển giao diện; máy chủ cũ thiếu cờ thì ẩn.
  Kiểm phần này: `flutter test test/features/mfa test/features/my_notes test/features/call_privacy
  test/features/auth/application/app_lock_timeout_test.dart test/features/auth/presentation/app_lock_gate_overlay_test.dart`.

## Phase M3 Workspace/RBAC/Profile/Settings

- `features/workspace`: gọi API thật `GET /api/v1/workspaces` và `GET /api/v1/rbac/me?workspace_id=...`; UI gate bằng permission code qua `PermissionSet`, không suy từ tên role.
- Active workspace lưu trong secure store bằng `SecureStoreKey.activeWorkspaceId`.
- Khi đổi workspace, app reset runtime scope trong Drift (`workspace_runtime`, `workspace:{id}:runtime`) và tăng generation để rebuild shell/provider phụ thuộc workspace; route chọn workspace dùng `context.go('/')` để reset navigation stack.
- `features/profile`: gọi `GET|PATCH /api/v1/users/me`; avatar chọn bằng camera/gallery qua `image_picker`, upload multipart vào `POST /api/v1/workspaces/{workspace_id}/files`, rồi cập nhật `avatar_url`.
- `features/settings`: lưu theme/language/notification/privacy preview theo session scope local; màn quyền riêng tư dùng session API từ M2 để list/revoke phiên.
- `features/admin_panel`: dòng "Trang quản trị" trong tab Cài đặt chỉ hiện khi `PermissionSet` có `admin.view`. Bấm thì mở trang quản trị ngay trong app (`features/embedded_web`, route `/admin-web`): lấy `runtime.admin_base_url` của discovery (chỉ nhận cùng origin), không có thì `<origin>/admin/`, luôn kèm `?from=app`. Khi có tham số này, nút "Về giao diện chat" của trang quản trị gửi `webtui://chat` và màn tự đóng. Địa chỉ không phải https (máy chủ thử) hoặc nền tảng không có WebView thì mở bằng trình duyệt như trước.
- `features/embedded_web`: màn trang web nhúng (WebView) cho trang quản trị và AutoSocial. Người dùng đăng nhập ngay trong trang (tài khoản của trang đó), app không chuyển token chat sang. Chỉ trang cùng origin và trong tiền tố đường dẫn của trang ở lại trong WebView; liên kết khác mở trình duyệt hệ thống, `javascript:` / `data:` / `file:` / `intent:` bị chặn. Trước khi tạo WebView app gọi `IdeWebSessionCleaner.prepareFor` (dữ liệu WebView của tài khoản khác bị xoá); đăng xuất / đổi tài khoản thì màn đóng rồi toàn bộ dữ liệu WebView bị xoá. Hộp `alert` / `confirm` của trang do app vẽ (tiêu đề nêu tên trang, tối đa 3 hộp / 10 giây). Màn khoá app che thì gỡ WebView khỏi cây. Android: `EmbeddedWebHost` (kênh `webtui/embedded_web_host`) tắt truy cập tệp, nội dung http, cửa sổ phụ, cookie bên thứ ba, nuốt inset thanh trạng thái, nhận tải tệp (báo chưa hỗ trợ) và tiến trình dựng trang chết. `webview_flutter*` chỉ được import ở hai tệp: của IDE và `embedded_web/data/webview_flutter_embedded_view.dart` (`tool/check_architecture.dart`).
- Tab Công việc: ô "AutoSocial" (route `/autosocial`) chỉ hiện ở máy chủ nội bộ VPSTTT có `capabilities.autosocial_web` và `runtime.autosocial_web_url` hợp lệ (https, không trùng tên miền chat / host IDE, không query / fragment); mở web AutoSocial trong màn trang nhúng.
- `features/invoices` (Sổ hoá đơn của Bot Kế toán): ô trong tab Công việc, route `/invoices`, `/invoices/:id`, `/invoice-companies`, `/invoice-sites`; chỉ hiện khi discovery có `capabilities.invoices` và `GET .../invoices/options` trả ít nhất một quyền. Máy chủ kiểm quyền; app chỉ hiện việc có trong `actions` và gửi kèm `version`, máy chủ báo 409 thì tải lại. Tệp tải về lưu bằng bộ lưu tệp của `features/ide_web`. Kiểm phần này: `flutter test test/features/invoices`.
- 403 từ backend được giữ message tiếng Việt trong `FailureKind.forbidden` và hiển thị như lỗi quyền, không map thành lỗi hệ thống chung.

## Flavor Và Base URL

Android có 3 product flavors: `dev`, `staging`, `prod`. Dart entrypoint tương ứng:

```sh
flutter run --flavor dev -t lib/main_dev.dart
flutter run --flavor staging -t lib/main_staging.dart
flutter run --flavor prod -t lib/main_prod.dart
```

Base URL không nằm trong widget. Cấu hình mặc định của cả 3 flavor đều trỏ backend thật `https://chat.vpsttt.com` để các chức năng sử dụng được ngay. Khi cần test backend local, có thể override bằng:

```sh
flutter run --flavor dev -t lib/main_dev.dart --dart-define=WEBTUI_API_BASE_URL=http://10.0.2.2:8080
```

## Kết Nối API Mobile

Flutter chạy native trên Android/iOS không bị chính sách CORS của trình duyệt. Khi app báo không thể kết nối máy chủ, kiểm tra DNS, chứng chỉ HTTPS, firewall và Nginx trước. Base URL production hiện là `https://chat.vpsttt.com`.

```sh
curl -I https://chat.vpsttt.com/ready
sudo ss -lntp | grep -E ':80|:443'
docker compose --env-file .compose.env -f deploy/docker/compose.prod.yml ps
docker compose --env-file .compose.env -f deploy/docker/compose.prod.yml logs --tail=100 nginx
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
```

## Chức Năng Nội Bộ VPSTTT

Tab **Automation** trong màn Kênh và các kênh / phiên bot (`is_automation`) là chức năng nội bộ VPSTTT. App chỉ bật khi
server là `chat.vpsttt.com` **và** `/api/v1/discovery` trả `zone.kind = "vpsttt_internal"` cùng capability
`automation` (`SelfHostedServerDiscovery.automationEnabled`). Mọi server khác (khách tự host), hoặc server cũ không trả
`zone.kind`, đều ẩn tab này và ẩn kênh bot khỏi cả danh sách Tin nhắn. Lệnh "/" gõ trong kênh bot do backend xử lý;
thẻ xác nhận của trợ lý AI trả lời bằng `ok` / `huỷ`.

## Firebase Push Notification

Mobile đăng ký thiết bị với backend qua `POST /api/v1/mobile/devices`. Nếu Firebase đã được cấu hình, app sẽ lấy FCM token và gửi lên backend; nếu chưa có cấu hình Firebase, app vẫn chạy và chỉ đăng ký thiết bị với `push_provider=none`.

Token FCM (và token PushKit VoIP trên iOS) chỉ được lấy khi hệ điều hành đã cho phép thông báo. Chưa cho phép thì máy chủ không đánh thức được app đang tắt, nên cuộc gọi đến không đổ chuông.

Lời mời bật thông báo (`lib/core/notifications/notification_permission_offer.dart`):
- Sau khi đăng nhập và qua hộp Điều khoản, app hiện hộp "Nhận cuộc gọi khi tắt app".
- Hộp hỏi quyền của hệ điều hành chỉ bật khi người dùng bấm "Cho phép".
- Bấm "Để sau" thì 7 ngày sau mời lại.
- Hệ điều hành từ chối thì không mời nữa; người dùng bật lại trong Cài đặt > Thông báo.

iPhone nhận cuộc gọi khi tắt app qua PushKit VoIP, nên máy chủ phải cấu hình APNs (`APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY_BASE64`). Xem `docs/operations/push-notifications.md` của backend.

Có thể cấu hình Firebase bằng native config của FlutterFire, hoặc truyền nhanh bằng `--dart-define`:

```sh
flutter run --flavor prod -t lib/main_prod.dart \
  --dart-define=FIREBASE_PROJECT_ID=your-project-id \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=123456789 \
  --dart-define=FIREBASE_API_KEY=AIza... \
  --dart-define=FIREBASE_ANDROID_APP_ID=1:123456789:android:abc
```

Với iOS, dùng `FIREBASE_IOS_APP_ID` và có thể bổ sung `FIREBASE_IOS_BUNDLE_ID` nếu cần.

## Ranh Giới Phụ Thuộc

- Presentation chỉ gọi controller/use case và design system.
- Dio, Drift, secure storage, Firebase và generated DTO/OpenAPI client không được import trong presentation/widget.
- Repository interface đặt trong domain; implementation nằm trong data.
- Access token giữ trong memory; refresh token đi qua `SecureKeyValueStore`.
- Cache/local data luôn phải có scope tenant như `workspace_id` khi thêm bảng nghiệp vụ.

Chạy rule kiến trúc:

```sh
dart run tool/check_architecture.dart
```

## Lệnh Kiểm Tra

```sh
flutter pub get
dart format --set-exit-if-changed lib test integration_test tool
dart run tool/check_architecture.dart
dart run tool/check_mobile_release.dart
flutter analyze
flutter test
flutter test integration_test/app_smoke_test.dart -d flutter-tester
flutter build apk --debug --flavor dev -t lib/main_dev.dart
```

## Chạy Thử Trên Dev VPS

`vpsttt-app run --device android` (hoặc `--device iphone`) dựng bản Linux của app và mở trong khung điện thoại; xem và
bấm trong IDE ở mục **Màn hình app**. Bản Linux chỉ để chạy thử, không phát hành:

- `linux/` là thư mục nền tảng do `flutter create --platforms=linux .` tạo.
- `dependency_overrides` trong `pubspec.yaml` thay phần Linux của hai gói bằng gói trong `tool/linux_preview/`, vì máy
  dev thiếu GStreamer / libsecret dev và không có dịch vụ kho khoá. Android / iOS vẫn dùng gói thật
  (`test/release/linux_preview_overrides_policy_test.dart` giữ điều này).
  - `audioplayers_linux`: không phát âm thanh.
  - `flutter_secure_storage_linux`: phiên đăng nhập chỉ giữ trong bộ nhớ, tắt hoặc khởi động lại app là phải đăng
    nhập lại. Khoá của kho tin mã hoá cũng mất theo, nên mỗi lần chạy app cất DB cũ sang
    `*.unreadable-<thời điểm>` (giữ tối đa 2 bản) và tạo DB mới.
- Bản chạy thử không kiểm được âm thanh, thông báo đẩy, cuộc gọi, camera. Lúc mở app, nhật ký báo
  `MissingPluginException` của `firebase_messaging` và `flutter_callkit_incoming` (hai gói này không có bản Linux):
  bỏ qua được.
- Lần dựng trước bị lỗi giữa chừng mà lần sau báo `file INSTALL cannot copy file ... /usr/local/...`: xoá `build/linux`
  rồi chạy lại (CMake nhớ sai thư mục cài từ lần lỗi).
- `vpsttt-app` dùng Flutter của công cụ, có thể khác bản CI (`FLUTTER_VERSION` trong `.github/workflows/mobile.yml`)
  nên chạy xong `pubspec.lock` có thể đổi vài gói đi kèm SDK. Không commit thay đổi đó: `git checkout -- pubspec.lock`.

## Android Packaging M11

- Workflow `.github/workflows/mobile.yml` chạy format, architecture/release check,
  analyze, unit/widget test, integration smoke test và debug APK.
- Job release chỉ build signed AAB/APK khi có đủ secret
  `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
  `ANDROID_KEY_PASSWORD` cùng biến Firebase/privacy production bắt buộc.
- Release artifact có APK, AAB, native debug symbols, SHA-256 checksum và
  `mobile-release-manifest.json`.
- Smoke test `integration_test/app_smoke_test.dart` chạy bằng
  `flutter test integration_test/app_smoke_test.dart -d flutter-tester` (không
  cần emulator/thiết bị); CI chạy lệnh này trong job `verify`.
- Hướng dẫn vận hành: `docs/android-internal-distribution.md`.
- Checklist security/privacy: `docs/release-security-checklist.md`.
- Device matrix M10/M11: `docs/android-device-matrix.md`.
- Play Console readiness: `docs/google-play-readiness.md`.
- Google Play + App Store readiness và mô hình push self-hosted:
  `docs/store-release-readiness.md`.
- Privacy policy draft: `docs/privacy-policy-draft.md`.
- Android direct download plan: `docs/android-direct-download-plan.md`.
- Static download page source trong companion repository:
  `../webtui-chat-portal/download/index.html`.

## Reference UI

Mẫu giao diện đã chốt mô tả tại
`docs/design/mobile/references/mobile-ui-reference.md`. Phase M1
dựng shell và design tokens; Phase M2 thêm auth/session foundation và login
entrypoint, chưa phụ thuộc backend/mock production trong widget test.



## Tin nhắn nâng cao

App đọc thẻ bot bản 1 và bản 2 (biểu đồ, sơ đồ, kế hoạch, bảng, biểu mẫu).
Nút callback và gửi biểu mẫu chỉ hoạt động khi máy chủ công bố `rich_cards_v2`;
máy chủ cũ vẫn hiển thị nội dung tin thường khi thẻ không hợp lệ. Xác nhận phê duyệt
cần máy chủ có API phê duyệt tương ứng.

Tin đang chạy dần nhận `MessageDelta`, bỏ đoạn trùng và tải lại khi thiếu thứ tự.
Kết quả cuối là tin đầy đủ. Nút xem lời chép phụ thuộc khả năng `transcription`
của máy chủ. Lịch sử ghi chú/bảng trắng hỗ trợ xem trước và khôi phục; xung đột
với người sửa khác được báo để tải lại, không âm thầm ghi đè.

## Đăng nhập và quản lý thiết bị

- Tính năng QR, duyệt thiết bị và xác minh email theo capability của máy chủ, không theo tên miền cố định.
- Quét mã đăng nhập máy tính trong Cài đặt; chỉ xác nhận mã cùng máy chủ đang dùng. Màn xác nhận
  hiển thị thiết bị, địa chỉ IP và thời điểm yêu cầu trước khi đồng ý hoặc từ chối.
- Phiên chờ duyệt chỉ xem trạng thái duyệt hoặc đăng xuất. Sau khi được duyệt, ứng dụng lấy phiên
  mới rồi tải workspace. Có nhiều workspace thì người dùng chọn trước khi vào hộp thư.
- Link `/invite/:token` giữ đích qua bước đăng nhập và có màn nhận lời mời rõ ràng.
- Xác minh email có đếm thời gian gửi lại; mã hết hạn hoặc bị khoá cần gửi lại mã mới.
- Danh sách phiên dùng `is_current` để nhận diện máy đang dùng; thu hồi máy khác không đăng xuất máy này.
  Khi phiên hiện tại bị thu hồi hoặc refresh bị từ chối, ứng dụng dọn dữ liệu phiên trước khi về đăng nhập.
- Hồ sơ hiển thị chức danh, phòng ban, nơi làm và ngày vào công ty khi máy chủ cung cấp.

## Hiển thị tên và ảnh người gửi trong nhóm

Tin nhắn nhóm hiển thị đúng người gửi, kể cả thành viên đã rời phòng; hội thoại trực tiếp giữ cách hiển thị hiện có.

### Công việc trong phòng

Tab Công việc có danh sách Việc của tôi và bộ lọc giao cho tôi / tôi giao / quá hạn. Trong phòng, người tạo và quản lý phòng được sửa hoặc xoá; người được giao được cập nhật trạng thái. Máy chủ vẫn kiểm tra quyền cho từng thao tác.

### Bảng trắng dùng chung

Bảng trắng dùng tài liệu schema 2 chung với web, có hình học, nét vẽ, chữ và biểu tượng. Lưu tuần tự, giữ đối tượng chưa hỗ trợ chỉnh sửa và thông báo lỗi lưu; người dùng có thể thử lại.

### Phiếu hỗ trợ khách hàng

Mục phiếu hỗ trợ có danh sách, chi tiết, phản hồi và ảnh đính kèm, đồng bộ thay đổi qua kết nối thời gian thực. App hiển thị hành động theo quyền; máy chủ kiểm tra quyền cho mọi thao tác.

