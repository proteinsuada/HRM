import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/demo/demo_store.dart';
import '../models/employee_request.dart';
import '../repositories/request_catalog.dart';
import '../repositories/requests_repository.dart';

class RequestFormController extends GetxController {
  RequestFormController(this.repository, this.access, this.store, this.kind) {
    final now = store.clock();
    date.value = DateTime(now.year, now.month, now.day);
    endDate.value = date.value;
  }
  final RequestsRepository repository;
  final AccessService access;
  final DemoStore store;
  final RequestKind? kind;
  final reason = TextEditingController();
  final date = DateTime(2000).obs;
  final endDate = DateTime(2000).obs;
  final shiftId = RxnString();
  final correction = CorrectionKind.checkIn.obs;
  final inMinutes = RxnInt();
  final outMinutes = RxnInt();
  final busy = false.obs;
  final error = RxnString();
  RequestType? get type => kind == null ? null : RequestCatalog.type(kind!);
  bool get canCreate => kind != null && repository.canCreate(kind!);
  List<ShiftOption> get shifts => repository.shifts;
  bool get needsShift =>
      kind == RequestKind.shiftRegistration || kind == RequestKind.shiftChange;
  bool get needsEndDate =>
      kind == RequestKind.leave || kind == RequestKind.shiftRegistration;
  bool get needsInTime =>
      kind == RequestKind.overtime ||
      (kind == RequestKind.attendanceCorrection &&
          correction.value != CorrectionKind.checkOut);
  bool get needsOutTime =>
      kind == RequestKind.overtime ||
      (kind == RequestKind.attendanceCorrection &&
          correction.value != CorrectionKind.checkIn);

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
          reason: reason.text.trim(),
          shiftId: needsShift ? shiftId.value : null,
          correction: kind == RequestKind.attendanceCorrection
              ? correction.value
              : null,
          inMinutes: needsInTime ? inMinutes.value : null,
          outMinutes: needsOutTime ? outMinutes.value : null,
        ),
      );
    } catch (failure) {
      if (!isClosed) {
        error.value = failure is AccessDenied
            ? failure.message
            : failure is FormatException
            ? failure.message
            : 'Chưa gửi được đơn. Vui lòng thử lại.';
      }
      return null;
    } finally {
      if (!isClosed) busy.value = false;
    }
  }

  @override
  void onClose() {
    reason.dispose();
    super.onClose();
  }
}
