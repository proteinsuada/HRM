import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../../core/demo/demo_store.dart';
import '../models/employee_request.dart';
import '../repositories/requests_repository.dart';

enum RequestsStatus { loading, ready, empty, error, forbidden }

class RequestsController extends GetxController {
  RequestsController(
    this.repository,
    this.access,
    this.store, {
    required this.approvals,
  });
  final RequestsRepository repository;
  final AccessService access;
  final DemoStore store;
  final bool approvals;
  final status = RequestsStatus.loading.obs;
  final requests = <EmployeeRequest>[].obs;
  final filter = Rxn<RequestStatus>();
  final busy = false.obs;
  final actionError = RxnString();
  final List<Worker> _workers = [];
  int _generation = 0;
  List<EmployeeRequest> get visibleRequests => requests
      .where((item) => filter.value == null || item.status == filter.value)
      .toList(growable: false);

  @override
  void onInit() {
    super.onInit();
    _workers.add(ever<UserSession?>(access.session.current, (_) => load()));
    _workers.add(ever<int>(store.changes, (_) => load()));
    load();
  }

  Future<void> load() async {
    final generation = ++_generation;
    requests.clear();
    status.value = RequestsStatus.loading;
    try {
      final result = await repository.fetch(approvals: approvals);
      if (isClosed || generation != _generation) return;
      requests.assignAll(result);
      status.value = result.isEmpty
          ? RequestsStatus.empty
          : RequestsStatus.ready;
    } on AccessDenied {
      if (!isClosed && generation == _generation) {
        status.value = RequestsStatus.forbidden;
      }
    } catch (_) {
      if (!isClosed && generation == _generation) {
        status.value = RequestsStatus.error;
      }
    }
  }

  bool canReview(EmployeeRequest request) =>
      approvals &&
      request.status == RequestStatus.pending &&
      access.canApprove(ownerId: request.ownerId, regionId: request.regionId);

  Future<bool> review(
    EmployeeRequest request, {
    required bool approve,
    String note = '',
  }) async {
    if (busy.value) return false;
    busy.value = true;
    actionError.value = null;
    try {
      await repository.review(request.id, approve: approve, note: note);
      return true;
    } catch (failure) {
      if (!isClosed) {
        actionError.value = failure is AccessDenied
            ? failure.message
            : failure is FormatException
            ? failure.message
            : 'Chưa xử lý được đơn. Vui lòng thử lại.';
      }
      return false;
    } finally {
      if (!isClosed) busy.value = false;
    }
  }

  @override
  void onClose() {
    for (final worker in _workers) {
      worker.dispose();
    }
    super.onClose();
  }
}
