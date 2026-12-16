import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../../core/demo/demo_store.dart';
import '../models/employee_request.dart';
import 'request_catalog.dart';

abstract class RequestsRepository {
  List<RequestType> get availableTypes;
  List<ShiftOption> get shifts;
  bool canCreate(RequestKind kind);
  Future<List<EmployeeRequest>> fetch({required bool approvals});
  Future<EmployeeRequest> submit(RequestDraft draft);
  Future<EmployeeRequest> detail(String id);
  Future<EmployeeRequest> review(
    String id, {
    required bool approve,
    String note = '',
  });
}

class MockRequestsRepository implements RequestsRepository {
  MockRequestsRepository(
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
  bool canCreate(RequestKind kind) =>
      access.can(AppPermission.createRequests) &&
      (kind != RequestKind.shiftRegistration ||
          access.can(AppPermission.registerShifts));

  @override
  List<RequestType> get availableTypes => RequestCatalog.types
      .where((type) => canCreate(type.kind))
      .toList(growable: false);
  @override
  List<ShiftOption> get shifts => RequestCatalog.shifts;

  @override
  Future<EmployeeRequest> detail(String id) async {
    final request = store.requests[id];
    if (request == null) throw const FormatException('Không tìm thấy đơn.');
    if (request.ownerId != session.current.value?.userId &&
        !access.allows(
          AppPermission.approveRequests,
          ownerId: request.ownerId,
          regionId: request.regionId,
        )) {
      throw const AccessDenied();
    }
    return request;
  }

  @override
  Future<List<EmployeeRequest>> fetch({required bool approvals}) async {
    final revision = session.revision;
    access.require(
      approvals ? AppPermission.approveRequests : AppPermission.createRequests,
    );
    await Future<void>.delayed(delay);
    access.requireSameSession(revision);
    return store.requests.values
        .where(
          (request) => approvals
              ? access.allows(
                  AppPermission.approveRequests,
                  ownerId: request.ownerId,
                  regionId: request.regionId,
                )
              : request.ownerId == session.current.value!.userId,
        )
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  void _validate(RequestDraft draft) {
    if (!canCreate(draft.kind)) throw const AccessDenied();
    if (draft.reason.trim().length < 5 || draft.reason.trim().length > 500) {
      throw const FormatException('Lý do cần từ 5 đến 500 ký tự.');
    }
    if (draft.endDate != null && draft.endDate!.isBefore(draft.date)) {
      throw const FormatException('Ngày kết thúc phải từ ngày bắt đầu trở đi.');
    }
    if (draft.kind == RequestKind.shiftRegistration) {
      if (draft.shiftDays.isEmpty) {
        throw const FormatException(
          'Thêm ít nhất một ngày đăng ký ca làm việc.',
        );
      }
      final dates = <DateTime>{};
      for (final day in draft.shiftDays) {
        if (!dates.add(requestDay(day.date))) {
          throw FormatException(
            'Ngày ${requestDate(day.date)} bị trùng trong đơn.',
          );
        }
        if (!shifts.any((shift) => shift.id == day.shiftId)) {
          throw FormatException(
            'Vui lòng chọn ca làm việc cho ngày ${requestDate(day.date)}.',
          );
        }
      }
    } else if (draft.shiftDays.isNotEmpty) {
      throw const FormatException(
        'Loại đơn này không hỗ trợ danh sách đăng ký ca.',
      );
    }
    if (draft.kind == RequestKind.shiftChange &&
        !shifts.any((shift) => shift.id == draft.shiftId)) {
      throw const FormatException('Vui lòng chọn ca làm việc.');
    }
    bool validTime(int? value) => value != null && value >= 0 && value < 1440;
    if (draft.kind == RequestKind.attendanceCorrection) {
      if (draft.correction == null) {
        throw const FormatException('Vui lòng chọn loại bổ sung.');
      }
      if (draft.correction != CorrectionKind.checkOut &&
          !validTime(draft.inMinutes)) {
        throw const FormatException('Vui lòng chọn giờ check in.');
      }
      if (draft.correction != CorrectionKind.checkIn &&
          !validTime(draft.outMinutes)) {
        throw const FormatException('Vui lòng chọn giờ check out.');
      }
    }
    if (draft.kind == RequestKind.overtime &&
        (!validTime(draft.inMinutes) || !validTime(draft.outMinutes))) {
      throw const FormatException('Vui lòng chọn thời gian làm thêm.');
    }
    if ((draft.kind == RequestKind.overtime ||
            (draft.kind == RequestKind.attendanceCorrection &&
                draft.correction == CorrectionKind.both)) &&
        draft.inMinutes! >= draft.outMinutes!) {
      throw const FormatException(
        'Giờ kết thúc phải sau giờ bắt đầu trong cùng ngày.',
      );
    }
  }

  @override
  Future<EmployeeRequest> submit(RequestDraft draft) async {
    final revision = session.revision;
    final captured = draft.snapshot();
    _validate(captured);
    await Future<void>.delayed(delay);
    access.requireSameSession(revision);
    _validate(captured);
    final user = session.current.value!;
    final request = EmployeeRequest(
      id: 'DEMO-${++store.sequence}',
      ownerId: user.userId,
      ownerName: user.name,
      regionId: user.regionId,
      regionName: user.regionName,
      type: RequestCatalog.type(captured.kind),
      draft: captured,
      createdAt: store.clock(),
    );
    store.requests[request.id] = request;
    store.notifyChanged();
    return request;
  }

  @override
  Future<EmployeeRequest> review(
    String id, {
    required bool approve,
    String note = '',
  }) async {
    final revision = session.revision;
    access.require(AppPermission.approveRequests);
    await Future<void>.delayed(delay);
    access.requireSameSession(revision);
    final request = store.requests[id];
    if (request == null) throw const FormatException('Không tìm thấy đơn.');
    if (!access.canApprove(
      ownerId: request.ownerId,
      regionId: request.regionId,
    )) {
      throw const AccessDenied('Bạn không được duyệt đơn này.');
    }
    if (request.status != RequestStatus.pending) {
      throw const FormatException('Đơn đã được xử lý trước đó.');
    }
    if (!approve && note.trim().length < 5) {
      throw const FormatException('Vui lòng nhập lý do từ chối từ 5 ký tự.');
    }
    if (note.trim().length > 500) {
      throw const FormatException('Ghi chú tối đa 500 ký tự.');
    }
    final result = request.reviewed(
      status: approve ? RequestStatus.approved : RequestStatus.rejected,
      by: session.current.value!.name,
      at: store.clock(),
      note: note.trim(),
    );
    store.requests[id] = result;
    store.notifyChanged();
    return result;
  }
}
