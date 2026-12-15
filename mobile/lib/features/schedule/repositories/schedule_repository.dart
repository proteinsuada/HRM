import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../../core/demo/demo_store.dart';
import '../../requests/models/employee_request.dart';
import '../../requests/repositories/request_catalog.dart';
import '../models/month_schedule.dart';

abstract class ScheduleRepository {
  DateTime get today;
  Future<MonthSchedule> fetchMonth(DateTime month);
}

class MockScheduleRepository implements ScheduleRepository {
  MockScheduleRepository(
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
  Future<MonthSchedule> fetchMonth(DateTime month) async {
    access.require(AppPermission.viewSchedule);
    final revision = session.revision;
    final user = session.current.value!;
    final first = DateTime(month.year, month.month);
    final next = DateTime(month.year, month.month + 1);
    await Future<void>.delayed(delay);
    access.requireSameSession(revision);
    final shifts = <CalendarShift>[];
    final fixed = user.schedule.type == ScheduleType.fixed;
    if (fixed) {
      for (
        var day = first;
        day.isBefore(next);
        day = DateTime(day.year, day.month, day.day + 1)
      ) {
        if (user.schedule.weekdays.contains(day.weekday)) {
          shifts.add(
            CalendarShift(
              date: day,
              label: user.schedule.label,
              shortLabel: 'CĐ',
              hours: user.schedule.hours,
              status: CalendarShiftStatus.fixed,
            ),
          );
        }
      }
    } else {
      for (final request in store.requests.values) {
        if (request.ownerId != user.userId ||
            request.draft.kind != RequestKind.shiftRegistration ||
            request.status == RequestStatus.rejected) {
          continue;
        }
        for (final registered in request.draft.shiftDays) {
          final date = requestDay(registered.date);
          if (date.isBefore(first) || !date.isBefore(next)) continue;
          final option = RequestCatalog.shifts.firstWhere(
            (shift) => shift.id == registered.shiftId,
          );
          shifts.add(
            CalendarShift(
              date: date,
              label: option.shortLabel.isEmpty
                  ? option.label
                  : 'Ca ${option.shortLabel.toLowerCase()}',
              shortLabel: option.shortLabel,
              hours: option.hours,
              status: request.status == RequestStatus.approved
                  ? CalendarShiftStatus.approved
                  : CalendarShiftStatus.pending,
              requestId: request.id,
            ),
          );
        }
      }
    }
    shifts.sort((a, b) {
      final date = a.date.compareTo(b.date);
      if (date != 0) return date;
      final status = a.status.index.compareTo(b.status.index);
      return status != 0 ? status : a.label.compareTo(b.label);
    });
    return MonthSchedule(
      month: first,
      ownerId: user.userId,
      isFixed: fixed,
      shifts: shifts,
    );
  }
}
