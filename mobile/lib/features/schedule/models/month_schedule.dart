enum CalendarShiftStatus { approved, pending, fixed }

extension CalendarShiftStatusLabel on CalendarShiftStatus {
  String get label => switch (this) {
    CalendarShiftStatus.approved => 'Đã duyệt',
    CalendarShiftStatus.pending => 'Chờ duyệt',
    CalendarShiftStatus.fixed => 'Lịch cố định',
  };
}

class CalendarShift {
  const CalendarShift({
    required this.date,
    required this.label,
    required this.shortLabel,
    required this.hours,
    required this.status,
    this.requestId,
  });
  final DateTime date;
  final String label;
  final String shortLabel;
  final String hours;
  final CalendarShiftStatus status;
  final String? requestId;
}

class MonthSchedule {
  MonthSchedule({
    required this.month,
    required this.ownerId,
    required this.isFixed,
    required List<CalendarShift> shifts,
  }) : shifts = List.unmodifiable(shifts);
  final DateTime month;
  final String ownerId;
  final bool isFixed;
  final List<CalendarShift> shifts;
  int get confirmedDays => shifts
      .where((shift) => shift.status != CalendarShiftStatus.pending)
      .map((shift) => shift.date)
      .toSet()
      .length;
  int get pendingDays => shifts
      .where((shift) => shift.status == CalendarShiftStatus.pending)
      .map((shift) => shift.date)
      .toSet()
      .length;
  List<CalendarShift> onDay(DateTime date) => shifts
      .where(
        (shift) =>
            shift.date.year == date.year &&
            shift.date.month == date.month &&
            shift.date.day == date.day,
      )
      .toList(growable: false);
}
