import 'package:get/get.dart';

enum UserRole { director, regionalManager, employee }

extension UserRoleLabel on UserRole {
  String get label => switch (this) {
    UserRole.director => 'Giám đốc',
    UserRole.regionalManager => 'Quản lý khu vực',
    UserRole.employee => 'Nhân viên bán hàng',
  };
}

enum ScheduleType { fixed, assigned }

class WorkSchedule {
  const WorkSchedule({
    required this.type,
    required this.label,
    required this.hours,
    required this.days,
  });
  final ScheduleType type;
  final String label;
  final String hours;
  final String days;
}

class UserSession {
  const UserSession({
    required this.userId,
    required this.name,
    required this.initials,
    required this.role,
    required this.regionId,
    required this.regionName,
    required this.location,
    required this.schedule,
    this.managedRegionIds = const [],
  });
  final String userId;
  final String name;
  final String initials;
  final UserRole role;
  final String regionId;
  final String regionName;
  final String location;
  final WorkSchedule schedule;
  final List<String> managedRegionIds;
}

abstract final class DemoAccounts {
  static const employee = UserSession(
    userId: 'employee-south',
    name: 'An',
    initials: 'AN',
    role: UserRole.employee,
    regionId: 'south',
    regionName: 'Miền Nam',
    location: 'Điện máy Demo • Quận 7',
    schedule: WorkSchedule(
      type: ScheduleType.assigned,
      label: 'Ca được phân • Ca sáng',
      hours: '08:00 – 17:00',
      days: 'Thứ 2 – Thứ 6',
    ),
  );
  static const northernEmployee = UserSession(
    userId: 'employee-north',
    name: 'Chi',
    initials: 'CH',
    role: UserRole.employee,
    regionId: 'north',
    regionName: 'Miền Bắc',
    location: 'Điện máy Demo • Cầu Giấy',
    schedule: WorkSchedule(
      type: ScheduleType.assigned,
      label: 'Ca được phân • Ca chiều',
      hours: '13:00 – 21:00',
      days: 'Thứ 2 – Thứ 6',
    ),
  );
  static const manager = UserSession(
    userId: 'manager-south',
    name: 'Bình',
    initials: 'BI',
    role: UserRole.regionalManager,
    regionId: 'south',
    regionName: 'Miền Nam',
    location: 'Văn phòng Demo • Miền Nam',
    managedRegionIds: ['south'],
    schedule: WorkSchedule(
      type: ScheduleType.fixed,
      label: 'Lịch làm việc cố định',
      hours: '08:00 – 17:00',
      days: 'Thứ 2 – Thứ 6',
    ),
  );
  static const director = UserSession(
    userId: 'director',
    name: 'Minh',
    initials: 'MI',
    role: UserRole.director,
    regionId: 'south',
    regionName: 'Miền Nam',
    location: 'Văn phòng Demo • Trụ sở',
    schedule: WorkSchedule(
      type: ScheduleType.fixed,
      label: 'Lịch làm việc cố định',
      hours: '09:00 – 18:00',
      days: 'Thứ 2 – Thứ 6',
    ),
  );
  static const visible = [employee, manager, director];
  static const all = [employee, northernEmployee, manager, director];
}

class SessionService extends GetxService {
  SessionService({UserSession initial = DemoAccounts.employee})
    : current = initial.obs;
  final Rx<UserSession> current;
  int revision = 0;

  void switchUser(UserSession user) {
    if (current.value.userId == user.userId) return;
    revision++;
    current.value = user;
  }
}
