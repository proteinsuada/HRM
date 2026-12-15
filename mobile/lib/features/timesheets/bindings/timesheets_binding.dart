import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/demo/demo_store.dart';
import '../controllers/timesheets_controller.dart';
import '../repositories/timesheets_repository.dart';

class TimesheetsBinding extends Bindings {
  @override
  void dependencies() => Get.lazyPut<TimesheetsController>(
    () => TimesheetsController(
      Get.find<TimesheetsRepository>(),
      Get.find<AccessService>(),
      Get.find<DemoStore>(),
    ),
  );
}
