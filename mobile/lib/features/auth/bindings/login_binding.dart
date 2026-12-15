import 'package:get/get.dart';
import '../../../core/access/user_session.dart';
import '../controllers/login_controller.dart';
import '../repositories/auth_repository.dart';

class LoginBinding extends Bindings {
  @override
  void dependencies() => Get.lazyPut<LoginController>(
    () =>
        LoginController(Get.find<AuthRepository>(), Get.find<SessionService>()),
  );
}
