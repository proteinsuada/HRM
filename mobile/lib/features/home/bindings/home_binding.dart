import 'package:get/get.dart';
import '../controllers/home_controller.dart';
import '../repositories/home_repository.dart';
import '../repositories/mock_home_repository.dart';
import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../../core/demo/demo_store.dart';
import '../../requests/repositories/requests_repository.dart';
import '../../workspace/repositories/workspace_repository.dart';

class HomeBinding extends Bindings {
  @override
  void dependencies() {
    if (!Get.isRegistered<SessionService>()) {
      Get.put(SessionService(), permanent: true);
    }
    final session = Get.find<SessionService>();
    if (!Get.isRegistered<AccessService>()) {
      Get.put(AccessService(session), permanent: true);
    }
    if (!Get.isRegistered<DemoStore>()) {
      Get.put(DemoStore(), permanent: true);
    }
    final access = Get.find<AccessService>();
    final store = Get.find<DemoStore>();
    Get.lazyPut<HomeRepository>(
      () => MockHomeRepository(session: session),
      fenix: true,
    );
    Get.lazyPut<RequestsRepository>(
      () => MockRequestsRepository(session, access, store),
      fenix: true,
    );
    Get.lazyPut<WorkspaceRepository>(
      () => MockWorkspaceRepository(session, access, store),
      fenix: true,
    );
    Get.lazyPut<HomeController>(
      () => HomeController(Get.find<HomeRepository>(), session: session),
      fenix: true,
    );
  }
}
