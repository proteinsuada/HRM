import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/demo/demo_store.dart';
import '../controllers/workspace_controller.dart';
import '../models/workspace_module.dart';
import '../repositories/workspace_repository.dart';

class WorkspaceBinding extends Bindings {
  WorkspaceBinding(this.module);
  final WorkspaceModule module;
  @override
  void dependencies() => Get.lazyPut<WorkspaceController>(
    () => WorkspaceController(
      module,
      Get.find<WorkspaceRepository>(),
      Get.find<AccessService>(),
      Get.find<DemoStore>(),
    ),
    tag: module.name,
  );
}
