import 'package:get/get.dart';
import '../core/access/access_service.dart';
import '../core/access/user_session.dart';
import '../core/demo/demo_store.dart';
import '../features/auth/repositories/auth_repository.dart';
import '../features/auth/repositories/firebase_auth_repository.dart';
import '../features/home/repositories/home_repository.dart';
import '../features/home/repositories/mock_home_repository.dart';
import '../features/home/repositories/api_home_repository.dart';
import '../features/schedule/repositories/api_schedule_repository.dart';
import '../features/timesheets/repositories/api_timesheets_repository.dart';
import '../features/requests/repositories/requests_repository.dart';
import '../features/requests/repositories/api_requests_repository.dart';
import '../features/workspace/repositories/workspace_repository.dart';
import '../features/schedule/repositories/schedule_repository.dart';
import '../features/timesheets/repositories/timesheets_repository.dart';

class AppBinding extends Bindings {
  @override
  void dependencies() {
    if (!Get.isRegistered<SessionService>()) {
      Get.put(SessionService(), permanent: true);
    }
    final session = Get.find<SessionService>();
    if (!Get.isRegistered<AccessService>()) {
      Get.put(AccessService(session), permanent: true);
    }
    if (!Get.isRegistered<DemoStore>()) Get.put(DemoStore(), permanent: true);
    final access = Get.find<AccessService>();
    final store = Get.find<DemoStore>();
    if (!Get.isRegistered<AuthRepository>()) {
      Get.lazyPut<AuthRepository>(() => FirebaseAuthRepository(), fenix: true);
    }
    if (!Get.isRegistered<HomeRepository>()) {
      Get.put<HomeRepository>(
        session.allowUserSwitch
            ? MockHomeRepository(session: session, store: store)
            : ApiHomeRepository(session),
        permanent: true,
      );
    }
    Get.lazyPut<RequestsRepository>(
      () => session.allowUserSwitch
          ? MockRequestsRepository(session, access, store)
          : ApiRequestsRepository(session, access, store),
      fenix: true,
    );
    Get.lazyPut<WorkspaceRepository>(
      () => MockWorkspaceRepository(session, access, store),
      fenix: true,
    );
    Get.lazyPut<ScheduleRepository>(
      () => session.allowUserSwitch
          ? MockScheduleRepository(session, access, store)
          : ApiScheduleRepository(() => session.current.value!.userId),
      fenix: true,
    );
    Get.lazyPut<TimesheetsRepository>(
      () => session.allowUserSwitch
          ? MockTimesheetsRepository(session, access, store)
          : ApiTimesheetsRepository(),
      fenix: true,
    );
  }
}
