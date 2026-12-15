# HRM Mobile — Sales workspace

Ứng dụng Flutter + GetX dành cho nhân viên bán hàng tại siêu thị điện máy. Phạm vi hiện tại: Design System, trang chủ và trang Tạo đơn từ tiếng Việt, sử dụng Mock Repository; chưa kết nối backend.

Ảnh tham khảo được dùng cho cách tổ chức menu 3 cột, icon pastel và Bottom Sheet. Tên, địa điểm và số liệu trong ứng dụng là giả lập; không dùng logo hoặc thông tin cá nhân trong ảnh.

Không tìm thấy `AGENTS.md` và `SPEC.md` trong workspace tại thời điểm triển khai. Phần này được xây dựng theo yêu cầu trong cuộc hội thoại.

## Chạy thử

Môi trường đã kiểm tra: Flutter 3.38.3, Dart 3.10.1. Cần Flutter có trong PATH, thiết bị Android/emulator hoặc Chrome.

```powershell
cd D:\HRM-DATN\HRM\mobile
flutter pub get
flutter devices
flutter run -d chrome
```

Chạy trên Android: mở emulator hoặc kết nối điện thoại đã bật USB debugging, rồi dùng `flutter run -d <device-id>` với ID từ `flutter devices`. iOS cần macOS và Xcode; chưa kiểm thử trên thiết bị iOS thật.

Font Be Vietnam Pro (400/500/600/700) được đóng gói trong `assets/fonts/`, dùng offline. Giấy phép đi kèm trong `assets/fonts/OFL.txt`. Lần cài dependencies đầu tiên cần internet; ứng dụng demo không gọi dịch vụ mạng.

## Trải nghiệm

- Chấm công vào ca → Bottom Sheet xác nhận → trạng thái Đang trong ca. Xác nhận ra ca để kết thúc; kéo trang xuống tải lại vẫn giữ kết quả trong phiên.
- Nhấn các tiện ích lịch, bảng lương, KPI, đào tạo để mở Bottom Sheet.
- Mục Đơn từ ở menu và thanh điều hướng mở trang riêng **Tạo đơn từ**, gồm danh sách các loại đơn, mô tả và nút quay lại. Chạm một loại đơn để xem thông tin cần có; chưa có biểu mẫu hoặc gửi đơn.
- Danh sách gồm: đăng ký ca làm việc, xin nghỉ, đổi ca, check in/out và làm thêm. Đơn check in/out dùng để đề nghị bổ sung khi quên check in, check out hoặc cả hai; việc đề nghị không tự động sửa giờ chấm công.
- Chạm thông báo, công việc hoặc bảng tin để xem nội dung minh họa.
- Thanh dưới mở lịch làm và hồ sơ bằng Bottom Sheet; mục Đơn từ chuyển sang trang riêng.
- Nút DEMO trên đầu trang cho phép xem dữ liệu đầy đủ, trạng thái rỗng hoặc lỗi. Mỗi lần tải mô phỏng độ trễ 650ms để thấy loading. Nút tải lại ở trạng thái lỗi/rỗng khôi phục bộ dữ liệu demo bình thường.

Chấm công chỉ lưu trong bộ nhớ của phiên chạy, lấy giờ thiết bị, không xác minh GPS/Wi-Fi. Khởi động lại app sẽ đặt lại dữ liệu. Số liệu KPI, ca làm và lịch tuần là nội dung minh họa, không phải tính toán nghiệp vụ thực tế.

## Cấu trúc

```text
lib/
  main.dart                         # Điểm khởi động
  app/app.dart                      # GetMaterialApp, theme, locale, binding
  core/
    theme/                          # AppColors, AppTheme, AppSpacing
    widgets/                        # Card, icon pastel, heading, empty/error state
  features/home/
    bindings/home_binding.dart      # Đăng ký Repository và Controller qua GetX
    controllers/home_controller.dart# Trạng thái tải, refresh, chấm công
    models/home_data.dart           # Dashboard, tiện ích, công việc, trạng thái
    repositories/
      home_repository.dart          # Hợp đồng truy cập dữ liệu
      mock_home_repository.dart     # Toàn bộ dữ liệu và hành vi demo
    views/
      home_view.dart                # Bố cục trang chủ và thanh điều hướng
      home_sheets.dart              # Bottom Sheet thao tác/xem thông tin
      widgets/                      # Ca làm, menu, KPI, danh sách công việc
  features/requests/views/
    create_request_view.dart        # Trang danh sách loại đơn, nhận dữ liệu đã tải
assets/fonts/                       # Be Vietnam Pro và giấy phép OFL
test/                              # Unit test và widget test
docs/                              # Design System và ảnh preview
```

Luồng: View → Controller → Repository → Model. View chỉ chứa nhãn giao diện và cách trình bày, không chứa hồ sơ, lịch, số liệu hoặc danh sách nghiệp vụ giả lập. Controller không phụ thuộc widget. Khi tích hợp API, triển khai `HomeRepository` rồi đổi đăng ký trong `HomeBinding`; các luồng nghiệp vụ cần được bổ sung ở giai đoạn sau.

## Kiểm tra

```powershell
flutter analyze
flutter test
```

Test bao phủ trạng thái loading/ready/empty/error và phục hồi; lưu chấm công khi refresh; tránh gửi trùng; xử lý lỗi ghi nhận; thao tác Bottom Sheet và điều hướng; tràn bố cục khi cuộn trên 320×640, 390×844, 430×932, 640×360 và 768×1024, gồm chữ phóng đến 2 lần.

Xuất lại ảnh giao diện thực từ Flutter widget renderer (không có thanh trạng thái hệ điều hành):

```powershell
flutter test --dart-define=CAPTURE_PREVIEW=true
```

Ảnh nằm trong `docs/previews/`: `home.png`, `home-full.png`, `attendance.png`, `create-request.png`. Test thông thường không ghi lại ảnh. Xem quy chuẩn tại [Design System](docs/DESIGN_SYSTEM.md).

