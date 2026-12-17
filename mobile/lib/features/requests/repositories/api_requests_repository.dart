import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../../core/demo/demo_store.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/network/request_key.dart';
import '../models/employee_request.dart';
import 'request_catalog.dart';
import 'requests_repository.dart';

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

EmployeeRequest requestFromJson(Map<String, dynamic> v) {
  final d = v['draft'] as Map<String, dynamic>;
  final kind = RequestKind.values.byName(v['kind'] as String);
  return EmployeeRequest(
    id: v['id'] as String,
    ownerId: v['owner_id'] as String,
    ownerName: v['owner_name'] as String,
    ownerRole: v['owner_role'] as String? ?? 'employee',
    regionId: v['region_id'] as String,
    regionName: v['region_name'] as String,
    storeName: v['store_name'] as String? ?? '',
    type: RequestCatalog.type(kind),
    createdAt: DateTime.parse(v['created_at'] as String),
    status: RequestStatus.values.byName(v['status'] as String),
    reviewedBy: v['reviewed_by'] as String?,
    reviewedAt: DateTime.tryParse(v['reviewed_at'] as String? ?? ''),
    reviewNote: v['review_note'] as String?,
    draft: RequestDraft(
      kind: kind,
      date: DateTime.parse(d['date'] as String),
      reason: d['reason'] as String,
      endDate: DateTime.tryParse(d['end_date'] as String? ?? ''),
      shiftId: d['shift_id'] as String?,
      correction: d['correction'] == null
          ? null
          : CorrectionKind.values.byName(d['correction'] as String),
      inMinutes: (d['in_minutes'] as num?)?.toInt(),
      outMinutes: (d['out_minutes'] as num?)?.toInt(),
      shiftDays: (d['shift_days'] as List? ?? [])
          .map(
            (day) => ShiftRegistrationDay(
              date: DateTime.parse(day['date'] as String),
              shiftId: day['shift_id'] as String,
            ),
          )
          .toList(),
    ),
  );
}

class ApiRequestsRepository implements RequestsRepository {
  ApiRequestsRepository(
    this.session,
    this.access,
    this.store, {
    HrmApiClient? api,
  }) : _api = api ?? HrmApiClient();
  final SessionService session;
  final AccessService access;
  final DemoStore store;
  final HrmApiClient _api;
  final _fallbackKeys = Map<RequestDraft, String>.identity();
  void close() => _api.close();
  @override
  bool canCreate(RequestKind kind) =>
      access.can(AppPermission.createRequests) &&
      (kind != RequestKind.shiftRegistration ||
          access.can(AppPermission.registerShifts));
  @override
  List<RequestType> get availableTypes =>
      RequestCatalog.types.where((t) => canCreate(t.kind)).toList();
  @override
  List<ShiftOption> get shifts => RequestCatalog.shifts;

  @override
  Future<List<EmployeeRequest>> fetch({required bool approvals}) async {
    access.require(
      approvals ? AppPermission.approveRequests : AppPermission.createRequests,
    );
    final revision = session.revision;
    final result = <EmployeeRequest>[];
    while (true) {
      access.requireSameSession(revision);
      final page = await _api.request(
        'GET',
        '/api/requests?approvals=$approvals&offset=${result.length}',
      );
      access.requireSameSession(revision);
      result.addAll(
        (page['requests'] as List).map(
          (r) => requestFromJson(r as Map<String, dynamic>),
        ),
      );
      if (page['has_more'] != true) return result;
    }
  }

  @override
  Future<EmployeeRequest> submit(RequestDraft draft) async {
    if (!canCreate(draft.kind)) throw const AccessDenied();
    final revision = session.revision;
    final captured = draft.snapshot();
    final key =
        captured.submissionKey ??
        _fallbackKeys.putIfAbsent(draft, newRequestKey);
    final v = await _api.request(
      'POST',
      '/api/requests',
      body: {
        'submission_key': key,
        'kind': captured.kind.name,
        'date': _date(captured.date),
        'reason': captured.reason,
        'end_date': captured.endDate == null ? null : _date(captured.endDate!),
        'shift_id': captured.shiftId,
        'correction': captured.correction?.name,
        'in_minutes': captured.inMinutes,
        'out_minutes': captured.outMinutes,
        'shift_days': captured.shiftDays
            .map((d) => {'date': _date(d.date), 'shift_id': d.shiftId})
            .toList(),
      },
    );
    access.requireSameSession(revision);
    final result = requestFromJson(v['request'] as Map<String, dynamic>);
    store.requests[result.id] = result;
    store.notifyChanged();
    return result;
  }

  @override
  Future<EmployeeRequest> detail(String id) async {
    final revision = session.revision;
    final v = await _api.request(
      'GET',
      '/api/requests/${Uri.encodeComponent(id)}',
    );
    access.requireSameSession(revision);
    return requestFromJson(v['request'] as Map<String, dynamic>);
  }

  @override
  Future<EmployeeRequest> review(
    String id, {
    required bool approve,
    String note = '',
  }) async {
    access.require(AppPermission.approveRequests);
    final revision = session.revision;
    final v = await _api.request(
      'PATCH',
      '/api/requests/${Uri.encodeComponent(id)}/review',
      body: {'approve': approve, 'note': note.trim()},
    );
    access.requireSameSession(revision);
    final result = requestFromJson(v['request'] as Map<String, dynamic>);
    store.requests[result.id] = result;
    store.notifyChanged();
    return result;
  }
}
