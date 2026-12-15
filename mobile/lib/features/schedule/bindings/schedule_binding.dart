import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/demo/demo_store.dart';
import '../controllers/schedule_controller.dart';
import '../repositories/schedule_repository.dart';

class ScheduleBinding extends Bindings {
  @override
  void dependencies() => Get.lazyPut<ScheduleController>(
    () => ScheduleController(
      Get.find<ScheduleRepository>(),
      Get.find<AccessService>(),
      Get.find<DemoStore>(),
    ),
  );
}
