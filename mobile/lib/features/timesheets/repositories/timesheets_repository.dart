import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../../core/demo/demo_store.dart';
import '../../requests/models/employee_request.dart';
import '../../requests/repositories/request_catalog.dart';
import '../models/attendance_record.dart';
import '../models/month_timesheet.dart';

abstract class TimesheetsRepository {
  DateTime get today;
  Future<MonthTimesheet> fetchMonth(DateTime month, {String? employeeId});
}

class MockTimesheetsRepository implements TimesheetsRepository {
  MockTimesheetsRepository(
    this.session,
    this.access,
    this.store, {
    this.delay = const Duration(milliseconds: 400),
  });
  final SessionService session;
  final AccessService access;
  final DemoStore store;
  final Duration delay;
  @override
  DateTime get today => requestDay(store.clock());

  @override
  Future<MonthTimesheet> fetchMonth(
    DateTime month, {
    String? employeeId,
  }) async {
    access.require(AppPermission.viewTimesheets);
    final revision = session.revision;
    final directory = {
      for (final user in DemoAccounts.all) user.userId: user,
      session.current.value!.userId: session.current.value!,
    };
    final users = directory.values
        .where(
          (user) => access.allows(
            AppPermission.viewTimesheets,
            ownerId: user.userId,
            regionId: user.regionId,
          ),
        )
        .toList();
    if (employeeId != null && !users.any((user) => user.userId == employeeId)) {
      throw const AccessDenied(
        'Bạn không có quyền xem bảng công của nhân viên này.',
      );
    }
    await Future<void>.delayed(delay);
    access.requireSameSession(revision);
    final asOf = store.clock();
    final first = DateTime(month.year, month.month);
    final next = DateTime(month.year, month.month + 1);
    bool inMonth(DateTime date) => !date.isBefore(first) && date.isBefore(next);
    final rows = <TimesheetDay>[];
    final choices = <TimesheetEmployee>[];
    for (final user in users) {
      final employee = TimesheetEmployee(
        id: user.userId,
        name: user.name,
        regionName: user.regionName,
      );
      choices.add(employee);
      if (employeeId != null && user.userId != employeeId) continue;
      final records = {
        for (final record in store.attendanceRecords.values)
          if (record.employeeId == user.userId &&
              inMonth(requestDay(record.date)))
            requestDay(record.date): record,
      };
      final approved =
          store.requests.values
              .where(
                (request) =>
                    request.ownerId == user.userId &&
                    request.status == RequestStatus.approved,
              )
              .toList()
            ..sort((a, b) {
              final time = (a.reviewedAt ?? a.createdAt).compareTo(
                b.reviewedAt ?? b.createdAt,
              );
              return time != 0 ? time : a.createdAt.compareTo(b.createdAt);
            });
      final corrections = <DateTime, List<String>>{};
      for (final request in approved.where(
        (request) => request.draft.kind == RequestKind.attendanceCorrection,
      )) {
        final date = requestDay(request.draft.date);
        if (!inMonth(date)) continue;
        DateTime? stamp(int? minutes) => minutes == null
            ? null
            : DateTime(
                date.year,
                date.month,
                date.day,
                minutes ~/ 60,
                minutes % 60,
              );
        final raw =
            records[date] ??
            AttendanceRecord(employeeId: user.userId, date: date);
        records[date] = raw.withTimes(
          checkIn: request.draft.correction == CorrectionKind.checkOut
              ? null
              : stamp(request.draft.inMinutes),
          checkOut: request.draft.correction == CorrectionKind.checkIn
              ? null
              : stamp(request.draft.outMinutes),
        );
        corrections.putIfAbsent(date, () => []).add(request.id);
      }
      for (final entry in records.entries) {
        final date = entry.key;
        final registrations = approved
            .where(
              (request) => request.draft.kind == RequestKind.shiftRegistration,
            )
            .expand((request) => request.draft.shiftDays)
            .where((day) => requestDay(day.date) == date)
            .map((day) => day.shiftId)
            .toSet();
        final shift = registrations.length == 1
            ? RequestCatalog.shifts
                  .where((shift) => shift.id == registrations.single)
                  .firstOrNull
            : null;
        final startMinutes = shift?.startMinutes ?? user.schedule.startMinutes;
        final endMinutes = shift?.endMinutes ?? user.schedule.endMinutes;
        final start = DateTime(
          date.year,
          date.month,
          date.day,
          startMinutes ~/ 60,
          startMinutes % 60,
        );
        var end = DateTime(
          date.year,
          date.month,
          date.day,
          endMinutes ~/ 60,
          endMinutes % 60,
        );
        if (endMinutes <= startMinutes) end = end.add(const Duration(days: 1));
        final issue = registrations.length > 1
            ? 'Có nhiều ca được duyệt cho cùng ngày; cần đối soát.'
            : user.schedule.type == ScheduleType.fixed &&
                  !user.schedule.weekdays.contains(date.weekday)
            ? 'Ngày này không thuộc lịch làm việc cố định.'
            : null;
        rows.add(
          TimesheetDay(
            asOf: asOf,
            employee: employee,
            record: entry.value,
            plannedStart: start,
            plannedEnd: end,
            shiftLabel: shift?.label ?? user.schedule.label,
            issue: issue,
            correctionIds: List.unmodifiable(corrections[date] ?? const []),
          ),
        );
      }
    }
    rows.sort((a, b) {
      final date = b.date.compareTo(a.date);
      return date != 0 ? date : a.employee.name.compareTo(b.employee.name);
    });
    return MonthTimesheet(
      month: first,
      employees: choices,
      days: rows,
      employeeId: employeeId,
    );
  }
}
