enum RequestKind {
  shiftRegistration,
  leave,
  shiftChange,
  attendanceCorrection,
  overtime,
}

enum RequestStatus { pending, approved, rejected }

enum CorrectionKind { checkIn, checkOut, both }

class RequestFormArguments {
  const RequestFormArguments(this.kind, {this.initialDate});
  final RequestKind kind;
  final DateTime? initialDate;
}

extension RequestStatusLabel on RequestStatus {
  String get label => switch (this) {
    RequestStatus.pending => 'Chờ duyệt',
    RequestStatus.approved => 'Đã duyệt',
    RequestStatus.rejected => 'Từ chối',
  };
}

class RequestType {
  const RequestType(this.kind, this.title, this.description, this.details);
  final RequestKind kind;
  final String title;
  final String description;
  final List<String> details;
}

class ShiftOption {
  const ShiftOption(
    this.id,
    this.label, {
    this.shortLabel = '',
    this.hours = '',
    this.startMinutes = 480,
    this.endMinutes = 1020,
  });
  final String id;
  final String label;
  final String shortLabel;
  final String hours;
  final int startMinutes;
  final int endMinutes;
}

class ShiftRegistrationDay {
  const ShiftRegistrationDay({required this.date, this.shiftId});
  final DateTime date;
  final String? shiftId;
}

class RequestDraft {
  const RequestDraft({
    required this.kind,
    required this.date,
    required this.reason,
    this.endDate,
    this.shiftId,
    this.correction,
    this.inMinutes,
    this.outMinutes,
    this.shiftDays = const [],
    this.submissionKey,
  });
  final RequestKind kind;
  final DateTime date;
  final DateTime? endDate;
  final String reason;
  final String? shiftId;
  final CorrectionKind? correction;
  final int? inMinutes;
  final int? outMinutes;
  final List<ShiftRegistrationDay> shiftDays;
  final String? submissionKey;

  /// Capture a sorted, immutable copy before starting an asynchronous write.
  RequestDraft snapshot() {
    final days =
        shiftDays
            .map(
              (day) => ShiftRegistrationDay(
                date: requestDay(day.date),
                shiftId: day.shiftId,
              ),
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final registration = kind == RequestKind.shiftRegistration;
    return RequestDraft(
      kind: kind,
      date: registration && days.isNotEmpty ? days.first.date : date,
      reason: reason.trim(),
      endDate: registration ? null : endDate,
      shiftId: registration ? null : shiftId,
      correction: correction,
      inMinutes: inMinutes,
      outMinutes: outMinutes,
      shiftDays: List<ShiftRegistrationDay>.unmodifiable(days),
      submissionKey: submissionKey,
    );
  }
}

class EmployeeRequest {
  const EmployeeRequest({
    required this.id,
    required this.ownerId,
    required this.ownerName,
    required this.regionId,
    required this.regionName,
    required this.type,
    required this.draft,
    required this.createdAt,
    this.status = RequestStatus.pending,
    this.reviewedBy,
    this.reviewedAt,
    this.reviewNote,
    this.storeName = '',
    this.ownerRole = 'employee',
  });
  final String id;
  final String ownerId;
  final String ownerName;
  final String regionId;
  final String regionName;
  final RequestType type;
  final RequestDraft draft;
  final DateTime createdAt;
  final RequestStatus status;
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final String? reviewNote;
  final String storeName;
  final String ownerRole;

  EmployeeRequest reviewed({
    required RequestStatus status,
    required String by,
    required DateTime at,
    required String note,
  }) => EmployeeRequest(
    id: id,
    ownerId: ownerId,
    ownerName: ownerName,
    regionId: regionId,
    regionName: regionName,
    type: type,
    draft: draft,
    createdAt: createdAt,
    status: status,
    reviewedBy: by,
    reviewedAt: at,
    reviewNote: note,
    storeName: storeName,
    ownerRole: ownerRole,
  );
}

String requestDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
DateTime requestDay(DateTime date) => DateTime(date.year, date.month, date.day);
String requestTime(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
