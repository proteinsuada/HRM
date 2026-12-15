import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../../core/demo/demo_store.dart';
import '../models/workspace_module.dart';
import '../repositories/workspace_repository.dart';

enum WorkspaceStatus { loading, ready, empty, error, forbidden }

class WorkspaceController extends GetxController {
  WorkspaceController(this.module, this.repository, this.access, this.store);
  final WorkspaceModule module;
  final WorkspaceRepository repository;
  final AccessService access;
  final DemoStore store;
  final status = WorkspaceStatus.loading.obs;
  final records = <WorkspaceRecord>[].obs;
  final busy = false.obs;
  final error = RxnString();
  late final Worker _sessionWorker;
  int _generation = 0;

  @override
  void onInit() {
    super.onInit();
    _sessionWorker = ever<UserSession?>(access.session.current, (_) => load());
    load();
  }

  Future<void> load() async {
    final generation = ++_generation;
    records.clear();
    status.value = WorkspaceStatus.loading;
    try {
      final result = await repository.fetch(module);
      if (isClosed || generation != _generation) return;
      records.assignAll(result);
      status.value = result.isEmpty
          ? WorkspaceStatus.empty
          : WorkspaceStatus.ready;
    } on AccessDenied {
      if (!isClosed && generation == _generation) {
        status.value = WorkspaceStatus.forbidden;
      }
    } catch (_) {
      if (!isClosed && generation == _generation) {
        status.value = WorkspaceStatus.error;
      }
    }
  }

  Future<void> closePayroll() async {
    if (busy.value) return;
    busy.value = true;
    error.value = null;
    try {
      await repository.closePayroll();
      if (!isClosed) await load();
    } catch (failure) {
      if (!isClosed) {
        error.value = failure is AccessDenied
            ? failure.message
            : failure is FormatException
            ? failure.message
            : 'Chưa chốt được kỳ lương demo.';
      }
    } finally {
      if (!isClosed) busy.value = false;
    }
  }

  @override
  void onClose() {
    _sessionWorker.dispose();
    super.onClose();
  }
}
