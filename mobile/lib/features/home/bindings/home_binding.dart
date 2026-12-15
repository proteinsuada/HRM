import 'package:get/get.dart';
import '../../../core/access/user_session.dart';
import '../controllers/home_controller.dart';
import '../repositories/home_repository.dart';

class HomeBinding extends Bindings {
  @override
  void dependencies() => Get.lazyPut<HomeController>(
    () => HomeController(
      Get.find<HomeRepository>(),
      session: Get.find<SessionService>(),
    ),
    fenix: true,
  );
}
