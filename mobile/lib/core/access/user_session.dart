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
    this.startMinutes = 480,
    this.endMinutes = 1020,
    this.weekdays = const [1, 2, 3, 4, 5],
  });
  final ScheduleType type;
  final String label;
  final String hours;
  final String days;
  final int startMinutes;
  final int endMinutes;
  final List<int> weekdays;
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
    this.isAdmin = false,
    this.storeId = '',
    this.storeName = '',
    this.employeeCode = '',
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
  final bool isAdmin;
  final String storeId, storeName, employeeCode;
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
      startMinutes: 780,
      endMinutes: 1260,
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
      startMinutes: 540,
      endMinutes: 1080,
      days: 'Thứ 2 – Thứ 6',
    ),
  );
  static const visible = [employee, manager, director];
  static const all = [employee, northernEmployee, manager, director];
}

class SessionService extends GetxService {
  SessionService({
    UserSession? initial,
    this.onSignOut,
    this.allowUserSwitch = true,
  }) : current = Rxn<UserSession>(initial);
  final Future<void> Function()? onSignOut;
  final bool allowUserSwitch;
  final Rxn<UserSession> current;
  int revision = 0;
  bool get isAuthenticated => current.value != null;

  void signIn(UserSession user) {
    revision++;
    current.value = user;
  }

  Future<void> signOut() async {
    revision++;
    current.value = null;
    await onSignOut?.call();
  }

  void switchUser(UserSession user) {
    if (!allowUserSwitch) {
      throw StateError('Vui lòng đăng xuất để đổi tài khoản.');
    }
    if (!isAuthenticated) throw StateError('Vui lòng đăng nhập trước.');
    if (current.value!.userId == user.userId) return;
    revision++;
    current.value = user;
  }
}
