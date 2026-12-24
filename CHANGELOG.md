# Nhật ký thay đổi

Mỗi lần sửa (mỗi Pull Request): tăng VERSION (sửa lỗi → số cuối, tính năng → số giữa) và thêm đúng một mục mới ở đầu
danh sách, theo mẫu bên dưới. Hàng chờ gộp tự đổi sang số kế tiếp khi hai nhánh cùng lấy một số.

## 1.96.0 · 24/12/2026
### Chạm vào ảnh chờ gửi để xem lớn trước khi gửi
- Ảnh đã chọn trong ô soạn tin nay chạm vào là xem được bản lớn: chụm hai ngón để phóng to, vuốt ngang để sang ảnh chờ gửi khác.
- Nút × gỡ ảnh và nút gửi lại khi lỗi vẫn ở chỗ cũ, chạm vào không mở ảnh.

## 1.95.1 · 24/12/2026
### Ảnh hoá đơn gửi cho Bot Kế toán nét hơn
- Chụp ảnh hoặc chọn ảnh trong phòng Bot Kế toán thì app gửi ảnh rộng tới 2400 điểm ảnh, nét như "Quét tài liệu", để bot đọc đúng chữ số
  nhỏ. Trước đây ảnh bị thu còn 1600 điểm ảnh như ảnh thường.
- Ảnh gửi ở các phòng khác giữ cỡ cũ cho nhẹ.

## 1.95.0 · 23/12/2026
### Tin nhắn tệp kiểu Zalo, lưu tệp về máy bằng một nút
- Tệp gửi trong chat (PDF, Word, Excel, PowerPoint, zip...) hiện thành thẻ gọn: trang giấy in đuôi tệp, mỗi loại một màu,
  tên tệp tối đa hai dòng, dung lượng. Tin của mình và của người khác cùng một kiểu thẻ.
- Chạm thẻ để mở tệp. Nút vuông ở góc phải để lưu về máy: Android 10 trở lên lưu vào thư mục Tải về, iPhone mở bảng chia
  sẻ để chọn "Lưu vào Tệp", Android cũ hơn mở bằng ứng dụng khác để lưu.
- Thẻ ghi phần trăm khi đang gửi hoặc đang tải về. Rời phòng chat giữa chừng thì tệp vẫn được lưu xong.
- Cảm xúc nay hiện cả dưới tin chỉ có tệp hoặc ảnh (trước đây app không hiện).
- Ô tệp chờ gửi trong ô soạn tin và tệp trong Ghi chú dùng cùng kiểu này.

## 1.94.0 · 22/12/2026
### Sổ hoá đơn: xem lại hoá đơn đã gửi cho Bot Kế toán
- Tab Công việc có ô "Sổ hoá đơn": nhân viên xem hoá đơn mình đã gửi cho Bot Kế toán, kế toán xem được tất cả. Số trên ô
  là số hoá đơn đang chờ kế toán.
- Tìm theo bên bán, số hoá đơn, mã số thuế; lọc theo tình trạng, tháng, công ty, người gửi.
- Mở một hoá đơn thấy đang vướng gì, tiền hàng, thuế, tổng tiền và lệch bao nhiêu, tệp gốc, ảnh chụp trang, thư gửi tới,
  từng bước bot đã làm. Thêm được ghi chú, cho bot chạy lại hoặc bỏ hoá đơn.
- Kế toán sửa số liệu rồi nhận vào sổ, ghi hoá đơn dịch vụ số, ghép hoá đơn trong thư vào yêu cầu đang chờ, khai công ty,
  gỡ trang bot đang được tự gửi, tải gộp tệp theo tháng.
- Thẻ của bot có nút mở thẳng hoá đơn trong sổ. Ảnh, tệp kèm tin có thẻ nay hiện dưới thẻ (trước đây app bỏ qua).
- Dòng Bot Kế toán trong Tin nhắn hiện số chưa đọc và câu cuối như một chat riêng.
- Ô chỉ hiện khi máy chủ công ty có Bot Kế toán (máy chủ bản 1.92.0 trở lên), quản trị đã bật và bạn được cấp quyền.

## 1.93.0 · 16/12/2026
### Thêm hai bộ nhãn dán động: Bông và Mèo Tũn
- Bảng nhãn dán có hàng nút chọn bộ: "Mèo Cam", "Bông", "Mèo Tũn". Hai bộ mới mỗi bộ 24 hình động, câu chữ vẽ sẵn trong
  hình. Gửi xong mở lại, bảng vẫn ở bộ vừa dùng.
- Máy bật "Giảm chuyển động" thì nhãn dán động hiện thành hình đứng yên.
- Cần máy chủ bản 1.89.0 trở lên: máy chủ cũ hơn sẽ từ chối nhãn dán của hai bộ mới (bộ "Mèo Cam" vẫn gửi bình thường).

## 1.92.0 · 16/12/2026
### Vuốt để trả lời, nhãn dán, gửi vị trí và trạng thái "Bận"
- Vuốt một tin sang trái để trả lời ngay tin đó (rung nhẹ khi kéo đủ xa). Không áp dụng khi đang chọn nhiều tin, tin đã
  xoá, khung chat không gửi được hoặc nhóm chỉ cho trưởng nhóm, phó nhóm nhắn.
- Nhãn dán: nút nhãn dán cạnh nút biểu cảm trong ô soạn tin, bộ "Mèo Cam" 16 hình, chạm là gửi. Tin nhãn dán hiện thành
  hình lớn.
- Gửi vị trí: mục "Vị trí" trong ô soạn tin hỏi quyền vị trí lúc bấm, lấy vị trí hiện tại và chỉ gửi khi bấm "Gửi vị
  trí này". Thẻ vị trí có nút mở bản đồ. App không lấy vị trí khi chạy nền. Danh sách hội thoại, dòng "Đang trả lời",
  thread và tin ghim ghi gọn "Vị trí" thay cho đường dẫn bản đồ dài.
- Trạng thái Bận: Hồ sơ → Trạng thái, chọn Bận 30 phút / 1 giờ / hết hôm nay / tới khi tắt, kèm ghi chú (tối đa 80 ký
  tự). Người khác thấy chấm đỏ và dòng "Bận · ghi chú · tới HH:mm" ở đầu chat, danh bạ, danh sách thành viên nhóm
  (nhãn "Trưởng nhóm" / "Phó nhóm" vẫn ở cạnh tên); tới giờ thì tự hết. Bận của người lâu không mở tổ chức này không
  còn tự mất sau nửa phút.
- Các tính năng này chỉ hiện khi máy chủ hỗ trợ (máy chủ bản 1.88.0); chat mã hoá đầu cuối không có nhãn dán và vị
  trí. Mất mạng hoặc chưa chắc đã gửi được thì app báo rõ, không tự gửi lại.
- Quyền mới: vị trí khi đang dùng app (Android: vị trí gần đúng và chính xác; iPhone: "Khi dùng app"). Trước khi phát
  hành cần cập nhật khai báo Data safety (Google Play) và nhãn quyền riêng tư (App Store).

## 1.91.0 · 16/12/2026
### Tự báo lỗi khi app sập và Thông báo công ty có nút "Đã đọc và xác nhận"
- App tự ghi lỗi và lần sập (cả lỗi lúc mở app, lỗi khi đang nhận thông báo hay cuộc gọi lúc app chạy nền) rồi gửi cho
  quản trị công ty ở lần mở sau. Quản trị xem trong trang quản trị, mục "Lỗi ứng dụng". Gửi: loại lỗi, vị trí lỗi trong
  mã, tên màn hình, phiên bản app và hệ điều hành, gắn với tài khoản gặp lỗi. Số điện thoại, email, đường link, tên tệp
  và mã bí mật được che trước khi lưu. Chưa gửi dòng máy và số bản dựng. Ảnh không tải được (mất mạng) không bị tính
  là lỗi app.
- Báo lỗi chỉ gửi bằng đúng tài khoản và máy chủ đã gặp lỗi; đăng xuất hoặc xoá tài khoản thì xoá báo lỗi đang chờ của
  máy chủ đó. Lỗi trùng chỉ tăng số lần; giữ tối đa 50 báo cáo chờ gửi, trong 7 ngày.
- Cài đặt có công tắc "Tự gửi báo lỗi cho quản trị công ty" (mặc định bật). Tắt thì không ghi và xoá báo lỗi đang chờ.
- Thông báo công ty (Công việc → Thông báo công ty): danh sách "Tất cả" / "Cần xử lý", số bài chờ xử lý trên ô. Mở bài
  là tính đã đọc; bài cần xác nhận có nút "Đã đọc và xác nhận". Bấm thông báo đẩy thì mở thẳng bài. Mở một bài rồi
  quay lại vẫn ở đúng chỗ đang xem trong danh sách; mất mạng rồi có lại thì danh sách và số chờ xử lý tự cập nhật.
- Người đăng bài (quyền quản lý thông báo) xem tiến độ đã đọc / đã xác nhận, lọc người nhận, nhắc người chưa đọc hoặc
  chưa xác nhận (mỗi giờ một lần), thu hồi bài. Bài đã thu hồi: người nhận chỉ còn thấy tiêu đề, người đăng vẫn xem
  lại được nội dung. Tiến độ chỉ ghi 100% khi mọi người đã xong. Soạn bài mới vẫn làm trên web.
- Chỉ hiện khi máy chủ đã có hai tính năng này (máy chủ bản 1.86.0 và 1.87.0). Trước khi phát hành: khai thêm "Dữ liệu
  sự cố" (Crash logs) trong Data safety (Google Play) và nhãn quyền riêng tư (App Store); tệp khai báo iPhone đã thêm.

## 1.90.0 · 16/12/2026
### Quản lý nhóm trong app và danh sách cuộc gọi (cả gọi nhỡ)
- Thông tin nhóm: đổi tên nhóm (1–100 ký tự) và công tắc "Chỉ trưởng nhóm, phó nhóm được nhắn". Cạnh tên thành viên có
  nhãn "Trưởng nhóm" / "Phó nhóm". Bấm vào thành viên: đặt / bỏ phó nhóm, mời ra khỏi nhóm (hỏi lại trước). Mục nào hiện
  ra theo quyền máy chủ trả về; máy chủ kiểm lại ở mỗi lần làm.
- Nhóm bật "chỉ trưởng nhóm, phó nhóm được nhắn": thành viên khác thấy dòng báo thay cho ô soạn tin (đổi qua lại mờ
  dần, chữ đang gõ còn nguyên), không gọi cả nhóm, mở phòng thoại hay tạo lịch họp được. Tin đang chờ gửi bị máy chủ từ
  chối vì chế độ này thì dừng, không tự gửi lại.
- Bị mời ra khỏi nhóm: app báo "Bạn đã được mời ra khỏi nhóm …", đóng phòng chat đang mở và bỏ nhóm khỏi danh sách.
- Danh bạ có thêm tab "Cuộc gọi": cuộc gọi đi, đến, nhỡ, từ chối, cả cuộc gọi nhóm; lọc "Gọi nhỡ", tìm theo tên, tải thêm
  cuộc gọi cũ. Gọi nhỡ hiện màu đỏ. Cuộc gọi 1-1 có nút gọi lại thoại / video (không có với cuộc gọi nhóm hay tài khoản
  đã xoá).
- Các phần này chỉ hiện khi máy chủ đã có quản lý nhóm và lịch sử cuộc gọi (máy chủ bản 1.84.0 và 1.85.0).

## 1.89.0 · 16/12/2026
### iPhone: gửi ảnh, tệp, liên kết từ app khác vào chat
- Bảng Chia sẻ của iPhone có mục "WebTUI Chat" (Android đã có từ trước)
  Đang xem ảnh, video, tệp hay trang web ở app khác, bấm Chia sẻ rồi chọn WebTUI Chat: app mở ra để chọn cuộc trò chuyện
  và gửi. Mỗi lần nhận tối đa 20 mục; có mục không đọc được thì báo rõ trước khi chuyển sang app. Ảnh HEIC của iPhone
  được đổi sang JPEG (cạnh dài tối đa 4096 điểm ảnh) để máy nào cũng xem được. iPhone không cho tự mở app thì nội dung
  được giữ sẵn trong 24 giờ: mở WebTUI Chat là chọn nơi gửi được ngay.
- Đang ở màn đăng nhập mà chia sẻ vào app: đăng nhập xong là hiện bảng chọn nơi gửi
  iPhone: kể cả khi app bị tắt giữa chừng (trong 24 giờ). Android: khi app chưa bị tắt; trước đây nội dung mất mà không
  báo gì. Android mở một liên kết của app thì liên kết đó không còn bị coi là nội dung cần chia sẻ.
- Mục này chỉ có trong bản phát hành sau khi làm xong phần chuẩn bị bên Apple
  Các bước ở `docs/ios-testflight-release.md` mục 1.5. Chưa làm thì bản TestFlight / App Store vẫn dựng và chạy như cũ.
- Yêu cầu gộp đụng mã iPhone được dựng thử trên máy macOS
  Lỗi biên dịch lộ ra ngay lúc kiểm, không phải đợi tới lúc gắn thẻ phát hành.

## 1.88.0 · 16/12/2026
### App theo kịp web: xem ai đã xem tin, ghim / ẩn đồng bộ mọi máy, danh sách hẹn giờ và lời nhắc
- Nhấn giữ một tin mình đã gửi → "Ai đã xem": danh sách người đã xem, đã nhận và chưa nhận. Không có với tin đang gửi,
  gửi lỗi, đã thu hồi hay tin bí mật. Máy chủ chưa có tính năng này thì app báo rõ.
- Ghim, ẩn và xoá hội thoại nay lưu trên máy chủ nên giống nhau trên mọi máy (app, web) của bạn. Lần đầu mở bản này,
  ghim / ẩn cũ chỉ lưu trên máy được đẩy lên máy chủ (không đè ghim đã có trên máy chủ). Hội thoại đã ẩn hiện lại khi
  có tin mới. Tối đa 5 hội thoại ghim. Mất mạng thì app báo chưa lưu được và trả về như cũ. Máy chủ cũ chưa có tính
  năng này thì ghim / ẩn vẫn lưu trên máy như trước.
- Hẹn giờ gửi có thêm "Chọn ngày giờ…" (sau hiện tại ít nhất 1 phút, tối đa 365 ngày tới); hẹn xong có nút "Xem".
- Màn mới "Hẹn giờ & nhắc" (Công việc → Hẹn giờ & nhắc): tin hẹn giờ đang chờ hoặc gửi lỗi và các lời nhắc, ghi rõ
  "Hẹn lúc" / "Nhắc lúc" và nơi gửi; huỷ tin hẹn giờ, xoá lời nhắc (hỏi lại trước khi làm). Tin trong chat mã hoá đầu
  cuối chỉ hiện "Tin mã hoá".

## 1.87.0 · 16/12/2026
### Họp trong app: xem được màn hình người khác đang chia sẻ
- Có người chia sẻ màn hình trong cuộc họp (thường từ máy tính) thì app hiện màn hình đó ở khung lớn phía trên
  Hình vừa khung, không cắt mép; người tham gia thu nhỏ thành một dải bên dưới. Chụm hai ngón để phóng to, chạm hai lần để
  về cỡ gốc. Chưa có hình thì hiện "Đang tải màn hình của …".
- Nút xem toàn màn hình, xoay ngang để đọc chữ nhỏ dễ hơn
  Người kia dừng chia sẻ hoặc rời họp thì app tự thoát toàn màn hình và quay về lưới người tham gia như cũ.
- Nhiều người cùng chia sẻ: app hiện màn hình của người mới chia sẻ nhất, có hàng chọn để chuyển sang xem người khác.

## 1.85.1 · 14/12/2026
### Sửa lỗi
- VPSTTT IDE: quét Face ID / vân tay sai nhiều lần thì nút "Thử lại" dùng được trở lại
  Trước đây quét sai khoảng 5 lần, điện thoại tạm khoá Face ID / vân tay. Màn mở IDE chỉ nhận quét khuôn mặt / vân tay
  nên bấm "Thử lại" không hiện khung quét nữa, chỉ báo lại "Chưa xác nhận được". Nay bấm "Thử lại" lúc đang tạm khoá,
  app hỏi mật mã máy để điện thoại mở lại Face ID / vân tay, rồi hiện ngay khung quét. Mật mã máy chỉ dùng để mở lại
  Face ID, không đủ để vào IDE: vẫn phải quét đúng khuôn mặt / vân tay. Phiên IDE giữ nguyên, không phải đăng nhập lại.

## 1.85.0 · 14/12/2026
### Mã hoá dữ liệu lưu trên điện thoại: kho tin, nháp, hàng chờ gửi và tệp đã tải
- Kho tin trên máy (tin đã tải, nháp, hàng chờ gửi...) nay được mã hoá (SQLite3MultipleCiphers, ChaCha20-Poly1305).
  Khoá 32 byte ngẫu nhiên nằm trong kho khoá của máy (iPhone: Keychain chỉ máy này; Android: Keystore, ở vùng riêng
  tách khỏi phiên đăng nhập), không theo bản sao lưu sang máy khác. Android 12 trở lên: dữ liệu của app cũng không được
  chép khi sao lưu hay chuyển dữ liệu sang máy mới. Ai chép được thư mục dữ liệu của app (bản sao lưu, công cụ đọc bộ
  nhớ máy) mà không lấy được khoá trong kho khoá của máy thì không đọc được kho tin.
- Lần đầu mở bản này, kho tin cũ được chuyển sang dạng mã hoá: chép sang tệp mới, kiểm toàn vẹn và số dòng từng bảng
  rồi mới thay tệp cũ, nên không mất tin, nháp hay hàng chờ gửi; bị tắt giữa chừng, máy bận, đầy bộ nhớ hay tệp mới
  chép ra bị lỗi thì giữ nguyên kho cũ và lần sau làm lại. Kho tin cũ bị hỏng không chuyển được thì được cất riêng
  (vẫn ở dạng chưa mã hoá) và app tạo kho mới.
- Đọc kho khoá của máy bị lỗi thì app báo lỗi và thử lại lần sau, không xoá kho tin. Riêng Android: 3 lần mở app liên
  tiếp vẫn không đọc được khoá (kho khoá của máy hỏng) thì xử lý như mất khoá (xem dưới). Mở kho tin lỗi (máy bận, đầy
  bộ nhớ...) thì app không nhớ lỗi: lần đọc / ghi kho tin kế tiếp sau 5 giây sẽ mở lại (thời gian chờ giãn dần tới
  mỗi phút một lần), không phải tắt app.
- Ảnh, video, ghi âm, tệp đã tải lưu trên máy ở dạng mã hoá. Trong lúc app chạy, tệp vừa mở (để phát hoặc mở bằng app
  khác) còn ở dạng thường trong thư mục tạm riêng của app; bị xoá sau 1 giờ không dùng (app kiểm mỗi 15 phút khi đang
  mở và khi trở lại từ nền), khi tổng vượt 512 MB (xoá tệp cũ nhất; tệp vừa mở trong 15 phút không bị xoá vì dung
  lượng, nên video hay tệp lớn hơn 512 MB vẫn mở được), khi mở lại app và khi đăng xuất. Tệp đang mở bằng
  app khác quá 1 giờ có thể bị xoá: khi đó mở lại tệp từ app. Video tải sẵn ở nền không để lại bản thường. Tệp chưa mã
  hoá của bản cũ bị xoá ở lần dọn đầu tiên, cần thì app tải lại.
- Ảnh đại diện đã cắt được xoá ngay sau khi tải lên; video đã nén chờ gửi còn sót được xoá khi mở app.
- Đổi so với trước: tệp chia sẻ (mục Công việc) và âm thanh giải từ ghi âm không còn giữ qua các lần mở app, mở lại thì
  tải lại. Nếu khoá trong kho khoá của máy mất hẳn (ví dụ khôi phục sang máy mới) thì kho tin cũ không đọc được nữa: tệp
  được cất riêng (giữ tối đa 2 bản), app tạo kho mới và tải lại từ máy chủ; hàng chờ gửi chưa kịp gửi lúc đó bị mất.
- Còn lại: ghi âm vừa thu chờ gửi vẫn nằm ở dạng thường trong thư mục tạm của app cho tới khi hệ điều hành dọn (hàng chờ
  gửi cần tệp này để gửi lại).
- Đây chưa phải mã hoá đầu cuối: máy chủ vẫn đọc được nội dung tin. Mã hoá đầu cuối làm ở các bước sau.

## 1.84.0 · 08/12/2026
### Lõi mã hoá đầu cuối cho app (chưa bật cho người dùng)
- Thêm phần lõi mã hoá đầu cuối viết bằng Dart (`lib/features/e2ee/crypto`): tạo và kiểm khoá, ký / kiểm chữ ký
  Ed25519, trao khoá cho từng máy bằng HPKE, mã hoá tin và tệp bằng AES-256-GCM, danh sách máy, nhật ký thành viên,
  đợt khoá, sao lưu khoá, gói lịch sử, mã khôi phục, ghép máy bằng QR và mã an toàn.
- Lõi phải khớp từng byte với bản chuẩn: qua dữ liệu thử chính thức của RFC 8032 (Ed25519), RFC 9180 (HPKE) và bộ dữ
  liệu thử mã hoá đầu cuối v1 gồm các ca đúng và 160 ca tấn công (sửa byte, giả chữ ký, tráo khoá, trả dữ liệu cũ,
  khoá / chữ ký có thành phần bậc thấp, chữ ký có R là điểm đơn vị...). Luật kiểm chữ ký chặt hơn RFC 8032 để app, web
  và máy chủ cùng một kết luận với cùng một chữ ký.
- Khoá chủ của một người đổi luôn báo lỗi riêng (để giao diện buộc hỏi người dùng so lại mã an toàn), khoá sai độ dài
  bị từ chối, và các hàm chỉ để sinh dữ liệu thử (tự chọn nonce, khoá tạm) tách sang `testing.dart`: mã chạy thật chỉ
  dùng được hàm tự sinh ngẫu nhiên. Kiểm chữ ký Ed25519 luôn qua lõi, không gọi thẳng hàm của thư viện (hàm này nhận
  nhầm một số chữ ký giả; đã có test giữ chặt).
- Hàm tra khoá máy do phần gọi truyền vào bị lỗi thì lõi báo "không khớp" như bản chuẩn; ghép máy bằng QR chỉ nhận
  khoá dùng chung đúng 32 byte ở mọi bước.
- Thêm gói `cryptography` 2.9.0, ghim đúng bản.
- Chưa có màn hình hay thay đổi cách nhắn tin: người dùng chưa thấy gì khác. Phần nối vào chat làm ở bước sau.

## 1.82.0 · 08/12/2026
### VPSTTT IDE: vào nhanh hơn (tải sẵn trang, giữ trang khi rời màn), xem số liệu từng lần vào
- Bấm ô VPSTTT IDE: trang IDE bắt đầu tải ngay trong lúc hộp Face ID / vân tay đang hiện, thay vì chờ quét xong mới
  tải. Huỷ quét thì trang đang tải (kể cả trang đã tải sẵn trên Wi-Fi) bị đóng ngay.
- Đang dùng Wi-Fi và tài khoản có quyền IDE: khoảng 3 giây sau khi mở app (hoặc quay lại app), app tải sẵn trang IDE ở
  nền. Bấm vào IDE chỉ còn quét Face ID và chờ IDE khởi động. Dùng dữ liệu di động thì không tải sẵn. Mỗi lần tải sẵn
  tính là một lượt mở IDE trên máy chủ, nên hai lần cách nhau ít nhất 10 phút; không ai vào trong 10 phút thì trang
  tải sẵn tự đóng.
- Trang tải sẵn KHÔNG tự đăng nhập: lệnh đăng nhập nhanh của trang chờ tới khi bạn mở màn IDE (dùng luôn lần quét Face ID
  ở ô IDE, không hỏi thêm). Chờ quá 90 giây thì huỷ, lúc vào trang tự xin lại. Đăng xuất, mất quyền IDE, đổi tài khoản
  hay phiên chat kết thúc thì trang tải sẵn bị đóng và dọn như trang thường.
- Rời màn IDE (về app) thì trang IDE vẫn được giữ, vào lại hiện ngay, không mở lượt mới.
- "Đăng nhập lại bằng mật khẩu" nay chỉ xoá phiên đăng nhập (cookie, dữ liệu trang), giữ lại tệp giao diện IDE đã tải
  về máy. Đăng xuất, mất quyền, đổi tài khoản, hoặc máy vừa thêm khuôn mặt / vân tay vẫn xoá sạch như trước.
- Giữ lâu dòng chữ trên màn đang mở IDE để xem số liệu: lần tải gần nhất (tệp qua mạng / lấy sẵn trên máy, dung lượng,
  thời gian) và 20 lần vào gần đây (mở mới / tải sẵn / dùng lại trang cũ, vì sao trang trước bị đóng, thời gian từng
  chặng). Số liệu chỉ nằm trên máy tới khi tắt app hoặc đăng xuất, không gửi đi đâu.

## 1.81.3 · 08/12/2026
### iPhone: nhận cuộc gọi khi app đang tắt không còn bị trắng màn hình
- Lỗi: app đã tắt hẳn, có người gọi tới lúc iPhone đang khoá. iPhone mở app ở nền để đổ chuông, nhưng lúc máy khoá thì
  dữ liệu đăng nhập lưu trong máy chưa đọc được. Bước mở app gặp lỗi đó là dừng hẳn, không bao giờ vẽ màn hình: bấm
  Nghe, mở khoá, vào app chỉ thấy màn trắng (tới khi tắt hẳn app), người gọi vẫn nghe đổ chuông. Cuộc gọi tới lúc máy
  khoá mà không nghe cũng làm lần mở app sau bị trắng.
- Nay app chờ máy mở khoá rồi mới đọc dữ liệu đăng nhập. Mở khoá xong app hiện bình thường và vào cuộc gọi đã bấm Nghe
  (nếu người gọi chưa tắt máy).
- Bấm Nghe trước khi app kịp sẵn sàng (iPhone không giữ lại lần bấm này): app đọc lại từ cuộc gọi đang có trên máy nên
  vẫn vào cuộc gọi.
- App đang chạy nền, bấm Nghe / Từ chối trên màn khoá: app chờ mở khoá rồi mới báo máy chủ. Trước đây app thử lại 4 lần
  trong khoảng 75 giây rồi thôi, mở khoá muộn hơn thì cuộc gọi không nối.
- Lỗi khác khi đọc dữ liệu lúc mở app (cả Android): hiện màn "Chưa mở được ứng dụng" có nút Thử lại, tự thử lại khi
  quay lại app, thay vì màn trắng.
- Chưa đổi: máy còn khoá thì app chưa nối được cuộc gọi, phải mở khoá máy, vì dữ liệu đăng nhập vẫn chỉ đọc được khi máy
  mở khoá.

## 1.81.2 · 08/12/2026
### iPhone: không còn bị bắt đăng nhập lại VPSTTT IDE bằng mật khẩu + mã 2 lớp khi khoá Face ID vẫn tốt
- Trước khi dùng khoá Face ID của VPSTTT IDE, app so "dấu Face ID" của máy với dấu lưu lúc tạo khoá. iOS (nhất là từ
  iOS 18) đôi khi tự đổi dấu này dù không ai thêm / xoá khuôn mặt. App coi đó là khoá hỏng, bỏ khoá mà không thử. Lần
  vào IDE sau (thường sau 8 tiếng, khi phiên IDE hết hạn) phải nhập lại mật khẩu + mã 2 lớp rồi bật lại Face ID.
- Nay dấu lệch hoặc mất thì app vẫn hỏi Face ID như thường rồi ký thử bằng chính khoá trong chip bảo mật: ký được thì
  giữ khoá và cập nhật dấu mới. Chỉ khi chip từ chối (đã thêm / xoá khuôn mặt, vân tay thật) mới báo khoá hết hiệu lực.
- Quét không nhận ra mặt, Face ID bị khoá tạm vì sai nhiều lần, máy vừa khoá màn hình: báo lỗi tạm, giữ khoá (trước
  đây có thể bị coi là khoá hỏng).
- Khoá tạo từ bản này được đánh dấu là khoá chỉ mở bằng sinh trắc học, để lỡ mất dấu Face ID đã lưu vẫn không phải bật
  lại. Khoá rất cũ (nhận cả mật mã máy) vẫn phải bật lại như trước.

## 1.81.1 · 07/12/2026
### Sửa test làm hỏng bản dựng TestFlight; ghi bù thay đổi của 1.79.1
- Test "huỷ lúc trang đang tải" kết thúc khi hẹn giờ 15 giây của màn chờ còn chạy (trang được giữ chạy ngầm để vào lại
  nhanh, đúng thiết kế). Flutter 3.44.9 của máy dựng coi đó là lỗi nên dừng bản dựng tag `mobile-v1.0.28`. Test nay chờ
  hẹn giờ hết rồi mới xong. App không đổi gì.
- Ghi bù 1.79.1 (PR #142, mục nhật ký bị mất khi gộp tay):
  - Khoá Face ID / vân tay cũ chỉ bị xoá khi khoá mới đã đăng nhập được. Trước đây bật lại hỏng giữa chừng (ví dụ gõ
    sai mã 2 lớp) làm mất khoá cũ, phải đăng nhập lại bằng mật khẩu.
  - Hộp hỏi tạo khoá giữ máy nói rõ "vào lại VPSTTT IDE trong 10 phút mà không phải quét Face ID" (Android: "vân tay /
    khuôn mặt"), nút "Cho phép".

## 1.81.0 · 07/12/2026
### VPSTTT IDE: màn đang mở kiểu cửa sổ lệnh, chữ chạy như terminal
- Màn chờ khi vào VPSTTT IDE đổi thành một cửa sổ lệnh tối: dòng lệnh `vpsttt ide open` tự gõ ra từng chữ, rồi các bước
  hiện lần lượt như máy đang chạy: "Kết nối máy chủ" (vòng chấm xoay, xong thì có dấu ✓ và thời gian thật đã mất), rồi
  "Tải không gian làm việc" với thanh ô vuông chạy theo tiến độ tải trang thật và số phần trăm.
- Bước kết nối chỉ báo xong khi máy chủ đã trả lời thật, không giả vờ xong trước.
- Nền quầng sáng của màn này và lớp khoá Face ID làm mềm hơn (mờ dần nhiều nấc, nền đặc) để hai màn nối nhau liền mạch.
- Máy bật giảm chuyển động: hiện đủ chữ ngay, không chạy hiệu ứng. Trình đọc màn hình chỉ đọc câu bước gọn.

## 1.80.0 · 07/12/2026
### VPSTTT IDE: màn đang mở mới có hiệu ứng tải, không còn màn trắng
- Trước đây vào VPSTTT IDE thì app hiện ngay khung trang còn trống (màn trắng / đen) trong lúc trang tải. Nay app hiện
  **màn đang mở**: biểu tượng VPSTTT IDE đứng đúng chỗ của lớp mở khoá Face ID (chuyển màn liền mạch), quanh biểu tượng
  là vòng xoay, bóng biểu tượng sáng lên rồi dịu xuống; dưới là câu bước ("Đang kết nối máy chủ…", rồi "Đang tải không
  gian làm việc…") và thanh tiến độ đi theo tiến độ tải thật của trang. Có nút "Huỷ" để quay lại.
- Màn này che trang tới khi trang IDE tải xong rồi mờ dần để lộ trang. Trang không báo tải xong thì sau 15 giây màn vẫn
  tự bỏ, không bị kẹt. Nút tròn quay lại app chỉ hiện khi trang đã hiện.
- Máy bật giảm chuyển động: vòng đứng yên, thanh tiến độ không chạy hiệu ứng, màn bỏ ngay không mờ dần.
- Màn lỗi / chờ đăng nhập / đã tắt giữ như cũ.

## 1.79.0 · 07/12/2026
### Tin nhắn kiểu Zalo / Telegram: vạch tin chưa đọc, nhắc tên có @All, xem trước liên kết, chọn nhiều tin, xoá ở phía mình
- **Tin chưa đọc**: mở phòng chat tại vạch "Tin nhắn chưa đọc" đặt trước tin chưa đọc đầu tiên. Nút nổi "↓" về tin mới
  nhất (kèm số tin mới), nút "@" nhảy lần lượt tới các tin nhắc tên mình chưa xem. Đang đọc tin cũ thì tin mới tới không
  kéo màn hình xuống, chỉ cộng số ở nút "↓"; tự gửi tin thì về cuối như cũ.
- **Nhắc tên**: gõ "@" trong ô soạn hiện danh sách thành viên để chọn (trước đây app chưa có). Mục "Nhắc cả nhóm" (@All)
  chỉ hiện khi máy chủ cho phép: không phải chat 1-1 và là người tạo nhóm, người có quyền quản lý kênh, hoặc nhóm có tối đa
  10 người. Tên được nhắc ("@Tên", "@All") được tô màu trong tin.
- **Xem trước liên kết**: tin có link hiện thẻ tiêu đề, mô tả, ảnh nhỏ (ảnh do máy chủ chat lấy và lưu đệm). Ô soạn hiện
  thẻ trước khi gửi, bấm × để gửi không kèm.
- **Chọn nhiều tin** (ấn giữ tin → "Chọn nhiều"): chọn tối đa 50 tin để chuyển tiếp (tới 1–10 cuộc trò chuyện một lần,
  giữ thứ tự gốc), sao chép chữ, xoá ở phía mình, hoặc thu hồi (khi mọi tin đã chọn là của mình, có hỏi xác nhận).
- **Xoá ở phía tôi** (ấn giữ một tin hoặc khi chọn nhiều): tin chỉ biến mất với chính mình trên mọi thiết bị, người khác
  vẫn thấy; có nút "Hoàn tác" trong 5 giây. Tin đã xoá cũng bị bỏ khỏi dữ liệu lưu trên máy.
- **Cần máy chủ chat bản 1.74.0** (PR "Tin nhắn kiểu Zalo / Telegram" của kho chat). Với máy chủ cũ hơn: không có mục
  "Nhắc cả nhóm" và thẻ xem trước; "Xoá ở phía tôi" và chuyển tiếp nhiều tin báo lỗi. Cập nhật máy chủ trước khi phát
  hành bản app này.
- Thêm test: vạch chưa đọc và nút nhảy, ghép trang tin khi đang ở giữa hội thoại, realtime không chèn lại tin đã ẩn, gợi
  ý @All, tô tên được nhắc, thẻ xem trước và nút ×, chọn nhiều, xoá ở phía mình + Hoàn tác, bộ nhớ đệm khi đổi tài khoản.

## 1.78.4 · 07/12/2026
### Màn Nghiệp vụ: ô Members hiện đúng số thành viên (trước đây luôn 0)
- App đọc khoá `members` mà máy chủ không gửi, nên ô Members trong dải số đầu màn Nghiệp vụ luôn hiện 0. Nay app đọc
  `active_members` (thành viên đang hoạt động, cùng số "tổng" của trang quản trị); máy chủ thiếu trường này thì lấy
  `members_total`.
- Hai ô Channels / Messages: máy chủ chat (PR #150) đổi cách đếm cho khớp trang quản trị. Channels không còn tính chat
  1-1 và phiên riêng với bot. Messages không còn tính nhật ký cuộc gọi, tin bot thông báo, tin kênh nghiệp vụ không ai
  mở xem được. App giữ nguyên cách đọc hai ô này, số đúng ngay khi máy chủ cập nhật.

## 1.78.3 · 07/12/2026
### Tab Tin nhắn không còn hiện số chưa đọc "ma" của kênh Đơn hàng / Gia hạn
- Kênh nghiệp vụ phiên riêng (Đơn hàng, Gia hạn...) bấm vào là mở phiên làm việc riêng của mỗi người, nên tin cũ trong
  kênh gốc không xem hay đánh dấu đã đọc được. Máy chủ vẫn đếm các tin đó: số đỏ ở tab Tin nhắn hiện 60 trong khi danh
  sách không có hội thoại nào chưa đọc, và số không bao giờ mất.
- App nay coi số chưa đọc của các kênh gốc này là 0 ở cả ba chỗ: khi tải danh sách từ máy chủ, khi đọc lại bộ nhớ đệm
  của bản app cũ và khi có tin mới tức thời. Số đỏ, chip "Chưa đọc" và tab Nghiệp vụ đều theo đó. Nhóm thường, chat 1-1
  và bot thông báo đếm như cũ. Phía máy chủ sửa cùng lỗi ở PR riêng của kho máy chủ chat.

## 1.78.2 · 07/12/2026
### VPSTTT IDE: đăng nhập nhanh không còn đơ máy, iPhone ra nền ngắn không phải Face ID lại, mỗi máy một khoá
- Android: tạo, nạp, ký và xoá khoá Face ID / vân tay của IDE nay chạy ở luồng nền thay vì luồng giao diện. Trước đây
  trên máy có chip bảo mật riêng (StrongBox), mỗi bước có thể mất vài giây làm màn hình đứng hoặc tối lúc hộp vân tay
  mở. App ghi thời gian từng bước vào nhật ký máy (thẻ `VpstttIdeKey`, không ghi tên khoá hay dữ liệu) để đo trên máy
  thật. Mã lỗi trả về trang IDE giữ nguyên.
- iPhone: ra màn hình chính lúc đang mở VPSTTT IDE thì app xin iOS chạy thêm (thường khoảng 30 giây) để kết nối IDE
  chưa đứt. Máy chủ IDE đóng phiên 15 giây sau khi kết nối cuối đóng, nên trước đây chỉ rời app vài giây là quay lại
  phải Face ID / đăng nhập lại. Hết giờ iOS cho, quay lại app hoặc đóng trang IDE thì app trả lại ngay. Cần thử trên
  iPhone thật.
- Mỗi máy chỉ giữ một khoá đăng nhập nhanh cho mỗi tài khoản: bật đăng nhập nhanh lại (khoá mới tạo xong) thì app xoá
  các khoá Face ID / vân tay cũ trong máy. Trước đây khoá cũ còn lại, trang IDE lần lượt thử từng khoá đã bị máy chủ
  thu hồi nên hiện nhiều lần thẻ "đăng nhập lại". Khoá cũ xoá hỏng thì lần bật sau xoá tiếp.

## 1.78.1 · 05/12/2026
### Sửa CI đỏ sau bản 1.78.0 (định dạng mã test)
- Hai tệp test phần VPSTTT IDE chưa đúng định dạng `dart format` của bản Flutter CI dùng (3.44.9), nên bước kiểm mã
  trên nhánh chính báo đỏ và chưa dựng được bản cài mới. Chỉ định dạng lại, không đổi nội dung bài kiểm.

## 1.78.0 · 05/12/2026
### VPSTTT IDE: lỗi tạm thời không còn bắt đăng nhập lại bằng mật khẩu + mã 2 lớp
- Trước đây nhiều lỗi chỉ thoáng qua vẫn làm app xoá phiên IDE trong máy, người dùng phải gõ lại mật khẩu và mã 2 lớp:
  phiên mở IDE hết hạn, máy chủ chat chập chờn khi kiểm công tắc tắt IDE, máy chủ trả lỗi 403 chung chung, Face ID quét
  hỏng vài lần, mở app lúc mất mạng rồi nối lại đúng máy chủ cũ.
- Nay app chỉ xoá phiên IDE khi thật sự mất quyền: đăng xuất, đổi tài khoản, đổi sang máy chủ khác, máy chủ báo rõ tài
  khoản không còn được dùng IDE, hoặc khoá Face ID trong máy đã hỏng hẳn.
- Face ID quét hỏng: app báo "Phiên IDE vẫn giữ nguyên, thử lại nhé" thay vì tự xoá khoá. Có thêm nút **Đăng nhập lại
  bằng mật khẩu** (hỏi xác nhận trước) cho ai muốn chủ động làm lại.
- Phần máy:
  - Android: lỗi đọc thông tin khoá trong chốc lát được báo là "tạm thời", không còn bị coi là khoá hỏng.
  - iPhone: máy không đọc được trạng thái Face ID, máy vừa khởi động lại chưa mở khoá, hoặc vừa lên iOS 18 không còn
    làm khoá bị coi là hỏng / bị xoá.

## 1.77.2 · 05/12/2026
### VPSTTT IDE: app nằm nền lâu rồi mở lại không còn bắt đăng nhập lại
- Trước đây, khi điện thoại tự tắt trang IDE để lấy bộ nhớ (hay gặp khi app nằm nền qua đêm) hoặc trang không tải lại
  được, app coi như phiên đã hết hạn và xoá sạch phiên IDE trên máy, nên người dùng phải đăng nhập lại mật khẩu + mã 2
  lớp.
- Nay app giữ nguyên phiên IDE và tự mở lại trang: đang xem thì mở lại ngay, app đang ở nền thì mở lại khi quay vào. Nếu
  trang lại bị tắt ngay trong vòng 1 phút, app thôi tự mở và hiện nút "Thử lại". Phiên hết hạn thật vẫn đăng nhập lại như
  trước.

## 1.77.1 · 05/12/2026
### VPSTTT IDE: quét Face ID / vân tay trục trặc một lần không còn làm mất phiên IDE
- Trước đây, khi mở VPSTTT IDE mà lần quét không được vì trục trặc thoáng qua (nhận mặt hỏng, Face ID tạm khoá, máy
  lỗi, app chưa đọc được khoá), app xoá luôn phiên IDE trên máy, nên người dùng phải đăng nhập lại bằng mật khẩu + mã
  2 lớp dù khoá đăng nhập nhanh vẫn còn hạn.
- Nay lần trục trặc đầu tiên chỉ hiện "Thử lại", phiên IDE giữ nguyên. Chỉ khi hỏng thêm một lần nữa trong 10 phút
  (vd. Face ID bị khoá lâu) app mới xoá phiên và cho mở bằng mã mở máy, dẫn tới trang mật khẩu + 2FA như trước.
- Khoá hỏng thật (đã thêm / xoá vân tay, khuôn mặt) vẫn xoá phiên ngay như cũ.

## 1.77.0 · 04/12/2026
### VPSTTT IDE: bật đăng nhập nhanh chỉ còn một lần quét vân tay / Face ID
- Trước đây khi trang IDE xin tạo khoá đăng nhập nhanh, app hiện bảng "Đăng ký điện thoại này với VPSTTT IDE?" với
  nút Đăng ký / Để sau, rồi máy mới hỏi Face ID. Người dùng dễ bấm nhầm "Để sau" và không biết bật lại ở đâu.
- Nay app không hiện bảng đó nữa: trang xin tạo khoá thì máy hỏi Face ID / vân tay ngay, quét xong là khoá được tạo và
  lưu. Bấm Huỷ trên hộp Face ID thì không có khoá, vẫn vào IDE bình thường.
- Vẫn chặn khi màn IDE đang bị che / khoá app hoặc trang đã đổi; khoá loại "giữ máy" (không cần quét) vẫn hỏi như cũ.
- Để người dùng không phải bấm "Bật" và nhập lại mã 2FA, đội IDE cần sửa phía trang IDE (đã gửi đề nghị riêng).

## 1.76.1 · 03/12/2026
### VPSTTT IDE: không còn hỏi "Xoá khoá của điện thoại này?" khi trang IDE tự dọn khoá
- Trang IDE tự xoá khoá đăng nhập nhanh trong 3 trường hợp: bật đăng nhập nhanh không thành (vd. gõ sai mã 2FA), bật
  lại trên máy đã có khoá, máy IDE báo khoá không còn dùng được. Trước đây mỗi lần như vậy app hiện hộp hỏi xoá khoá,
  dễ làm người dùng hiểu nhầm. Nay app xoá luôn, không hỏi (theo đề nghị B1 của đội IDE).
- Xoá khoá chỉ làm mất đăng nhập nhanh (đăng nhập lại bằng mật khẩu + 2FA rồi bật lại), không lộ dữ liệu. Trang chỉ
  xoá được khoá của chính người đang đăng nhập App Chat, trên đúng trang IDE; màn IDE đang bị che / khoá app thì không
  xoá.

## 1.76.0 · 03/12/2026
### VPSTTT IDE: đã xác nhận Face ID / vân tay thì 7 ngày không hỏi lại
- Trước đây rời VPSTTT IDE (về app, xuống nền) quá 5 phút là lần sau vào phải xác nhận Face ID / vân tay lại. Nay hạn
  này là **7 ngày**, tính từ lần cuối còn dùng IDE.
- Vẫn hỏi lại ngay khi: tắt hẳn app rồi mở lại, đăng xuất / đổi tài khoản chat, mất quyền IDE.
- Lưu ý: trong 7 ngày đó, ai cầm điện thoại đang mở khoá cũng vào được IDE trong app mà không phải quét. Muốn chặn thì
  bật "Khóa ứng dụng" trong phần cài đặt của app.

## 1.75.0 · 03/12/2026
### VPSTTT IDE: một lần Face ID / vân tay cho cả mở IDE lẫn đăng nhập nhanh
- Ai đã bật đăng nhập nhanh của VPSTTT IDE trên máy: bấm ô VPSTTT IDE chỉ hỏi Face ID / vân tay **một lần**. Lần quét đó
  vừa mở IDE vừa dùng cho lần ký đăng nhập nhanh ngay sau (trong 60 giây), không còn hỏi lần thứ hai. Hộp hỏi lúc này
  chỉ nhận Face ID / vân tay, không có nút nhập mã mở máy.
- Không quét được (vừa thêm / xoá vân tay hay khuôn mặt, máy tạm khoá sinh trắc vì sai nhiều lần...): app đăng xuất VPSTTT
  IDE trên máy (xoá phiên của trang) rồi mới cho nhập mã mở máy, nên mã mở máy chỉ đưa tới trang đăng nhập mật khẩu +
  2FA, không vào thẳng IDE được. Việc xoá này xoá cả dữ liệu đăng nhập của các trang web mở trong app (Trang quản trị,
  AutoSocial): lần sau mở các trang đó phải đăng nhập lại.
- Ai chưa bật đăng nhập nhanh: hỏi như bản trước (Face ID / vân tay hoặc mã mở máy).

## 1.74.0 · 02/12/2026
### Hỏi vân tay / khuôn mặt trước khi mở VPSTTT IDE
- Bấm ô VPSTTT IDE ở tab Công việc: hộp Face ID / vân tay / mã mở máy của hệ thống hiện ngay trên màn đang đứng (như app
  ngân hàng), xác nhận xong mới chuyển sang IDE; huỷ thì ở lại chỗ cũ. Đã xác nhận (hoặc vừa dùng IDE) trong 5 phút qua
  thì vào thẳng, không hỏi lại. Android: mở bằng khuôn mặt thì vào luôn, không phải bấm thêm nút "Xác nhận".
- App ở nền hơn 5 phút rồi quay lại màn IDE: trang IDE bị che bằng lớp khoá kiểu iPhone (biểu tượng VPSTTT IDE có ổ
  khoá, nền ánh xanh) và hộp của hệ thống tự hiện. Trang vẫn chạy ngầm nên xác nhận xong là dùng tiếp, không phải đăng
  nhập lại IDE.
- Nút mở khoá tròn ở dưới lớp khoá vẽ đúng cách máy mở khoá: hình khuôn mặt và chữ "Mở khoá bằng Face ID" trên iPhone có
  Face ID, hình vân tay "Mở khoá bằng vân tay" trên máy có vân tay; lúc hộp của hệ thống đang mở thì nút toả sóng.
- Huỷ hộp hỏi thì app không hỏi lặp: bấm nút mở khoá để hỏi lại, hoặc "Quay lại" về app. Máy chưa đặt khoá màn hình thì
  app báo cần đặt khoá trong Cài đặt của máy, chưa mở được IDE.
- Lần xác nhận chỉ nhớ trong lúc app đang chạy; tắt app, đăng xuất, đổi tài khoản, đổi máy chủ hoặc mất quyền IDE thì
  phải xác nhận lại. Hộp mở khoá app vẫn như cũ.

## 1.73.0 · 01/12/2026
### Trang quản trị và AutoSocial mở ngay trong app
- **Trang quản trị** (Cài đặt → Trang quản trị, chỉ chủ sở hữu / quản trị workspace thấy) nay mở ngay trong app, không
  chuyển sang trình duyệt nữa. Lần đầu đăng nhập tài khoản như trên web; lần sau vào thẳng. Nút "Về giao diện chat" của
  trang quản trị đóng trang, về lại app.
- **Ô AutoSocial** mới ở tab Công việc → Ứng dụng: mở web AutoSocial ngay trong app, đăng nhập bằng tài khoản AutoSocial một
  lần rồi app nhớ. Ô chỉ hiện khi máy chủ chat đã bật (máy chủ nội bộ VPSTTT, máy chủ bản 1.69.0 trở lên đặt địa chỉ
  AutoSocial).
- Hai trang dùng chung kiểu màn của VPSTTT IDE: trang phủ kín màn hình, nút tròn quay lại kéo được (mỗi trang nhớ chỗ
  riêng), nút Back của máy lùi trang trước rồi mới đóng.
- An toàn:
  - đăng xuất hoặc đổi tài khoản chat thì app đóng trang và xoá phiên đăng nhập của các trang này trên máy;
  - chỉ trang thuộc đúng địa chỉ ở lại trong app, liên kết sang trang khác (vd đăng nhập Facebook khi kết nối tài khoản
    mạng xã hội) mở bằng trình duyệt;
  - lời nhắn / hỏi xác nhận của trang hiện bằng hộp của app có ghi tên trang;
  - màn khoá app đang che thì ẩn trang.
- Chưa làm: tải tệp xuống ngay trong app (app báo, mời làm trên máy tính); đăng nhập trang quản trị bằng SSO (Google…)
  trong app.

## 1.72.1 · 28/11/2026
### Sửa lỗi: bản iPhone không dựng được
- Bản iPhone (TestFlight) dựng hỏng từ khi thêm phần VPSTTT IDE: gói cuộc gọi có một lớp tên `Data` trùng tên với kiểu
  dữ liệu của Apple, Xcode không biết dùng cái nào ("'Data' is ambiguous"). App nay chỉ rõ dùng kiểu của Apple, gói
  cuộc gọi vẫn gọi bằng tên đầy đủ như cũ. Không đổi gì về tính năng.

## 1.72.0 · 28/11/2026
### VPSTTT IDE: kéo nút quay lại sang chỗ khác
- Nút tròn quay lại app trên trang IDE giờ kéo được: đè lên nút của IDE (như nút "+" góc dưới trái) thì kéo nó đi chỗ
  khác. Thả tay ra nút tự trượt vào mép trái hoặc phải gần nhất, giữ nguyên độ cao vừa thả.
- Chỗ đậu được nhớ suốt lúc app còn chạy: quay lại app rồi mở IDE lần nữa, nút vẫn ở chỗ cũ. Tắt hẳn app thì về góc dưới
  trái.
- Bấm (không kéo) vẫn quay lại app như cũ. Đang thu micro thì chỉ báo thu nằm cạnh nút, phía giữa màn hình.

## 1.71.0 · 28/11/2026
### VPSTTT IDE: trang IDE tràn màn, vào lại không phải đăng nhập lại
- Trang IDE đã hiện thì bỏ thanh trên của app: trang phủ kín màn hình, chỉ còn một nút tròn nổi ở góc dưới bên trái để
  quay lại app (đang thu micro thì cạnh nút có chỉ báo đang thu). Các màn chờ / lỗi vẫn có thanh trên gọn (cao 52).
- Trên Android hết dải trống giữa phần trên màn hình và thanh công cụ của IDE (WebView không còn nhận thêm phần chừa
  của thanh trạng thái).
- Quay lại app không còn đóng trang IDE: trang được giữ chạy ngầm, lần sau mở VPSTTT IDE là vào thẳng, không phải đăng
  nhập + 2FA lại. Lúc giữ ngầm âm thanh và micro dừng, trang không hỏi quyền, không mở liên kết hay tải tệp được. Trang bị đóng hẳn
  (lần sau phải đăng nhập lại) khi tắt hẳn app, đăng xuất chat, mất quyền dùng IDE hoặc trang bị lỗi.

## 1.70.0 · 27/11/2026
### VPSTTT IDE: đăng nhập ngay trong WebView (cách mới của đội IDE)
- Máy chủ chat không trả địa chỉ đăng nhập riêng của IDE thì ô VPSTTT IDE vẫn bật: app mở thẳng màn IDE trong WebView,
  người dùng đăng nhập IDE ngay trong đó (không mở trình duyệt ngoài, không cầu nối khoá thiết bị).
- Link tải tệp của IDE trên `ide.<tên miền chat>` (`/appchat/download/…`) mở bằng trình duyệt của máy như trước, vẫn kiểm
  cổng 443 và đường dẫn an toàn.
- Máy chủ còn dùng cách cũ (có địa chỉ đăng nhập riêng) vẫn chạy như trước. Đăng xuất, bị thu hồi phiên hay đổi người
  dùng trên cùng máy vẫn xoá sạch cookie và dữ liệu WebView của IDE.

## 1.69.1 · 26/11/2026
### Khai cửa hàng: dữ liệu IDE giữ cho thiết bị đã đăng ký
- Theo trả lời lần 3 của đội IDE: với mỗi điện thoại đã đăng ký, IDE giữ tên tài khoản IDE, mã băm email và khoá công khai
  của máy tới khi người dùng thu hồi thiết bị. Bổ sung vào bản khai App Store, Google Play và bản nháp chính sách riêng tư.
  App không đổi gì.

## 1.69.0 · 26/11/2026
### Gỡ VPSTTT IDE bản cũ (native) khỏi app
- Đội IDE xác nhận màn VPSTTT IDE nhúng thay hẳn bản cũ, nên bỏ toàn bộ mục IDE cũ: các màn, ghép máy bằng mã QR, kênh
  kết nối riêng, thông báo kiểu IDE cũ. Ô "VPSTTT IDE" mới không đổi.
- Lần mở app đầu tiên sau khi cập nhật, app xoá hai khoá cũ của bản IDE cũ trong kho bảo mật của máy.
- Bỏ sáu thư viện chỉ bản cũ dùng (nhận dạng giọng nói trên máy, giữ màn sáng, terminal, tô màu mã, markdown, mã hoá
  riêng) và câu xin quyền nhận dạng giọng nói trên iPhone; sửa câu xin quyền camera, Face ID cho đúng việc còn lại.
- App nhẹ hơn khoảng 59.500 dòng mã.

## 1.68.0 · 26/11/2026
### VPSTTT IDE: làm theo hợp đồng đã chốt với đội IDE
- **Đăng nhập trên trang riêng của IDE:** mật khẩu, 2FA, PIN nhập trên trang của IDE mở bằng trình duyệt của máy; app và
  máy chủ chat không thấy các mã này.
- **Mở nhanh bằng PIN / 2FA:** khi IDE cần xác minh lại, app mở trình duyệt rồi tự quay lại màn IDE. Huỷ giữa chừng thì
  vẫn giữ nguyên màn đang mở.
- **Tệp kết quả:** khi không có cầu nối, liên kết tải của IDE mở bằng trình duyệt, không hỏi.
- **Chặn chụp / quay màn IDE:** khi màn VPSTTT IDE đang hiện, Android chặn chụp và quay màn hình; iPhone che nội dung khi
  đang quay màn hình. Rời màn thì thôi chặn.
- Ô VPSTTT IDE chỉ hiện khi máy chủ báo đủ địa chỉ màn nhúng và địa chỉ đăng nhập của IDE; máy chủ chưa cập nhật thì ô ẩn.
- Khai App Store, Google Play, chính sách riêng tư theo trả lời của đội IDE: dữ liệu lưu ở đâu, bao lâu, AI nào trả lời
  (Claude, GPT), cách yêu cầu xoá. Mục giọng nói tạm chưa khai, chờ IDE xác nhận dịch vụ giọng nói có dùng bên ngoài không.

## 1.67.1 · 26/11/2026
### Kiểm tra tự động trên GitHub đỡ tốn phút chạy
- Đẩy thêm commit vào một PR thì lượt kiểm cũ của chính PR đó tự huỷ, không chạy hết. Nhánh chính và thẻ phát hành không bị
  huỷ giữa chừng. App không đổi gì.

## 1.67.0 · 25/11/2026
### VPSTTT IDE ngay trong app
- **Ô "VPSTTT IDE"** ở Công việc → Ứng dụng: chỉ hiện ở máy chủ nội bộ đã bật tích hợp; khi hiện thì ô IDE cũ ẩn đi.
- **Mở IDE:** đăng nhập bằng trình duyệt của máy rồi tự quay lại app; máy đã đăng ký thì vào thẳng. Có màn báo rõ khi đang mở,
  chờ trình duyệt, chưa kết nối được (Thử lại), mở quá nhiều lần, quản trị tắt, chưa được cấp quyền, hết hạn, WebView cũ.
- **Trang IDE chỉ chạy ở địa chỉ IDE của máy chủ mình.** Liên kết ra ngoài thì hỏi rồi mở bằng trình duyệt.
- **Giao diện riêng cho VPSTTT IDE:** hình cửa sổ mã đổi theo từng trạng thái, thanh trên có địa chỉ trang, bảng hỏi trượt từ dưới nói rõ
  ai hỏi và chuyện gì sẽ xảy ra.
- **Dùng khả năng của điện thoại, luôn hỏi trước:**
  - đăng ký / xoá khoá thiết bị; ký bằng vân tay hoặc khuôn mặt;
  - micro: hỏi một lần mỗi lần mở màn, có chỉ báo đang thu kèm giờ, tự tắt khi rời màn, xuống nền, khoá app hoặc có cuộc gọi;
  - gửi tệp cho IDE; lưu tệp IDE trả về (tối đa 10 MB, chặn loại cài đặt / trang web).
- **Đăng xuất, đổi người, đổi máy chủ:** đóng màn, báo máy chủ thu hồi phiên IDE và xoá dữ liệu trang trên máy. Khoá thiết bị giữ lại
  khi cùng người đăng nhập lại; xoá khi người khác đăng nhập hoặc xoá tài khoản.

## 1.66.0 · 25/11/2026
### VPSTTT IDE ngay trong app: phần nền cho Android và iPhone
- Chuẩn bị cho màn VPSTTT IDE trong app; bản này chưa có gì mới hiện ra với người dùng.
- **Khoá thiết bị:** tạo, ký, xoá khoá nằm trong chip an toàn (Android: chip bảo mật / vùng an toàn; iPhone: Secure Enclave). Khoá
  không xuất ra được; gỡ app trên iPhone thì khoá cũ không dùng lại.
- **Đăng nhập bằng trình duyệt của máy** rồi quay lại app, tách riêng đăng nhập của app chat.
- **Cầu nối cho trang IDE:** chỉ trang đúng địa chỉ, ở khung chính, mới gọi được; dừng micro và xoá dữ liệu trang theo lệnh app.
- Không thêm quyền mới. Câu xin quyền micro và Face ID trên iPhone nói rõ thêm việc dùng cho VPSTTT IDE.

## 1.65.3 · 23/11/2026
### Sửa lỗi
- Mục Ticket khách chỉ hiện với nhân viên (có quyền "Trả lời ticket khách" `order.ticket_reply` hoặc kế toán
  `order.billing`). Máy chủ chat từ bản 1.60.1 không cho thành viên thường (chỉ có `order.view`) xem ticket của khách,
  nên trước đây họ thấy mục nhưng mở ra chỉ báo không có quyền. Người có `order.billing` mà không có quyền trả lời vẫn
  xem được, không trả lời được như cũ.

## 1.65.2 · 23/11/2026
### Sửa lỗi
- Chia sẻ tệp từ ứng dụng khác vào app an toàn hơn: app chỉ nhận bản sao của tệp được chia sẻ, lưu trong thư mục tạm
  riêng, và làm sạch tên tệp trước khi lưu.
- Tệp không hợp lệ hoặc không đọc được thì không được thêm vào tin nhắn; app báo số tệp bị bỏ qua.

## 1.65.1 · 23/11/2026
### IDE trên app: siết bảo mật theo rà soát
- **Khoá xác nhận thao tác quan trọng:**
  - chỉ nhận vân tay / khuôn mặt mức mạnh, không nhận mật mã máy;
  - mất hiệu lực khi máy thêm sinh trắc mới, khi đó app báo cần gắn lại máy với IDE;
  - máy đã gắn từ bản trước phải gắn lại một lần.
- **Che màn hình:** mọi màn IDE chặn chụp màn hình (Android) và che nội dung khi quay / chiếu màn hình (iOS).
- **Ở nền quá 15 phút:** app xoá nội dung IDE khỏi bộ nhớ; mở lại thì nối lại và hỏi lại vân tay. Mốc 5 phút hỏi lại vân
  tay giữ nguyên.
- **Giới hạn trên điện thoại:**
  - không chọn được chế độ quyền "Tự động" cho phiên AI;
  - tab IDE chỉ có trên Android và iOS;
  - thao tác máy IDE chưa mở cho điện thoại thì báo rõ, không tự thử lại.
- **Đổi tài khoản / máy chủ:** xoá hẳn bản gắn và khoá IDE của tài khoản trước.
- **Tệp:** tắt lưu tệp IDE ra ngoài app; tệp tạm xoá khi đóng màn xem.
- **Bản phát hành:**
  - không nhận địa chỉ máy chủ localhost;
  - không ghi nhật ký gỡ lỗi;
  - Android khai rõ cấu hình mạng: bản phát hành không dùng HTTP thường.
- **Màn khoá IDE:** máy chủ báo IDE đang tắt, hoặc tài khoản chưa đủ điều kiện (xác thực 2 lớp, xác minh email), thì tab IDE
  hiện màn khoá kèm lý do và không nối.
- **CI và luật duyệt:**
  - CI quét lỗ hổng thư viện: thư viện Dart có lỗi thì chặn, thư viện Gradle chỉ cảnh báo;
  - thêm luật duyệt riêng cho repo.

## 1.65.0 · 23/11/2026
### Tính năng
- Đăng nhập trên điện thoại hỗ trợ xác thực hai lớp: sau mật khẩu, đăng nhập bằng tài khoản công ty (SSO) hoặc mã email,
  màn mới hiện rõ tài khoản đang đăng nhập, ô mã chia 6 ô (dán được cả mã, đủ 6 số tự xác minh), "Thử cách khác" để dùng
  mã khôi phục; báo số lần thử còn lại, chỉ đếm giờ ở phút cuối, hết hạn thì mời đăng nhập lại. Tài khoản chỉ bật passkey
  được hướng dẫn mở trang đăng nhập trên trình duyệt (app chưa hỗ trợ passkey). Cần cho máy chủ chat bản mới (bắt buộc
  bước hai khi đăng nhập).
- Xoá tài khoản phải xác thực lại trước khi xoá; tắt xác thực hai lớp phải nhập mã xác thực.
- Đăng nhập SSO bỏ dở quá 10 phút sẽ tự huỷ, cần bấm đăng nhập lại.

## 1.64.0 · 23/11/2026
### Phê duyệt: hiện nội dung đọc được của yêu cầu
- Màn chi tiết của yêu cầu phê duyệt do bot / hệ thống khác gửi (vd bài mạng xã hội chờ duyệt) nay hiện nội dung đọc được,
  thay cho dữ liệu dạng mã:
  - chữ, chọn / chép được;
  - ảnh, bấm để xem lớn;
  - các ô thông tin;
  - nút mở liên kết https bằng trình duyệt ngoài.
- Danh sách phê duyệt hiện một dòng tóm tắt nội dung.
- Yêu cầu đã huỷ hiện kèm lý do. Kết quả thực hiện hiện theo nhãn bên gửi (vd "Đã đăng", "Đăng lỗi: …").
- Hiện email người đã duyệt / từ chối.
- Máy chủ chưa gửi các trường mới thì màn hiện như trước.

## 1.63.0 · 23/11/2026
### Tính năng
- Cài đặt: thêm dòng "Trang quản trị" cho chủ sở hữu và quản trị workspace
  Dòng nằm ngay dưới "Workspace". Bấm vào thì trang quản trị của máy chủ đang dùng mở trong trình duyệt, không cần
  tự gõ địa chỉ /admin. Trên trang quản trị có nút "Về giao diện chat" để mở lại app. Thành viên thường không thấy
  dòng này. Trang quản trị vẫn tự kiểm quyền và đăng nhập riêng, lần đầu mở cần đăng nhập trong trình duyệt.
  App đọc địa chỉ trang quản trị từ máy chủ (chỉ nhận địa chỉ cùng tên miền). Máy chủ không báo thì app dùng
  `<máy chủ>/admin/`.

## 1.62.1 · 21/11/2026
### Tài liệu thiết kế: gỡ ảnh mẫu có dữ liệu cá nhân
- Gỡ 2 ảnh mẫu giao diện trong `docs/design/mobile/references/`, vì trong ảnh có họ tên, email và ảnh của người thật.
- Các tài liệu từng trỏ tới ảnh nay trỏ sang bản mô tả bằng chữ `mobile-ui-reference.md` (đủ bố cục, màu, kích thước).
  Bỏ dòng dặn "thiếu ảnh thì dừng dựng giao diện", để các lượt làm giao diện sau không bị chặn.
- Chỉ đổi tài liệu: mã, giao diện và tính năng của app giữ nguyên.

## 1.62.0 · 20/11/2026
### IDE trên app: hoàn thiện phần còn thiếu
- **Kết nối**: phiên đăng nhập app vừa hết hạn thì app tự làm mới rồi nối lại IDE một lần, không bắt đăng nhập lại.
  Mất mạng đúng lúc làm mới thì vẫn tự nối lại sau, không báo nhầm là hết phiên.
  IDE báo không có quyền dùng ở máy chủ này, hoặc phiên vẫn hết hạn sau khi làm mới: dừng hẳn, không tự nối lại mãi
  (cả tab IDE, chat AI và Chat thường), hiện lời rõ ràng kèm nút Thử lại. Máy ghép bằng tài khoản chat khác thì báo
  riêng và mời gắn lại.
- **Gỡ chính điện thoại này** khi IDE không trả lời (hết giờ chờ, mất mạng): vẫn gỡ ghép ở máy chủ chat và xoá khoá
  trên điện thoại, báo "IDE chưa xác nhận thu hồi" để kiểm lại trên IDE máy tính. Tự bấm huỷ bước xác nhận thì giữ
  nguyên. Thu hồi máy khác mà lỗi thì vẫn báo lỗi như cũ, không đụng khoá trên điện thoại.
- **Chặn chụp màn hình** khi xem mật khẩu DB có đếm số hộp đang mở: hai hộp chồng nhau thì đóng một hộp không tắt chặn.
- **Tệp**: tệp lớn (trên 20.000 ký tự) tô màu cú pháp ở luồng nền, hiện chữ thường trước nên không đứng hình; khác biệt
  quá dài chỉ hiện phần đầu kèm lời báo; tìm trong tệp giới hạn 2.000 kết quả; tệp .txt, .log, .csv có biểu tượng riêng.
- **Terminal**: IDE đóng phiên đang xem (có thể do mở trên thiết bị khác) thì hiện lời báo và nút "Mở lại ở đây",
  không tự giành lại phiên.
- **Chat thường**: chọn được dự án Chat khi tạo cuộc mới; cuộc AI Agent ẩn ô nhập, thay bằng nút "Chạy ngay"; dòng
  phụ (model, mức suy nghĩ) chữ thường, nhỏ hơn.
- **Khác**: tiền hiện kiểu Việt Nam ("850.000 đ", "1,1 triệu đ", "1,2 tỷ đ"); biểu đồ quá 60 điểm bỏ chấm tròn cho
  dễ nhìn; Hàng chờ gộp khoá các chế độ khác trong lúc đang đổi; nút "Ghi chú mới" mở đúng đường dẫn riêng; nút Quay
  lại trong các màn tab Thêm đọc tiếng Việt cho trình đọc màn hình.

## 1.61.0 · 20/11/2026
### Giao diện
- Các màn bên trong tab **Thêm** của IDE trên app (Việc cần làm, Ghi chú, Chat thường, Máy chủ, Skill, AI Agent, Giám sát,
  Màn hình app, Báo cáo...) gọn hơn theo IDE web:
  - Nút nổi có chữ nhỏ lại (cao 44 thay vì 56): "Thêm việc", "Ghi chú mới", "Chat mới", "Thêm máy chủ",
    và cả "Phiên mới" (tab AI), "Terminal mới" (tab Terminal).
  - Chip chọn (khoảng thời gian, chỉ số, loại máy) bỏ dấu tích và viền; mục đang chọn nền tím nhạt chữ tím đậm.
    Áp cho mọi chip chọn trong IDE (cả bảng cài đặt phiên AI, Triển khai, Hàng chờ gộp). Giám sát tách khoảng thời gian
    và chỉ số thành hai hàng.
  - Nút trong thẻ (Cài, Cập nhật, Gỡ, Kiểm tra, Sửa, Thu hồi) thấp hơn, vùng bấm vẫn đủ lớn; nút gỡ / xoá viền đỏ nhạt.
  - AI Agent: các ô số liệu xếp lưới 3 cột thay vì mỗi ô một hàng (chữ hệ thống cỡ lớn thì 2 cột).
  - Báo cáo: ô "Chưa có báo cáo" thấp lại.

## 1.60.0 · 20/11/2026
### Giao diện
- Tab **IDE** trên app làm lại theo IDE web: màu nhấn tím, chữ nhỏ hơn khoảng 1 điểm để thấy được nhiều nội dung một
  lúc, nút và tiêu đề gọn hơn. Áp cho các tab AI, Tệp, Terminal, Dự án, Thêm, bảng duyệt và các màn bên trong.
- Ô nhập chat với AI to hơn, cao dần khi gõ nhiều rồi cuộn được bên trong để xem lại nội dung đang nhập.
- Terminal, xem tệp, sửa tệp và xem khác biệt (diff) luôn nền tối như IDE web, dù điện thoại đang để chế độ sáng.
- Tab Tệp: hàng tệp gọn hơn kiểu cây thư mục (vùng bấm vẫn ≥ 44). Tab Thêm: lưới 3 cột ô nhỏ, thấy hết các mục trong
  một màn; chữ hệ thống cỡ lớn thì mỗi mục một hàng.
- Ngoài IDE: nút chính trong hộp thoại xác nhận của app ở nền tối đổi từ xanh sáng sang xanh đậm hơn để chữ trắng đủ
  tương phản.

## 1.59.0 · 20/11/2026
### Tính năng
- Tab **Thêm** của IDE trên app có **Màn hình app** (xem app đang chạy thử trên máy IDE, 1 khung mỗi giây, chọn máy và
  nền tối, chỉ xem) và **Studio video** (danh sách video theo trạng thái, xem các cảnh của kịch bản, xem / tải video đã
  xuất).
- An toàn: khung ảnh từ IDE được kiểm định dạng và kích thước trước khi vẽ; huỷ vân tay khi mở màn hình app không còn
  làm nút kẹt ở "Đang mở…".
- Chọn dự án không làm video trong Studio video thì báo gọn "Không có video" thay vì báo lỗi và mời thử lại; lời lỗi
  chạy app quá dài được cắt ngắn.

## 1.58.0 · 20/11/2026
### Tính năng
- Tab **Thêm** của IDE trên app có thêm các mục (mục nào IDE công ty chưa mở cho điện thoại thì không hiện):
  - **Skill** và **AI Agent**: xem, cài, cập nhật, gỡ; tạo AI Agent mới và chạy nhiệm vụ cho agent;
  - **Web & DB**: bật / tắt web demo, đổi công khai, xem / xoá database demo;
  - **Giám sát** máy chủ (CPU trực tiếp, RAM, ổ đĩa, lịch sử, tiến trình nặng nhất) và **Máy chủ của tôi** (thêm, sửa, gỡ);
  - **Chat thường** với AI: danh sách cuộc chat, trả lời chạy dần, gửi ảnh / tệp, xếp tin chờ, chia sẻ cuộc chat;
  - **Hồ sơ và mức dùng AI** (đổi ảnh đại diện), **Điện thoại đã gắn** (gỡ máy khác, gỡ máy này).
- Thao tác nguy hiểm (ghi đè, bật công khai, xem mật khẩu database, gỡ máy chủ / điện thoại...) cần xác nhận vân tay.
- An toàn: ảnh đại diện quá lớn bị từ chối trước khi giải mã; mật khẩu chép ra tự xoá khỏi bộ nhớ tạm sau 60 giây; tệp
  tải lên chỉ vào thư mục riêng của người dùng; chữ do IDE gửi được lọc ký tự ẩn / đảo chiều.
- Hộp xác nhận vân tay ghi rõ đối tượng thao tác (tên máy chủ, điện thoại, dự án, tệp kèm đích khi đổi tên /
  chuyển / chép) do app tự ghi; lời IDE gửi dài
  thì cuộn trong khung, không che nút. Khi đang xem mật khẩu database thì chặn chụp màn hình. Gỡ máy này rồi rời màn
  ngay vẫn xoá ghép trên điện thoại.

## 1.57.0 · 20/11/2026
### Tính năng
- IDE trên app có tab **Thêm** (mục nào IDE công ty chưa mở cho điện thoại thì không hiện):
  - **Việc cần làm**: việc của tôi / theo dự án, lọc theo trạng thái, giao việc (chọn người nhận, hạn theo ngày), đổi
    trạng thái kèm ghi chú, sửa, xoá (cần vân tay), xem gợi ý AI, chuyển việc cho AI làm;
  - **Nhật ký AI**, **Nhật ký thao tác** (lọc loại, tìm, tải thêm, giờ theo máy);
  - **Ghi chú dự án**: xem, sửa, tạo; nếu người khác vừa sửa thì báo và giữ nguyên chữ đang gõ; phiên bản cũ và khôi
    phục; sơ đồ chỉ sửa trên máy tính;
  - **Báo cáo** của tôi theo dự án, **Kiến trúc** (sơ đồ, rủi ro, lỗi / cảnh báo), **Changelog nền tảng**.
- Bấm thông báo "Có việc mới" của IDE mở thẳng việc đó.
- An toàn: "Giao cho AI" đặt cả tên lẫn chi tiết việc trong khối trích dẫn, ghi rõ ai viết, bỏ ký tự ẩn, để phiên AI
  không làm theo chữ trong việc như lệnh; tên việc / ghi chú có ký tự đảo chiều chữ thì hiện rõ; khôi phục ghi chú không
  gửi trùng khi bấm hai lần. Chữ hệ thống cỡ lớn thì tab Thêm hiện thành danh sách một cột.

## 1.56.0 · 20/11/2026
### Tính năng
- IDE trên app có tab **Dự án** (cần IDE công ty mở chức năng này cho điện thoại; trước đó dùng cổng IDE giả):
  - chọn dự án (tìm theo tên, nhóm theo dự án Git / VPS / trên máy / dự án riêng), xem nhánh, tệp đang sửa, lịch sử commit;
  - tạo PR, gộp PR (xếp vào hàng chờ, cần vân tay), màn **Hàng chờ gộp** tự làm mới: PR đang chờ, vừa gộp, bị trả về
    kèm nhật ký lý do, rút PR, đổi chế độ duyệt (khi được phép), việc nhẹ;
  - **Triển khai**: bắt buộc bấm Xem trước (danh sách tệp đổi, cảnh báo, khác biệt) rồi mới bấm Triển khai được; bản xem
    trước quá 15 phút, khác máy đích hoặc đã dùng thì phải xem trước lại; xoá nhiều tệp phải xác nhận riêng; kéo về, lịch
    sử, quay lại bản cũ, khôi phục một tệp (cần vân tay); dự án riêng, chuyển dự án sang Git, máy đích, xin quyền vào máy
    chủ tạm (1–8 giờ).
- Bấm thông báo "PR đã gộp / bị trả về" mở thẳng hàng chờ gộp của dự án đó.
- An toàn: tên tệp, tiêu đề PR, commit có ký tự ẩn / đảo chiều chữ thì hiện rõ dạng `<U+202E>` để không bị giả dạng;
  đường dẫn dài cắt ở giữa, luôn giữ tên tệp; Kéo về, rút PR, xoá việc nhẹ, quay lại bản cũ đều hỏi lại và không gửi
  trùng khi bấm hai lần; nút Mở PR hỏi trước và chỉ mở liên kết https.

## 1.55.0 · 20/11/2026
### Tính năng
- IDE trên app có tab **Terminal** (cần IDE công ty bật terminal cho điện thoại; trước đó dùng cổng IDE giả):
  - Danh sách terminal đang chạy: tên, dự án, kiểu (Shell / Claude / Codex / SSH), nhãn "Máy khác đang gắn"; nhấn giữ
    để kết thúc phiên (có hỏi lại). Nút **Terminal mới**: chọn dự án và kiểu, hoặc máy chủ SSH được cấp / máy của tôi.
  - Mở hoặc gắn lại terminal luôn hỏi vân tay / khuôn mặt trước; huỷ thì không mở.
  - Màn terminal đầy đủ màu, chụm 2 ngón đổi cỡ chữ, tự báo cỡ màn cho máy tính, giữ màn hình sáng khi đang mở.
    Hàng phím phụ: Esc, Tab, Ctrl, Alt, mũi tên, `|` `~` `/` `-`, Home, End, PgUp, PgDn. Sao chép chữ đã chọn; dán
    nhiều dòng (kể cả có dấu Enter ẩn) thì hỏi lại, chữ dán được bỏ ký tự điều khiển, không bị Ctrl / Alt đang giữ
    làm sai.
  - Đóng màn chỉ ngắt kết nối, phiên trên máy tính vẫn chạy. Báo rõ: mất kết nối (nút Nối lại), phiên đã kết thúc
    (kèm mã), quá số terminal, quản trị đã tắt terminal, không tìm thấy dự án / máy đã chọn.
- Gói mới: `xterm` (vẽ terminal, MIT) và `wakelock_plus` (giữ màn hình sáng, BSD).

## 1.54.0 · 20/11/2026
### Tính năng
- IDE trên app có tab **Tệp** (cần IDE công ty bật phần Tệp cho điện thoại; trước đó dùng cổng IDE giả):
  - Cây tệp của từng dự án: thư mục xếp trước, chấm màu trạng thái git, hiện / ẩn tệp ẩn, kéo để làm mới.
  - Xem tệp chữ có tô màu cú pháp, xem ảnh; sửa tệp có số dòng, tìm và thay, hoàn tác / làm lại. Lưu khi máy tính vừa
    sửa cùng tệp thì app hỏi: Tải lại / Ghi đè / Xem khác biệt. Thoát khi chưa lưu thì hỏi lại.
  - Tạo tệp / thư mục, đổi tên, chép, chuyển, xoá vào thùng rác; thùng rác khôi phục được, xoá hẳn phải xác nhận rồi
    IDE đòi vân tay.
  - Tìm theo tên và theo chữ trong dự án (mở đúng dòng khớp), xem khác biệt git, tải tệp về máy, tải tệp lên, nhờ IDE
    tải từ liên kết (chỉ `https://`), nén zip, đổi tài liệu văn phòng sang PDF.
  - "Hỏi AI về tệp này" mở phiên AI có sẵn `@đường-dẫn`.
  - Tệp bí mật (`.env`, khoá…) chỉ hiện tên, có khoá, không mở / chép / đổi tên / chuyển / nén trên điện thoại.
  - Ảnh rất lớn được thu nhỏ khi hiện để app không hết bộ nhớ.
  - App kiểm đường dẫn và tên trước khi gửi (không `..`, không `/` trong tên); IDE vẫn là nơi kiểm cuối.
- Gói mới: `re_highlight` (tô màu cú pháp, giấy phép MIT).

## 1.53.0 · 20/11/2026
### Tính năng
- IDE trên app làm được việc AI như IDE web (cần IDE công ty bật phần cho điện thoại; trước đó dùng cổng IDE giả):
  - Tab **Phiên AI**: danh sách phiên nhóm theo dự án, nhãn đang làm / chờ duyệt / kế hoạch chờ duyệt / xong / kẹt;
    kéo để làm mới, nhấn giữ để dừng phiên (có hỏi lại). Nút **Phiên mới**: chọn dự án, Claude / Codex, nhánh làm riêng.
  - Màn trò chuyện với AI: chữ chạy theo thời gian thực, gửi tin (có nhập bằng giọng nói tiếng Việt), dừng lượt, quay
    lại / làm lại từ một tin, xem các bước AI đang làm, đổi model / mức suy nghĩ / chế độ trong **Cài đặt phiên**.
  - **Bảng duyệt**: trả lời câu hỏi, duyệt lệnh, duyệt kế hoạch. Thao tác quan trọng IDE đòi xác nhận thì app hỏi vân
    tay / khuôn mặt và ký bằng khoá xác nhận; app tự viết tóm tắt từ chính lệnh sẽ gửi, chữ IDE gửi kèm chỉ nối sau
    "IDE ghi:". Mỗi yêu cầu xác nhận chỉ ký một lần, chỉ ký khi khớp đúng một thao tác đang chờ. Kế hoạch chờ duyệt
    hiện dạng Markdown (tiêu đề, gạch đầu dòng); dòng thêm / bớt trong phần khác biệt tô màu cả dòng. Duyệt xong
    chỉ đóng bảng duyệt, vẫn ở lại màn trò chuyện. Bảng vân tay ghi thao tác bằng lời dễ hiểu và chừa thanh vuốt.
  - Trả lời của AI hiện đủ Markdown (bảng, mã có nút chép, chữ màu), biểu đồ, biểu mẫu (gửi giống IDE web) và sơ đồ vẽ
    ngay trong app. Liên kết hỏi trước khi mở, chỉ mở http / https.
  - Tệp AI tạo ra (apk, zip, pdf, ảnh…): tải về có thanh tiến độ, nút Huỷ, kiểm mã băm; Android 10+ lưu vào **Tải về**,
    iPhone mở bảng chia sẻ. Tên tệp được làm sạch, giới hạn 2 GB, xoá tệp tạm sau khi lưu.
  - Màn **Tiến trình**: xem log chạy theo, huỷ tiến trình (có hỏi lại).
- Thông báo IDE: AI chờ duyệt / làm xong / tiến trình xong thì điện thoại nhận thông báo, chạm mở đúng phiên hoặc tiến
  trình. Chỉ máy đã gắn với IDE mới nhận. Gắn máy gửi kèm mã thiết bị nhận thông báo; máy chưa bật thông báo thì app báo.
- Đăng xuất thì app gỡ máy khỏi danh sách nhận thông báo IDE trên máy chủ chat (mạng lỗi vẫn đăng xuất bình thường).
- Gói mới: `markdown` (đọc Markdown) và `speech_to_text` (nhập giọng nói), giấy phép BSD. Android khai báo thêm dịch vụ
  nhận dạng giọng nói (dùng quyền micro sẵn có).

## 1.52.0 · 20/11/2026
### Tính năng
- Bước đầu đưa IDE công ty lên app (nền móng, chưa dùng được với IDE thật): khi máy chủ chat báo có IDE
  (`capabilities.ide`, chỉ máy chủ nội bộ VPSTTT) thì mục **Ứng dụng** hiện ô **IDE**. Mỗi lần mở mục IDE phải xác thực
  chủ máy bằng vân tay / khuôn mặt (không có thì dùng mã khoá màn hình); máy không đặt khoá màn hình thì không vào được.
- Màn **Gắn máy**: quét mã QR trên IDE, app tạo khoá thiết bị (Ed25519, cất trong kho bảo mật của máy) và khoá xác nhận
  P-256 nằm trong Keystore (Android) / Secure Enclave (iPhone), mỗi lần ký phải xác thực lại. Thao tác quan trọng sau này
  sẽ hỏi xác nhận bằng khoá này.
- Màn **IDE**: nối tới IDE qua máy chủ chat, bắt tay bằng chữ ký khoá thiết bị, giữ kết nối (ping mỗi ≤ 25 giây), tự nối
  lại khi rớt mạng. IDE báo đã gỡ máy thì xoá thông tin gắn; IDE từ chối khoá (chưa gắn / sai người) thì dừng, giữ
  thông tin gắn và hiện nút **Thử lại** / **Gắn lại**; gắn lại xong tự nối lại. Phiên AI và tiến trình hiện "sắp có".
- Đăng xuất hoặc đổi máy chủ thì xoá thông tin gắn IDE trên máy; khoá không dùng chéo giữa người dùng / máy chủ.
- Khoá thiết bị IDE chỉ nằm trên máy này (iPhone không sao lưu / chuyển sang máy khác). Mỗi lần gắn lại tạo khoá xác
  nhận mới; gắn hỏng thì giữ nguyên khoá cũ. IDE cần Android 9 trở lên. Rời app quá 5 phút thì phải xác thực lại trước khi
  nối lại IDE (đo bằng đồng hồ của máy tính cả lúc ngủ, chỉnh giờ hệ thống không lách được).

## 1.51.0 · 19/11/2026
### Tính năng
- Thiết lập ứng dụng có nhóm mới "Dung lượng và tải tự động":
  - "Dung lượng lưu trên máy": xem ảnh, video, tin thoại và tệp đã tải đang chiếm bao nhiêu. "Xóa bộ nhớ đệm" xoá hết
    các tệp đó (có hỏi lại; không đăng xuất, không mất tin nhắn), lần xem sau tải lại từ máy chủ.
  - "Tự tải ảnh khi dùng 4G" (mặc định bật): tắt thì khi dùng dữ liệu di động, ảnh chưa có trên máy hiện ô "Chạm để tải
    ảnh"; ảnh đã tải vẫn hiện ngay.
- Thu hồi / xoá tin nhắn (cả tin tự xoá khi hết hạn): ảnh, video, tin thoại và tệp của tin đó đã lưu trên máy bị xoá
  luôn, không còn nằm lại tới 7 ngày.
- Android: video từ 30 MB trở xuống vừa xem (phát dần từ máy chủ) được tải ngầm vào máy khi dùng Wi-Fi (hoặc khi bật tự
  tải trên 4G); lần xem sau phát thẳng từ máy, không tải lại.
- Mở cuộc trò chuyện dùng luôn danh sách tệp máy chủ gửi kèm từng tin (khi máy chủ đã cập nhật bản gửi kèm tệp), không
  phải hỏi riêng từng tin có ảnh / tệp như trước. Máy chủ cũ vẫn chạy như trước.
- Cuộc gọi đỡ hỏi máy chủ: màn gọi hỏi 5 giây một lần thay vì mỗi giây. Bên kia nhận máy thì màn chuyển ngay (qua
  realtime) và đồng hồ thời lượng tự chạy trên máy; nghe ở máy khác của mình thì màn tự đóng; mất kết nối rồi nối lại
  thì hỏi lại ngay. Hộp "Cuộc gọi đến" hỏi máy chủ 2 giây một lần (đếm ngược và rung vẫn từng giây).

## 1.50.4 · 19/11/2026
### Sửa lỗi
Giao diện app đợt 1 (theo bản rà soát giao diện 19/11):
- Hồ sơ cá nhân: mở màn Hồ sơ khi hồ sơ đã tải sẵn thì các ô trống trơn (bấm Lưu dễ ghi đè thành rỗng): nay luôn điền
  sẵn; nút Lưu khoá tới khi hồ sơ tải xong.
- Thanh tin ghim: chỉ thấy tin nằm trong trang đang tải, tin người khác ghim / tin cũ không hiện: nay lấy đúng danh sách
  ghim của máy chủ, cập nhật ngay khi có người ghim / bỏ ghim.
- Danh sách Tin nhắn: dòng phụ của nhóm là mô tả nhóm thay vì tin mới nhất: nay hiện "Tên: nội dung" như Zalo (tin của
  mình "Bạn: …", tin chỉ có tệp "Tên: đã gửi một tệp", tin bí mật "Tin nhắn bí mật"), đổi ngay khi có tin mới. Cần máy
  chủ bản mới (trả tin mới nhất + tên người gửi cho mọi nhóm); máy chủ cũ vẫn hiện mô tả nhóm như trước.
- Giờ tin nhắn chỉ hiện khi chạm vào tin: nay giờ hiện dưới tin cuối của mỗi cụm tin; chat 1-1 có "Đã gửi" dưới tin
  cuối của mình và "Đã xem" dưới tin người kia đã xem tới; nhóm chỉ có giờ.
- Đăng xuất: hỏi lại trước khi đăng xuất; tự đăng xuất không còn hiện băng "Phiên đăng nhập đã kết thúc" ở màn đăng nhập.
- Phê duyệt: bấm Duyệt thì hỏi lại; Từ chối bắt buộc nhập lý do; nút đang gửi hiện vòng quay, không bấm hai lần được.
- Tạo / sửa cuộc họp: thoát khi còn thay đổi chưa lưu thì hỏi "Bỏ thay đổi?"; chưa sửa gì thì thoát thẳng (vẫn vuốt lùi
  được).
- Đăng nhập: chữ "Ghi nhớ đăng nhập" không còn xuống 3 dòng, bấm cả dòng để tích; gợi ý ô tài khoản đổi sang ví dụ chung
  `ban@congty.vn`.

## 1.50.3 · 19/11/2026
### Sửa lỗi
- Không ra được bản Android trên CH Play / tệp APK từ bản 1.50.0: bước kiểm quyền của bản phát hành chặn hẳn quyền ghi
  bộ nhớ, trong khi app cần quyền này (chỉ trên Android 9–10) để "Lưu ảnh / video về máy". Nay quyền này được chấp nhận
  khi giới hạn tới Android 10 như hướng dẫn của Google; khai không giới hạn, khai cho Android mới hơn, quyền đọc bộ nhớ
  / thư viện ảnh vẫn bị chặn như cũ. Bản iPhone không bị ảnh hưởng.

## 1.50.2 · 18/11/2026
### Sửa lỗi
Rà soát cuộc gọi, xem video / ảnh / tin thoại và kho tệp trên máy (18/11):
- Cuộc gọi:
  - Gác máy khi màn gọi còn đang chuẩn bị (mạng chậm) làm micro / camera vẫn bật, iPhone còn "cuộc gọi ma" trên thanh
    trạng thái, Android kẹt thông báo "đang gọi": nay dừng hẳn và báo kết thúc.
  - Bấm Tắt tiếng trên giao diện cuộc gọi của iPhone (màn hình khoá) mà bên kia vẫn nghe thấy: nay đồng bộ hai chiều
    với nút Mic trong app.
  - Màn gọi kẹt "Đang khôi phục kết nối…" mãi sau lần mất kết nối thứ hai: nay luôn có hạn kết thúc.
  - Đổi Wi-Fi ↔ 4G giữa cuộc gọi: lấy lại thông tin máy chủ chuyển tiếp trước khi khôi phục, gửi lại yêu cầu khôi phục
    nếu chưa có trả lời, bên nhận cũng xin khôi phục được; bên nhận chờ 30 giây thay vì 15 giây.
  - Tín hiệu kết nối chỉ gửi một lần nên mất một gói là treo "Đang kết nối": nay gửi lại "sẵn sàng" / offer / ICE khi
    chưa có trả lời (có giới hạn, kể cả khi lượt gửi đầu lỗi mạng); các bước thương lượng chạy lần lượt và không bị
    lệnh mạng chậm chặn; lỗi phụ không còn cắt cả cuộc gọi. App đọc đúng lý do của yêu cầu thương lượng lại (bật
    camera / xin khôi phục kết nối) mà trước đây luôn bị bỏ trống.
  - Mạng chập chờn đúng lúc có cuộc gọi đến bị coi là "cuộc gọi đã kết thúc" (tắt chuông, rồi 8 giây sau hộp cuộc gọi
    hiện lại): nay thử lại, chỉ tắt khi máy chủ báo thật sự đã kết thúc; đã bấm Nghe trên màn hình khoá thì vẫn mở
    màn gọi, không bỏ treo cuộc gọi im lặng.
  - Cuộc gọi video mà camera bị từ chối / đang bận thì hỏng cả cuộc: nay chuyển sang chỉ thoại. Nhận cuộc gọi: lấy
    micro trước rồi mới nhận; thiếu quyền micro thì báo trên máy này và không nhận, nhưng không từ chối thay người
    dùng (máy khác của họ vẫn đổ chuông), không còn "nhận rồi cắt".
  - Gọi video khi đang đeo tai nghe Bluetooth / có dây không còn bị ép ra loa ngoài.
  - Đồng hồ cuộc gọi chạy khi chưa có tiếng: nay hiện "Đang kết nối…" tới khi thông thật sự.
  - Bắt đầu / nhận cuộc gọi thì tin thoại, video đang phát tự dừng.
- Xem video:
  - Android: video phát dần bị đứng hình khi đường phát hết hạn (xem lâu hơn 15 phút / tạm dừng lâu), bấm phát không
    phản hồi: nay tự xin đường mới và phát tiếp đúng chỗ; không được thì báo lỗi có nút thử lại (không tự tải cả
    tệp khi người dùng không bấm, tránh tốn 4G).
  - Nút Phát / Tạm dừng nay đổi theo trạng thái thật (phát hết, bị hệ thống dừng).
  - iPhone không xem được video trên 250 MB: nay xem được tới mức gửi tối đa (vẫn chỉ tải khi bấm, có phần trăm).
  - Cuộn khỏi video / tin thoại đang tải không còn huỷ lượt tải (quay lại vẫn thấy phần trăm).
  - Video cũ chưa có ảnh bìa: chạm khi đang mở khung xem trước thì sẵn sàng là phát luôn.
  - Xem rồi lưu video vào thư viện ảnh không còn tải lại lần nữa (dùng chung một tệp đã lưu).
- Ảnh trên 5 MB nay xem được toàn màn hình (tới 30 MB; lớn hơn thì hiện ảnh thu nhỏ).
- Tin thoại / video không còn phát chồng lên nhau: phát cái mới thì cái đang phát tự dừng; tin đang tải dở không tự
  phát chen ngang khi người dùng đã bấm phát cái khác hoặc đang trong cuộc gọi.
- Mở tệp: đã rời phòng chat thì không tự bật app khác lên khi tải xong; truyền đúng loại tệp cho app mở.
- Kho tệp trên máy: tệp vừa dùng (đang phát / đang mở bằng app khác) không bị xoá khi kho đầy; mở một tệp rất lớn
  không còn xoá sạch kho; ghi nhiều thì dọn ngay để giữ mức 1 GB; không ghi tệp vào kho sau khi đã đăng xuất. Mục Tệp
  chia sẻ không còn xoá nhầm tệp đang tải dở của lượt khác.

## 1.50.1 · 18/11/2026
### Sửa lỗi
- CI nhánh chính đỏ từ khi gộp bản 1.50.0 (bước `flutter pub get --enforce-lockfile`), nên đẩy tag TestFlight / CH Play
  sẽ không dựng được. Nguyên nhân: tệp khoá thư viện `pubspec.lock` được tạo bằng Flutter bản mới hơn bản CI dùng
  (3.44.9): 7 thư viện đi kèm SDK (`clock`, `intl`, `matcher`, `meta`, `stack_trace`, `test_api`, `vector_math`) bị
  ghi bản mới hơn, và còn sót thư viện `listen` không dùng nữa. Nay tạo lại tệp khoá bằng đúng Flutter 3.44.9 của CI.
  Không đổi tính năng.

## 1.50.0 · 18/11/2026
### Tính năng
- Ấn giữ tin nhắn nay mở bảng thao tác mới kiểu Zalo thay cho bảng nút cũ: nền phía sau mờ đi, trên cùng là hàng
  cảm xúc nhanh (❤️ 👍 😆 😮 😭 😡, nút "+" mở thêm), giữa là tin nhắn đang chọn, dưới là thẻ trắng xếp 4 cột, mỗi
  thao tác một biểu tượng màu và chữ bên dưới (Trả lời, Chuyển tiếp, Sao chép, Lưu ảnh, Ghim, Nhắc, Tạo task,
  Thread…). Bảng hiện ngay chỗ ngón tay nhấn; báo cáo / chặn để cuối, màu đỏ.
- Lưu ảnh / video về máy: nút tải về ở góc trên khi xem ảnh toàn màn hình, và ô "Lưu ảnh" / "Lưu video" khi ấn giữ
  tin nhắn có ảnh / video. Lưu thẳng vào thư viện Ảnh (iPhone) / Thư viện (Android); lần đầu máy hỏi quyền thêm ảnh.

### Sửa lỗi
- Video trên iPhone: khi đang tải video về để phát, nay hiện vòng tiến độ có số phần trăm thay vì vòng quay mãi; tải
  hỏng thì hiện "Không phát được video, chạm để thử lại" và chạm lại được (trước đây nút bị khoá, phải thoát phòng chat
  vào lại).

## 1.49.0 · 18/11/2026
### Tính năng
- Lưu tệp đã tải trên điện thoại 7 ngày: ảnh, ảnh thu nhỏ, ảnh bìa video, video, tin nhắn thoại, tệp đính kèm, ảnh
  đại diện và mục "Tệp chia sẻ" tải một lần là xem lại được ngay, kể cả sau khi tắt / mở lại app, không tải lại từ
  máy chủ (log máy chủ 17/11: 86% lượt tải tệp là tải lại tệp đã có). Trước đây ảnh chỉ giữ trong bộ nhớ, video / tin
  thoại bị xoá khi rời màn hình, còn tệp chỉ giữ tới lần mở app sau.
  - Tệp không mở lại trong 7 ngày thì tự xoá; tổng kho tối đa 1 GB, đầy thì xoá tệp lâu không dùng nhất trước. App tự
    dọn khi mở và sau khi tải.
  - Kho chia riêng theo máy chủ và tài khoản: đăng xuất, đổi máy chủ hay phiên bị thu hồi thì xoá cùng tệp đính kèm như
    trước; tài khoản khác đăng nhập trên máy không đọc được.
  - Android: video lần đầu vẫn phát dần (không phải chờ tải hết); video đã tải về trước đó thì phát thẳng từ máy.
### Sửa lỗi
- Ảnh bị máy chủ từ chối (403 / 404, ví dụ ảnh đại diện kiểu cũ người khác không có quyền xem) bị app hỏi lại liên tục
  mỗi lần vẽ lại màn hình (log 17/11: một ảnh 42 lần). Nay app nhớ lỗi 10 phút rồi mới thử lại.
- Mở lại một phòng chat, app hỏi lại máy chủ danh sách tệp đính kèm của từng tin có tệp (log 17/11: cùng một tin 18
  lần). Nay app nhớ trong lúc đang chạy; máy chủ báo tin vừa được gắn thêm tệp thì hỏi lại.
  Không đổi giao diện; máy chủ cũ vẫn dùng được (máy chủ bản mới trả "không đổi" cho trình duyệt web).

## 1.48.2 · 18/11/2026
### Sửa lỗi
- Dựng bản Android khi đẩy tag (mobile-v1.0.20) bị hỏng: kho thư viện Maven Central trả "429 Too Many Requests" (giới
  hạn lượt tải theo địa chỉ máy dựng của GitHub) vì mỗi lần dựng đều tải lại toàn bộ thư viện Gradle. Nay bước kiểm tra
  và bước dựng lưu đệm thư viện Gradle (dùng lại bộ đệm của nhánh chính), và bước dựng bản Android ký tự thử lại tối đa
  3 lần (chờ 1 rồi 2 phút) khi bị lỗi tải. Không đổi mã app.

## 1.48.1 · 18/11/2026
### Sửa lỗi
- Gọi tới lúc máy đang khoá / app đang chạy nền thì bắt máy được nhưng không nghe thấy gì, cuộc gọi treo ở "Đang kết
  nối" (lỗi có từ bản 1.47.1, TestFlight mobile-v1.0.19). Nguyên nhân: từ 1.47.1 màn gọi dùng chung kết nối thời gian
  thực của app thay vì mở kết nối mới; khi máy khoá, iPhone tạm dừng app nên kết nối này chết mà app vẫn tưởng còn
  mở, nên tín hiệu bắt đầu cuộc gọi không tới được (log máy chủ 18/11 có cả hai kiểu: bên nghe không nhận được, bên
  gọi không nhận được). Nay làm như Signal / WhatsApp, chuẩn bị ngay trong lúc chuông reo:
  - chuông vừa reo (màn hình khoá, thông báo, hộp "Cuộc gọi đến") là app kiểm kết nối và nối lại ngay, nên bấm Nghe
    thì kết nối thường đã sẵn;
  - kết nối im quá 35 giây (bình thường máy chủ trả lời mỗi 25 giây) bị coi là đã chết và được nối lại ngay; im vài
    giây thì hỏi thử máy chủ, không thấy trả lời thì nối lại;
  - bấm Nghe là nhận cuộc gọi ngay, mở micro / camera song song; chỉ bước cuối (báo "sẵn sàng" cho người gọi) mới chờ
    kết nối sống, tối đa 5 giây, không chờ trước khi nhận máy như bản sửa đầu;
  - mở lại app từ nền cũng kiểm và nối lại ngay.
- iPhone: bấm Nghe / Từ chối / Kết thúc trên giao diện cuộc gọi của iPhone (màn hình khoá), app chưa bao giờ báo lại
  "đã xử lý" cho hệ thống (lỗi có từ 27/10). iPhone chỉ mở âm thanh cho cuộc gọi sau khi app báo đã xử lý lệnh Nghe,
  nên khi máy khoá có thể không nghe được dù đã kết nối. Nay app báo ngay khi bấm, như mẫu chuẩn của Apple. Phần này
  chỉ kiểm được trên iPhone thật.
  Không đổi giao diện, không cần cập nhật máy chủ; cần đẩy bản TestFlight mới để có bản sửa.

## 1.48.0 · 17/11/2026
### Tính năng
- Chuyển sang video ngay trong cuộc gọi thoại: màn gọi có nút "Video" khi đã kết nối. Bấm là bật camera của mình,
  loa ngoài bật theo, có nút tắt camera và đổi camera. Bên kia tự chuyển sang màn video và có nút "Bật camera" để bật
  camera của họ. Camera bật giữa chừng dùng cùng cấu hình video nhẹ như cuộc gọi video (960×540, tối đa 800 kbps).
  Nếu máy bên kia còn dùng bản cũ chưa hỗ trợ, sau 8 giây camera tự tắt và app báo rõ.
### Sửa lỗi
- Đã bắt máy mà hộp "Cuộc gọi đến" vẫn hiện lại: khi nghe từ màn hình khoá / thông báo của điện thoại, app mở lên còn
  thấy cuộc gọi "đang đổ chuông" (máy chủ chưa kịp nhận lệnh nghe) nên hiện hộp lần nữa. Nay cuộc gọi đã nghe hoặc màn
  gọi đang mở thì không hiện lại hộp, và chỉ mở màn gọi đúng một lần.
- Đang trong cuộc gọi mà có người khác gọi tới thì lỗi:
  - cuộc gọi tới sau được tự từ chối với lý do "đang bận", không hiện hộp, không đổ chuông;
  - người gọi thấy "Người nhận đang bận trong cuộc gọi khác.";
  - đang có cuộc gọi mà bấm gọi người khác thì app báo "Bạn đang trong một cuộc gọi khác.".
  Cần máy chủ bản 1.48.0 để người nhận đang bận cũng thấy cuộc gọi nhỡ.
- Bước kiểm tra tự động của app (định dạng mã) báo đỏ trên nhánh chính sau bản 1.47.x vì 2 tệp chưa định dạng, nên
  tag TestFlight / Google Play không dựng được: đã định dạng lại, không đổi mã.

## 1.47.2 · 17/11/2026
### Giao diện
- Chữ trong app dùng phông của hệ thống giống Zalo trên điện thoại: iPhone hiện bằng San Francisco (phông của Apple),
  Android hiện bằng Roboto. Trước đây app tự kèm phông Roboto nhưng menu, hộp thoại, một số nút lại theo phông hệ
  thống nên trên iPhone chữ bị lẫn hai kiểu; nay toàn app cùng một phông, chữ Việt hiển thị chuẩn của máy. App nhẹ hơn
  khoảng 0,5 MB vì không còn kèm phông chữ.

## 1.47.1 · 17/11/2026
### Sửa lỗi
- Bớt giật / đơ khi nhiều người gọi nhau liên tục (máy chủ không quá tải; nguyên nhân ở app)
  - Phòng chat, màn gọi dùng chung một kết nối realtime sống suốt phiên. Trước đây mỗi lần mở / rời một cuộc trò chuyện
    hay vào màn gọi, app mở kết nối mới rồi đóng (kết nối chỉ sống khoảng 20 giây), kèm tải lại hàng loạt dữ liệu, làm
    điện thoại giật đúng lúc đang gọi. Nay rời phòng chỉ rời phòng; không còn màn nào nghe thì 30 giây sau mới đóng kết nối.
  - Mở phòng chat / bắt đầu cuộc gọi không còn tải lại hồ sơ của chính mình mỗi lần (lấy từ phiên đăng nhập trên máy).
  - Gọi video quay 960×540, 24 hình/giây, tối đa 800 kbps (trước: 1280×720 không giới hạn): máy đỡ nóng, nhiều cuộc gọi
    cùng một Wi-Fi văn phòng không còn chiếm hết băng thông; mạng yếu thì hình giảm độ nét trước, giữ chuyển động mượt.

## 1.47.0 · 17/11/2026
### Tính năng
- Trạng thái hoạt động (chấm xanh "Đang hoạt động") cập nhật gần như ngay lập tức: app nhận sự kiện `PresenceChanged`
  từ máy chủ qua kết nối realtime thay vì chờ lượt hỏi lại 30 giây. Mở lại app hoặc nối lại mạng thì app tự tải lại
  trạng thái. Máy chủ chưa có sự kiện này thì app vẫn hỏi lại mỗi 30 giây như cũ.
- Hồ sơ đồng nghiệp: chạm vào ảnh đại diện để xem toàn màn hình, phóng to bằng hai ngón, chạm hoặc vuốt xuống để đóng.
  Người chưa có ảnh thì ảnh đại diện không bấm được.
- Thiết lập ứng dụng làm lại cho nền sáng: mỗi nhóm là một thẻ trắng bo góc trên nền xám, tiêu đề nhóm chữ xám thay
  chữ xanh, nút cuối dòng ("Cho phép", "Xóa", "Cập nhật"...) thành nút viên thuốc xám. Nền tối giữ như cũ. Bỏ đường kẻ
  thừa khi dòng "Tự khóa sau" / quyền riêng tư cuộc gọi bị ẩn.

## 1.46.1 · 17/11/2026
### Sửa lỗi
- Bước kiểm tra tự động của app báo đỏ sau bản 1.46.0 nên không dựng được bản TestFlight / Google Play: màn hồ sơ đồng
  nghiệp gọi thẳng thư viện mạng (Dio) để nhận biết lỗi "không có quyền xem / không tìm thấy", trái luật kiến trúc của app.
  Nay màn này dùng hàm dùng chung `failureKindOf` ở lớp xử lý lỗi; hồ sơ không xem được (403 / 404) vẫn báo rõ, không có
  nút thử lại như trước, lỗi mạng vẫn có nút thử lại.

## 1.46.0 · 17/11/2026
### Tính năng
- Xem hồ sơ đồng nghiệp ngay trong chat
  - Chat 1-1: bấm ảnh hoặc tên ở đầu phòng chat, hoặc chọn "Xem hồ sơ" trong menu ≡, để mở hồ sơ người kia. Menu chat
    1-1 không còn mục "Chi tiết nhóm" (trước đây mở nhầm trang chi tiết nhóm cho cuộc trò chuyện riêng). Ở nhóm, bấm
    ảnh / tên vẫn mở chi tiết nhóm.
  - Trong nhóm: bấm ảnh người gửi cạnh tin nhắn (trừ tin của bot) để xem hồ sơ người đó, có nút Nhắn tin / Gọi thoại /
    Gọi video mở chat riêng với họ.
  - Hồ sơ gồm ảnh, tên, chức danh · phòng ban, trạng thái hoạt động, email và điện thoại (có nút chép), nơi làm việc,
    ngày vào làm. Máy chủ chỉ trả hồ sơ người cùng tổ chức; không xem được thì báo rõ, mất mạng thì có nút Thử lại.
- Màn chào khi cuộc trò chuyện chưa có tin nhắn (thay câu "Bắt đầu cuộc trò chuyện")
  - Chat 1-1: ảnh người kia trong các vòng "sóng chào", câu "Gửi lời chào tới {tên}", nút "Vẫy tay chào" gửi ngay 👋
    (giống web) và 3 câu gợi ý bấm vào là điền sẵn vào ô soạn để sửa trước khi gửi.
  - Nhóm: "Hãy là người mở đầu cuộc trò chuyện" và nút "Chào cả nhóm". Chat với bot tự động: lời mời chung, không có
    nút. Đang chặn người kia hoặc chat bot thông báo: không có nút gửi.

## 1.45.1 · 17/11/2026
### Giao diện
- Thanh trên cùng màn chat nhẹ hơn
  - Nền sáng: thanh không còn màu xanh đặc mà là nền trắng có đường kẻ mảnh bên dưới, giống các màn Tin nhắn, Bạn bè,
    Cài đặt. Tên người / nhóm chữ đậm màu chữ chính, dòng "Đang hoạt động" / số thành viên màu xám, nút gọi thoại,
    gọi video và nút ba gạch màu xanh; icon giờ / pin của điện thoại chuyển sang màu tối để vẫn thấy rõ.
  - Nền tối: giữ nền tối như cũ, nút gọi đổi sang màu xanh dịu cho đồng bộ.

## 1.45.0 · 17/11/2026
### Giao diện
- Nút gọi ở trang Bạn bè và màn Thiết lập ứng dụng gọn, liền mạch hơn
  - Hai nút gọi thoại / gọi video cuối mỗi dòng đồng nghiệp đổi sang biểu tượng nét mềm bo tròn (giống kiểu Zalo),
    cỡ 24, màu chữ phụ; vùng bấm giữ 44.
  - Thiết lập ứng dụng (Cài đặt → Thiết lập nâng cao) ở nền sáng không còn dải xám chia khối như trang web: nền trang
    trùng nền các dòng, tiêu đề nhóm chữ màu xanh, các nhóm cách nhau bằng khoảng trắng. Nền tối giữ như cũ.
  - Chủ đề và Ngôn ngữ không còn hộp thả xuống: dòng hiện lựa chọn hiện tại, bấm vào mở bảng chọn trượt từ dưới lên.
  - Mọi biểu tượng trên màn dùng chung một bộ nét mềm (trước trộn hai kiểu).
  - Bỏ dòng mô tả nhỏ dưới mỗi mục, mỗi mục gọn một dòng. Giờ yên lặng hiện giờ bên phải cạnh công tắc; mục "Ai được
    gọi cho tôi" chỉ hiện dòng phụ khi không tải được (để biết chạm là thử lại).

## 1.44.4 · 17/11/2026
### Sửa lỗi bảo mật
- Đăng nhập SSO (OIDC) dùng PKCE: mỗi lần bấm đăng nhập SSO, app tạo một mã bí mật chỉ giữ trong bộ nhớ và gửi bản
  băm lên máy chủ; khi trình duyệt trả về, app phải trình đúng mã bí mật đó mới đổi được token. Trước đây một app khác
  cài trên máy đăng ký cùng đường dẫn `webtui://` có thể chặn mã đăng nhập và chiếm phiên. Giao diện không đổi.
  - Cần máy chủ đã cập nhật bản có PKCE mới được bảo vệ; với máy chủ cũ, SSO vẫn đăng nhập được như trước.

## 1.44.3 · 17/11/2026
### Sửa lỗi
- Chat bot thông báo hiện đúng giờ và nội dung tin mới nhất; chấm "đang hoạt động" khớp giữa danh sách và chi tiết nhóm
  Dòng bot thông báo ở màn Tin nhắn trước đây hiện giờ tạo kênh (vd. 09:45) và chữ "Thông báo của bạn" dù tin mới nhất
  (vd. cuộc gọi nhỡ lúc 10:35) đến sau. Nay hiện đúng giờ và nội dung tin bot mới nhất (cần máy chủ bản mới; máy chủ cũ
  vẫn hiện như trước). Danh sách thành viên trong chi tiết nhóm trước đây hiện chấm xanh cho mọi người còn trong nhóm;
  nay chấm xanh chỉ hiện khi người đó thật sự đang trực tuyến, cùng nguồn với màn Tin nhắn và Danh bạ, và cả ba nơi tự
  cập nhật mỗi 30 giây.

## 1.44.2 · 17/11/2026
### Dọn mã
- Bỏ mã không còn dùng, không đổi chức năng hay giao diện
  - Xoá 3 tệp không còn nơi nào mở / gọi: bảng lịch sử phiên bản ghi chú / bảng trắng (chưa từng gắn vào màn nào)
    và DTO workspace cũ.
  - Xoá các hàm không ai gọi: các hàm đọc phản hồi máy chủ kiểu cũ trong DTO hội thoại / đăng nhập, hàm chọn icon hai lớp
    cho lối tắt, hàm icon tệp chia sẻ, hàm in JSON và một hàm xoá token xác thực lại rỗng. Tổng bớt khoảng 900 dòng.
  - Nén không mất dữ liệu 5 ảnh icon đơn sắc Android (30,2 KB còn 24,7 KB); điểm ảnh giống hệt bản cũ.

## 1.44.1 · 17/11/2026
### Sửa lỗi
- Cài đặt: thanh Âm lượng và Cỡ chữ nay có tác dụng thật (trước đây kéo chỉ di chuyển nút, không đổi gì, không lưu)
  - Cỡ chữ: 7 nấc từ 85% tới 130% (mặc định 100%); kéo là chữ cả app đổi ngay, nhân thêm với cỡ chữ của điện thoại, tổng
    giữ trong 80%–150% để màn hình không vỡ. Được lưu lại, mở lại app vẫn giữ.
  - Âm lượng: chỉnh độ to nhạc chuông cuộc gọi đến (khi đang mở app), chuông chờ khi gọi đi và âm báo kết thúc / không
    liên lạc được, nấc 10%; kéo về 0 thì không đổ chuông (vẫn rung, vẫn hiện cuộc gọi). Thả tay khỏi thanh là phát thử tiếng chuông khoảng 1,5 giây. Âm báo tin nhắn
    do điện thoại phát theo âm lượng thông báo của máy nên không đổi theo thanh này.
  - Chữ to không còn làm nhãn "Âm lượng" bị cắt thành "Âm lượ…".

## 1.44.0 · 17/11/2026
### Tính năng
- Đẩy tag là tự cập nhật app trên CH Play
  - Sau khi đẩy tag `mobile-vX.Y.Z`, GitHub build, ký, kiểm bản AAB rồi tự đưa lên Google Play, không phải tải AAB về và
    tạo bản phát hành bằng tay trên Play Console nữa. Mặc định vẫn tắt; bật bằng biến `ENABLE_ANDROID_PLAY_UPLOAD=true`
    trong môi trường `production` của GitHub, kèm khoá tài khoản dịch vụ Google `PLAY_SERVICE_ACCOUNT_JSON`.
  - Chọn kênh bằng `PLAY_TRACK` (mặc định `internal`; `production` là cập nhật thẳng cho người dùng). Muốn phát hành dần
    thì đặt `PLAY_ROLLOUT_FRACTION` (vd `0.2` = 20% người dùng), sau đó tăng dần trên Play Console.
  - Mục "Có gì mới" trên CH Play lấy từ lời nhắn của tag (`git tag -a ... -m "..."`, tối đa 500 ký tự); tag không có lời
    nhắn thì ghi "Cải thiện và sửa lỗi.". Chữ ký số của tag được lọc bỏ, không lọt vào ghi chú.
  - Bản lên kênh `production` vẫn qua Google duyệt như khi tải lên bằng tay; người dùng nhận bản mới sau khi duyệt xong.

## 1.43.1 · 17/11/2026
### Sửa lỗi
- iPhone không nhận được thông báo tin nhắn khi thoát ra màn hình chính: app chưa bao giờ xin mã thông báo của Apple nên
  máy chủ không có địa chỉ để gửi tin (mọi iPhone đăng ký "không nhận thông báo"). Nay app xin mã ngay khi mở, chờ có mã
  rồi mới đăng ký với máy chủ, và tự thử lại sau 10 giây / 30 giây / 2 phút nếu mã đến muộn.
- Chuẩn bị cho thông báo hiển thị từ máy chủ: tin đẩy nào iPhone đã tự hiện thì app không hiện thêm một thông báo nữa.
- Lưu ý: cuộc gọi đến trên iPhone khi app đã thoát còn cần khoá APNs đặt trên máy chủ (không nằm trong bản app).

## 1.43.0 · 17/11/2026
### Tính năng
- Trình soạn Ghi chú làm lại giống app Ghi chú iPhone: một ô soạn, dòng đầu là tiêu đề, tự lưu, định dạng hiện trực tiếp
  - Mở ghi chú là sửa được ngay: bỏ chế độ xem riêng, nút Sửa, nút Lưu và ô tiêu đề riêng. Dòng đầu tiên tự thành tiêu
    đề (chữ lớn); trên cùng ghi ngày giờ sửa. Ghi chú tự lưu sau khi ngừng gõ khoảng 1 giây, khi bấm Xong, khi rời màn
    hoặc chuyển sang app khác. Ghi chú mới chưa gõ gì thì không tạo.
  - Định dạng hiện thẳng khi gõ, không thấy ký hiệu markdown: tiêu đề / đề mục / đề mục phụ, đậm, nghiêng, gạch ngang,
    mã, khối đơn cách, danh sách chấm, danh sách số, trích dẫn; liên kết http và #tag tô màu. Ô tick tròn bấm thẳng
    để đánh dấu xong (lưu ngay). Enter ở dòng danh sách / ô tick tự thêm dòng cùng kiểu, Enter ở dòng trống thì thoát
    danh sách, xoá lùi ở đầu dòng thì bỏ kiểu danh sách.
  - Thanh công cụ dưới cùng (nằm trên bàn phím khi đang gõ): Aa mở bảng định dạng, nút ô tick, nút máy ảnh, nút soạn
    ghi chú mới. Nút Xong trên đầu để ẩn bàn phím.
  - Gõ #tag trong ghi chú để gắn tag, xoá chữ là bỏ tag. Tag đặt từ trước (không có trong chữ) vẫn giữ, sửa ở menu ⋯
    → Tag.
  - Ảnh trong ghi chú: chụp ảnh, chọn ảnh (tối đa 10 ảnh một lần) hoặc chọn tệp. Ảnh hiện thành lưới ngay trong ghi
    chú, bấm để xem to (vuốt qua lại, phóng to); gỡ khỏi ghi chú bằng nhấn giữ hoặc trong màn xem ảnh (có hỏi lại).
    Tệp lớn được tải lên từng phần.
  - Menu ⋯: ghim / bỏ ghim, chuyển thư mục, tag, sao chép nội dung, xoá ghi chú.
  - Ghi chú vừa được sửa ở thiết bị khác: dừng tự lưu, cho chọn Giữ bản của tôi (ghi đè) hoặc Tải bản mới nhất. Rời
    màn khi chưa lưu được (mất mạng) thì hỏi ở lại hay bỏ phần chưa lưu. Xoá hết chữ của ghi chú cũ rồi thoát thì hỏi
    xoá ghi chú hay giữ bản đã lưu.
  - Nội dung vẫn lưu dạng markdown như trước nên trang web và ghi chú cũ vẫn đọc / sửa bình thường.

## 1.42.0 · 17/11/2026
### Tính năng
- Màn cuộc gọi đến mới (tông sáng, có hiệu ứng), bộ âm thanh cuộc gọi mới; sửa lỗi không hiện tên người gọi
  - Cuộc gọi đến khi đang mở app hiện toàn màn hình thay cho hộp thoại nhỏ: nền trắng pha nhẹ màu theo người gọi (giao
    diện tối thì dịu theo nền tối), ảnh đại diện lớn, tên người gọi chữ lớn, nhãn Cuộc gọi thoại / video đến. Hai nút
    tròn lớn Từ chối (đỏ) và Trả lời (xanh; gọi video thì biểu tượng máy quay).
  - Hiệu ứng cuộc gọi: màn trượt lên khi xuất hiện, ba vòng sóng lan ra quanh ảnh, ảnh "thở" nhẹ, nút Trả lời lắc như
    chuông reo và nảy nhẹ, ba chấm chạy ở dòng "đang gọi cho bạn", mảng màu nền trôi chậm. Máy bật giảm chuyển động thì
    tắt hết; màn nhỏ tự thu gọn, không tràn.
  - Thêm nút Nhắn tin (từ chối rồi mở ngay trò chuyện với người gọi) và Tắt chuông (im chuông, rung mà cuộc gọi vẫn
    chờ để trả lời). Cuộc gọi nhóm đổ chuông dùng cùng màn: tên nhóm, "người gọi đang gọi nhóm".
  - Bộ âm thanh mới: nhạc chuông khi có cuộc gọi đến (cả chuông gốc Android khi app chạy nền), tiếng chờ khi gọi đi,
    tiếng kết thúc khi gác máy / bên kia gác / bị từ chối, lời báo không liên lạc được khi gọi đi mà hết giờ không ai
    bắt máy. Bỏ hai tệp chuông cũ. iPhone khi app chạy nền vẫn dùng chuông hệ thống (gói cuộc gọi chưa cho đổi).
  - Sửa lỗi màn cuộc gọi đến chỉ ghi "Cuộc gọi đến", không có tên người gọi: báo cuộc gọi qua kết nối thời gian thực
    (lúc đang mở app) không kèm tên, app chỉ tra danh bạ đã tải sẵn. Nay app tìm người gọi theo danh bạ / thành viên,
    trò chuyện 1-1 của cuộc gọi, và nếu chưa có thì hỏi máy chủ danh sách thành viên cuộc trò chuyện để điền tên + ảnh
    (màn vẫn hiện ngay, tên cập nhật khi tải xong). Màn gọi sau khi trả lời cũng mang đúng tên người gọi.

## 1.41.1 · 17/11/2026
### Sửa lỗi
- iPhone (bản TestFlight): xem được video gửi trong nhóm, video và ghi âm ở mục Tệp
  - Trước đây mở lên chỉ thấy ảnh bìa, hình không chạy, đồng hồ đứng ở 0:00, không báo lỗi. Nguyên nhân: trên iPhone, app
    phát thẳng từ đường dẫn phát dần của máy chủ và trình phát của iPhone đứng ở bước chuẩn bị mà không báo lỗi, nên app
    cũng không lùi về cách khác. Tin thoại trong tin nhắn (tải về máy rồi mới phát) vẫn nghe được bình thường.
  - Nay trên iPhone, video và ghi âm luôn được tải về máy rồi phát (như tin thoại). Video lớn sẽ chờ tải xong mới chạy.
  - Trên Android, nếu phát dần quá 12 giây chưa sẵn sàng thì app tự tải tệp về rồi phát, không đứng hình mãi.

## 1.41.0 · 17/11/2026
### Tính năng
- Ấn giữ một cuộc trò chuyện ở màn Tin nhắn để mở menu thao tác (giống nút ba chấm của Zalo trên web)
  - Menu hiện ngay tại dòng vừa ấn (dòng gần đáy thì menu bật lên phía trên), dòng đó được tô nền để biết menu của ai.
  - Chat 1-1: Ghim hội thoại, Đánh dấu chưa đọc / đã đọc, Tắt / Bật thông báo, Ẩn trò chuyện, Xoá hội thoại, Báo xấu.
  - Nhóm: như trên nhưng thay "Xoá hội thoại" bằng Rời nhóm (hoặc Xoá nhóm nếu bạn có quyền xoá), không có Báo xấu.
    Kênh nghiệp vụ (Đơn hàng, Gia hạn...) chỉ có Đánh dấu đã đọc / chưa đọc vì chỗ của chúng cố định.
  - Ghim, đánh dấu chưa đọc và ẩn được lưu trên máy này, riêng cho từng tài khoản: cài lại app hoặc dùng máy khác sẽ
    không còn. Hội thoại ghim nằm trên cùng danh sách.
  - Đánh dấu chưa đọc hiện số 1 tới khi mở lại hội thoại. Đánh dấu đã đọc báo lên máy chủ như khi mở phòng (máy khác
    cũng hết số chưa đọc); mất mạng thì báo lỗi và giữ nguyên số. Ẩn trò chuyện: biến khỏi danh sách, gõ tên vào ô tìm để mở lại;
    có tin nhắn mới thì tự hiện lại.
  - Xoá hội thoại (chat 1-1) hỏi lại trước khi gỡ khỏi danh sách trên máy này; tin nhắn trên máy chủ vẫn còn, có tin mới
    thì hội thoại hiện lại. Tắt thông báo, Rời / Xoá nhóm và Báo xấu dùng đúng chức năng sẵn có của máy chủ.

## 1.40.0 · 17/11/2026
### Tính năng
- Trang Bạn bè thiết kế lại kiểu Zalo
  - Bỏ tiêu đề lớn: ô tìm đồng nghiệp ngay trên cùng, hai tab gạch chân Đồng nghiệp / Nhóm.
  - Danh bạ chia nhóm theo chữ cái A–Z (bỏ dấu tiếng Việt: "Ánh" vào A, "Đức" vào D; tên bắt đầu bằng số / ký tự lạ vào
    nhóm "#" ở cuối), tiêu đề chữ cái dính khi cuộn.
  - Mỗi người có nút gọi thoại và gọi video bên phải tên: bấm là mở chat riêng và gọi ngay. Người đã chặn hoặc chưa
    mở được chat riêng thì không có hai nút này.
  - Chỉ hiện tên như Zalo; email chỉ hiện khi hai người trùng tên để phân biệt.
- Bộ icon ứng dụng tab Công việc dạng ô màu bo góc kiểu mini app: Lịch họp cam, Tệp xanh lá, Ghi chú tím, các ứng dụng
  khác theo màu máy chủ đặt; ô "Thêm" viền đứt. Giao diện sáng: nền ô màu pastel rất nhạt, biểu tượng mang màu riêng
  tươi và nhạt (vẫn đủ tương phản 3:1 để nhìn rõ), ô "Thêm" xanh rất nhạt (không còn xám); giao diện tối: ô màu đậm, biểu tượng trắng.
- Khung phòng chat kiểu Zalo
  - Thanh đầu nền xanh, chữ và nút gọi / gọi video / menu màu trắng (nền tối: thanh tối, chữ sáng).
  - Nền danh sách xám xanh nhạt; tin của mình nền xanh nhạt chữ đậm, tin người khác nền trắng; bo góc kiểu Zalo.
  - Ô soạn: emoji bên trái, ô nhập ở giữa, bên phải nút thêm (đính kèm), ảnh, ghi âm; gõ chữ thì ảnh + ghi âm đổi
    thành nút gửi.
  - Nhãn ngày ("Hôm nay") rõ hơn ở nền tối.

## 1.39.0 · 17/11/2026
### Tính năng
- Gọn khung các tab chính để dành chỗ cho nội dung
  - Bỏ tiêu đề lớn "Tin nhắn", "Công việc", "Cài đặt": ô tìm kiếm nằm ngay dưới thanh trạng thái. Tab Bạn bè đổi ở bản
    sau (cùng đợt thiết kế lại kiểu Zalo).
  - Tab Tin nhắn: nút soạn tin (cây bút) nằm bên trái ô tìm kiếm, kính lúp nằm trong ô tìm.
  - Tab Công việc: thay tiêu đề bằng ô tìm việc, bấm vào mở danh sách việc của tôi với ô tìm.
  - Tab Cài đặt: bỏ tiêu đề và nút "Sửa hồ sơ"; bấm vào thẻ hồ sơ (ảnh, tên) để sửa như trước.
  - Thanh tab nổi thấp hơn: 64 → 56 px, biểu tượng 24 px, chữ 10,5 px, giống Telegram.
  - Chip lọc (Tất cả / Nhóm / Cá nhân / Nghiệp vụ / Chưa đọc) kiểu Messenger: không viền, nền xám nhạt, chip đang chọn
    nền xanh nhạt chữ xanh, số đếm nằm trong chip.

## 1.38.1 · 16/11/2026
### Sửa lỗi
- Trang đăng nhập / đăng ký ở giao diện tối không còn mất chữ
  - Trước đây nền, ô nhập, nút và các hộp cảnh báo cố định màu sáng, còn chữ tự đổi sang màu sáng khi bật nền tối nên
    chữ chìm vào nền. Nay mọi màu theo giao diện sáng / tối; thanh cảnh báo điều khoản cũng sửa theo.
  - Chữ phụ ở nền sáng đậm hơn một chút cho đủ độ tương phản 4,5:1.
- Mở bàn phím trong phòng chat không còn che tin nhắn cuối
  - Đang ở cuối cuộc trò chuyện thì khi bàn phím mở (hoặc đóng), danh sách tự đẩy lên để tin cuối nằm ngay trên ô soạn.
    Đang kéo lên đọc tin cũ thì danh sách giữ nguyên chỗ đang đọc.

## 1.36.0 · 16/11/2026
### Tính năng
- Thanh tab dưới thành viên thuốc nổi, kính trong kiểu Telegram
  - Thanh tab là khối bo tròn nổi cách hai mép màn hình và đáy (ngay trên thanh home / thanh cử chỉ). Danh sách cuộn ra
    phía sau và chạy hai bên; lớp kính làm mờ nội dung phía sau nên thấy màu ảnh, tin nhắn ánh qua mà chữ vẫn rõ. Có
    viền sáng mảnh ở mép trên và bóng đổ mềm.
  - Mục đang chọn có nền viên thuốc nhỏ trượt mượt sang tab mới, biểu tượng đặc + chữ xanh; mục khác là biểu tượng nét
    màu chữ chính. Bấm thì biểu tượng nhún nhẹ và máy rung nhẹ khi đổi tab. Máy bật giảm chuyển động thì không trượt.
  - Nền tối: kính tối sáng hơn nền một bậc, nền mục chọn tối hơn (như Telegram). Số chưa đọc vẫn là viên đỏ ở góc.
  - Chữ hệ thống rất lớn: nhãn tab giữ tối đa ×1,3 để không tràn khỏi viên thuốc. Máy tính bảng / màn rộng: viên thuốc
    rộng tối đa 520 điểm, nằm giữa. Vùng trong suốt quanh viên thuốc không chặn chạm vào nội dung phía sau.

## 1.35.2 · 16/11/2026
### Sửa lỗi
- Ảnh đại diện của bot (logo có góc trong suốt) không còn lộ nền xanh lá ở các góc. Từ giao diện mới, ảnh đại diện luôn
  vẽ một dải màu chọn theo tên nằm dưới ảnh, nên logo nào có phần trong suốt cũng bị lộ màu đó. Nay dải màu chỉ hiện
  khi chưa có ảnh (đi kèm chữ viết tắt hoặc biểu tượng nhóm / kênh); ảnh đã tải hiển thị đúng như ảnh gốc. Áp dụng mọi
  nơi có ảnh đại diện: danh sách Tin nhắn, đầu phòng chat, ảnh cạnh tin nhắn, danh bạ.

## 1.35.1 · 16/11/2026
### Sửa lỗi
- App không dựng được sau khi gộp giao diện liền mạch (1.35.0) với ảnh đại diện theo giới tính (1.33.0) và màn Việc của
  tôi (1.34.0): báo lỗi `gender` ở ảnh đại diện và `overdue` ở biểu tượng. Đã sửa, kèm trả lại phần bị mất khi gộp:
  - Người chưa có ảnh đại diện lại hiện hình người xám theo giới tính (kiểu Facebook) thay cho chữ viết tắt, kể cả ở
    đầu Cài đặt và danh sách Đồng nghiệp trong Bạn bè.
  - Hình người không còn viền màu mảnh ở mép tròn.
  - Nhãn "Quá hạn" trong Việc của tôi dùng biểu tượng đồng hồ báo thức cùng bộ biểu tượng mới.
- Sửa số phiên bản trong nhật ký: mục giao diện liền mạch là 1.35.0 (trước ghi nhầm 1.33.0, trùng số với mục ảnh đại
  diện theo giới tính).

## 1.35.0 · 16/11/2026
### Tính năng
- Giao diện mới liền mạch kiểu Zalo / Telegram: icon không khung, ảnh đại diện to và rõ mặt, thanh lọc trượt ngang kiểu
  YouTube
  - Icon: đổi sang bộ Phosphor (giấy phép MIT, đóng gói sẵn trong app). Bỏ mọi ô nền bao quanh icon; thanh tab dưới
    dùng icon nét màu xám khi chưa chọn, icon đặc màu xanh khi chọn; icon to hơn (tab 28px, nút đầu màn 26px).
  - Thanh tab dính sát đáy màn hình, nền kính mờ, thay cho viên thuốc nổi có nền bao mục đang chọn.
  - Ảnh đại diện: 56px ở danh sách hội thoại, 48px ở danh bạ, 92px ở đầu Cài đặt; ảnh canh lên phía mặt; chấm trạng
    thái nằm sát mép tròn, không đè vào mặt; người chưa có ảnh hiện 2 chữ cái trắng trên dải màu.
  - Thanh lọc ở Tin nhắn và Bạn bè: chip phẳng không viền, trượt ngang tràn mép, mờ dần ở mép phải khi còn chip; bấm
    chip thì rung nhẹ và tự cuộn chip đó vào giữa.
  - Bốn tab Tin nhắn, Bạn bè, Công việc, Cài đặt có tiêu đề lớn kiểu iOS; nội dung nằm thẳng trên nền trắng, các nhóm
    tách nhau bằng dải xám mảnh, đường kẻ giữa dòng thụt vào tới chữ (bỏ thẻ bo góc, viền, bóng).
  - Màu xanh nhấn đậm hơn một bậc và chữ xám phụ đậm hơn để chữ đạt tương phản tối thiểu 4,5:1.
  - Tin nhắn: tiêu đề lớn có nút soạn tin và chuông; ô tìm + thanh lọc (Tất cả, Nhóm, Cá nhân, Chưa đọc kèm số) dính
    trên cùng khi cuộn. Dòng hội thoại: tên, giờ, ghim ở hàng trên; tin cuối và số chưa đọc ở hàng dưới; nhóm tắt
    thông báo có chuông gạch cạnh tên và số chưa đọc màu xám.
  - Bạn bè: hai chip Đồng nghiệp / Nhóm kèm số; dòng đồng nghiệp chỉ còn ảnh, tên, email. Bỏ nút khiên cuối dòng, báo
    cáo / chặn vẫn mở bằng nhấn giữ (trình đọc màn hình có hành động riêng).
  - Công việc: Việc của tôi (3 cột số + việc gần hạn), lưới Ứng dụng dùng icon hai tông màu không ô nền, thêm nhóm
    Họp sắp tới (3 cuộc họp gần nhất chưa huỷ, bấm mở chi tiết). Bỏ dòng "Chưa có lối tắt".
  - Cài đặt: đầu màn có ảnh đại diện lớn, tên, email và nút Sửa hồ sơ; dòng cài đặt chữ thường, giá trị xám bên phải,
    công tắc kiểu iOS. Đổi tên "Danh sách dày" thành "Danh sách gọn".

## 1.34.0 · 16/11/2026
### Tính năng
- Màn Việc của tôi thiết kế lại rõ ràng, hiện đại
  Ba ô đếm Chưa nhận / Đã nhận / Hoàn thành (7 ngày qua) làm bộ lọc, cùng màu với thẻ Việc của tôi ở tab Công việc. Việc
  chưa xong chia nhóm theo hạn: Quá hạn (tô đỏ), Hôm nay, Ngày mai, 7 ngày tới, Sau này, Không có hạn; mỗi việc là một
  thẻ trong khối bo tròn có ô trạng thái (bấm để nhận / hoàn thành, có Hoàn tác), tên việc tối đa 2 dòng, nhãn hạn màu
  ("Quá hạn 2 ngày", "Hôm nay 17:00", "Hạn 20/11") và tên nhóm. Việc đã xong chia Hôm nay / Hôm qua / Trước đó với nhãn
  "Xong 09:05". Tìm theo tên chia kết quả theo trạng thái. Khi trống có lời hướng dẫn theo từng mục; hỗ trợ nền tối và
  tiếng Anh.

## 1.33.0 · 16/11/2026
### Tính năng
- Ảnh đại diện mặc định theo giới tính (kiểu Facebook): người chưa đặt ảnh đại diện (hoặc ảnh không tải được) hiện
  hình người màu xám thay cho nền màu + chữ viết tắt. Nam → hình nam, nữ → hình nữ, chưa chọn hoặc "Không muốn nói" →
  hình người trung tính. Có cả bản nền tối. Áp dụng ở danh sách tin nhắn 1-1, đầu phòng chat, ảnh cạnh tin nhắn (cả
  trong nhóm), danh bạ, thành viên nhóm, chọn thành viên khi tạo nhóm, hồ sơ cá nhân, người được giao việc. Ảnh nhóm,
  kênh, bot, chat bot thông báo và tin do bot gửi giữ như cũ.
- Hồ sơ cá nhân có thêm mục "Giới tính" (Nam / Nữ / Không muốn nói): chọn là lưu ngay, ảnh đại diện mặc định đổi theo;
  lưu lỗi thì báo và giữ lựa chọn cũ. Cần máy chủ đã cập nhật bản có giới tính; máy chủ cũ thì mọi người hiện hình
  trung tính.


## 1.32.1 · 16/11/2026
### Sửa lỗi
- Tin chưa đọc dễ nhận ra hơn: trong danh sách Tin nhắn, dòng xem trước của hội thoại còn tin chưa đọc in đậm, màu chữ
  đậm; giờ gửi tô xanh. Đọc xong thì trở về chữ xám thường. Áp dụng cả dòng bot thông báo.
- Bảng Công việc của nhóm: chip đang chọn (Tổng quan, Họp, Đã chia sẻ, Biên bản...) không còn vòng tròn xám đè lên
  biểu tượng (trông như lỗi hover); chip đang chọn chỉ đổi nền xanh.
- Đổi cách gọi "kênh" thành "nhóm" trên giao diện app (Xoá nhóm, Chi tiết nhóm, tab Nhóm trong Bạn bè, Nhóm đã tham
  gia / có thể tham gia, thông báo lỗi, cài đặt thông báo...), cả bản tiếng Anh (channel → group). Thanh dưới chat bot
  thông báo ghi "Bot thông báo, không trả lời được". Giữ chữ "kênh" ở phần nghiệp vụ (kênh bán hàng của hộp thư khách,
  bot tạo phiên riêng).

## 1.32.0 · 16/11/2026
### Tính năng
- Lịch họp đầy đủ: tạo họp, xem theo tuần, sửa / dời / huỷ, nhắc họp, mời và phản hồi, họp định kỳ, biên bản, kiểm
  trùng lịch, link cho khách
  - Màn Lịch họp (ô "Lịch họp" trong tab Công việc): dải 7 ngày có chấm ở ngày có họp, chuyển tuần trước / tuần sau,
    tab Sắp tới / Đã qua; mỗi thẻ có nhãn trạng thái và phản hồi của mình. Nút + ở đầu màn để tạo họp.
  - Tạo họp: chọn nhóm có sẵn, hoặc chọn từng người thì app tạo một nhóm riêng tư mới cho cuộc họp. Đặt ngày giờ, nội
    dung, link họp ngoài (chỉ https) nếu không dùng phòng video sẵn có, mốc nhắc, người tham dự (cả nhóm hoặc chọn
    người). Khi chọn giờ, app báo người nào đã có họp khác trùng giờ.
  - Nhắc họp: mặc định 15 phút trước và lúc bắt đầu, đổi được (0 / 5 / 10 / 15 / 30 / 60 phút, tối đa 3 mốc). Bấm
    thông báo nhắc họp hoặc thông báo họp bị đổi là mở thẳng chi tiết cuộc họp.
  - Họp định kỳ: hằng ngày / hằng tuần (chọn thứ) / hằng tháng, kết thúc theo ngày hoặc số buổi (tối đa 100 buổi, trong
    1 năm). Sửa hoặc huỷ một buổi lặp lại thì hỏi "Chỉ buổi này" hay "Cả chuỗi"; sửa cả chuỗi thì buổi đã sửa riêng
    trước đó giữ nguyên.
  - Chi tiết cuộc họp: "Vào họp" mở từ 10 phút trước giờ họp (link ngoài thì mở link, không thì vào phòng video), "Nhắn
    vào nhóm", phản hồi Tham gia / Có thể / Từ chối, danh sách người dự.
  - Biên bản họp: soạn, lưu, gửi vào nhóm; giao việc cho người dự ngay từ cuộc họp.
  - Link cho khách: người tổ chức bật / tắt link để người ngoài xin vào họp (người tổ chức duyệt); có nút sao chép.
    Nhóm đang bật một link công khai khác thì app báo cần tắt link đó trước.
  - Cần máy chủ bản có Lịch họp mới; máy chủ cũ thì màn Lịch họp vẫn liệt kê họp sắp tới như trước.

## 1.31.2 · 16/11/2026
### Sửa lỗi
- Nút "+ Ghi chú mới" gọn lại, thẻ cuộc gọi nhỡ của bot ghi rõ ai gọi, danh sách chat hiện số tin chưa đọc
  - Nút nổi "Ghi chú mới" trước là hình tròn xanh, chữ tràn ra ngoài; nay là nút dạng viên thuốc, chữ nằm gọn bên trong.
    Áp dụng chung cho mọi nút nổi có chữ trong app.
  - Tin "cuộc gọi nhỡ" của bot thông báo nay hiện đúng thẻ của bot: ghi "<tên> đã gọi cho bạn", có nút "Gọi lại" (gọi
    thẳng người đó) và "Mở cuộc trò chuyện". Trước đây app coi nó như tin cuộc gọi nhỡ trong phòng bot, không ghi tên
    người gọi, bấm "Gọi lại" bị báo "Cuộc gọi chỉ thực hiện trong tin nhắn 1-1".
  - Danh sách Tin nhắn hiện huy hiệu đỏ số tin chưa đọc bên cạnh từng chat: chat 1-1 hiện 1–5, quá 5 ghi "5+"; nhóm hiện
    1–99, quá 99 ghi "99+".
  - Có tin mới thì số này tự tăng ngay và hội thoại lên đầu danh sách, không phải kéo để tải lại. App cộng tại chỗ từ
    tin vừa đến, không gọi lại máy chủ; tin của chính mình và hội thoại đang mở (máy tính bảng) không được cộng.
  - Cần máy chủ bản 1.44.1 trở lên mới có số chưa đọc của nhóm; máy chủ cũ chỉ có ở chat 1-1.

## 1.31.1 · 16/11/2026
### Sửa lỗi
- Bản Android dựng được trở lại, thư viện giải mã ghi âm đạt căn lề 16 KB
  - Từ bản 1.30.0, CI không dựng được app Android, báo lỗi CXX1110. Nguyên nhân là thư viện giải mã ghi âm WebM / Ogg
    (opus_flutter_android) khai Android tối thiểu API 19, mà bộ dịch NDK của Flutter chỉ nhận từ API 21. App vốn chỉ
    cài được từ API 24 nên nay cho phần này dịch ở mức 21.
  - Thư viện đó cũng được dịch bằng NDK cũ nên libopus chỉ căn lề 4 KB, không qua bước kiểm 16 KB của bản phát hành
    (Google Play đòi cho Android 15+). Nay nó được dịch bằng cùng NDK với app và đạt 16 KB.

## 1.31.0 · 16/11/2026
### Tính năng
- Rời nhóm và xoá nhóm
  - Trong phòng chat nhóm, menu ≡ và màn thông tin nhóm có thêm "Rời nhóm" và "Xoá nhóm"; cả hai đều có hộp xác nhận.
  - Rời nhóm: nhóm biến mất khỏi Tin nhắn của mình, người khác vẫn nhắn tiếp. Người cuối cùng rời thì nhóm tự xoá.
  - Xoá nhóm: chỉ người tạo nhóm hoặc quản trị làm được; nhóm biến mất ở mọi thành viên và không mở lại được.
  - Đang mở một nhóm mà nhóm đó bị người khác xoá thì app tự đóng và báo "Nhóm đã bị xoá".
  - Không có ở chat 1-1 và kênh bot.
  - Cần máy chủ bản có Rời / Xoá nhóm; máy chủ cũ thì không hiện hai nút này.

## 1.30.0 · 16/11/2026
### Tính năng
- Cài đặt gọn lại, cả app có tiếng Anh, chọn được giao diện Sáng / Tối; video trong Tệp có ảnh xem trước; iPhone nghe được
  mọi ghi âm; thanh tab không còn vệt xám ở tab cũ; tạo nhóm hiện đủ thành viên
  Đầu tab Cài đặt nay là một thẻ có ảnh đại diện, tên và dòng "Hồ sơ cá nhân"; bấm vào mở màn Hồ sơ, trong đó có mục
  "Tài khoản và bảo mật". Bỏ hai dòng "Hồ sơ cá nhân" và "Tài khoản" bị trùng ở dưới. Chọn "English" trong Thiết lập
  ứng dụng thì cả app đổi sang tiếng Anh ngay (Tin nhắn, phòng chat, gọi điện, Công việc, Nghiệp vụ, Ticket khách,
  Ghi chú, Phê duyệt, Cài đặt, thông báo lỗi...), không phải mở lại app. Vẫn còn tiếng Việt: nội dung tin nhắn, tên
  kênh và thông báo do máy chủ gửi về, màn chọn máy chủ trước khi đăng nhập. Ghi âm dạng WebM / Ogg (thường gửi từ web) trước đây iPhone không phát được; nay app tự đổi
  sang dạng iPhone đọc được ngay trên máy (lần đầu chờ một chút, lần sau phát ngay; bản đã đổi bị xoá cùng tệp tải về khi đăng xuất), nên ở mục Tệp và trong phòng chat
  đều nghe được mọi ghi âm. Nếu một tệp vẫn không đổi được thì app mở bảng "Mở bằng ứng dụng khác".
  Thanh tab nổi (có từ 1.29.0): bấm sang tab khác thì chỉ tab đó đổi màu, tab cũ không còn vệt xám đọng lại; chữ tab
  đang chọn xanh đậm hơn cho dễ đọc, bóng dưới thanh nhẹ hơn; tên tab đổi theo ngôn ngữ đang chọn.
  Tạo nhóm: nhóm mới mở ra hiện đúng số thành viên vừa chọn (trước đây hiện chỉ có mình người tạo) và nhóm riêng tư
  vừa tạo hoặc vừa được thêm vào hiện ngay trong mục Tin nhắn, không phải chờ có tin đầu tiên. Thêm người nào lỗi thì
  app báo "Không thêm được N người". Đang mở app mà bị người khác thêm vào nhóm thì nhóm hiện ngay trong Tin nhắn
  (cần máy chủ đã cập nhật bản hỗ trợ), không phải kéo tải lại.
  Thiết lập ứng dụng → Giao diện: chọn "Tối" thì cả app đổi sang nền tối ngay (không phải mở lại app, không mất màn
  đang mở); "Hệ thống" thì theo chế độ sáng / tối của điện thoại. Màn đăng nhập vẫn giữ nền sáng. Tệp chia sẻ → Video:
  video cũ chưa có ảnh xem trước nay được app tự lấy một khung hình làm ảnh bìa (lấy ngay trên máy, lưu lại cho lần
  sau), không còn ô đen. Trên iPhone, video dạng WebM không lấy được ảnh nên vẫn hiện biểu tượng video.
  Số tin chưa đọc (danh sách tin, thanh tab dưới, lối tắt Ticket khách) luôn là viên tròn gọn 18px, giãn ngang theo
  số ("99+"), không còn bị kéo dài thành hình bầu dục.

## 1.29.1 · 15/11/2026
### Sửa lỗi
- Chạy thử app trên Dev VPS bằng `vpsttt-app run` không còn báo lỗi
  Trước đây lệnh báo "No Linux desktop project configured" vì app chưa có phần dựng cho Linux (công cụ chạy thử mở bản
  Linux của app trong khung điện thoại). Thêm phần đó xong thì máy dev lại thiếu thư viện cho hai gói: âm thanh và kho
  lưu phiên đăng nhập. Nay app có thư mục Linux, và riêng bản chạy thử dùng hai gói thay thế: không phát âm thanh, phiên
  đăng nhập chỉ giữ tới khi tắt app. Bản Android / iOS phát hành không đổi gì. Cách chạy thử ghi ở README, mục "Chạy
  Thử Trên Dev VPS".

## 1.29.0 · 15/11/2026
### Tính năng
- Thanh điều hướng dưới dạng nổi như Telegram; ô nhập tin sát đáy; ô Ứng dụng đều nhau
  - Thanh Tin nhắn / Bạn bè / Công việc / Cài đặt giờ là thanh nổi hình viên thuốc, nền kính mờ, cách hai mép màn
    hình. Mục đang chọn có nền viên thuốc phía sau. Danh sách cuộn ra phía sau thanh, cuộn hết thì mục cuối vẫn nằm
    trên thanh.
  - Phòng chat: bỏ dải trống thừa dưới ô nhập tin. Nền trắng của ô nhập chạy tới mép màn hình, hàng nhập nằm sát ngay
    trên thanh home của iPhone (Android giữ đúng chỗ thanh điều hướng). Khi bàn phím mở, ô nhập sát bàn phím.
  - Khu Ứng dụng ở tab Công việc: ô biểu tượng Lịch họp, Tệp chia sẻ, Thêm cùng kích thước và cùng bo góc; chữ bên
    dưới thẳng hàng.

## 1.27.2 · 15/11/2026
### Sửa lỗi
- App mời bật thông báo để nhận cuộc gọi khi đang tắt app
  Trước đây app chỉ xin quyền thông báo khi người dùng tự vào Cài đặt bấm "Cho phép". Ai chưa bấm thì máy chủ không
  đánh thức được app đang tắt, nên có người gọi mà điện thoại không đổ chuông, phải mở app mới thấy. Nay sau khi đăng
  nhập (đã qua hộp Điều khoản), app hiện hộp "Nhận cuộc gọi khi tắt app". Bấm "Cho phép" thì điện thoại hỏi quyền
  thông báo; được cho phép thì app đăng ký với máy chủ để nhận cuộc gọi và tin nhắn khi đang tắt. Bấm "Để sau" thì 7
  ngày sau mới nhắc lại. Từ chối ở hộp của điện thoại thì app không nhắc nữa, người dùng tự bật trong cài đặt điện
  thoại. iPhone còn cần máy chủ cài khoá Apple (APNs) mới đổ chuông được khi tắt app.

## 1.28.0 · 15/11/2026
### Tính năng
- Ảnh đại diện nhóm; người gọi không còn thấy hộp "Cuộc gọi đến" của chính cuộc mình gọi
  Nhóm có ảnh đại diện: mở thông tin nhóm, bấm "Đổi ảnh nhóm" (hoặc bấm vào ảnh nhóm), chụp mới hay chọn ảnh có sẵn rồi
  cắt vuông; ảnh hiện ở danh sách Tin nhắn, đầu phòng chat, tab Kênh và thông tin nhóm. Thành viên nào của nhóm cũng đổi
  được; kênh công khai chỉ người quản lý kênh đổi được. Cần máy chủ 1.38.0 trở lên. Sửa lỗi bấm gọi (thoại hay video)
  thì máy người gọi cũng hiện hộp "Cuộc gọi đến — Nghe / Từ chối": app nay nhớ các cuộc do chính máy mình gọi (kể cả
  khi máy chủ báo trước khi tạo xong cuộc gọi), nhận ra cuộc gọi đi từ máy khác cùng tài khoản theo tài khoản đã đăng
  nhập trên máy (không cần tải hồ sơ qua mạng như trước), và tự đóng hộp nếu lỡ hiện. Người được gọi vẫn đổ chuông như cũ.


## 1.27.1 · 15/11/2026
### Sửa lỗi
- Đầu phòng chat gọn lại, tên người hiện đủ
  Đầu phòng chat chỉ còn hai nút gọi thoại, gọi video và nút ba gạch (≡). Tìm tin nhắn, báo cáo hoặc chặn, công cụ
  làm việc và chi tiết kênh nằm trong menu của nút ba gạch. Các nút, ảnh đại diện nhỏ gọn hơn; chữ tên tự nhỏ dần khi
  thiếu chỗ. Nhờ vậy tên ba chữ như "Nguyễn Thanh Tiền" hiện đủ trên điện thoại khổ hẹp (360–390 điểm). Tên nhóm quá
  dài vẫn bị cắt bằng "…".

## 1.27.0 · 15/11/2026
### Tính năng
- Kênh vào Danh bạ, Tin nhắn hiện sẵn các kênh đang dùng
  Màn Bạn bè có hai tab "Đồng nghiệp" và "Kênh". Tab Kênh liệt kê kênh bạn đã tham gia (kể cả kênh chưa có tin) và
  kênh công khai có thể tham gia, có ô tìm theo tên; bấm kênh đã tham gia là vào chat ngay. Danh sách Tin nhắn gộp
  chat riêng với kênh, xếp theo tin mới nhất: luôn có ba kênh Chung, Thông báo, Trò chuyện, cùng mọi kênh bạn tham
  gia đã có tin nhắn; kênh chưa có tin chỉ nằm ở Bạn bè > Kênh. Khu "Nhóm có thể tham gia" cuối Tin nhắn chuyển
  sang tab Kênh. Máy chủ chưa cập nhật thì kênh khác chỉ hiện ở Tin nhắn khi còn tin chưa đọc.

## 1.26.1 · 15/11/2026
### Sửa lỗi
- Chat 1-1 chỉ hiện avatar người kia cạnh tin, không lặp tên người gửi
  Trong cuộc trò chuyện riêng, tin của người kia giờ có avatar nhỏ bên trái (giống Zalo) thay vì dòng tên lặp lại trên
  mỗi cụm tin, kể cả thẻ cuộc gọi đến. Nhóm và kênh vẫn hiện tên người gửi như cũ để biết ai nói.

## 1.26.0 · 14/11/2026
### Tính năng
- Gọi điện không còn kẹt "Đang kết nối", video có ảnh xem trước, hiện tên người gửi, biểu tượng kênh có màu
  Cuộc gọi đi từ một thiết bị không còn đổ chuông nhầm trên thiết bị khác đăng nhập cùng tài khoản (trước đây bấm
  nhận ở đó sẽ kẹt "Đang kết nối"). Bắt máy không được (cuộc gọi đã kết thúc hoặc đã nhận ở máy khác) thì app báo rõ rồi
  tự đóng; sau 40 giây vẫn chưa nối được tiếng thì báo "Không kết nối được, vui lòng thử lại" và kết thúc gọn.
  Video cũ chưa có ảnh bìa tự lấy khung hình đầu để xem trước; bấm phát là xem ngay trong lúc tải dần, không phải chờ
  tải hết. Tin của người khác hiện tên người gửi ở tin đầu mỗi cụm, cả trong nhắn riêng lẫn nhóm. Biểu tượng kênh
  mỗi loại một màu (Chung xanh dương, Thông báo cam, Trò chuyện xanh ngọc, bot tím...).

## 1.25.0 · 14/11/2026
### Tính năng
- Tệp chia sẻ thiết kế lại gọn và hiện đại
  Tệp chia theo nhóm thời gian (Hôm nay, Hôm qua, Tháng này, từng tháng cũ hơn) trong các khối bo tròn; nút lọc dạng
  viên kèm số tệp từng loại; có ô tìm tệp theo tên. Lọc Ảnh / Video hiện dạng lưới ảnh thu nhỏ (chia theo tháng), video
  có thời lượng. Tên do máy tự đặt (voice-…, image_picker_…, chuỗi ký tự dài) hiện gọn thành "Ghi âm", "Video", "Ảnh";
  dòng phụ chỉ còn đuôi tài liệu, thời lượng, kích thước và giờ / ngày. Ghi âm có nút nghe tròn; video chưa có ảnh bìa
  (gửi từ bản cũ) hiện ô tối có dấu phát thay vì ô lỗi. Chữ phụ đậm hơn cho dễ đọc.

## 1.24.0 · 14/11/2026
### Tính năng
- App gọn hơn, xem tệp ngay, hộp thoại làm mới theo góp ý đợt 2
  Tin nhắn: tab Nghiệp vụ chỉ còn 3 kênh Đơn hàng, Gia hạn, Kế toán; các kênh hệ thống khác (giám sát, cảnh báo,
  webhook, nhật ký...) ẩn khỏi app (máy chủ và web giữ nguyên). Nút lọc theo thứ tự Tất cả, Nhóm, Cá nhân (chat 1-1),
  Nghiệp vụ, Chưa đọc; chat bot thông báo không tính vào Nhóm hay Cá nhân. "Tạo kênh" đổi thành "Tạo nhóm": đặt tên,
  mô tả, chọn thành viên ngay khi tạo, nhóm luôn riêng tư (thêm người lỗi thì nhóm vẫn tạo và báo số người chưa thêm).
  Chat: ảnh và video hiện đúng tỉ lệ, sát phía người gửi, giờ nằm ở góc ảnh; thẻ cuộc gọi chỉ còn một biểu tượng
  hướng gọi (đến / đi / nhỡ) và nút "Gọi lại"; "Tạo bình chọn" chỉ có trong nhóm, không có ở chat 1-1.
  Công việc: bỏ tiêu đề lớn, nút tìm nhỏ cạnh "Xem tất cả"; biểu tượng tab Công việc là chiếc cặp.
  Tệp chia sẻ: ảnh và video có ảnh thu nhỏ, tài liệu có logo PDF / Word / Excel / PowerPoint; bấm ghi âm là nghe ngay
  tại dòng; video phát ngay không cần tải hết tệp; PDF xem ngay trong app; tệp đã mở được lưu tạm (xoá khi đăng
  xuất) để lần sau mở tức thì; lưu / chia sẻ tệp qua "Mở bằng ứng dụng khác".
  Mọi hộp thoại và bảng chọn đổi sang kiểu mới đồng bộ (nền trắng, bo tròn, nút lớn, thao tác xoá / chặn nút đỏ);
  My Note gom việc chọn, tạo, đổi tên, xoá thư mục vào một bảng Lọc; hộp "Xác thực lại" chọn cách xác thực bằng nút.

## 1.23.0 · 14/11/2026
### Tính năng
- Màn chat mới theo ảnh mẫu, có "Đã xem"
  Đầu trang có ảnh, tên và trạng thái hoạt động thật ("Đang hoạt động" hoặc "Hoạt động N phút trước"), nút gọi thoại,
  gọi video và nút "…" gom các công cụ khác. Tin của mình màu xanh, của người khác màu trắng; ảnh và video hiện sát viền,
  giờ nằm ngay trên ảnh, chú thích tách thành bong bóng riêng; tin thoại có nút phát và sóng âm; thẻ cuộc gọi có nút gọi
  lại (cuộc gọi nhỡ chữ đỏ). Ô nhập có nút "+", biểu tượng cảm xúc trong ô, nút mic đổi thành nút gửi khi đã gõ chữ. Chat
  1-1 hiện "Đã xem" dưới tin cuối của mình khi người kia đã đọc (cần máy chủ bản mới).

## 1.22.0 · 14/11/2026
### Tính năng
- Màn Tin nhắn và tab Công việc mới theo ảnh mẫu
  Màn Tin nhắn gọn hơn: bỏ tiêu đề lớn, nút soạn tin nằm bên trái ô tìm, các nút lọc Tất cả / Chưa đọc / Nghiệp vụ / Nhóm,
  kênh có biểu tượng riêng trong ô vuông, người có ảnh tròn và chấm xanh khi đang hoạt động. Thanh dưới nổi bo tròn 4 mục
  với bộ biểu tượng mới (cùng họ với bản web). Tab Công việc có "Việc của tôi" (số việc Chưa nhận / Đã nhận / Hoàn thành,
  các việc sắp tới hạn, bấm ô vuông để nhận hoặc hoàn thành việc), My Note, và khối "Ứng dụng" gồm Lịch họp chung, Tệp
  chia sẻ và các lối tắt do quản trị thêm (quản trị thấy ô "Thêm" và "Quản lý"). Máy chủ chưa cập nhật thì ẩn Lịch họp và
  lối tắt.
  Số đỏ trên tab Tin nhắn đếm mọi tin chưa đọc (không đổi theo nút lọc hay ô tìm đang chọn), không tính chat đã tắt
  tiếng và người đã chặn. Nút lọc không thu nhỏ chữ: máy màn hẹp thì vuốt ngang để xem hết. "Hoàn thành" ở màn Việc
  của tôi chỉ liệt kê việc xong trong 7 ngày qua cho khớp ô đếm; việc cũ hơn tìm theo tên.
  Thay đổi khác cần biết: bỏ hai nút lọc "Cá nhân" và "Ghim" (chat ghim vẫn nằm đầu danh sách); bỏ dải kênh nghiệp vụ
  trên đầu danh sách (xem ở nút lọc "Nghiệp vụ"); tab Công việc bỏ thẻ "chọn phòng + công cụ cộng tác" (công cụ cộng tác
  vẫn mở được trong phòng chat). My Note làm lại: soạn có định dạng (đậm, nghiêng, tiêu đề, danh sách, ô tick, mã), liên
  kết bấm được; bảng Lọc theo thư mục / thẻ / ghim, quản lý thư mục chuyển vào bảng Lọc.

## 1.21.0 · 14/11/2026
### Tính năng
- Thông báo chuyển sang chat với bot, bỏ nút chuông
  Trên máy chủ đã cập nhật, app không còn nút chuông và danh sách thông báo. Các thông báo (cuộc gọi nhỡ, được giao
  việc, nhắc hẹn, lời mời kết bạn, duyệt yêu cầu, hộp thư khách, đăng nhập thiết bị mới) đến dưới dạng tin của
  "<Tên tổ chức> Bot" trong một cuộc chat riêng, như bot trên Telegram. Mỗi tin là một thẻ có nút: "Mở việc", "Mở
  hội thoại", "Gọi lại", "Chấp nhận / Từ chối" lời mời... bấm là tới đúng màn hoặc xử lý ngay. Lỗi khi bấm nút hiện
  ngay dưới hàng nút. Chat bot chỉ đọc (không gõ được) và có mục "Tắt / Bật thông báo" trong menu ba chấm. Liên kết
  cũ mở màn thông báo nay mở chat bot. Máy chủ chưa cập nhật thì app vẫn giữ nút chuông như cũ.


## 1.18.3 · 14/11/2026
### Sửa lỗi
- Cài đặt: hiện logo tổ chức và bấm được mục Workspace
  Ô tròn ở thẻ đầu trang Cài đặt nay hiện logo của tổ chức (cùng logo ở góc trên bên trái) thay cho chữ viết tắt;
  máy chủ chưa đặt logo thì vẫn hiện chữ viết tắt như cũ. Mục "Workspace" trước đây có mũi tên nhưng bấm không có
  gì khi tài khoản chỉ thuộc một workspace; nay bấm vào mở danh sách workspace để xem workspace đang dùng, và khi vừa
  được mời vào workspace khác thì bấm "Tải lại" để thấy và chuyển sang. Cần cài bản app mới để thấy.

## 1.20.1 · 14/11/2026
### Sửa lỗi
- App kết nối realtime được với mọi máy chủ, gọi điện không còn kẹt "Đang kết nối"
  App nay gửi kèm địa chỉ máy chủ ("Origin") khi mở kết nối realtime. Các máy chủ chưa cập nhật từ chối kết nối thiếu
  thông tin này, làm app không nhận được tín hiệu cuộc gọi: bấm nghe xong vẫn đứng ở "Đang kết nối", không nghe được
  gì, và tin nhắn mới chỉ hiện khi app tự tải lại. Cần cài bản app mới để có thay đổi này.


## 1.20.0 · 14/11/2026
### Tính năng
- Màn Tin nhắn rộng chỗ hơn: bỏ thanh tiêu đề, dải Nghiệp vụ thu gọn
  Màn Tin nhắn không còn thanh tiêu đề "Tên tổ chức · Tin nhắn" ở trên cùng; chuông thông báo và nút soạn tin mới nằm
  ngay cạnh ô tìm kiếm. Dải kênh Nghiệp vụ (Đơn hàng, Gia hạn, Kế toán...) mặc định thu thành một dòng "Nghiệp vụ",
  kèm tổng số tin chưa đọc của các kênh; bấm vào dòng đó để mở ra / thu lại, app nhớ lựa chọn trong lúc đang dùng.
  Danh sách hội thoại vì thế hiện được nhiều hơn trên một màn hình. Các tab Bạn bè, Công việc, Cài đặt giữ nguyên.

## 1.19.1 · 14/11/2026
### Sửa lỗi
- Hộp "Điều khoản và quyền riêng tư" không còn bật lên mỗi lần mở app
  Trước đây mỗi lần mở app hoặc đổi workspace, hộp này che cả màn hình với dòng "Đang kiểm tra trạng thái chính
  sách..." dù người dùng đã đồng ý từ trước. Nay app kiểm tra ngầm: ai đã đồng ý thì không thấy gì nữa; hộp chỉ hiện
  khi máy chủ báo tài khoản thật sự chưa đồng ý (đồng ý một lần là xong, tới khi chính sách có phiên bản mới). Mất
  mạng lúc kiểm tra thì chỉ hiện một dải nhỏ phía trên có nút "Thử lại", không che màn hình. Gửi tin vẫn bị khoá cho
  tới khi kiểm tra xong như trước.

## 1.19.0 · 14/11/2026
### Tính năng
- Ảnh bìa cho video và ảnh thu nhỏ trong chat
  Gửi video thì app tự lấy một khung hình làm ảnh bìa gửi kèm, nên người nhận thấy ngay video là gì. Video trong
  khung chat hiện ảnh bìa, nút phát và thời lượng; chỉ khi bấm phát mới tải video (trước đây phải tải cả video mới
  thấy gì). Ảnh trong khung chat và kho "Ảnh, video, tệp" hiện bản nhỏ cho nhanh, bấm vào mở bản gốc. Cần máy chủ
  bản mới; máy chủ cũ thì hiện như trước.


## 1.18.2 · 14/11/2026
### Sửa lỗi
- Bấm kênh Ticket luôn mở màn trả lời ticket khách
  Trước đây bấm kênh Ticket trên điện thoại vẫn vào phòng chat với bot Ticket (nhất là khi kênh đã mở dạng phòng
  riêng, hoặc mở từ thông báo / máy tính bảng). Nay mọi lối vào kênh Ticket (danh sách hội thoại, ô kênh nghiệp vụ,
  thông báo, công cụ workspace, màn hình rộng) đều chuyển thẳng sang hộp thư Ticket khách, giống mục Ticket trên web,
  vì ticket đã về hết hộp thư này. Bỏ nút "Mở kênh chat Ticket". Người không có quyền xem ticket vẫn mở phòng chat
  như trước.

## 1.18.1 · 13/11/2026
### Sửa lỗi
- Bản build TestFlight không còn bị chặn bởi một test chập chờn
  Bước kiểm tra trước khi build đôi khi báo lỗi ở test "tải video theo từng phần, tối đa 3 phần cùng lúc" trên máy
  build chậm, dù app không có lỗi, làm bản build dừng giữa chừng. Nay test chờ đủ 3 phần cùng chạy rồi mới đo, nên
  kết quả ổn định. App không thay đổi gì.

## 1.18.0 · 12/11/2026
### Tính năng
- Bấm kênh Ticket là vào thẳng màn trả lời ticket khách
  Trước đây bấm kênh Ticket trong hộp thư chỉ mở khung chat của bot, còn màn trả lời ticket khách (giống mục Ticket
  trên web) nằm khuất ở tab Nghiệp vụ. Nay nhân viên có quyền xem ticket bấm kênh Ticket là mở ngay danh sách ticket
  (Chưa trả lời / Đã trả lời / Tất cả) để đọc và trả lời khách. Nút "Mở kênh chat Ticket" ở góc trên giúp quay lại
  khung chat của bot khi cần gõ lệnh. Người không có quyền xem ticket vẫn vào kênh chat như cũ.

## 1.17.3 · 12/11/2026
### Sửa lỗi
- Màn quét mã QR làm lại: camera tràn màn, khung quét lớn ở giữa
  Trước đây khi quét mã đăng nhập máy tính (hoặc quét QR trong chat), camera chỉ hiện một dải nhỏ ở đỉnh màn hình,
  khung quét bé và bị dòng chữ che, phần còn lại đen. Nay camera phủ cả màn hình, khung quét vuông lớn nằm giữa với
  4 góc trắng bo tròn và vạch quét chạy lên xuống (tự tắt khi điện thoại bật giảm chuyển động), chữ hướng dẫn nằm
  ngay dưới khung, nút Đèn pin to ở đáy và đổi màu khi đèn đang bật. Quét được mã thì điện thoại rung nhẹ. Không mở
  được camera (chưa cấp quyền, camera bận) thì hiện lời hướng dẫn rõ ràng kèm nút "Thử lại". Cần cài bản app mới để thấy.

## 1.17.2 · 12/11/2026
### Sửa lỗi
- App dùng đúng logo ở thanh bên trái của web
  Icon app trên Android và iPhone, logo màn đăng nhập, màn chờ khi mở app và icon trên Google Play nay cùng một logo
  với thanh bên trái của web: bóng chat xanh có chữ W trắng, đặt trên ô trắng. Trước đây Android 8 trở lên chỉ hiện
  một khối trắng có chữ W vì hình bị phóng quá khung. Icon đổi màu theo hình nền (Android 13+) cũng hiện đúng hình
  bóng chat có chữ W. Cần cài bản app mới để thấy.

## 1.17.1 · 12/11/2026
### Sửa lỗi
- Danh sách phiên đăng nhập gọn lại
  Màn Quyền riêng tư trước đây liệt kê mọi lần đăng nhập, kể cả các phiên đã thu hồi hay hết hạn từ lâu, nên rất dài.
  Nay chỉ hiện máy đang dùng và vài phiên còn hoạt động gần nhất (tối đa 3 phiên). Bấm "Xem tất cả" để xem hết, các
  phiên đã thu hồi / hết hạn xếp xuống cuối; bấm "Thu gọn" để ẩn lại.

## 1.17.0 · 11/11/2026
### Tính năng
- Bot AI đang vẽ biểu đồ thì ghi "Đang vẽ…" thay vì hiện dữ liệu thô
  Bot AI nay có thể trả biểu đồ, sơ đồ, kế hoạch hoặc bảng. Trong lúc bot còn đang trả lời, app giấu phần dữ liệu dùng
  để vẽ và ghi "Đang vẽ…" dưới tin. Trả lời xong thì tin hiện thẻ có hình như các thẻ bot khác.

## 1.16.0 · 11/11/2026
### Tính năng
- Lời tin nhắn thoại chạy theo tiếng
  Khi bấm "Xem lời" mà máy chủ có lời chia đoạn kèm giờ, app hiện từng đoạn kèm mốc giờ. Trong lúc nghe, đoạn đang nói
  được tô sáng và in đậm, khung lời tự cuộn tới đoạn đó mà không kéo cả khung chat. Chạm một đoạn thì tin thoại tua tới
  đầu đoạn và phát (chưa tải thì tải rồi phát). Máy chủ chỉ có lời gộp một khối thì vẫn hiện như cũ.


## 1.15.0 · 11/11/2026
### Sửa lỗi
- Phê duyệt hiện đúng tình trạng sau khi duyệt
  Trước đây phiếu đã duyệt có thể hiện "Đã thực hiện" dù chưa có gì được làm. Nay app hiện "Đã duyệt", "Đã duyệt –
  chờ bot thực hiện", "Đã duyệt – đang thực hiện", "Đã thực hiện" hoặc "Thực hiện lỗi" kèm lý do, theo thông tin
  máy chủ gửi. Máy chủ cũ chưa gửi thông tin mới thì app vẫn hiện như trước (không báo nhầm "Đã thực hiện").

## 1.14.0 · 11/11/2026
### Tính năng
- Gọi cả nhóm ổn định hơn và chuẩn bị phát hành đều đặn
  Mở app từ thông báo "gọi cả nhóm" (hoặc quay lại app) thì cuộc gọi còn đang đổ chuông hiện lại để bấm nhận. Đã từ
  chối thì thông báo tới muộn không làm máy đổ chuông lại; thời gian đổ chuông theo đúng giờ của máy chủ. Khi nhận gọi,
  app báo máy nào đã nhận để các máy khác của mình thôi đổ chuông. Đóng màn họp lúc đang kết nối thì app ngắt kết nối
  hẳn. Bản phát hành Android có thể tự đẩy lên kênh thử nội bộ của Google Play khi quản trị bật trong cài đặt CI; bài
  kiểm tra khởi động app chạy lại trong CI; tài liệu cũ đã được dọn cho bản mã nguồn mở.

## 1.13.0 · 11/11/2026
### Tính năng
- Họp LiveKit và gọi cả nhóm trên app
  Khi máy chủ bật họp LiveKit, app vào họp ngay trong app: xem lưới hình của mọi người, bật / tắt micro, camera, đổi
  camera trước / sau, chuyển loa, rời phòng; mất kết nối thì có nút thử lại, thiếu quyền micro / camera thì app giải
  thích cách cấp. Họp Jitsi vẫn mở bằng trình duyệt như cũ, và gửi kèm vé vào phòng khi máy chủ bật chế độ vé. Khi
  máy chủ bật gọi nhóm, người quản lý kênh có nút "Gọi cả nhóm" trong phòng cộng tác. Các thành viên khác nhận
  chuông "X đang gọi nhóm Y" như cuộc gọi thường: trên iPhone qua màn hình cuộc gọi của máy, trên Android qua thông
  báo cuộc gọi. Nhận thì vào thẳng phòng họp, từ chối thì máy khác của mình cũng thôi đổ chuông, người gọi huỷ thì
  chuông tắt. Máy chủ cũ chưa có các tính năng này thì app giữ nguyên như trước. Chưa thử trên iPhone và Android thật.

## 1.12.0 · 10/11/2026
### Tính năng
- Hộp thư khách trên app
  Khi máy chủ bật hộp thư khách, trang chủ có ô "Hộp thư khách": xem các cuộc trò chuyện của khách gửi qua email,
  Facebook, Zalo hoặc hệ thống khác, có nhãn nguồn, thẻ và người phụ trách; lọc theo trạng thái (đang mở / chờ
  khách / đã đóng) và theo người xử lý (của tôi / chưa gán). Trong một cuộc trò chuyện: đọc tin, trả lời khách (tin
  đi về đúng kênh khách đã nhắn), ghi chú nội bộ, nhận / bỏ nhận xử lý, đổi trạng thái, gắn thẻ. Tin gửi lỗi hiện
  trạng thái kèm lý do. Danh sách và tin mới tự cập nhật; bấm thông báo tin khách mới thì mở đúng cuộc trò chuyện.

## 1.11.0 · 10/11/2026
### Tính năng
- Gửi video nhanh hơn, không phải ngồi chờ
  Video chọn từ mục Video được nén ngay trên điện thoại về chất lượng 720p trước khi gửi, nên nhẹ hơn nhiều lần
  (trên Android, video quay 1 phút còn khoảng 20 MB) và người nhận cũng mở xem nhanh hơn. Video nhỏ, hoặc máy không
  nén được, thì gửi bản gốc. Muốn gửi đúng bản gốc thì chọn video qua mục Tệp.
  Bấm Gửi được ngay khi video còn đang nén / tải: tin hiện liền trong khung chat với vòng tiến độ "Đang nén…" /
  "Đang tải lên", vẫn nhắn tiếp bình thường, thoát phòng chat thì video vẫn tải tiếp và tự gửi khi xong. Mất mạng
  giữa chừng thì tin báo lỗi, bấm thử lại sẽ tải tiếp phần còn thiếu.
  Tệp lớn được tải nhiều phần cùng lúc nên nhanh hơn trên mạng di động.

## 1.10.0 · 10/11/2026
### Tính năng
- Màn Phê duyệt trên app và duyệt nhanh từ thông báo
  Người có quyền thấy danh sách yêu cầu đang chờ và đã xử lý, xem chi tiết, bấm Duyệt hoặc Từ chối kèm ghi chú.
  Thông báo yêu cầu phê duyệt có sẵn nút Duyệt / Từ chối; bấm vào thông báo thì mở đúng yêu cầu đó. Mục này chỉ
  hiện khi máy chủ bật tính năng phê duyệt.
  Màn Nghiệp vụ có đường dẫn riêng để mở lại đúng chỗ từ thông báo. Workspace không có tab Nghiệp vụ thì ô Phê
  duyệt hiện ở tab Tất cả.
  Bấm Duyệt / Từ chối khi app đang chạy nền: lần mở app sau sẽ gửi lên máy chủ theo đúng workspace của yêu cầu và
  báo kết quả. Lần bấm của máy chủ khác hoặc đã quá 24 giờ thì không gửi mà báo rõ để xử lý lại.

## 1.9.1 · 10/11/2026
### Sửa lỗi
- App dựng được lại sau khi gộp đủ bốn lõi
  Lần gộp các lõi 1–4 làm trùng và thiếu mã ở phần thông báo, kết nối thời gian thực, hàng chờ gửi tin và thông
  tin máy chủ nên app không dựng được. Đã ghép lại để giữ đủ chức năng của cả bốn lõi.
- Giữ tuỳ chọn đăng nhập QR, duyệt thiết bị và xác minh email khi mở lại app
  Trước đây các tuỳ chọn này bị lưu sai chỗ nên mất khi app mở lại từ thông tin máy chủ đã lưu.
- Sửa số phiên bản trong nhật ký thay đổi
  Các mục của lõi 1, 3, 4 bị trùng số với mục cũ, nay đánh lại theo thứ tự.

## 1.9.0 · 10/11/2026
### Tính năng
- Hiển thị thẻ tin nhắn và thao tác ngay trong hội thoại
  Thêm biểu đồ, sơ đồ, kế hoạch, bảng, nút bấm và biểu mẫu theo khả năng máy chủ công bố.
- Theo dõi câu trả lời đang viết, xem lời chép và lịch sử tài liệu
  Ghép đoạn trả lời theo thứ tự; hỗ trợ lời chép tin thoại và xem, khôi phục ghi chú hoặc bảng trắng.

## 1.8.0 · 10/11/2026
### Tính năng
- Quyền riêng tư trong trò chuyện
  My Note có cache, quyền nhận cuộc gọi và khoá ứng dụng theo thời gian không dùng, giữ nguyên màn gọi.
  Hoàn thiện xác thực lại và cài đặt TOTP; gửi/xem tin bí mật qua API, không lưu nội dung vào draft hoặc outbox.
  Tin bí mật tự che sau 60 giây hoặc khi chạy nền; bật bảo vệ chụp màn hình Android trong lúc xem.
  Nhận sự kiện hết hạn để bỏ tin khỏi danh sách, giữ cờ/hạn dùng nhưng loại nội dung khỏi cache.

## 1.7.1 · 10/11/2026
### Sửa lỗi
- Nhận cuộc gọi trên một máy, gửi lại tin chờ ở mọi hội thoại
  Dừng chuông khi đã nhận trên máy khác và bỏ qua tín hiệu không dành cho máy này; giữ cuộc gọi của máy đang nghe.
  Gửi lại tin chờ khi mở app, có mạng hoặc kết nối lại, theo thứ tự trong từng hội thoại và giữ mã chống gửi trùng.
  Tải lại dữ liệu khi mốc đồng bộ hết hạn, khử sự kiện trùng; dừng hẹn gửi lại khi app vào nền. Cần máy chủ hỗ trợ
  các trường và sự kiện mới để dùng đầy đủ xử lý cuộc gọi nhiều thiết bị.

## 1.7.0 · 10/11/2026

### Tính năng
- Đăng nhập và quản lý thiết bị theo chính sách máy chủ
  Quét QR để đăng nhập máy tính, xác nhận hoặc từ chối thiết bị mới, xác minh email, nhận lời mời và chọn
  workspace. Hồ sơ hiển thị thêm chức danh, phòng ban, nơi làm và ngày vào công ty khi máy chủ hỗ trợ.
### Sửa lỗi
- Thu hồi máy khác không đăng xuất máy đang dùng
  Nhận diện phiên hiện tại bằng thông tin máy chủ; dọn dữ liệu phiên khi bị thu hồi, giữ luồng chờ duyệt và
  yêu cầu chọn rõ workspace khi tài khoản thuộc nhiều workspace.

## 1.6.0 · 10/11/2026
### Tính năng
- Theo dõi và xử lý phiếu hỗ trợ khách hàng
  Xem danh sách và chi tiết, phản hồi kèm ảnh, nhận thay đổi trực tiếp và chuyển trạng thái theo quyền được cấp.

## 1.5.0 · 10/11/2026
### Tính năng
- Bảng trắng dùng chung với web
  Vẽ nét, hình, chữ và biểu tượng; giữ các đối tượng từ web khi chỉnh sửa trên app. Hiện lỗi khi lưu thất bại để người dùng có thể thử lại.

## 1.4.0 · 10/11/2026
### Tính năng
- Quản lý việc trong phòng và xem Việc của tôi
  Tạo, giao, sửa, xoá và cập nhật trạng thái theo vai trò; lọc việc được giao, việc đã giao và quá hạn. Thông báo đưa thẳng đến việc liên quan.
- Cố định mốc giờ của bài kiểm thử quá hạn để kết quả không thay đổi theo ngày chạy.

## 1.3.1 · 10/11/2026
### Sửa lỗi
- Chuẩn hóa định dạng và cú pháp Dart để kiểm tra tự động không dừng trước bước test.

## 1.3.0 · 10/11/2026
### Tính năng
- Hiển thị tên và ảnh người gửi trong nhóm
  Tin nhắn nhóm hiển thị đúng người gửi, kể cả thành viên đã rời phòng; hội thoại trực tiếp giữ cách hiển thị hiện có.

## 1.2.0 · 02/11/2026
### Tính năng
- Xoá thông báo, mục Nghiệp vụ gọn theo nhóm, sửa tin nhắn thoại và tab Công việc
  Thông báo: vuốt sang trái hoặc giữ lâu để xoá từng cái, nút thùng rác trên cùng để xoá tất cả (có hỏi lại); cần máy
  chủ bản mới, máy chủ cũ sẽ báo chưa hỗ trợ. Mục Nghiệp vụ hiện dạng lưới ô chia nhóm Bán hàng / Hỗ trợ khách / Giám
  sát & cảnh báo / Kỹ thuật, thứ tự cố định Đơn hàng, Gia hạn, Kế toán, Doanh thu..., mỗi kênh có biểu tượng riêng;
  dải Nghiệp vụ ở Tất cả cũng theo thứ tự này. Tin nhắn thoại ghi trên web không còn hiện thành khung video. Tab Công
  việc: bấm Họp nhóm, Đã chia sẻ, Ghi chú chung, Bảng trắng, Việc cần làm không còn ra màn hình trống.

## 1.1.0 · 27/10/2026
### Tính năng
- Sửa gọi điện không có tiếng trên iPhone, thêm chuông, góp ý trong app và nhiều lỗi giao diện
  Cuộc gọi trên iPhone kết nối nhưng không nghe tiếng: app báo cho WebRTC khi CallKit bật âm thanh cuộc gọi. Gọi đi
  có chuông chờ đến lúc bên kia nhận máy; cuộc gọi đến khi đang mở app có nhạc chuông (kêu cả khi gạt im lặng) và rung.
  Danh bạ là mọi thành viên workspace, bấm là nhắn được ngay (không cần kết bạn), tìm bạn bè trong danh sách này. Thêm
  mục Cài đặt → Gửi góp ý. Sửa: hộp thoại Điều khoản hiện liên tục, tải ảnh đại diện không được, ô tìm kiếm không đóng
  được (chạm ra ngoài, kéo danh sách hoặc nút x để đóng). Bỏ chặn chụp / quay màn hình.
  Tin nhắn và nhóm / kênh gộp chung một hộp thư (bỏ tab Kênh): ghim lên đầu, còn lại theo tin mới nhất; lọc Tất cả /
  Chưa đọc / Cá nhân / Nhóm / Ghim (Bot khi dùng chat.vpsttt.com); kênh công khai chưa tham gia gợi ý ở cuối; nút soạn
  để nhắn riêng hoặc tạo nhóm.
  Sửa thêm trong phòng chat: tin vừa có chữ vừa có ảnh / tệp hiện đủ tệp; thả cảm xúc, ghim, sửa tin không làm mất
  ảnh / voice; quay lại app không hiện màn "đang tải" và không tự kéo xuống cuối khi đang đọc tin cũ; chưa cho gửi khi
  tệp còn đang tải lên (trước đây tệp đó bị bỏ). Danh sách hội thoại cập nhật khi rời phòng chat; mất mạng rồi có lại
  thì tự lấy bù tin bị lỡ; thông báo lỗi bằng tiếng Việt thay cho chữ kỹ thuật. Khung trả lời theo luồng tự hiện
  trả lời mới, sửa, thu hồi.
  Trên chat.vpsttt.com: dải "Nghiệp vụ" ở đầu hộp thư chứa các kênh bot (gia hạn, order, proxy, VPS...), bấm một lần
  là vào, kênh có tin chưa đọc đứng đầu rồi tới kênh dùng gần nhất; tab Nghiệp vụ đứng ngay sau Tất cả. Mỗi tab ghi số
  hội thoại chưa đọc. Mở kênh / tin riêng vào phòng ngay, không chờ tải lại danh sách.

## 1.0.4 · 27/10/2026
### Sửa lỗi
- Sửa lỗi biên dịch phần nhận cuộc gọi đến trên iOS
  Đoạn hiện màn hình cuộc gọi đến (CallKit) truyền dữ liệu sai kiểu cho thư viện cuộc gọi nên Xcode không build được
  app. Đổi sang đúng kiểu thư viện yêu cầu, chức năng không đổi.

## 1.0.3 · 27/10/2026
### Sửa lỗi
- Sửa lỗi biên dịch Swift làm hỏng bước build iOS
  Đoạn xử lý liên kết mở app (universal link) lúc khởi động viết sai cú pháp Swift nên Xcode không đóng gói được app.
  Viết lại đúng cú pháp, chức năng không đổi.

## 1.0.2 · 27/10/2026
### Sửa lỗi
- App iOS yêu cầu iOS 15 trở lên để build được bản TestFlight
  Thư viện thông báo đẩy Firebase bản mới chỉ chạy trên iOS 15 trở lên nên bước build iOS trên GitHub báo lỗi. Nâng
  phiên bản iOS tối thiểu của app từ 13.0 lên 15.0 (iPhone 6s trở về sau vẫn cài được).

## 1.0.1 · 26/10/2026
### Sửa lỗi
- Sửa lỗi làm hỏng bước kiểm tra và build trên GitHub
  Bản 1.0.0 có đoạn test viết sai kiểu định dạng nên bước kiểm tra tự động dừng, không build được app. Bản này sửa
  lại để GitHub chạy tiếp các bước build Android / iOS. Máy build của GitHub nay mặc định dùng Java 25 làm Gradle báo
  lỗi khi build Android; workflow cài cố định Java 17 như dự án yêu cầu.

## 1.0.0 · 26/10/2026
### Tính năng
- Build iOS lên TestFlight bằng GitHub Actions; chức năng nội bộ VPSTTT chỉ có trên chat.vpsttt.com
  Gắn tag `mobile-vX.Y.Z` là GitHub tự build app iOS có ký và đẩy lên TestFlight (tuỳ chọn tự gửi duyệt App Store).
  Tab Automation và các kênh bot nội bộ chỉ hiện khi đăng nhập server chat.vpsttt.com; server khác (khách tự host)
  không có. Đây cũng là bản đầu tiên đánh số phiên bản: từ đây mỗi lần gộp ghi thay đổi ở tệp này.
