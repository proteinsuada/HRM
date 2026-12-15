import '../models/home_data.dart';
import 'home_repository.dart';
import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../requests/repositories/request_catalog.dart';
import '../../requests/models/employee_request.dart';
import '../../../core/demo/demo_store.dart';
import '../../timesheets/models/attendance_record.dart';
import '../../timesheets/models/month_timesheet.dart';

/// Fictional records; changes live only for this app session.
class MockHomeRepository implements HomeRepository {
  MockHomeRepository({
    this.delay = const Duration(milliseconds: 650),
    DateTime Function()? clock,
    SessionService? session,
    DemoStore? store,
  }) : _clock = clock ?? DateTime.now,
       session = session ?? SessionService(),
       store = store ?? DemoStore(clock: clock);
  final Duration delay;
  final DateTime Function() _clock;
  final SessionService session;
  final DemoStore store;
  late final access = AccessService(session);
  final Map<String, HomeData> _data = {};

  @override
  Future<HomeData?> fetchHome({
    DemoScenario scenario = DemoScenario.populated,
  }) async {
    access.require(AppPermission.viewProfile);
    final revision = session.revision;
    await Future<void>.delayed(delay);
    access.requireSameSession(revision);
    if (scenario == DemoScenario.error) {
      throw StateError('Simulated repository failure');
    }
    if (scenario == DemoScenario.empty) return null;
    return _attendanceData(session.current.value!.userId, _clock());
  }

  @override
  Future<HomeData> recordAttendance() async {
    final revision = session.revision;
    access.require(AppPermission.recordAttendance);
    await Future<void>.delayed(delay);
    access.requireSameSession(revision);
    final userId = session.current.value!.userId;
    final now = _clock();
    final key = attendanceKey(userId, now);
    final existing = store.attendanceRecords[key];
    if (existing?.checkOut != null) return _attendanceData(userId, now);
    if (existing?.checkIn != null && now.isBefore(existing!.checkIn!)) {
      throw const FormatException('Giờ ra phải sau giờ vào.');
    }
    final record = existing == null
        ? AttendanceRecord(
            employeeId: userId,
            date: requestDay(now),
            checkIn: now,
          )
        : existing.withTimes(checkOut: now);
    store.recordAttendance(record);
    return _attendanceData(userId, now);
  }

  HomeData _attendanceData(String userId, DateTime now) {
    final key = attendanceKey(userId, now);
    var data = _data.putIfAbsent(key, _createData);
    final record = store.attendanceRecords[key];
    if (record?.checkIn != null) {
      data = data.withAttendance(
        AttendanceStatus.checkedIn,
        attendanceTime(record!.checkIn),
      );
    }
    if (record?.checkOut != null) {
      data = data.withAttendance(
        AttendanceStatus.checkedOut,
        attendanceTime(record!.checkOut),
      );
    }
    return data;
  }

  HomeData _createData() {
    final user = session.current.value!;
    final now = _clock();
    final day = now.weekday == 7 ? 'Chủ nhật' : 'Thứ ${now.weekday + 1}';
    return HomeData(
      employeeName: user.name,
      initials: user.initials,
      role: user.role.label,
      store: user.location,
      dateLabel:
          '$day, ${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}',
      shift: user.schedule.hours,
      shiftLabel: user.schedule.label,
      sales: '68.500.000',
      target: '100.000.000 đ',
      kpiProgress: .685,
      kpiHint: 'Bạn đã hoàn thành 68,5% mục tiêu. Tiếp tục nhé!',
      features:
          [
                FeatureItem(
                  HomeFeature.attendance,
                  'Chấm công',
                  'Theo dõi ca làm hôm nay.',
                ),
                FeatureItem(
                  HomeFeature.schedule,
                  'Lịch làm việc',
                  'Xem lịch làm việc và ca đăng ký theo tháng.',
                  permission: AppPermission.viewSchedule,
                ),
                FeatureItem(
                  HomeFeature.requests,
                  'Đơn từ',
                  'Chọn loại đơn bạn cần tạo.',
                ),
                FeatureItem(
                  HomeFeature.payroll,
                  'Bảng lương',
                  'Thông tin thu nhập minh họa.',
                  details: [
                    'Kỳ lương: tháng hiện tại',
                    'Lương cơ bản: 8.000.000 đ',
                    'Phụ cấp: 1.000.000 đ',
                    'Trạng thái: Chưa chốt kỳ lương',
                  ],
                ),
                FeatureItem(
                  HomeFeature.kpi,
                  'KPI bán hàng',
                  'Cùng tiến gần hơn đến mục tiêu.',
                  details: [
                    'Doanh số: 68.500.000 đ',
                    'Mục tiêu: 100.000.000 đ',
                    'Hoàn thành: 68,5%',
                  ],
                ),
                FeatureItem(
                  HomeFeature.training,
                  'Đào tạo',
                  'Nâng cao kỹ năng mỗi ngày.',
                  details: [
                    'Kiến thức sản phẩm điện lạnh • 20 phút',
                    'Kỹ năng tư vấn tại quầy • 15 phút',
                    'Các khóa học chỉ là nội dung minh họa.',
                  ],
                ),
                const FeatureItem(
                  HomeFeature.regions,
                  'Khu vực',
                  'Quản lý khu vực demo.',
                  permission: AppPermission.manageRegions,
                ),
                const FeatureItem(
                  HomeFeature.stores,
                  'Điểm bán',
                  'Điểm bán trong phạm vi phụ trách.',
                  permission: AppPermission.manageStores,
                ),
                const FeatureItem(
                  HomeFeature.employees,
                  'Nhân viên',
                  'Nhân viên trong phạm vi phụ trách.',
                  permission: AppPermission.manageEmployees,
                ),
                const FeatureItem(
                  HomeFeature.assignShifts,
                  'Phân ca',
                  'Lịch làm việc trong phạm vi phụ trách.',
                  permission: AppPermission.assignShifts,
                ),
                const FeatureItem(
                  HomeFeature.approvals,
                  'Duyệt đơn',
                  'Duyệt hoặc từ chối đơn trong phạm vi quyền.',
                  permission: AppPermission.approveRequests,
                ),
                const FeatureItem(
                  HomeFeature.timesheets,
                  'Bảng công',
                  'Xem công theo phạm vi được cấp.',
                  permission: AppPermission.viewTimesheets,
                ),
                const FeatureItem(
                  HomeFeature.reports,
                  'Báo cáo',
                  'Xem báo cáo theo phạm vi được cấp.',
                  permission: AppPermission.viewReports,
                ),
                const FeatureItem(
                  HomeFeature.closePayroll,
                  'Chốt lương',
                  'Chốt kỳ lương demo.',
                  permission: AppPermission.closePayroll,
                ),
              ]
              .where(
                (item) =>
                    item.permission == null || access.can(item.permission!),
              )
              .toList(growable: false),
      tasks: user.role != UserRole.employee
          ? [
              WorkItem(
                title: user.role == UserRole.director
                    ? 'Xem báo cáo toàn hệ thống'
                    : 'Kiểm tra lịch làm trong khu vực',
                subtitle: user.role == UserRole.director
                    ? 'Theo dõi hoạt động các khu vực'
                    : user.regionName,
                tag: 'Quản lý',
                done: false,
              ),
              const WorkItem(
                title: 'Xử lý các đơn đang chờ duyệt',
                subtitle: 'Kiểm tra thông tin trước khi phê duyệt',
                tag: 'Đơn từ',
                done: false,
              ),
            ]
          : const [
              WorkItem(
                title: 'Kiểm tra quầy trưng bày',
                subtitle: 'Hoàn thành trước 09:00',
                tag: 'Đầu ca',
                done: false,
              ),
              WorkItem(
                title: 'Cập nhật kiến thức sản phẩm',
                subtitle: 'Dòng sản phẩm điện lạnh mới',
                tag: 'Đào tạo',
                done: false,
              ),
              WorkItem(
                title: 'Đọc hướng dẫn bán hàng',
                subtitle: 'Đã hoàn thành',
                tag: 'Hoàn tất',
                done: true,
              ),
            ],
      notices: const [
        FeatureItem(
          HomeFeature.notifications,
          'Sẵn sàng cho tuần bán hàng mới',
          'Cập nhật trưng bày và kiểm tra nhãn giá trước khi đón khách.',
          details: [
            'Thông báo nội bộ • Dữ liệu minh họa',
            'Kiểm tra khu vực được phân công, vệ sinh quầy và đối chiếu nhãn giá trước ca làm.',
          ],
        ),
        FeatureItem(
          HomeFeature.notifications,
          'Lịch đào tạo sản phẩm mới',
          'Tài liệu học đã sẵn sàng trong mục Đào tạo.',
          details: [
            'Đào tạo nội bộ • Dữ liệu minh họa',
            'Chủ động xem tài liệu kiến thức sản phẩm trong tuần này.',
          ],
        ),
      ],
      requestTypes: RequestCatalog.types
          .where(
            (type) =>
                type.kind != RequestKind.shiftRegistration ||
                access.can(AppPermission.registerShifts),
          )
          .map(
            (type) => FeatureItem(
              HomeFeature.requests,
              type.title,
              type.description,
              details: type.details,
              requestKind: type.kind,
            ),
          )
          .toList(growable: false),
    );
  }
}
