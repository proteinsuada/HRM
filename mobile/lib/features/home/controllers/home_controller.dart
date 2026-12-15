import 'package:get/get.dart';
import '../models/home_data.dart';
import '../repositories/home_repository.dart';
import '../../../core/access/user_session.dart';
import '../../../core/access/access_service.dart';
import '../../../app/app_routes.dart';

enum HomeStatus { loading, ready, empty, error }

class HomeController extends GetxController {
  HomeController(this._repository, {SessionService? session})
    : session = session ?? SessionService();
  final HomeRepository _repository;
  final SessionService session;
  late final access = AccessService(session);
  Worker? _sessionWorker;
  final status = HomeStatus.loading.obs;
  final data = Rxn<HomeData>();
  final isRecording = false.obs;
  final actionError = RxnString();
  final kpiRevision = 0.obs;
  DemoScenario scenario = DemoScenario.populated;
  int _requestId = 0;

  @override
  void onInit() {
    super.onInit();
    _sessionWorker = ever<UserSession?>(session.current, (_) {
      _requestId++;
      data.value = null;
      actionError.value = null;
      status.value = HomeStatus.loading;
      if (session.isAuthenticated) load(demoScenario: DemoScenario.populated);
    });
    load();
  }

  Future<void> load({DemoScenario? demoScenario}) async {
    if (!session.isAuthenticated) {
      data.value = null;
      status.value = HomeStatus.empty;
      return;
    }
    scenario = demoScenario ?? scenario;
    final requestId = ++_requestId;
    actionError.value = null;
    status.value = HomeStatus.loading;
    try {
      final result = await _repository.fetchHome(scenario: scenario);
      if (isClosed || requestId != _requestId) return;
      data.value = result;
      status.value = result == null ? HomeStatus.empty : HomeStatus.ready;
    } catch (_) {
      if (isClosed || requestId != _requestId) return;
      status.value = HomeStatus.error;
    }
  }

  Future<void> restoreDemo() => load(demoScenario: DemoScenario.populated);

  Future<void> logout() async {
    try {
      await session.signOut();
    } finally {
      Get.offAllNamed(AppRoutes.login);
    }
  }

  Future<bool> recordAttendance() async {
    if (isRecording.value || data.value == null) return false;
    isRecording.value = true;
    final revision = session.revision;
    actionError.value = null;
    try {
      final result = await _repository.recordAttendance();
      if (isClosed || session.revision != revision) return false;
      data.value = result;
      return true;
    } catch (_) {
      if (!isClosed && session.revision == revision) {
        actionError.value = 'Chưa ghi nhận được. Vui lòng thử lại.';
      }
      return false;
    } finally {
      if (!isClosed) isRecording.value = false;
    }
  }

  @override
  void onClose() {
    _sessionWorker?.dispose();
    super.onClose();
  }
}
