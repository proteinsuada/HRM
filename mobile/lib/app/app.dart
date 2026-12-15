import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import '../core/theme/app_theme.dart';
import '../features/home/bindings/home_binding.dart';
import '../features/home/views/home_view.dart';
import 'app_routes.dart';
import '../core/access/access_service.dart';
import '../core/access/permission_middleware.dart';
import '../features/requests/views/create_request_view.dart';
import '../features/requests/views/request_form_view.dart';
import '../features/requests/views/requests_view.dart';
import '../features/requests/bindings/requests_binding.dart';
import '../features/workspace/bindings/workspace_binding.dart';
import '../features/workspace/models/workspace_module.dart';
import '../features/workspace/views/workspace_view.dart';

class HrmApp extends StatelessWidget {
  const HrmApp({super.key});
  @override
  Widget build(BuildContext context) => GetMaterialApp(
    title: 'HRM • Không gian làm việc',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    locale: const Locale('vi', 'VN'),
    supportedLocales: const [Locale('vi', 'VN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    initialBinding: HomeBinding(),
    initialRoute: AppRoutes.home,
    getPages: [
      GetPage(name: AppRoutes.home, page: () => const HomeView()),
      GetPage(
        name: AppRoutes.accessDenied,
        page: () => const AccessDeniedView(),
      ),
      GetPage(
        name: AppRoutes.createRequest,
        page: () => const CreateRequestView(),
        middlewares: [PermissionMiddleware(AppPermission.createRequests)],
      ),
      GetPage(
        name: AppRoutes.requestForm,
        page: () => RequestFormView(),
        binding: RequestFormBinding(),
        middlewares: [PermissionMiddleware(AppPermission.createRequests)],
      ),
      GetPage(
        name: AppRoutes.myRequests,
        page: () => const RequestsView(approvals: false),
        binding: RequestsBinding(approvals: false),
        middlewares: [PermissionMiddleware(AppPermission.createRequests)],
      ),
      GetPage(
        name: AppRoutes.approvals,
        page: () => const RequestsView(approvals: true),
        binding: RequestsBinding(approvals: true),
        middlewares: [PermissionMiddleware(AppPermission.approveRequests)],
      ),
      for (final module in WorkspaceModule.values)
        GetPage(
          name: module.route,
          page: () => WorkspaceView(module: module),
          binding: WorkspaceBinding(module),
          middlewares: [PermissionMiddleware(module.permission)],
        ),
    ],
  );
}
