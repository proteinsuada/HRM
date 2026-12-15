import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/demo/demo_store.dart';
import '../controllers/request_form_controller.dart';
import '../controllers/requests_controller.dart';
import '../models/employee_request.dart';
import '../repositories/requests_repository.dart';

class RequestsBinding extends Bindings {
  RequestsBinding({required this.approvals});
  final bool approvals;
  @override
  void dependencies() => Get.lazyPut<RequestsController>(
    () => RequestsController(
      Get.find<RequestsRepository>(),
      Get.find<AccessService>(),
      Get.find<DemoStore>(),
      approvals: approvals,
    ),
    tag: approvals ? 'approvals' : 'mine',
  );
}

class RequestFormBinding extends Bindings {
  @override
  void dependencies() {
    final argument = Get.arguments;
    Get.lazyPut<RequestFormController>(
      () => RequestFormController(
        Get.find<RequestsRepository>(),
        Get.find<AccessService>(),
        Get.find<DemoStore>(),
        argument is RequestKind
            ? argument
            : argument is RequestFormArguments
            ? argument.kind
            : null,
        initialDate: argument is RequestFormArguments
            ? argument.initialDate
            : null,
      ),
    );
  }
}
