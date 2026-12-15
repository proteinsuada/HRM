import '../models/employee_request.dart';

abstract final class RequestCatalog {
  static const shifts = [
    ShiftOption('morning', 'Ca sáng • 08:00 – 17:00'),
    ShiftOption('afternoon', 'Ca chiều • 13:00 – 21:00'),
  ];
  static const types = [
    RequestType(
      RequestKind.shiftRegistration,
      'Đơn đăng ký ca làm việc',
      'Đăng ký ca làm việc mong muốn theo ngày hoặc khoảng thời gian.',
      [
        'Thông tin cần có: ngày hoặc khoảng thời gian đăng ký, ca làm việc mong muốn, địa điểm làm việc và người duyệt.',
        'Ghi chú thêm nhu cầu hoặc lý do đăng ký ca để quản lý xem xét.',
      ],
    ),
    RequestType(
      RequestKind.leave,
      'Đơn xin nghỉ',
      'Xin nghỉ một hoặc nhiều ngày làm việc.',
      ['Thông tin cần có: ngày bắt đầu, ngày kết thúc, lý do và người duyệt.'],
    ),
    RequestType(
      RequestKind.shiftChange,
      'Đơn đổi ca',
      'Đề xuất thay đổi ca được phân công.',
      ['Thông tin cần có: ca hiện tại, ca mong muốn và lý do đổi ca.'],
    ),
    RequestType(
      RequestKind.attendanceCorrection,
      'Đơn check in/out',
      'Đề nghị bổ sung chấm công khi quên check in vào ca hoặc check out ra ca.',
      [
        'Dùng khi bạn quên check in, quên check out hoặc quên cả hai trong ca làm việc.',
        'Thông tin cần có: ngày làm việc, ca làm việc, loại bổ sung (check in, check out hoặc cả hai), giờ thực tế cần bổ sung, lý do và người duyệt.',
      ],
    ),
    RequestType(
      RequestKind.overtime,
      'Đơn làm thêm',
      'Đề xuất thời gian làm ngoài ca.',
      ['Thông tin cần có: ngày, thời gian làm thêm và nội dung công việc.'],
    ),
  ];

  static RequestType type(RequestKind kind) =>
      types.firstWhere((type) => type.kind == kind);
}
