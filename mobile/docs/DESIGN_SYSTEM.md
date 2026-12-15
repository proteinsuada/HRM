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

- `AppCard`: bề mặt trắng, radius 16, padding mặc định 16. Dùng cho nhóm thông tin cùng mục đích.
- `PastelIcon`: icon trên nền pastel, mặc định 48×48, radius 14; icon là thông tin bổ trợ cho nhãn.
- `SectionHeading`: tiêu đề nhóm và nút xem thêm tùy chọn.
- `AppStateView`: icon, tiêu đề, mô tả và nút tải lại cho rỗng/lỗi; loading dùng progress indicator có nhãn.
- `AttendanceCard`: ca làm, địa điểm, trạng thái có chữ và nút chính. Vào/ra ca cần xác nhận ở Bottom Sheet; nút xác nhận bị vô hiệu trong lúc ghi nhận.
- `FeatureGrid`: GridView 3 cột; chiều cao hàng đo theo nhãn thực tế và text scale. Không cắt nhãn hoặc giảm cỡ chữ để nhét nội dung.
- `KpiCard`: số liệu nổi bật, mục tiêu và thanh tiến độ có semantics.
- `TaskList`: trạng thái công việc có biểu tượng và nội dung chữ, hỗ trợ mở chi tiết.
- `HomeSheets`: sheet có drag handle, nút đóng, vùng cuộn, safe area và giới hạn 85% chiều cao; chiều rộng tối đa 640.
- `CreateRequestView`: trang riêng có AppBar và nút quay lại, danh sách thẻ loại đơn có icon pastel, tiêu đề, mô tả và mũi tên. Dữ liệu được truyền từ Controller sau khi tải qua Repository; danh sách cuộn và không đặt chiều cao cố định cho thẻ.

Nhãn giao diện tiếng Việt đặt gần widget; dữ liệu mẫu và danh sách nghiệp vụ lấy từ Repository. `FeatureStyle` ánh xạ loại tiện ích sang icon và màu, không chứa dữ liệu nghiệp vụ.

## Bố cục và tương tác

Trang có safe area, lề ngang 20, nhóm cách nhau 24. Nút chính cao tối thiểu 50; icon button và ô menu có vùng chạm tối thiểu theo Material. Màn hình nhỏ hoặc ngang cuộn theo chiều dọc. Nội dung trên màn hình rộng được căn giữa; menu vẫn 3 cột.

Từ trên xuống: header → lời chào và ngày → ca làm → tiện ích → KPI → công việc → bảng tin. Thanh điều hướng được giữ dưới cùng trang chủ. Mục Đơn từ ở menu và thanh dưới mở trang Tạo đơn từ; các mục phụ còn lại mở sheet. Quay lại từ trang Tạo đơn từ giữ nguyên trạng thái trang chủ.

Trạng thái luôn có nhãn chữ đi kèm màu. Hành động chấm công có bước xác nhận, tiến trình và thông báo lỗi tại sheet. Các nút icon có tooltip; thanh tiến độ có nhãn đọc màn hình. Trạng thái rỗng/lỗi có nút phục hồi dữ liệu demo; kéo xuống để tải lại ở trạng thái có dữ liệu.

## Mở rộng

Dùng màu và spacing trong `core/theme`, dùng `AppCard`/`PastelIcon` cho thành phần mới. Dữ liệu mới được khai báo bằng Model và cấp qua Repository; Controller quản lý trạng thái bất đồng bộ. Không bổ sung API, GPS, lương hoặc luồng duyệt đơn vào View.

Ảnh render thực: [Trang chủ](previews/home.png), [Toàn bộ nội dung](previews/home-full.png), [Sheet chấm công](previews/attendance.png), [Trang Tạo đơn từ](previews/create-request.png).
