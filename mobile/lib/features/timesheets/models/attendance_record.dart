class AttendanceRecord {
  const AttendanceRecord({
    required this.employeeId,
    required this.date,
    this.checkIn,
    this.checkOut,
    this.checkInLocation,
    this.checkOutLocation,
  });
  final String employeeId;
  final DateTime date;
  final DateTime? checkIn;
  final DateTime? checkOut;
  final String? checkInLocation, checkOutLocation;

  AttendanceRecord withTimes({DateTime? checkIn, DateTime? checkOut}) =>
      AttendanceRecord(
        employeeId: employeeId,
        date: date,
        checkIn: checkIn ?? this.checkIn,
        checkOut: checkOut ?? this.checkOut,
        checkInLocation: checkInLocation,
        checkOutLocation: checkOutLocation,
      );
}

String attendanceKey(String employeeId, DateTime date) =>
    '$employeeId|${date.year}-${date.month}-${date.day}';
