import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../../core/demo/demo_store.dart';
import '../../../core/network/hrm_api_client.dart';
import '../models/employee_request.dart';
import '../repositories/requests_repository.dart';

enum RequestsStatus { loading, ready, empty, error, forbidden }

class RequestsController extends GetxController with WidgetsBindingObserver {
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
  Timer? _timer;
  List<EmployeeRequest> get visibleRequests => requests
      .where((item) => filter.value == null || item.status == filter.value)
      .toList(growable: false);

  @override
  void onInit() {
    super.onInit();
    _workers.add(ever<UserSession?>(access.session.current, (_) => load()));
    _workers.add(ever<int>(store.changes, (_) => load()));
    if (!access.session.allowUserSwitch) {
      WidgetsBinding.instance.addObserver(this);
      _timer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (!busy.value && status.value != RequestsStatus.loading) load();
      });
    }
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
      (request.ownerRole != 'regionalManager' ||
          access.session.current.value?.role == UserRole.director) &&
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
      final updated = await repository.review(
        request.id,
        approve: approve,
        note: note,
      );
      if (isClosed) return false;
      final index = requests.indexWhere((r) => r.id == updated.id);
      if (index >= 0) requests[index] = updated;
      return true;
    } catch (failure) {
      if (!isClosed) {
        actionError.value = failure is AccessDenied
            ? failure.message
            : failure is FormatException
            ? failure.message
            : failure is ApiFailure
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
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    for (final worker in _workers) {
      worker.dispose();
    }
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy.value) load();
  }
}
