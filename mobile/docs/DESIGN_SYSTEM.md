# Design System — HRM Mobile

Modern Enterprise Mobile App, Material Design 3. Giao diện ưu tiên thao tác trong ca bán hàng: xác định ca hiện tại → chấm công → mở tiện ích → xem mục tiêu và việc cần làm.

## Token

| Nhóm | Giá trị | Nguồn |
|---|---|---|
| Primary | `#2563EB` | `AppColors.primary` |
| Nền | `#F4F6FA` | `AppColors.background` |
| Card | Trắng, radius 16, elevation 0 | `AppTheme`, `AppCard` |
| Chữ chính / phụ | `#17243B` / `#64748B` | `AppColors.ink`, `muted` |
| Đường phân cách | `#E8EDF4` | `AppColors.line` |
| Khoảng cách | 4 / 8 / 12 / 16 / 24 / 32 | `AppSpacing` |
| Chiều rộng nội dung tối đa | 640 logical pixels | `AppSpacing.maxContentWidth` |
| Icon | Xanh dương, tím, cam, xanh lá, hồng, teal trên nền pastel | `styleFor`, `PastelIcon` |

Font Be Vietnam Pro local, hỗ trợ đầy đủ dấu tiếng Việt. Headline 28/700, title 20/700 và 16/600, body 13, caption 12, button 14/600; menu sử dụng 11/500. Chữ theo text scale hệ thống, không khóa tỷ lệ phóng.

## Thành phần

- `LoginView`: biểu mẫu tên đăng nhập/mật khẩu có hiện/ẩn mật khẩu, validation, loading, thông báo sai thông tin và tài khoản dùng thử. Nội dung cuộn khi mở bàn phím hoặc tăng cỡ chữ; thương hiệu và badge xuống dòng trên màn hình hẹp. Chọn tài khoản chỉ điền sẵn form; role được xác định từ kết quả đăng nhập.

- `AppCard`: bề mặt trắng, radius 16, padding mặc định 16. Dùng cho nhóm thông tin cùng mục đích.
- `PastelIcon`: icon trên nền pastel, mặc định 48×48, radius 14; icon là thông tin bổ trợ cho nhãn.
- `SectionHeading`: tiêu đề nhóm và nút xem thêm tùy chọn.
- `AppStateView`: icon, tiêu đề, mô tả và nút tải lại cho rỗng/lỗi; loading dùng progress indicator có nhãn.
- `AttendanceCard`: ca làm, địa điểm, trạng thái có chữ và nút chính. Vào/ra ca cần xác nhận ở Bottom Sheet; nút xác nhận bị vô hiệu trong lúc ghi nhận.
- `FeatureGrid`: GridView 3 cột; chiều cao hàng đo theo nhãn thực tế và text scale. Không cắt nhãn hoặc giảm cỡ chữ để nhét nội dung.
- `KpiCard`: số liệu nổi bật, mục tiêu và thanh tiến độ có semantics.
- `TaskList`: trạng thái công việc có biểu tượng và nội dung chữ, hỗ trợ mở chi tiết.
- `HomeSheets`: sheet có drag handle, nút đóng, vùng cuộn, safe area và giới hạn 85% chiều cao; chiều rộng tối đa 640.
- `CreateRequestView`: trang riêng có AppBar, nút quay lại và Đơn của tôi. Danh mục từ Repository được lọc theo quyền, thẻ loại đơn có icon pastel, tiêu đề, mô tả, mũi tên; danh sách cuộn và không đặt chiều cao cố định cho thẻ.
- `RequestFormView`: nhập ngày/ca, giờ bổ sung hoặc làm thêm và lý do; có validation, tiến trình gửi và lỗi. TextEditingController thuộc vòng đời widget; Controller quản lý draft và thao tác bất đồng bộ.
- `ShiftRegistrationFields`: danh sách thẻ ngày–ca, có nút thêm ngày, sửa ngày và xóa từng dòng; bộ chọn ngày vô hiệu các ngày đã chọn ở dòng khác. Giữ lựa chọn ca của các dòng còn lại khi xóa/sửa. Mỗi dòng có ca riêng và không dùng khoảng ngày bắt đầu/kết thúc.
- `RequestsView` / `RequestDetailSheet`: danh sách có bộ lọc trạng thái; chi tiết và nút duyệt/từ chối theo quyền, từ chối cần lý do. Trạng thái luôn có nhãn chữ.
- `WorkspaceView`: danh sách quản lý/báo cáo có nhãn phạm vi, loading, rỗng, lỗi và trạng thái không đủ quyền.
- `ScheduleView` / `MonthlyCalendar`: trang lịch tháng riêng, tuần bắt đầu từ Thứ 2, chuyển tháng và về hôm nay. Ô ngày có ca ngắn, trạng thái bằng màu và nhãn; chọn ngày để xem ca/giờ chi tiết. Hôm nay và ngày chọn có dấu hiệu riêng. Khi chữ lớn, lịch cuộn ngang để giữ đầy đủ nhãn; trang cuộn dọc theo chiều cao tự nhiên.
- `TimesheetsView`: điều hướng tháng, phạm vi và bộ lọc nhân viên theo quyền; hai thẻ Ngày làm việc/Tổng số công, chỉ báo thiếu chấm công, công thức và chi tiết từng ngày. Chữ lớn/màn hình hẹp xếp hai thẻ theo cột. Công nguyên màu xanh lá, công thiếu thời gian màu cam, thiếu chấm công/cần đối soát màu hồng, đang trong ca màu xanh dương; trạng thái luôn có nhãn chữ.
- `MonthNavigation`: thanh tháng dùng chung cho Lịch làm việc và Bảng công, nút tháng trước/sau và tiêu đề có thể xuống dòng.

Nhãn giao diện tiếng Việt đặt gần widget; dữ liệu mẫu và danh sách nghiệp vụ lấy từ Repository. `FeatureStyle` ánh xạ loại tiện ích sang icon và màu, không chứa dữ liệu nghiệp vụ.

## Bố cục và tương tác

Trang có safe area, lề ngang 20, nhóm cách nhau 24. Nút chính cao tối thiểu 50; icon button và ô menu có vùng chạm tối thiểu theo Material. Màn hình nhỏ hoặc ngang cuộn theo chiều dọc. Nội dung trên màn hình rộng được căn giữa; menu vẫn 3 cột.

Ứng dụng mở ở trang Đăng nhập. Sau khi đăng nhập: header → lời chào, vai trò và ngày → ca làm → tiện ích theo quyền → KPI cá nhân → công việc → bảng tin. Thanh điều hướng được giữ dưới cùng trang chủ. Mục Đơn từ mở trang Tạo đơn từ; Lịch làm việc mở trang lịch tháng; các màn đơn và danh sách quản lý mở trang riêng. Chi tiết duyệt đơn, chấm công, hồ sơ và thông báo dùng sheet. Quay lại giữ trạng thái trang chủ; Đổi tài khoản trong DEMO hoặc Đăng xuất trong hồ sơ yêu cầu xác nhận rồi quay về login.

Trạng thái luôn có nhãn chữ đi kèm màu. Hành động chấm công có bước xác nhận, tiến trình và thông báo lỗi tại sheet. Các nút icon có tooltip; thanh tiến độ có nhãn đọc màn hình. Trạng thái rỗng/lỗi có nút phục hồi dữ liệu demo; kéo xuống để tải lại ở trạng thái có dữ liệu.

## Mở rộng

Dùng màu và spacing trong `core/theme`, dùng `AppCard`/`PastelIcon` cho thành phần mới. Dữ liệu mới được khai báo bằng Model và cấp qua Repository; Controller quản lý trạng thái bất đồng bộ. Không bổ sung API, GPS, lương hoặc luồng duyệt đơn vào View.

Ảnh render thực: [Trang chủ](previews/home.png), [Toàn bộ nội dung](previews/home-full.png), [Sheet chấm công](previews/attendance.png), [Trang Tạo đơn từ](previews/create-request.png).

Phân quyền: [Quản lý](previews/manager-home.png), [Giám đốc](previews/director-home.png), [Biểu mẫu](previews/request-form.png), [Danh sách duyệt](previews/approvals.png), [Chi tiết duyệt](previews/review-request.png). Xem [quy tắc quyền](ACCESS_CONTROL.md).

[Đăng ký ca theo từng ngày trong một đơn](previews/shift-registration.png).

[Đăng nhập](previews/login.png).

[Lịch làm việc theo tháng](previews/monthly-schedule.png).

[Bảng công tháng](previews/timesheets.png), [Chi tiết công](previews/timesheets-details.png), [Cách tính](TIMESHEETS.md).
