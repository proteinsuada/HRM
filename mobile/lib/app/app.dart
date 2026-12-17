import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import '../core/theme/app_theme.dart';
import '../core/branding/app_brand.dart';
import '../features/home/bindings/home_binding.dart';
import '../features/home/views/home_view.dart';
import 'app_routes.dart';
import 'app_binding.dart';
import '../core/access/auth_middleware.dart';
import '../core/access/user_session.dart';
import '../features/auth/bindings/login_binding.dart';
import '../features/auth/views/login_view.dart';
import '../features/auth/views/change_password_view.dart';
import '../features/employees/views/employee_management_view.dart';
import '../features/organization/views/organization_view.dart';
import '../features/kpi/views/kpi_view.dart';
import '../features/sales/views/sales_view.dart';
import '../features/sales/views/products_view.dart';
import '../features/sales/views/payroll_revenue_view.dart';
import '../features/payroll/views/payroll_view.dart';
import '../features/reports/views/reports_view.dart';
import '../features/reports/views/report_detail_view.dart';
import '../features/reports/views/report_person_view.dart';
import '../features/training/views/training_view.dart';
import '../features/training/views/training_detail_view.dart';
import '../features/notifications/views/notifications_view.dart';
import '../core/access/access_service.dart';
import '../core/access/permission_middleware.dart';
import '../features/requests/views/create_request_view.dart';
import '../features/requests/views/request_form_view.dart';
import '../features/requests/views/requests_view.dart';
import '../features/requests/views/request_detail_view.dart';
import '../features/requests/bindings/requests_binding.dart';
import '../features/workspace/bindings/workspace_binding.dart';
import '../features/workspace/models/workspace_module.dart';
import '../features/workspace/views/workspace_view.dart';
import '../features/schedule/bindings/schedule_binding.dart';
import '../features/schedule/views/schedule_view.dart';
import '../features/timesheets/bindings/timesheets_binding.dart';
import '../features/timesheets/views/timesheets_view.dart';

class HrmApp extends StatelessWidget {
  const HrmApp({super.key});
  @override
  Widget build(BuildContext context) => GetMaterialApp(
    title: AppBrand.name,
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    locale: const Locale('vi', 'VN'),
    supportedLocales: const [Locale('vi', 'VN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    initialBinding: AppBinding(),
    initialRoute:
        Get.isRegistered<SessionService>() &&
            Get.find<SessionService>().isAuthenticated
        ? AppRoutes.home
        : AppRoutes.login,
    getPages: [
      GetPage(
        name: AppRoutes.reports,
        page: () => const ReportsView(),
        middlewares: [PermissionMiddleware(AppPermission.viewReports)],
      ),
      GetPage(
        name: '${AppRoutes.reports}/:reportId/people/:uid',
        page: () => ReportPersonView(
          reportId: Get.parameters['reportId'] ?? '',
          employeeUid: Get.parameters['uid'] ?? '',
        ),
        middlewares: [PermissionMiddleware(AppPermission.viewReports)],
      ),
      GetPage(
        name: '${AppRoutes.reports}/:reportId',
        page: () =>
            ReportDetailView(reportId: Get.parameters['reportId'] ?? ''),
        middlewares: [PermissionMiddleware(AppPermission.viewReports)],
      ),
      GetPage(
        name: AppRoutes.sales,
        page: () => SalesView(
          initialMonth: DateTime.tryParse('${Get.parameters['month']}-01'),
        ),
        middlewares: [PermissionMiddleware(AppPermission.viewKpi)],
      ),
      GetPage(
        name: AppRoutes.products,
        page: () => const ProductsView(),
        middlewares: [PermissionMiddleware(AppPermission.viewKpi)],
      ),
      GetPage(
        name: AppRoutes.confirmedRevenue,
        page: () => PayrollRevenueView(
          initialMonth: DateTime.tryParse('${Get.parameters['month']}-01'),
        ),
        middlewares: [PermissionMiddleware(AppPermission.viewKpi)],
      ),
      GetPage(
        name: '${AppRoutes.requestDetail}/:requestId',
        page: () =>
            RequestDetailView(requestId: Get.parameters['requestId'] ?? ''),
        middlewares: [AuthMiddleware()],
      ),
      GetPage(
        name: AppRoutes.training,
        page: () => const TrainingView(),
        middlewares: [PermissionMiddleware(AppPermission.viewTraining)],
      ),
      GetPage(
        name: '${AppRoutes.training}/:courseId',
        page: () =>
            TrainingDetailView(courseId: Get.parameters['courseId'] ?? ''),
        middlewares: [PermissionMiddleware(AppPermission.viewTraining)],
      ),
      GetPage(
        name: AppRoutes.notifications,
        page: () => const NotificationsView(),
        middlewares: [AuthMiddleware()],
      ),
      GetPage(
        name: AppRoutes.kpi,
        page: () => const KpiView(),
        middlewares: [PermissionMiddleware(AppPermission.viewKpi)],
      ),
      GetPage(
        name: AppRoutes.changePassword,
        page: () => const ChangePasswordView(),
        middlewares: [AuthMiddleware()],
      ),
      GetPage(
        name: AppRoutes.login,
        page: () => const LoginView(),
        binding: LoginBinding(),
        middlewares: [GuestMiddleware()],
      ),
      GetPage(
        name: AppRoutes.home,
        page: () => const HomeView(),
        binding: HomeBinding(),
        middlewares: [AuthMiddleware()],
      ),
      GetPage(
        name: AppRoutes.accessDenied,
        page: () => const AccessDeniedView(),
        middlewares: [AuthMiddleware()],
      ),
      GetPage(
        name: AppRoutes.createRequest,
        page: () => const CreateRequestView(),
        middlewares: [PermissionMiddleware(AppPermission.createRequests)],
      ),
      GetPage(
        name: AppRoutes.schedule,
        page: () => const ScheduleView(),
        binding: ScheduleBinding(),
        middlewares: [PermissionMiddleware(AppPermission.viewSchedule)],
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
          page: () =>
              !Get.find<SessionService>().allowUserSwitch &&
                  (module == WorkspaceModule.regions ||
                      module == WorkspaceModule.stores)
              ? OrganizationView(regions: module == WorkspaceModule.regions)
              : module == WorkspaceModule.employees &&
                    !Get.find<SessionService>().allowUserSwitch
              ? const EmployeeManagementView()
              : (module == WorkspaceModule.payroll ||
                        module == WorkspaceModule.closePayroll) &&
                    !Get.find<SessionService>().allowUserSwitch
              ? const PayrollView()
              : module == WorkspaceModule.reports &&
                    !Get.find<SessionService>().allowUserSwitch
              ? const ReportsView()
              : module == WorkspaceModule.timesheets
              ? const TimesheetsView()
              : WorkspaceView(module: module),
          binding:
              Get.isRegistered<SessionService>() &&
                  !Get.find<SessionService>().allowUserSwitch &&
                  (module == WorkspaceModule.payroll ||
                      module == WorkspaceModule.reports ||
                      module == WorkspaceModule.closePayroll)
              ? null
              : module == WorkspaceModule.timesheets
              ? TimesheetsBinding()
              : WorkspaceBinding(module),
          middlewares: [PermissionMiddleware(module.permission)],
        ),
    ],
  );
}
