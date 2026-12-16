import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/demo/demo_store.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/network/request_key.dart';
import '../models/employee_request.dart';
import '../repositories/request_catalog.dart';
import '../repositories/requests_repository.dart';

class RequestFormController extends GetxController {
  RequestFormController(
    this.repository,
    this.access,
    this.store,
    this.kind, {
    DateTime? initialDate,
  }) {
    final now = initialDate ?? store.clock();
    date.value = DateTime(now.year, now.month, now.day);
    endDate.value = date.value;
    if (isShiftRegistration) {
      shiftDays.add(ShiftRegistrationDay(date: date.value));
    }
  }
  final RequestsRepository repository;
  final AccessService access;
  final DemoStore store;
  final RequestKind? kind;
  final _submissionKey = newRequestKey();
  String reason = '';
  final date = DateTime(2000).obs;
  final endDate = DateTime(2000).obs;
  final shiftId = RxnString();
  final shiftDays = <ShiftRegistrationDay>[].obs;
  final shiftDaysError = RxnString();
  final correction = CorrectionKind.checkIn.obs;
  final inMinutes = RxnInt();
  final outMinutes = RxnInt();
  final busy = false.obs;
  final error = RxnString();
  RequestType? get type => kind == null ? null : RequestCatalog.type(kind!);
  bool get canCreate => kind != null && repository.canCreate(kind!);
  List<ShiftOption> get shifts => repository.shifts;
  int get initialInMinutes =>
      access.session.current.value!.schedule.startMinutes;
  int get initialOutMinutes =>
      access.session.current.value!.schedule.endMinutes;
  bool get isShiftRegistration => kind == RequestKind.shiftRegistration;
  bool get needsShift => kind == RequestKind.shiftChange;
  bool get needsEndDate => kind == RequestKind.leave;
  bool get needsInTime =>
      kind == RequestKind.overtime ||
      (kind == RequestKind.attendanceCorrection &&
          correction.value != CorrectionKind.checkOut);
  bool get needsOutTime =>
      kind == RequestKind.overtime ||
      (kind == RequestKind.attendanceCorrection &&
          correction.value != CorrectionKind.checkIn);

  bool canSelectShiftDay(DateTime date, {int? exceptIndex}) {
    final day = requestDay(date);
    return !shiftDays.asMap().entries.any(
      (entry) =>
          entry.key != exceptIndex && requestDay(entry.value.date) == day,
    );
  }

  DateTime get nextShiftDay {
    var candidate = requestDay(
      shiftDays.isEmpty ? date.value : shiftDays.last.date,
    );
    while (!canSelectShiftDay(candidate)) {
      candidate = DateTime(candidate.year, candidate.month, candidate.day + 1);
    }
    return candidate;
  }

  bool addShiftDay(DateTime date) {
    if (busy.value) return false;
    if (!canSelectShiftDay(date)) {
      shiftDaysError.value =
          'Ngày ${requestDate(date)} đã có trong đơn. Hãy chọn ngày khác.';
      return false;
    }
    shiftDays.add(ShiftRegistrationDay(date: requestDay(date)));
    shiftDaysError.value = null;
    error.value = null;
    return true;
  }

  bool updateShiftDay(int index, {DateTime? date, String? shiftId}) {
    if (busy.value || index < 0 || index >= shiftDays.length) return false;
    final current = shiftDays[index];
    final selected = requestDay(date ?? current.date);
    if (!canSelectShiftDay(selected, exceptIndex: index)) {
      shiftDaysError.value =
          'Ngày ${requestDate(selected)} đã có trong đơn. Hãy chọn ngày khác.';
      return false;
    }
    shiftDays[index] = ShiftRegistrationDay(
      date: selected,
      shiftId: shiftId ?? current.shiftId,
    );
    shiftDaysError.value = null;
    error.value = null;
    return true;
  }

  void removeShiftDay(int index) {
    if (busy.value || index < 0 || index >= shiftDays.length) return;
    shiftDays.removeAt(index);
    shiftDaysError.value = null;
    error.value = null;
  }

  String? validateReason(String? value) {
    final length = value?.trim().length ?? 0;
    return length < 5 || length > 500 ? 'Nhập lý do từ 5 đến 500 ký tự.' : null;
  }

  Future<EmployeeRequest?> submit() async {
    if (busy.value) return null;
    busy.value = true;
    error.value = null;
    try {
      if (!canCreate) throw const AccessDenied();
      return await repository.submit(
        RequestDraft(
          kind: kind!,
          date: date.value,
          endDate: needsEndDate ? endDate.value : null,
          reason: reason.trim(),
          submissionKey: _submissionKey,
          shiftId: needsShift ? shiftId.value : null,
          correction: kind == RequestKind.attendanceCorrection
              ? correction.value
              : null,
          inMinutes: needsInTime ? inMinutes.value : null,
          outMinutes: needsOutTime ? outMinutes.value : null,
          shiftDays: isShiftRegistration
              ? shiftDays.toList(growable: false)
              : const [],
        ),
      );
    } catch (failure) {
      if (!isClosed) {
        error.value = failure is AccessDenied
            ? failure.message
            : failure is FormatException
            ? failure.message
            : failure is ApiFailure
            ? failure.message
            : 'Chưa gửi được đơn. Vui lòng thử lại.';
      }
      return null;
    } finally {
      if (!isClosed) busy.value = false;
    }
  }
}
