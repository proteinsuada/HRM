# Báo cáo hình ảnh

Đăng nhập bằng tài khoản thật, chọn **Báo cáo** trên trang chủ.

- **Giám đốc:** chọn **Tạo yêu cầu báo cáo**, nhập tên, hướng dẫn, hạn nộp (giờ Việt Nam), số ảnh tối thiểu/tối đa và phạm vi toàn công ty, khu vực hoặc điểm bán. Hệ thống giao cho nhân viên đang hoạt động tại thời điểm phát hành. Nội dung và danh sách được giao được giữ nguyên để đối chiếu.
- **Nhân viên:** mở yêu cầu → **Gửi báo cáo** → **Soạn báo cáo**, nhập ghi chú, chụp ảnh hoặc chọn từ thư viện. Có thể lưu bản nháp trên máy chủ. Mỗi báo cáo cần 1–5 ảnh theo cấu hình, tối đa 5 MB/ảnh. Gửi trễ vẫn được ghi nhận, có nhãn trễ hạn.
- **Quản lý:** xem nhân viên hiện đang thuộc các điểm bán trong khu vực của mình, lọc theo nhân viên/điểm bán/trạng thái, xem ảnh phóng to, nhận xét, xác nhận hoặc yêu cầu bổ sung kèm lý do.
- **Giám đốc:** xem toàn bộ tiến độ và lịch sử, kể cả nhân viên đã rời doanh nghiệp. Quản lý cũ mất quyền xem khi nhân viên chuyển khỏi phạm vi phụ trách. Điểm bán lúc được giao và lúc gửi được lưu để tra cứu.

Sau khi gửi, nhân viên có nút **Sửa báo cáo** để sửa nội dung, giữ/bỏ ảnh cũ hoặc thêm ảnh mới. Bản nháp sửa được lưu để tiếp tục trên thiết bị khác. Mỗi lần gửi lại tạo một phiên bản mới ở trạng thái **Đã gửi**, kể cả khi bản trước đã được xác nhận, để quản lý xem lại. Nội dung, ảnh và phản hồi của các lần gửi trước vẫn được giữ. Việc bỏ ảnh khỏi bản sửa không xóa ảnh trong lịch sử. Sửa sau hạn nộp vẫn được ghi nhận là gửi trễ. Xác nhận báo cáo không thay đổi lương hoặc tiền phạt.

Yêu cầu mới, báo cáo mới và phản hồi đều thông báo **trong ứng dụng** qua biểu tượng chuông, có liên kết tới đúng báo cáo. Tính năng này không gửi thông báo đẩy.

Ảnh được tải tuần tự, có nút thử lại nếu mất mạng. Mã tải ảnh và mã lần gửi giúp tránh trùng dữ liệu khi máy chủ đã lưu nhưng phản hồi bị mất. Ảnh đã tải và bản nháp đã lưu dùng lại được trên thiết bị khác. Ảnh đang chờ tải và nội dung chưa lưu chưa đồng bộ; ứng dụng nhắc trước khi thoát màn hình. Tính năng cần có kết nối backend để tải/lưu/gửi.

Ảnh JPG, PNG, WebP được backend kiểm tra, thu nhỏ cạnh dài tối đa 1920 px, chuyển JPEG và bỏ EXIF. Ảnh được tải qua API kiểm tra Firebase ID token và phạm vi xem cho từng lần tải.

## Lưu trữ và sao lưu

Metadata, bản nháp, lịch sử, danh sách giao và thông báo lưu trong PostgreSQL (migration `0010_photo_reports`, `0011_report_editing`). Các phiên bản có thể dùng chung ảnh đã lưu; ảnh cũ được giữ để xem lại lịch sử. File ảnh lưu tại `backend/.runtime/report-images`, hoặc đường dẫn `HRM_REPORTS_DIR` trong `backend/.env`.

Máy chủ triển khai cần ổ đĩa bền vững tại thư mục ảnh. PostgreSQL không chứa nội dung file ảnh; phải sao lưu cả hai:

```powershell
cd D:\HRM-DATN\HRM\backend
.\.venv\Scripts\python.exe tools\backup_reports.py
```

File ZIP nằm trong `backend/.runtime/backups`, gồm `database.dump`, thư mục `report-images/` và `manifest.json`. Công cụ giữ khóa chung với các thao tác lưu/gửi ảnh để bản dump và các file ảnh được tham chiếu khớp nhau. Biến `POSTGRES_BIN` có thể trỏ tới thư mục chứa `pg_dump` nếu PostgreSQL không cài ở đường dẫn mặc định. Lưu bản sao này ở nơi riêng có kiểm soát quyền truy cập.

Để phục hồi trên môi trường mới: dừng backend, phục hồi `database.dump` vào một database trống bằng `pg_restore --no-owner --no-acl`, chép **nội dung** `report-images/` vào `HRM_REPORTS_DIR`, cấu hình backend dùng database và thư mục đó rồi khởi động lại. Giữ nguyên UID tài khoản Firebase gắn với dữ liệu. Không phục hồi chồng lên database đang được sử dụng.

APK và web dùng cùng dữ liệu khi cùng trỏ tới backend và Firebase project. Điện thoại thật cần `HRM_API_BASE_URL` trỏ tới địa chỉ backend mà điện thoại truy cập được; localhost của máy tính không phải địa chỉ của điện thoại. Không cần bật Firebase Storage cho cách lưu ảnh hiện tại.

## Cập nhật bản phát triển

Sau khi thêm plugin chọn ảnh, dừng phiên `flutter run`, chạy `flutter pub get` rồi chạy lại `flutter run -d chrome` (hoặc thiết bị đang dùng). Phiên đang mở từ trước có thể chưa đăng ký plugin dù đã hot reload. Lưu bản nháp trước khi khởi chạy lại. Xem [hướng dẫn Flutter về khởi chạy lại sau khi thêm plugin](https://docs.flutter.dev/packages-and-plugins/using-packages#adding-a-package-dependency-to-an-app-using-flutter-pub-add).
