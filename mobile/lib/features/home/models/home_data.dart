import '../../../core/access/access_service.dart';
import '../../requests/models/employee_request.dart';

enum DemoScenario { populated, empty, error }

enum AttendanceStatus { notStarted, checkedIn, checkedOut }

enum HomeFeature {
  attendance,
  schedule,
  requests,
  payroll,
  kpi,
  training,
  profile,
  notifications,
  tasks,
  regions,
  stores,
  employees,
  assignShifts,
  approvals,
  timesheets,
  reports,
  closePayroll,
}

class FeatureItem {
  const FeatureItem(
    this.feature,
    this.title,
    this.description, {
    this.details = const [],
    this.requestKind,
    this.permission,
  });
  final HomeFeature feature;
  final String title;
  final String description;
  final List<String> details;
  final RequestKind? requestKind;
  final AppPermission? permission;
}

class WorkItem {
  const WorkItem({
    required this.title,
    required this.subtitle,
    required this.tag,
    required this.done,
  });
  final String title;
  final String subtitle;
  final String tag;
  final bool done;
}

class HomeData {
  const HomeData({
    required this.employeeName,
    required this.initials,
    required this.role,
    required this.store,
    required this.dateLabel,
    required this.shift,
    required this.shiftLabel,
    required this.sales,
    required this.target,
    required this.kpiProgress,
    required this.kpiHint,
    required this.features,
    required this.tasks,
    required this.notices,
    required this.requestTypes,
    this.attendance = AttendanceStatus.notStarted,
    this.checkInTime,
    this.checkOutTime,
  });
  final String employeeName;
  final String initials;
  final String role;
  final String store;
  final String dateLabel;
  final String shift;
  final String shiftLabel;
  final String sales;
  final String target;
  final double kpiProgress;
  final String kpiHint;
  final List<FeatureItem> features;
  final List<WorkItem> tasks;
  final List<FeatureItem> notices;
  final List<FeatureItem> requestTypes;
  final AttendanceStatus attendance;
  final String? checkInTime;
  final String? checkOutTime;

  HomeData withAttendance(AttendanceStatus status, String time) => HomeData(
    employeeName: employeeName,
    initials: initials,
    role: role,
    store: store,
    dateLabel: dateLabel,
    shift: shift,
    shiftLabel: shiftLabel,
    sales: sales,
    target: target,
    kpiProgress: kpiProgress,
    kpiHint: kpiHint,
    features: features,
    tasks: tasks,
    notices: notices,
    requestTypes: requestTypes,
    attendance: status,
    checkInTime: status == AttendanceStatus.checkedIn ? time : checkInTime,
    checkOutTime: status == AttendanceStatus.checkedOut ? time : checkOutTime,
  );
}
