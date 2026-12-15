class AttendanceRecord {
  const AttendanceRecord({
    required this.employeeId,
    required this.date,
    this.checkIn,
    this.checkOut,
  });
  final String employeeId;
  final DateTime date;
  final DateTime? checkIn;
  final DateTime? checkOut;

  AttendanceRecord withTimes({DateTime? checkIn, DateTime? checkOut}) =>
      AttendanceRecord(
        employeeId: employeeId,
        date: date,
        checkIn: checkIn ?? this.checkIn,
        checkOut: checkOut ?? this.checkOut,
      );
}

String attendanceKey(String employeeId, DateTime date) =>
    '$employeeId|${date.year}-${date.month}-${date.day}';
