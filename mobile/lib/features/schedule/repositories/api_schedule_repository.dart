import '../../../core/network/hrm_api_client.dart';
import '../models/month_schedule.dart';
import 'schedule_repository.dart';

class ApiScheduleRepository implements ScheduleRepository {
  ApiScheduleRepository(this.ownerId, {HrmApiClient? api})
    : _api = api ?? HrmApiClient();
  final String Function() ownerId;
  final HrmApiClient _api;
  DateTime _today = DateTime.now();
  @override
  DateTime get today => DateTime(_today.year, _today.month, _today.day);
  @override
  Future<MonthSchedule> fetchMonth(DateTime month) async {
    final data = await _api.request(
      'GET',
      '/api/attendance/schedule?month=${month.year}-${month.month.toString().padLeft(2, '0')}',
    );
    _today = DateTime.parse(data['server_time'] as String).toLocal();
    return MonthSchedule(
      month: month,
      ownerId: ownerId(),
      isFixed: data['is_fixed'] == true,
      shifts: (data['shifts'] as List).map((raw) {
        final item = raw as Map<String, dynamic>;
        final start = DateTime.parse(item['starts_at'] as String).toLocal(),
            end = DateTime.parse(item['ends_at'] as String).toLocal();
        String time(DateTime v) =>
            '${v.hour.toString().padLeft(2, '0')}:${v.minute.toString().padLeft(2, '0')}';
        return CalendarShift(
          date: DateTime.parse(item['work_date'] as String),
          label: item['shift_label'] as String,
          shortLabel: item['shift_key'] == 'manager'
              ? 'QL'
              : item['shift_key'] == 'morning'
              ? 'Sáng'
              : 'Chiều',
          hours: '${time(start)} – ${time(end)}',
          status: item['status'] == 'fixed'
              ? CalendarShiftStatus.fixed
              : item['status'] == 'pending'
              ? CalendarShiftStatus.pending
              : CalendarShiftStatus.approved,
          requestId: item['status'] == 'fixed'
              ? null
              : item['source_request_id'] as String,
        );
      }).toList(),
    );
  }
}
