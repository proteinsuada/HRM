# Bảng công tháng

Trang Bảng công tại menu dùng `TimesheetsView`, `TimesheetsController`, `TimesheetsBinding`, `TimesheetsRepository`, thay cho danh sách số ngày công cố định trước đây. Route `/workspace/timesheets` được giữ để không làm thay đổi các điểm mở trang.

## Quy tắc đã thống nhất

- Đủ thời gian trong khung ca = 1 công/ngày.
- Đi muộn hoặc về sớm: công giảm theo tỷ lệ thời gian thiếu.
- Phần check in sớm / check out muộn ngoài khung ca không bù giờ thiếu trong ca, không tăng quá 1 công/ngày.
- Thiếu check in hoặc check out: chưa cộng công. Nếu đang trong ca của ngày hiện tại thì hiển thị Đang trong ca; sau giờ kết thúc chưa có lượt ra mới đánh dấu thiếu check out.
- Ngày làm việc là ngày có đủ lượt chấm công hợp lệ và có thời gian làm trong khung ca, kể cả chỉ được tính một phần công. Nhân viên có một dòng tổng hợp cho mỗi ngày; quản lý xem tất cả sẽ thấy tổng ngày-người trong phạm vi được cấp.

```text
Thời gian ghi nhận trong ca = phần giao của [giờ vào, giờ ra] và [đầu ca, cuối ca]
Công ngày = thời gian ghi nhận trong ca / thời lượng ca
Tổng công = cộng công từng ngày, tối đa 1 công/ngày
```

Từng ngày được làm tròn đến hai chữ số thập phân trước khi cộng; lưu bằng đơn vị 1/100 công để số tổng khớp số hiển thị. Dữ liệu có giờ ra trước giờ vào, ca không hợp lệ hoặc nhiều ca khác nhau được duyệt cho cùng ngày sẽ được đánh dấu Cần đối soát, chưa cộng công.

Ví dụ ca 08:00–17:00:

| Check in | Check out | Công |
|---|---|---|
| 08:00 | 17:00 | 1,00 |
| 08:54 | 17:00 | 0,90 |
| 08:00 | 16:06 | 0,90 |
| 08:00 | 12:30 | 0,50 |
| 09:00 | 18:00 | 0,89 |
| 08:00 | Chưa có | Chưa tính |

## Nguồn dữ liệu

`DemoStore.attendanceRecords` giữ bản ghi chấm công gốc, có khóa nhân viên + ngày. Thao tác vào/ra ca từ trang chủ ghi vào cùng kho này, nên xuất hiện trên Bảng công; dữ liệu và trạng thái chấm công được tách theo ngày và tài khoản.

Trong tháng hiện tại, kho demo tạo tối đa sáu ngày quá khứ cho mỗi tài khoản, gồm đủ ca, thiếu 10%, nửa ca và thiếu lượt ra. Các số ở trang tổng hợp được tính lại từ bản ghi, không hardcode trong View. Có thể dùng `DemoStore(seedAttendance: false)` cho thử nghiệm với dữ liệu trống.

Ca đã đăng ký và được duyệt được ưu tiên để xác định khung giờ chuẩn của ngày. Nếu chưa có ca đăng ký được duyệt, dùng ca mặc định được cấu hình ở tài khoản demo; Giám đốc/Quản lý dùng lịch cố định. Đăng ký ca không tự tạo ngày công: vẫn cần dữ liệu check in/out thực tế.

Đơn check in/out đã duyệt được áp dụng khi tính báo cáo: chỉ bổ sung đúng lượt vào/ra theo loại đơn. Giữ nguyên bản ghi gốc, ghi rõ mã đơn trên dòng công đã điều chỉnh. Đơn chờ duyệt và bị từ chối không làm tăng công. Chưa áp dụng phép hưởng lương, làm thêm, engine lương hoặc tự trừ giờ nghỉ giữa ca; toàn bộ tính toán vẫn là demo trong bộ nhớ, chưa có backend.

## Phân quyền và trạng thái

Repository luôn kiểm tra `viewTimesheets` và phạm vi trước khi trả dữ liệu hoặc nhận employeeId từ bộ lọc. Nhân viên chỉ xem cá nhân; quản lý chỉ xem khu vực được giao; giám đốc xem toàn hệ thống. Chọn nhân viên ngoài quyền bị từ chối ở Repository.

Controller có loading, rỗng, lỗi/thử lại và không đủ quyền; bỏ kết quả cũ khi đổi tháng, bộ lọc hoặc tài khoản. Bản ghi mới/đơn được xử lý kích hoạt tải lại báo cáo. Tháng không có dữ liệu vẫn hiển thị 0 ngày, 0,00 công và thông báo trống.

Kiểm thử ở `test/timesheets_test.dart` gồm tỷ lệ công, ca qua đêm với timestamp đầy đủ, giờ thiếu/không hợp lệ, ngày đang trong ca, lọc tháng và nhân viên, đơn được duyệt, giữ bản ghi gốc, chấm công từ trang chủ và responsive.

Ảnh: [Bảng công](previews/timesheets.png), [Chi tiết công](previews/timesheets-details.png).
