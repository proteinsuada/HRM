import '../models/home_data.dart';
import 'home_repository.dart';
import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../requests/repositories/request_catalog.dart';
import '../../requests/models/employee_request.dart';

/// Fictional records; changes live only for this app session.
class MockHomeRepository implements HomeRepository {
  MockHomeRepository({
    this.delay = const Duration(milliseconds: 650),
    DateTime Function()? clock,
    SessionService? session,
  }) : _clock = clock ?? DateTime.now,
       session = session ?? SessionService();
  final Duration delay;
  final DateTime Function() _clock;
  final SessionService session;
  late final access = AccessService(session);
  final Map<String, HomeData> _data = {};

  @override
  Future<HomeData?> fetchHome({
    DemoScenario scenario = DemoScenario.populated,
  }) async {
    final revision = session.revision;
    await Future<void>.delayed(delay);
    access.requireSameSession(revision);
    if (scenario == DemoScenario.error) {
      throw StateError('Simulated repository failure');
    }
    if (scenario == DemoScenario.empty) return null;
    return _data.putIfAbsent(session.current.value.userId, _createData);
  }

  @override
  Future<HomeData> recordAttendance() async {
    final revision = session.revision;
    access.require(AppPermission.recordAttendance);
    await Future<void>.delayed(delay);
    access.requireSameSession(revision);
    final userId = session.current.value.userId;
    final data = _data.putIfAbsent(userId, _createData);
    if (data.attendance == AttendanceStatus.checkedOut) return data;
    final now = _clock();
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    return _data[userId] = data.withAttendance(
      data.attendance == AttendanceStatus.notStarted
          ? AttendanceStatus.checkedIn
          : AttendanceStatus.checkedOut,
      time,
    );
  }

  HomeData _createData() {
    final user = session.current.value;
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
                  'Lịch được phân công trong tuần.',
                  details: [
                    user.schedule.label,
                    user.schedule.days,
                    user.schedule.hours,
                    user.location,
                  ],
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
      tasks: const [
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
