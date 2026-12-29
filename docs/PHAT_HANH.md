# Phát hành RetroReel 2.0.0

Dành cho người giữ tài khoản cửa hàng. Làm lần lượt từ trên xuống.

## 1. Khóa phát hành Android: sao lưu trước tiên

- Khóa: `src/android/upload-keystore.jks`. Mật khẩu: `src/android/key.properties`.
- Chép cả hai tệp vào trình quản lý mật khẩu hoặc ổ lưu riêng. Không gửi cho ai, không đưa lên GitHub (đã có trong `.gitignore`).
- Đây là khóa **tải lên**. Khi bật Play App Signing (mặc định), Google giữ khóa ký chính, nên nếu lỡ mất khóa này vẫn xin đổi được.

## 2. Google Play

Tệp cần nộp: `src/build/app/outputs/bundle/release/app-release.aab`

Dựng lại khi cần (đứng trong `src`): `flutter build appbundle --release`. Mỗi lần nộp phải tăng số sau dấu `+` ở dòng `version:` trong `pubspec.yaml`.

1. Tạo ứng dụng trong Play Console, mã gói `app.hienlab.hien`. **Mã gói không đổi được sau khi nộp**, muốn đổi thì đổi trước.
2. Đưa `phat_hanh/privacy.html` lên một địa chỉ công khai (GitHub Pages là đủ), sau khi điền ngày và email liên hệ. Dán địa chỉ đó vào mục Privacy policy.
3. Dán nội dung trong `phat_hanh/noi_dung_cua_hang.md`, tải hình trong `phat_hanh/cua_hang/`: `icon_512.png` (biểu tượng), `feature_1024x500.png` (ảnh bìa), `phone_1.png` đến `phone_6.png` (ảnh chụp điện thoại). Đừng dùng ảnh trong `anh/`: chúng dài quá tỉ lệ Play nhận. Làm lại hình: `python tool/cua_hang.py`.
4. Khai báo trong App content:

| Mục | Trả lời |
|---|---|
| Data safety | Không thu thập, không chia sẻ dữ liệu nào |
| Ads | Không |
| App access | Mọi chức năng dùng được ngay, không cần đăng nhập |
| Foreground service, Media processing và Data sync | "Render video do người dùng bấm xuất; có thông báo tiến độ; dừng khi xong hoặc khi người dùng hủy." Cần kèm một video ngắn quay cảnh xuất video rồi rời ứng dụng |
| Location | Vị trí gần đúng, chỉ khi đang dùng, mặc định tắt, chỉ để ghi vào ảnh |
| Target audience | 13 tuổi trở lên (để không rơi vào chương trình dành cho gia đình) |

5. Đưa lên **Internal testing** trước, cài từ Play trên ít nhất một máy Samsung và một máy chạy đúng Android 10 (bản thấp nhất ứng dụng nhận), làm bảng kiểm ở mục 4.
6. Tài khoản cá nhân mới tạo có thể phải qua một đợt closed testing trước khi được phát hành rộng. Play Console sẽ ghi rõ yêu cầu hiện hành.

## 3. App Store

Phần iOS đã biên dịch được bằng Xcode 27.2 và đã chạy qua các bài thử trên máy ảo iPhone Duo, cả lúc gập lẫn lúc mở. iPhone thường luôn đứng thẳng; màn trong của Duo và iPad phủ kín và xoay theo máy (`Screen` trong `AppDelegate.swift`). Camera đã thử trên iPhone 13 Pro Max bằng `tool/camera_ios.sh`; bảng kiểm ở mục 4 vẫn cần làm tay trước khi nộp. Việc phải làm:

Bản iOS là **bản cập nhật** của app đang có trên App Store: Camera Perfect 360 Plus, ID 1152796168, mã `com.cheepsoft.PerfectCam`, team Duong Bac (`23S5TA2YQC`), bản đang phát hành là 1.1. Vì vậy số phiên bản phải lớn hơn 1.1, và không được bỏ iPad vì bản cũ có iPad. Android vẫn dùng mã `app.hienlab.hien`.

1. Hai mã `com.cheepsoft.PerfectCam` và `com.cheepsoft.PerfectCam.ShareIn` đều phải bật App Group `group.com.cheepsoft.PerfectCam` (Xcode, Signing & Capabilities).
2. Trên Mac, trong `src`: `flutter pub get`, mở `Runner.xcworkspace`, chạy trên iPhone thật (Team đã đặt sẵn). Thử camera tự động: `tool/camera_ios.sh <mã máy> 23S5TA2YQC`.
3. `flutter build ipa --release`, tải lên bằng Transporter.
4. App Privacy: chọn **Data Not Collected**. Khai báo quyền riêng tư (`PrivacyInfo.xcprivacy`) đã có sẵn ở cả hai target.
5. App Store Connect còn đòi: **Privacy Policy URL** `https://cheepapps-software.web.app/retroreel/privacy.html`, **Support URL** `https://cheepapps-software.web.app/retroreel/support.html` (chép `docs/phat_hanh/privacy.html` và `support.html` vào `public/retroreel/` của kho cheepapps-software rồi `firebase deploy --only hosting`), mục Age Rating, và ảnh chụp màn hình iPhone. Bộ ảnh đang có cỡ 1080×1920 là của Play, không dùng được cho iPhone.
6. Giữ `TARGETED_DEVICE_FAMILY = "1,2"`: bản đang phát hành có iPad nên Apple không nhận bản cập nhật bỏ iPad. Phải nộp ảnh chụp iPad và thử trên iPad thật, cả cửa sổ nhỏ.
7. Nút "Đánh giá ứng dụng" mở trang viết đánh giá của ID 1152796168. Tên, mô tả, ảnh và từ khóa trên App Store Connect còn của app cũ: thay hết cho khớp bản mới.

## 4. Bảng kiểm trên máy thật

Máy ảo không thử được các mục này:

- [ ] Chụp dọc, ngang trái, ngang phải bằng camera trước và sau: ảnh đúng chiều
- [ ] iPhone: chụp selfie dọc và ngang hai phía, trên iPhone 17 và một máy cũ hơn; chạm lấy nét đúng chỗ chạm, cả khi cầm ngang
- [ ] iPhone: chia sẻ ảnh từ ứng dụng Ảnh sang RetroReel
- [ ] iPhone Duo: chụp và sửa ảnh khi gập, khi mở, và gập mở lúc đang ở trong camera
- [ ] iPhone Duo mở: chụp bằng camera trước và sau, dọc và ngang, có và không khóa xoay màn hình; ảnh và phim lưu ra phải đúng chiều
- [ ] Quay video dọc và ngang: đúng chiều, có tiếng, chạy khớp hình
- [ ] Ảnh gốc đủ độ phân giải của máy
- [ ] Khung lấy nét bám đúng khuôn mặt
- [ ] Đang quay thì có cuộc gọi, hoặc vuốt về màn hình chính: đoạn quay vẫn còn
- [ ] Xuất video 5 phút trở lên, rời ứng dụng trong lúc xuất
- [ ] Đăng sang Instagram, Facebook, Threads, TikTok, Zalo
- [ ] Từ chối từng quyền rồi bật lại trong Cài đặt
- [ ] Máy gần đầy bộ nhớ: báo lỗi rõ, không mất ảnh cũ
- [ ] Máy tính bảng và máy gập
