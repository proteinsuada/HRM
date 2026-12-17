# Chấm công GPS và xác thực khuôn mặt

Áp dụng cho tài khoản nhân viên và quản lý thật trên APK Android. Web dùng để quản lý,
xác minh hồ sơ và xem bảng công. Tài khoản demo vẫn tách riêng dữ liệu mô phỏng.

## Bắt đầu

1. Giám đốc/admin cấu hình tọa độ và bán kính tại **Điểm bán → Sửa**.
2. Nhân viên đăng nhập APK, mở **Chấm công → Đăng ký khuôn mặt**, đọc và đồng ý
   mục đích sử dụng. Chụp ba ảnh trực tiếp theo hướng dẫn camera trước.
3. Quản lý khu vực hoặc giám đốc mở **Xác minh khuôn mặt nhân viên** trên trang
   chủ, xem ảnh và đối chiếu trực tiếp đúng người trước khi đánh dấu xác nhận,
   bấm duyệt. Không duyệt chỉ dựa vào tên hoặc ảnh mà không kiểm tra danh tính.
4. Nhân viên đăng ký ca trong **Đơn từ** và chờ quản lý duyệt. Lịch ca lấy từ
   PostgreSQL. Không tự gán ca cố định cho tài khoản chưa được duyệt ca.
5. Đến điểm bán, mở **Chấm công → Xác thực vào ca**. Chụp camera theo hướng dẫn,
   cấp quyền vị trí chính xác. Ra ca thực hiện lại để xác thực và ghi giờ ra.
6. Xem dữ liệu thật tại **Bảng công**. Nhân viên xem của mình; quản lý xem của
   mình và nhân viên hiện thuộc khu vực; giám đốc xem toàn bộ, gồm lịch sử
   nhân viên đã xóa. Không cấp quyền xem bảng công của quản lý khác.

## Chấm công của quản lý

1. Giám đốc mở **Văn phòng & lịch quản lý** trên trang chủ. Tại tab **Văn phòng**,
   tạo văn phòng, chọn tọa độ trực tiếp trên bản đồ (hoặc nhập tọa độ), bán kính
   và danh sách quản lý được chấm công. Văn phòng tách riêng với điểm bán,
   không tham gia tính doanh số hoặc KPI. Có thể sửa, tắt hoặc xóa văn phòng.
2. Trong tab **Lịch quản lý**, đặt lịch tuần, ngày bắt đầu áp dụng và giờ vào/ra
   cho từng quản lý. Lịch riêng theo ngày cho phép đổi giờ hoặc đặt ngày nghỉ.
   Chưa lưu lịch thì quản lý chưa được vào ca; hệ thống không tự cấp lịch.
   Lịch mới giữ phiên bản cũ, không thay đổi giờ dự kiến của ca đã vào.
   Lịch riêng theo ngày đã có lượt chấm công không được sửa.
3. Quản lý mở **Chấm công của tôi**, tự đăng ký khuôn mặt bằng camera trực tiếp.
   Giám đốc kiểm tra danh tính và duyệt hồ sơ. Quản lý chỉ duyệt khuôn mặt của
   nhân viên mình quản lý, không tự duyệt hoặc duyệt quản lý khác.
4. Quản lý được chấm công tại mọi điểm bán hiện thuộc khu vực mình phụ trách,
   hoặc văn phòng đang bật và đã được cấp quyền. Không cần giám đốc cấp riêng
   từng điểm bán; điểm bán mới trong khu vực tự được áp dụng. Điểm bán phải có GPS.
   Máy chủ kiểm tra lại quyền và tọa độ khi ghi nhận, kể cả khi quyền vừa đổi.
5. Có thể vào ca ở văn phòng và ra ca ở điểm bán khác được phép, vẫn chỉ có một
   bản ghi ca/ngày. Vị trí vào và ra lưu riêng cùng tên, tọa độ tại thời điểm
   ghi nhận; sửa/xóa văn phòng hoặc điểm bán không đổi bằng chứng cũ.
   Khi các bán kính trùng nhau, ứng dụng cho chọn trong danh sách địa điểm
   được phép và phù hợp GPS, không cho tự chọn điểm ngoài phạm vi.
6. Đơn nghỉ/đổi ca/bổ sung công của quản lý gửi giám đốc duyệt và chỉ thông báo
   trong ứng dụng. Quản lý không tự duyệt hoặc duyệt đơn của quản lý khác.
   Đơn nghỉ đã duyệt chặn vào ca, lịch riêng theo ngày ưu tiên hơn lịch tuần;
   đơn đổi ca đã duyệt áp dụng cho lịch tuần khi không có lịch riêng.

Lịch sử bảng công không tự sửa công thức tính lương đang có.

## Quy tắc hiện tại

- Với nhân viên: ca sáng 08:00–17:00, ca chiều 13:00–21:00, theo danh mục ca đăng ký hiện có.
  Một ca mỗi ngày, đúng quy tắc biểu mẫu đăng ký hiện tại. Ca đổi đã duyệt được
  áp dụng; đơn nghỉ được duyệt chặn vào ca; hai ca duyệt mâu thuẫn cần đối soát.
- Cho vào ca từ hai giờ trước giờ bắt đầu đến cuối ca. Cho ra ca tối đa sáu giờ
  sau giờ kết thúc. Ca còn mở phải được ra ca hoặc bổ sung công trước ca mới.
- Máy chủ lấy giờ ghi nhận; không nhận giờ chấm công từ thiết bị. Dữ liệu được
  lưu PostgreSQL và đồng bộ qua cùng backend giữa APK và Web.
- GPS phải nằm trong bán kính, độ chính xác không quá 50 m hoặc nửa bán kính
  (lấy mức nhỏ hơn, tối thiểu 5 m). Mẫu phải mới trong 30 giây, lấy sau khi
  tạo phiên xác thực. GPS bị đánh dấu giả lập bị từ chối.
- Mỗi lần xác thực có phiên dùng một lần, hết hạn sau ba phút, tối đa ba lần
  thử; ảnh đã sử dụng không được nộp lại nguyên bản. Gửi lại cùng kết quả sau
  khi mất mạng trả cùng bản ghi, không tạo lượt chấm công trùng.
- Camera phải có đúng một khuôn mặt, đủ gần và rõ. Máy chủ dùng YuNet để tìm
  khuôn mặt và SFace để đối chiếu 1:1 với hồ sơ đã được quản lý duyệt. Không dùng
  khóa vân tay/khuôn mặt của chính điện thoại để thay thế hồ sơ nhân viên.
- Khi cần đổi khuôn mặt, nhân viên đăng ký lại và quản lý duyệt lại. Quản lý
  có thể thu hồi hồ sơ; các phiên chấm công dùng hồ sơ cũ sẽ không còn hợp lệ.
- GPS chỉ lấy khi chấm công, không theo dõi vị trí liên tục. Nếu không đủ
  điều kiện hoặc thiết bị lỗi, dùng **Đơn từ → Đơn check in/out**, chờ quản lý
  duyệt. Giờ gốc và bằng chứng không bị ghi đè; bảng công thể hiện phần bổ sung.
- Công thức lương hiện có không bị thay đổi để tự động trừ/tính lại theo công.

## Giới hạn chống gian lận

Quay mặt theo chuỗi ngẫu nhiên và kiểm tra ảnh trùng là biện pháp cơ bản, không
phải PAD/liveness được chứng nhận. GPS do thiết bị cung cấp cũng không phải
bằng chứng chống giả mạo tuyệt đối. Máy bị can thiệp hoặc video/ảnh được xử lý
có thể vượt qua các biện pháp này. Trước khi dùng làm căn cứ lương chính thức,
cần thử với người thật, ánh sáng/thiết bị thực tế, điều chỉnh ngưỡng và đánh giá
PAD, chống giả GPS/attestation nếu yêu cầu mức chống gian lận cao hơn. Không
cam kết chống giả mạo 100% hoặc dùng tín hiệu khuôn mặt duy nhất để phạt lương.

## Triển khai backend

```powershell
cd D:\HRM-DATN\HRM\backend
.venv\Scripts\python.exe -m pip install -r requirements.txt
.venv\Scripts\python.exe tools/prepare_face_models.py
.venv\Scripts\python.exe tools/prepare_database.py
```

Mô hình tải về `.runtime/face-models`, kiểm tra SHA256 trước khi dùng. Công cụ
tạo `.runtime/biometric.key` nếu chưa có, không hiển thị giá trị khóa. Các đường
dẫn có thể đổi bằng `HRM_FACE_MODELS_DIR`, `HRM_BIOMETRIC_KEY_FILE` trong `.env`.
Không tạo khóa mới đè khóa đang dùng: dữ liệu đã mã hóa cần đúng khóa cũ.

Ảnh xác minh và vector khuôn mặt mã hóa bằng Fernet trước khi ghi PostgreSQL,
không lưu ảnh khuôn mặt ở thư mục ảnh báo cáo. Chỉ ảnh xác minh được cung cấp
qua endpoint có Bearer token và kiểm tra phạm vi, `Cache-Control: no-store`;
vector không trả về client. Xóa tài khoản sẽ xóa hồ sơ khuôn mặt, giữ lịch sử
chấm công. File ảnh tạm camera Android được xóa sau khi đọc và không đưa vào
thư viện ảnh. Khi vận hành ngoài USB/local phải dùng HTTPS cho API.

`tools/backup_reports.py` sao lưu database, ảnh báo cáo và khóa mã hóa khuôn mặt
vào cùng archive. Archive chứa dữ liệu nhạy cảm và khóa giải mã, cần giữ riêng
cho quản trị, hạn chế quyền truy cập. Khôi phục phải đặt đúng khóa vào đường
dẫn cấu hình trước khi mở lại chức năng. Mô hình có thể tải lại bằng công cụ.

Ngưỡng cosine mặc định `HRM_FACE_MATCH_THRESHOLD=0.45`, cho cấu hình trong khoảng
0.363–1.0. Đây là giá trị khởi đầu cần kiểm thử thực tế, không phải ngưỡng đúng
cho mọi tập nhân viên. Chạy camera Android cần build/cài lại APK sau khi thêm
plugin; hot reload không bổ sung được plugin và quyền native mới.

Nguồn: [OpenCV hướng dẫn YuNet/SFace](https://docs.opencv.org/4.x/d0/dd4/tutorial_dnn_face.html).
Giấy phép mô hình giữ tại `backend/third_party/face_models/`: YuNet MIT, SFace
Apache 2.0, theo bản OpenCV Zoo. Khuôn mặt không được gửi tới dịch vụ nhận diện
đám mây bên ngoài.
