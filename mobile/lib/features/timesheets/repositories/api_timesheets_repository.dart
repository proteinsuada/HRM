import '../../../core/network/hrm_api_client.dart';
import '../models/attendance_record.dart';
import '../models/month_timesheet.dart';
import 'timesheets_repository.dart';

class ApiTimesheetsRepository implements TimesheetsRepository {
  ApiTimesheetsRepository({HrmApiClient? api}) : _api = api ?? HrmApiClient();
  final HrmApiClient _api;
  DateTime _today = DateTime.now();
  @override
  DateTime get today => DateTime(_today.year, _today.month, _today.day);
  @override
  Future<MonthTimesheet> fetchMonth(
    DateTime month, {
    String? employeeId,
  }) async {
    final query =
        'month=${month.year}-${month.month.toString().padLeft(2, '0')}${employeeId == null ? '' : '&employee_uid=${Uri.encodeComponent(employeeId)}'}';
    final data = await _api.request('GET', '/api/attendance/timesheets?$query');
    final stamp = DateTime.parse(data['server_time'] as String).toLocal();
    _today = stamp;
    final employees = (data['employees'] as List)
        .map(
          (e) => TimesheetEmployee(
            id: e['id'] as String,
            name: e['name'] as String,
            regionName: e['region_name'] as String,
          ),
        )
        .toList();
    DateTime? time(dynamic value) =>
        value == null ? null : DateTime.parse(value as String).toLocal();
    return MonthTimesheet(
      month: month,
      employees: employees,
      employeeId: employeeId,
      days: (data['days'] as List).map((r) {
        final employee = employees.firstWhere((e) => e.id == r['employee_id']);
        return TimesheetDay(
          employee: employee,
          record: AttendanceRecord(
            employeeId: employee.id,
            date: DateTime.parse(r['work_date'] as String),
            checkIn: time(r['check_in']),
            checkOut: time(r['check_out']),
            checkInLocation: r['check_in_location']?['name'] as String?,
            checkOutLocation: r['check_out_location']?['name'] as String?,
          ),
          plannedStart: time(r['starts_at'])!,
          plannedEnd: time(r['ends_at'])!,
          shiftLabel: r['shift_label'] as String,
          asOf: stamp,
          issue: r['issue'] as String?,
          correctionIds: (r['correction_ids'] as List? ?? []).cast<String>(),
        );
      }).toList(),
    );
  }
}
