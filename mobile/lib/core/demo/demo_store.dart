import 'package:get/get.dart';
import '../../features/requests/models/employee_request.dart';
import '../../features/requests/repositories/request_catalog.dart';
import '../access/user_session.dart';
import '../../features/timesheets/models/attendance_record.dart';

/// Shared in-memory data survives account switches, but not app restarts.
class DemoStore extends GetxService {
  DemoStore({DateTime Function()? clock, bool seedAttendance = true})
    : clock = clock ?? DateTime.now {
    final now = this.clock();
    for (final entry in [
      DemoAccounts.employee,
      DemoAccounts.northernEmployee,
      DemoAccounts.manager,
    ]) {
      final kind = entry.role == UserRole.employee
          ? RequestKind.attendanceCorrection
          : RequestKind.leave;
      final type = RequestCatalog.type(kind);
      final id = 'DEMO-${++sequence}';
      requests[id] = EmployeeRequest(
        id: id,
        ownerId: entry.userId,
        ownerName: entry.name,
        regionId: entry.regionId,
        regionName: entry.regionName,
        type: type,
        draft: RequestDraft(
          kind: kind,
          date: DateTime(now.year, now.month, now.day),
          reason: kind == RequestKind.leave
              ? 'Xin nghỉ để giải quyết việc cá nhân.'
              : 'Quên chấm công vào ca, đề nghị bổ sung giờ thực tế.',
          correction: kind == RequestKind.attendanceCorrection
              ? CorrectionKind.checkIn
              : null,
          inMinutes: kind == RequestKind.attendanceCorrection ? 480 : null,
        ),
        createdAt: now,
      );
    }
    if (seedAttendance) _seedAttendance();
  }
  final DateTime Function() clock;
  final Map<String, EmployeeRequest> requests = {};
  final Map<String, AttendanceRecord> attendanceRecords = {};
  final changes = 0.obs;
  int sequence = 0;
  bool payrollClosed = false;
  void notifyChanged() => changes.value++;

  void recordAttendance(AttendanceRecord record) {
    attendanceRecords[attendanceKey(record.employeeId, record.date)] = record;
    notifyChanged();
  }

  void _seedAttendance() {
    final now = clock();
    for (final user in DemoAccounts.all) {
      var index = 0;
      for (var number = 1; number < now.day && index < 6; number++) {
        final date = DateTime(now.year, now.month, number);
        if (!user.schedule.weekdays.contains(date.weekday)) continue;
        final start = DateTime(
          date.year,
          date.month,
          date.day,
          user.schedule.startMinutes ~/ 60,
          user.schedule.startMinutes % 60,
        );
        var end = DateTime(
          date.year,
          date.month,
          date.day,
          user.schedule.endMinutes ~/ 60,
          user.schedule.endMinutes % 60,
        );
        if (!end.isAfter(start)) end = end.add(const Duration(days: 1));
        final duration = end.difference(start).inMinutes;
        final checkIn = index == 1
            ? start.add(Duration(minutes: duration ~/ 10))
            : start;
        final checkOut = index == 3
            ? null
            : index == 2
            ? start.add(Duration(minutes: duration ~/ 2))
            : end;
        attendanceRecords[attendanceKey(user.userId, date)] = AttendanceRecord(
          employeeId: user.userId,
          date: date,
          checkIn: checkIn,
          checkOut: checkOut,
        );
        index++;
      }
    }
  }
}
