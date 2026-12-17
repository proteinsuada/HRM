import '../../../core/access/user_session.dart';
import '../../../core/demo/demo_store.dart';
import '../../../core/network/hrm_api_client.dart';
import '../models/home_data.dart';
import 'home_repository.dart';
import 'mock_home_repository.dart';

class ApiHomeRepository implements HomeRepository {
  ApiHomeRepository(this.session, {HrmApiClient? api})
    : _api = api ?? HrmApiClient();
  final SessionService session;
  final HrmApiClient _api;
  @override
  Future<HomeData?> fetchHome({
    DemoScenario scenario = DemoScenario.populated,
  }) async {
    final user = session.current.value!;
    // Reuse the feature catalog only; attendance and times always come from API.
    final catalog = (await MockHomeRepository(
      session: session,
      store: DemoStore(),
      delay: Duration.zero,
    ).fetchHome())!;
    final data = user.role != UserRole.director
        ? await _api.request('GET', '/api/attendance')
        : null;
    final record = data?['record'] as Map<String, dynamic>?,
        plan = data?['plan'] as Map<String, dynamic>?;
    String stamp(dynamic value) {
      final time = DateTime.parse(value as String).toLocal();
      return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    }

    final serverNow = data == null
        ? DateTime.now()
        : DateTime.parse(data['server_time'] as String).toLocal();
    return HomeData(
      employeeName: user.name,
      initials: user.initials,
      role: user.role.label,
      store: user.storeName.isNotEmpty ? user.storeName : user.location,
      dateLabel: '${serverNow.day}/${serverNow.month}/${serverNow.year}',
      shift: plan == null
          ? 'Chưa có ca được duyệt'
          : '${stamp(plan['starts_at'])} – ${stamp(plan['ends_at'])}',
      shiftLabel:
          plan?['shift_label'] as String? ?? 'Đăng ký ca và chờ quản lý duyệt',
      sales: '0',
      target: '0 đ',
      kpiProgress: 0,
      kpiHint: '',
      attendance: record?['check_out'] != null
          ? AttendanceStatus.checkedOut
          : record?['check_in'] != null
          ? AttendanceStatus.checkedIn
          : AttendanceStatus.notStarted,
      checkInTime: record?['check_in'] == null
          ? null
          : stamp(record!['check_in']),
      checkOutTime: record?['check_out'] == null
          ? null
          : stamp(record!['check_out']),
      features: catalog.features
          .map(
            (f) =>
                f.feature == HomeFeature.attendance &&
                    user.role == UserRole.director
                ? FeatureItem(
                    HomeFeature.attendance,
                    'Duyệt khuôn mặt',
                    'Xác minh danh tính nhân viên trước khi chấm công.',
                  )
                : f.feature == HomeFeature.attendance &&
                      user.role == UserRole.regionalManager
                ? FeatureItem(
                    HomeFeature.attendance,
                    'Chấm công của tôi',
                    'Chấm công tại văn phòng hoặc điểm bán trong phạm vi phụ trách.',
                  )
                : f,
          )
          .toList(),
      tasks: const [],
      notices: const [],
      requestTypes: catalog.requestTypes,
    );
  }

  @override
  Future<HomeData> recordAttendance() =>
      throw StateError('Cần GPS và camera trực tiếp tại màn hình chấm công.');
}
