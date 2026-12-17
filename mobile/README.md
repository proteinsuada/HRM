# HRM Mobile

## Kết nối điện thoại Android qua USB

APK thử nghiệm trên điện thoại thật dùng API `http://127.0.0.1:8000` được chuyển
tiếp tới backend máy tính qua USB. Backend phải đang chạy. Sau khi rút/cắm lại
cáp hoặc khởi động lại điện thoại, quy tắc chuyển tiếp có thể mất dù ứng dụng
vẫn đăng nhập; khi đó các màn tải dữ liệu báo không thể kết nối dịch vụ.

Từ thư mục gốc `HRM`, chạy lại:

```powershell
.\mobile\connect-android.ps1
```

Lệnh kiểm tra backend, tìm thiết bị đã cho phép USB debugging và thiết lập lại
chuyển tiếp cổng 8000. Nếu có nhiều thiết bị, dùng
`.\mobile\connect-android.ps1 -DeviceId SERIAL`, thay `SERIAL` bằng mã thiết bị
từ `adb devices`. Sau đó bấm **Thử lại** trong ứng dụng; không cần cài lại APK
hoặc đăng xuất.

Khi tự chạy/build cho điện thoại thật qua USB, truyền
`--dart-define=HRM_API_BASE_URL=http://127.0.0.1:8000` cho lệnh Flutter. Địa chỉ
`10.0.2.2` mặc định chỉ dành cho Android Emulator. Hướng dẫn cấu hình chấm công
thật nằm tại [Chấm công GPS và khuôn mặt](docs/ATTENDANCE.md).

## Giao diện và chế độ demo

Phần dưới mô tả chế độ demo dùng Mock Repository để thử giao diện, tách với
tài khoản thật sử dụng Firebase Authentication và backend PostgreSQL.

Ứng dụng Flutter + GetX tiếng Việt với Design System Material 3, đăng nhập, trang chủ và phân quyền demo cho Giám đốc, Quản lý khu vực, Nhân viên.

Font Be Vietnam Pro local (400/500/600/700), primary #2563EB, nền #F4F6FA, card trắng radius 16, menu 3 cột và Bottom Sheet. Ảnh tham khảo chỉ dùng cho bố cục; thông tin và dữ liệu trong demo đều giả lập.

Không tìm thấy AGENTS.md hoặc SPEC.md trong workspace khi triển khai; quy tắc được lấy từ yêu cầu trong cuộc hội thoại.

## Chạy thử

Môi trường kiểm tra: Flutter 3.38.3, Dart 3.10.1.

```powershell
cd D:\HRM-DATN\HRM\mobile
flutter pub get
flutter devices
flutter run -d chrome
```

Android: mở emulator hoặc kết nối điện thoại đã bật USB debugging, rồi chạy `flutter run -d <device-id>`. iOS cần macOS/Xcode, chưa thử trên thiết bị iOS thật.

Lần tải dependencies đầu tiên cần internet. Font và giấy phép OFL được đóng gói trong assets/fonts; app demo không gọi API.

## Thử phân quyền

Ứng dụng mở ở màn hình **Đăng nhập**. Nhập thông tin bên dưới, hoặc chọn thẻ tài khoản dùng thử để điền sẵn rồi nhấn Đăng nhập. Vai trò được lấy từ kết quả Mock Auth Repository; chọn thẻ chưa làm thay đổi phiên đăng nhập.

| Vai trò | Tên đăng nhập | Mật khẩu demo |
|---|---|---|
| Nhân viên | `nhanvien` | `Demo@123` |
| Quản lý khu vực | `quanly` | `Demo@123` |
| Giám đốc | `giamdoc` | `Demo@123` |

Đăng xuất qua **Cá nhân → Đăng xuất**, hoặc **DEMO → Đổi tài khoản**, sau đó đăng nhập bằng tài khoản khác. Menu DEMO không còn chuyển role trực tiếp. Menu và lịch làm thay đổi theo tài khoản; chấm công riêng từng người, các đơn được giữ trong bộ nhớ của lần chạy ứng dụng để thử gửi–duyệt qua nhiều tài khoản.

1. Đăng nhập `nhanvien` → Đơn từ → Đơn xin nghỉ, nhập lý do và gửi đơn demo.
2. Xem Đơn của tôi: đơn ở trạng thái Chờ duyệt, nhân viên không có quyền duyệt.
3. Đăng xuất, đăng nhập `quanly` → Duyệt đơn. Mở đơn của nhân viên và duyệt/từ chối; từ chối cần lý do.
4. Đăng xuất, đăng nhập lại `nhanvien` để xem kết quả trong Đơn của tôi.
5. Đăng nhập `giamdoc` để xem/duyệt đơn toàn hệ thống, gồm đơn mẫu Miền Bắc. Quản lý Miền Nam chỉ thấy đơn trong khu vực mình quản lý.

Chỉ nhân viên được đăng ký ca. Cả ba vai trò có đơn check in/out khi quên chấm công. Giám đốc và Quản lý có lịch cố định được cấu hình trong DemoAccounts. Nút DEMO cũng cho phép thử trạng thái rỗng/lỗi; có bước tải mô phỏng và nút phục hồi dữ liệu.

Đơn đăng ký ca dùng danh sách ngày–ca: mỗi ngày chọn ca riêng, có thể thêm nhiều ngày không liên tiếp vào một đơn, sửa ngày hoặc xóa dòng. Mỗi ngày chỉ xuất hiện một lần và phải có ca hợp lệ. Danh sách đơn hiển thị số ngày; chi tiết và màn duyệt hiển thị đầy đủ từng ngày–ca. Người quản lý duyệt/từ chối cả đơn.

**Lịch làm việc** ở menu và **Lịch làm** ở thanh dưới mở trang riêng theo tháng. Có nút tháng trước/sau và Về hôm nay; từng ngày hiển thị tên ca ngắn, chạm ngày để xem giờ và trạng thái. Ca chờ duyệt màu cam, ca đã duyệt màu xanh; đơn bị từ chối không lên lịch. Chỉ đọc đăng ký của tài khoản hiện tại, không suy diễn những ngày ở giữa hai ngày đăng ký thành lịch liên tục. Nếu nhiều đăng ký cùng ngày, ô lịch có `+n`, chi tiết liệt kê đầy đủ. Chưa có đăng ký thì lịch để trống và có nút đăng ký; mở form từ lịch sẽ điền ngày đang chọn. Với Giám đốc/Quản lý, trang hiển thị lịch cố định theo ngày trong tuần đã cấu hình.

**Bảng công** tổng hợp theo tháng với hai số chính: Ngày làm việc và Tổng số công. Đủ ca = 1 công; thiếu 10% giờ trong ca = 0,90 công; không bù giờ thiếu bằng giờ ngoài ca. Có chi tiết vào/ra và công từng ngày, trạng thái đang trong ca/thiếu chấm công, chuyển tháng và lọc nhân viên theo quyền. Ngày đăng ký ca không tự tính thành ngày công. Thao tác chấm công ở trang chủ và đơn bổ sung đã duyệt cùng cập nhật báo cáo. Xem [công thức và giới hạn demo](docs/TIMESHEETS.md).

[Quyền, phạm vi và quy tắc nghiệp vụ](docs/ACCESS_CONTROL.md) mô tả ma trận triển khai, cách kiểm tra và các mặc định còn chờ chốt: cấp quản lý không tự duyệt; quyền lương của Giám đốc mặc định cá nhân.

## Cấu trúc

```text
lib/
  main.dart
  app/                         # GetMaterialApp, route và middleware/binding
  core/
    access/                    # Session, role, permission, scope
    demo/                      # Dữ liệu chung trong bộ nhớ
    theme/                     # AppColors, AppTheme, AppSpacing
    widgets/                   # Card, icon pastel, heading, state view
  features/
    auth/                      # View, Controller, Binding, Mock Auth Repository
    schedule/                  # Lịch tháng cá nhân, ca đăng ký và lịch cố định
    timesheets/                # Tổng hợp tháng, công từng ngày và phạm vi nhân viên
    home/                      # View, Controller, Binding, Model, Repository
    requests/                  # Loại đơn, form, đơn cá nhân, duyệt đơn
      bindings/
      controllers/
      models/
      repositories/
      views/
    workspace/                 # Danh sách quản lý/báo cáo theo phạm vi
      bindings/
      controllers/
      models/
      repositories/
      views/
assets/fonts/                  # Font Be Vietnam Pro và OFL
test/                         # Unit test và widget test
docs/                         # Design System, phân quyền và ảnh preview
```

View trình bày dữ liệu; Controller quản lý trạng thái và gọi Repository; Session/AccessService tập trung quy tắc quyền. Middleware chặn route, Repository kiểm tra lại quyền và phạm vi đọc/ghi. Dữ liệu mẫu và danh sách nghiệp vụ nằm ở DemoAccounts, RequestCatalog và Mock Repository.

`AppBinding` đăng ký các service và repository dùng chung; `HomeBinding` và `LoginBinding` đăng ký controller của từng trang. `AuthMiddleware` yêu cầu đăng nhập, `GuestMiddleware` chuyển người đã đăng nhập về trang chủ, `PermissionMiddleware` tiếp tục kiểm tra quyền chức năng. Đăng xuất xóa session, vô hiệu kết quả thao tác cũ và xóa lịch sử điều hướng nội bộ.

Khi tích hợp API, thay các hợp đồng AuthRepository, HomeRepository, RequestsRepository, WorkspaceRepository, ScheduleRepository bằng implementation thật. Backend cần kiểm tra quyền theo session đã xác thực ở mỗi API.

## Giới hạn

Đây là demo trong bộ nhớ: đăng nhập kiểm tra ba tài khoản giả lập tại máy, chưa xác thực bằng server/token hoặc lưu đăng nhập lâu dài. Mở lại ứng dụng phải đăng nhập lại. Thông tin mật khẩu demo được công khai để thử giao diện; không dùng cho tài khoản thực. Lịch tháng đọc ca từ đơn đăng ký được duyệt; Bảng công tính tỷ lệ thời gian trong ca từ kho chấm công dùng chung với trang chủ, có áp dụng đơn check in/out đã duyệt khi tính mà không ghi đè bản gốc. Chưa xác minh GPS/Wi-Fi, chưa có engine nghỉ phép/đổi ca, ngày lễ, giờ nghỉ giữa ca, làm thêm hoặc tính lương. Các màn quản lý hiển thị danh sách mẫu theo phạm vi, chưa có CRUD quản trị/phân ca; chốt lương chỉ là trạng thái giả lập. Khởi động lại ứng dụng sẽ đặt lại dữ liệu.

## Kiểm tra và ảnh

```powershell
flutter analyze
flutter test
flutter test --dart-define=CAPTURE_PREVIEW=true
flutter build web
```

Kiểm thử bao phủ quyền ba role, phạm vi cá nhân/khu vực/hệ thống, gửi–duyệt đơn, kiểm tra ngày/giờ, chặn gửi/duyệt trùng, đổi tài khoản giữa thao tác, middleware và responsive. Trang chủ được thử trên 320×640, 390×844, 430×932, 640×360, 768×1024 với chữ phóng tới 2 lần; biểu mẫu được thử ở 320×640 với chữ 1,8 lần.

Lệnh CAPTURE_PREVIEW xuất lại ảnh thực từ Flutter widget renderer trong docs/previews (không có thanh trạng thái hệ điều hành): login, home, home-full, attendance, create-request, request-form, shift-registration, monthly-schedule, timesheets, timesheets-details, manager-home, director-home, approvals, review-request. Test thông thường không ghi ảnh.

Xem [Design System](docs/DESIGN_SYSTEM.md), [Phân quyền](docs/ACCESS_CONTROL.md) hoặc [ảnh duyệt đơn](docs/previews/review-request.png).

