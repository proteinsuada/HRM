import '../../../core/access/access_service.dart';

enum WorkspaceModule {
  regions,
  stores,
  employees,
  shifts,
  timesheets,
  payroll,
  reports,
  closePayroll,
}

extension WorkspaceModuleInfo on WorkspaceModule {
  AppPermission get permission => switch (this) {
    WorkspaceModule.regions => AppPermission.manageRegions,
    WorkspaceModule.stores => AppPermission.manageStores,
    WorkspaceModule.employees => AppPermission.manageEmployees,
    WorkspaceModule.shifts => AppPermission.assignShifts,
    WorkspaceModule.timesheets => AppPermission.viewTimesheets,
    WorkspaceModule.payroll => AppPermission.viewPayroll,
    WorkspaceModule.reports => AppPermission.viewReports,
    WorkspaceModule.closePayroll => AppPermission.closePayroll,
  };
  String get title => switch (this) {
    WorkspaceModule.regions => 'Quản lý khu vực',
    WorkspaceModule.stores => 'Quản lý điểm bán',
    WorkspaceModule.employees => 'Quản lý nhân viên',
    WorkspaceModule.shifts => 'Phân ca',
    WorkspaceModule.timesheets => 'Bảng công',
    WorkspaceModule.payroll => 'Bảng lương',
    WorkspaceModule.reports => 'Báo cáo',
    WorkspaceModule.closePayroll => 'Chốt bảng lương',
  };
  String get route => '/workspace/$name';
}

class WorkspaceRecord {
  const WorkspaceRecord({
    required this.id,
    required this.ownerId,
    required this.regionId,
    required this.title,
    required this.subtitle,
    required this.details,
  });
  final String id;
  final String ownerId;
  final String regionId;
  final String title;
  final String subtitle;
  final List<String> details;
}
