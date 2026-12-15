enum RequestKind {
  shiftRegistration,
  leave,
  shiftChange,
  attendanceCorrection,
  overtime,
}

enum RequestStatus { pending, approved, rejected }

enum CorrectionKind { checkIn, checkOut, both }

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
  const ShiftOption(this.id, this.label);
  final String id;
  final String label;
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
  });
  final RequestKind kind;
  final DateTime date;
  final DateTime? endDate;
  final String reason;
  final String? shiftId;
  final CorrectionKind? correction;
  final int? inMinutes;
  final int? outMinutes;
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
  );
}

String requestDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
String requestTime(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
