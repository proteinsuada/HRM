import 'attendance_record.dart';

class TimesheetEmployee {
  const TimesheetEmployee({
    required this.id,
    required this.name,
    required this.regionName,
  });
  final String id;
  final String name;
  final String regionName;
}

enum TimesheetDayStatus { complete, missing, needsReview, inProgress }

class TimesheetDay {
  const TimesheetDay({
    required this.employee,
    required this.record,
    required this.plannedStart,
    required this.plannedEnd,
    required this.shiftLabel,
    this.issue,
    this.correctionIds = const [],
    this.asOf,
  });
  final TimesheetEmployee employee;
  final AttendanceRecord record;
  final DateTime plannedStart;
  final DateTime plannedEnd;
  final String shiftLabel;
  final String? issue;
  final List<String> correctionIds;
  final DateTime? asOf;
  DateTime get date => record.date;
  bool get missingPunch => record.checkIn == null || record.checkOut == null;
  int get plannedMinutes => plannedEnd.difference(plannedStart).inMinutes;
  TimesheetDayStatus get status {
    if (issue != null || plannedMinutes <= 0) {
      return TimesheetDayStatus.needsReview;
    }
    if (missingPunch) {
      if (record.checkIn != null &&
          record.checkOut == null &&
          asOf != null &&
          asOf!.year == date.year &&
          asOf!.month == date.month &&
          asOf!.day == date.day &&
          !asOf!.isBefore(record.checkIn!) &&
          asOf!.isBefore(plannedEnd)) {
        return TimesheetDayStatus.inProgress;
      }
      return TimesheetDayStatus.missing;
    }
    if (record.checkOut!.isBefore(record.checkIn!)) {
      return TimesheetDayStatus.needsReview;
    }
    return TimesheetDayStatus.complete;
  }

  int get coveredMinutes {
    if (status != TimesheetDayStatus.complete) return 0;
    final start = record.checkIn!.isAfter(plannedStart)
        ? record.checkIn!
        : plannedStart;
    final end = record.checkOut!.isBefore(plannedEnd)
        ? record.checkOut!
        : plannedEnd;
    return end.isAfter(start) ? end.difference(start).inMinutes : 0;
  }

  int get creditHundredths =>
      status != TimesheetDayStatus.complete || plannedMinutes <= 0
      ? 0
      : ((coveredMinutes * 100) / plannedMinutes).round().clamp(0, 100);
  bool get worked =>
      status == TimesheetDayStatus.complete && coveredMinutes > 0;
  int? get missingMinutes => status == TimesheetDayStatus.complete
      ? plannedMinutes - coveredMinutes
      : null;
  String get statusLabel => switch (status) {
    TimesheetDayStatus.needsReview => 'Cần đối soát',
    TimesheetDayStatus.inProgress => 'Đang trong ca',
    TimesheetDayStatus.missing =>
      record.checkIn == null ? 'Thiếu check in' : 'Thiếu check out',
    TimesheetDayStatus.complete =>
      coveredMinutes == plannedMinutes ? 'Đủ ca' : 'Thiếu thời gian ca',
  };
}

class MonthTimesheet {
  MonthTimesheet({
    required this.month,
    required List<TimesheetEmployee> employees,
    required List<TimesheetDay> days,
    this.employeeId,
  }) : employees = List.unmodifiable(employees),
       days = List.unmodifiable(days);
  final DateTime month;
  final List<TimesheetEmployee> employees;
  final List<TimesheetDay> days;
  final String? employeeId;
  int get workedDays => days.where((day) => day.worked).length;
  int get totalCreditHundredths =>
      days.fold(0, (sum, day) => sum + day.creditHundredths);
  int get missingDays =>
      days.where((day) => day.status == TimesheetDayStatus.missing).length;
  int get inProgressDays =>
      days.where((day) => day.status == TimesheetDayStatus.inProgress).length;
  int get reviewDays =>
      days.where((day) => day.status == TimesheetDayStatus.needsReview).length;
  bool get aggregatesPeople => employeeId == null && employees.length > 1;
  String get calculationNote =>
      'Đủ thời gian trong ca = 1 công. Đi muộn/về sớm giảm công theo tỷ lệ phút thiếu; tối đa 1 công/ngày. Thiếu lượt chấm công chưa tính công. Làm tròn từng ngày đến 2 chữ số rồi cộng.';
}

String workCredits(int hundredths) =>
    '${hundredths ~/ 100},${(hundredths % 100).toString().padLeft(2, '0')}';
String attendanceTime(DateTime? time) => time == null
    ? '—'
    : '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
String workDuration(int minutes) {
  if (minutes < 60) return '$minutes phút';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours giờ' : '$hours giờ $rest phút';
}
