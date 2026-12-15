# Phân quyền demo

Ứng dụng dùng Role + Permission + Scope. `SessionService` giữ tài khoản demo hiện tại; `AccessService` cấp quyền rõ ràng cho từng role. Giám đốc không được tự động kế thừa mọi quyền của nhân viên: đăng ký ca chỉ dành cho nhân viên.

Ứng dụng bắt đầu ở màn Đăng nhập. Session mặc định rỗng (`current == null`), nên mọi permission đều bị từ chối trước khi đăng nhập. `MockAuthRepository` kiểm tra tên đăng nhập/mật khẩu giả lập và trả về tài khoản kèm role; giao diện không truyền role để tự cấp quyền. Các thẻ tài khoản dùng thử chỉ điền sẵn form, vẫn phải nhấn Đăng nhập.

Ba tài khoản: `nhanvien`, `quanly`, `giamdoc`, dùng chung mật khẩu minh họa `Demo@123`. Đây là thông tin giả lập công khai; không có token hoặc xác thực server. Đăng xuất qua Cá nhân hoặc Đổi tài khoản trong DEMO sẽ xóa session và stack điều hướng, tăng revision để hủy kết quả thao tác bất đồng bộ cũ. Mở lại app phải đăng nhập lại; không lưu mật khẩu/session lâu dài.

| Chức năng | Giám đốc | Quản lý khu vực | Nhân viên |
|---|---|---|---|
| Hồ sơ, lịch cá nhân, tạo đơn | Cá nhân | Cá nhân | Cá nhân |
| Quản lý khu vực | Toàn hệ thống | Không | Không |
| Điểm bán, nhân viên, phân ca | Toàn hệ thống | Trong khu vực phụ trách | Không |
| Đăng ký ca | Không | Không | Có |
| Chấm công | Lịch cố định | Lịch cố định | Ca được phân |
| Duyệt đơn | Toàn hệ thống | Trong khu vực phụ trách | Không |
| Bảng công, báo cáo | Toàn hệ thống | Trong khu vực phụ trách | Cá nhân |
| Bảng lương | Cá nhân, mặc định tối thiểu | Cá nhân | Cá nhân |
| Chốt kỳ lương demo | Có | Không | Không |

Quyền xem lương mở rộng của Giám đốc chưa được xác định trong yêu cầu, nên bản demo chỉ cấp xem lương cá nhân. Quy tắc tự duyệt của cấp quản lý cũng chưa được chốt: `AccessService.allowSelfApproval` mặc định `false`, áp dụng cho cả ba vai trò. Cờ này chỉ thay đổi quy tắc tự duyệt; nhân viên vẫn không có quyền duyệt bất cứ đơn nào, kể cả khi cờ bật.

## Kiểm tra truy cập

1. `AuthMiddleware` chặn trang chủ khi chưa đăng nhập. `PermissionMiddleware` ưu tiên chuyển về đăng nhập nếu chưa có session, sau đó mới xét quyền. `GuestMiddleware` chuyển người đã đăng nhập khỏi trang login về trang chủ.
2. Mock Home Repository lọc menu theo quyền. Danh mục loại đơn lọc riêng quyền đăng ký ca.
3. `PermissionMiddleware` chặn mở route không được cấp quyền. Form kiểm tra quyền của từng loại đơn, kể cả khi mở trực tiếp bằng arguments.
4. Mock Home/Requests/Workspace Repository kiểm tra session/quyền/phạm vi khi đọc hoặc ghi. Người tạo đơn và khu vực được lấy từ session, không nhận từ form. Quản lý bị chặn khi xử lý ID đơn ngoài khu vực, dù biết ID.

`AccessScope.self` so sánh người sở hữu; `region` kiểm tra `managedRegionIds`; `all` cho toàn hệ thống trong chức năng đã được cấp. Không dùng tên hiển thị hoặc chức danh dạng chuỗi để phân quyền.

## Gửi và duyệt đơn

Các biểu mẫu demo gồm đăng ký ca, xin nghỉ, đổi ca, check in/out và làm thêm. Đơn check in/out hỗ trợ quên vào ca, ra ca hoặc cả hai; có giờ thực tế và lý do. Đơn xin nghỉ có ngày bắt đầu/kết thúc; đổi ca có lựa chọn ca mong muốn. Kiểm tra lý do và thứ tự ngày/giờ ở cả Controller/Form và Repository.

Đăng ký ca dùng `RequestDraft.shiftDays`, mỗi phần tử có ngày và ca tương ứng. Có thể đăng ký một hoặc nhiều ngày, gồm các ngày không liên tiếp, và chọn ca khác nhau cho từng ngày. Người dùng được thêm, sửa ngày, chọn ca và xóa dòng; form mặc định có một dòng ngày hiện tại chưa chọn ca. Repository yêu cầu ít nhất một ngày, ca hợp lệ cho mọi ngày, không trùng ngày theo lịch dù giờ trong DateTime khác nhau. Dữ liệu được chụp thành danh sách bất biến và sắp xếp ngày tăng dần trước khi ghi, tránh thay đổi draft trong lúc gửi. Không diễn giải hai ngày thành một khoảng ngày liên tục. Chi tiết duyệt hiển thị mọi ngày/ca; trạng thái duyệt áp dụng cho cả đơn.

Mọi đơn mới bắt đầu ở trạng thái **Chờ duyệt**. Một Giám đốc hoặc Quản lý hợp lệ có thể duyệt hoặc từ chối; không cần hai cấp cùng duyệt. Từ chối phải có lý do. Khi xử lý, lưu người duyệt, thời điểm và ghi chú. Đơn đã xử lý không được xử lý lần thứ hai. Danh sách có bộ lọc trạng thái.

Chuyển tài khoản giữ lại các đơn trong `DemoStore`; chấm công được lưu riêng theo từng tài khoản. Mỗi thao tác bất đồng bộ gắn với phiên hiện tại: đổi tài khoản trong lúc tải/ghi sẽ bỏ kết quả cũ và không ghi dưới danh tính tài khoản mới.

## Dữ liệu và giới hạn demo

- Ba tài khoản đăng nhập: An / Nhân viên Miền Nam, Bình / Quản lý Miền Nam, Minh / Giám đốc. Có đơn mẫu của Chi / Nhân viên Miền Bắc để kiểm tra phạm vi. DEMO không còn đổi role trực tiếp; cần đăng xuất và đăng nhập tài khoản khác.
- Giờ làm mẫu được cấu hình ở `DemoAccounts` / `WorkSchedule`; lịch cố định Giám đốc 09:00–18:00, Quản lý 08:00–17:00, Thứ 2–Thứ 6. Đây là số liệu mẫu, có thể đổi trong cấu hình, chưa có engine tính đi muộn/về sớm hoặc lịch ngày lễ.
- Các màn khu vực, điểm bán, nhân viên, phân ca, lương, báo cáo hiển thị danh sách minh họa đã lọc phạm vi; chưa có CRUD quản trị hoặc bộ máy phân ca. Bảng công có trang tổng hợp tháng tính từ bản ghi chấm công. Nút chốt lương chỉ đổi trạng thái kỳ lương giả lập, có bước xác nhận.
- Lịch tháng cá nhân đọc từng ngày/ca từ đơn đăng ký của chính tài khoản: đã duyệt là ca chính thức, chờ duyệt là dự kiến, từ chối bị loại khỏi lịch. Chấm công ở trang chủ ghi vào kho dùng chung để tính Bảng công. Đơn check in/out đã duyệt được áp dụng trong báo cáo mà không ghi đè bản gốc; chưa có engine nghỉ phép/đổi ca hoặc tính lương.

Bảng công theo [quy tắc công tháng](TIMESHEETS.md): nhân viên chỉ xem cá nhân; quản lý xem và lọc nhân viên trong khu vực; giám đốc xem toàn hệ thống. Tổng ngày làm việc khi chọn tất cả nhân viên là tổng ngày-người, không phải số ngày lịch khác nhau. Chọn nhân viên ngoài phạm vi bị từ chối ở Repository.

`ScheduleRepository.fetchMonth` không nhận employeeId từ giao diện; luôn lấy tài khoản từ session và kiểm tra quyền `viewSchedule`. Giám đốc/Quản lý xem lịch cố định cá nhân trên trang này; phạm vi toàn hệ thống/khu vực vẫn nằm ở Bảng công/Báo cáo. Controller bỏ dữ liệu cũ khi đổi tháng, đăng xuất hoặc đổi tài khoản, và tải lại khi trạng thái đơn thay đổi. Lịch cố định sinh theo `WorkSchedule.weekdays`, không suy diễn lịch nhân viên từ chuỗi mô tả ca trên trang chủ.
- Đăng nhập hiện dùng Mock Auth Repository, chưa có backend/token, GPS/Wi-Fi hay lưu trữ lâu dài. Khi tích hợp backend, API phải tự xác thực session, kiểm tra permission/scope và xử lý thay đổi trạng thái trong transaction; quyền trên Flutter không thay thế kiểm tra tại API.

## Thử luồng đầy đủ

1. Đăng nhập `nhanvien`, vào Đơn từ → Đơn xin nghỉ, nhập lý do và gửi.
2. Xem Đơn của tôi: đơn mới ở trạng thái Chờ duyệt, không có nút duyệt.
3. Đăng xuất, đăng nhập `quanly`, mở Duyệt đơn ở menu. Chỉ thấy đơn Miền Nam; mở đơn nhân viên vừa gửi và duyệt/từ chối.
4. Đăng xuất, đăng nhập lại `nhanvien`, mở Đơn của tôi để xem trạng thái và người xử lý.
5. Đăng nhập `giamdoc`, mở Duyệt đơn để thấy cả đơn Miền Bắc. Kiểm tra Bảng công/Báo cáo theo phạm vi tương ứng của từng role.

Các ca kiểm thử nằm trong `test/auth_test.dart`, `test/access_and_requests_test.dart` và `test/role_workflow_test.dart`, gồm đăng nhập đúng/sai, gửi trùng, đăng xuất và truy cập trực tiếp route, ID ngoài khu vực, gửi đơn bằng loại không được cấp quyền, gửi/duyệt trùng, đổi phiên giữa thao tác và biểu mẫu trên màn hình nhỏ với chữ lớn.
