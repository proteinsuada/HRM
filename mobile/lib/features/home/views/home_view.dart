import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/access/user_session.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/branding/app_brand.dart';
import '../../../core/widgets/brand_mark.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../../core/widgets/pastel_icon.dart';
import '../../../core/widgets/section_heading.dart';
import '../controllers/home_controller.dart';
import '../models/home_data.dart';
import '../../../app/app_routes.dart';
import '../../workspace/models/workspace_module.dart';
import 'home_sheets.dart';
import 'widgets/attendance_card.dart';
import 'widgets/feature_grid.dart';
import 'widgets/kpi_card.dart';
import '../../kpi/views/live_kpi_card.dart';
import '../../notifications/views/notifications_view.dart';
import 'widgets/task_list.dart';
import '../../attendance/views/face_reviews_view.dart';
import '../../attendance/views/attendance_management_view.dart';

class HomeView extends GetView<HomeController> {
  const HomeView({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSpacing.maxContentWidth,
          ),
          child: Column(
            children: [
              _header(context),
              Expanded(
                child: Obx(
                  () => switch (controller.status.value) {
                    HomeStatus.loading => const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 16),
                          Text('Đang chuẩn bị ngày làm việc…'),
                        ],
                      ),
                    ),
                    HomeStatus.empty => _centeredState(
                      AppStateView(
                        title: 'Chưa có dữ liệu',
                        message:
                            'Dữ liệu làm việc sẽ xuất hiện tại đây khi được cập nhật.',
                        onRetry: controller.restoreDemo,
                      ),
                    ),
                    HomeStatus.error => _centeredState(
                      AppStateView(
                        title: 'Chưa thể tải trang chủ',
                        message:
                            'Đã xảy ra lỗi tải dữ liệu demo. Vui lòng thử lại.',
                        onRetry: controller.restoreDemo,
                        isError: true,
                      ),
                    ),
                    HomeStatus.ready => _dashboard(
                      context,
                      controller.data.value!,
                    ),
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: Obx(
      () => NavigationBar(
        selectedIndex: 0,
        onDestinationSelected: controller.status.value != HomeStatus.ready
            ? null
            : (index) {
                switch (index) {
                  case 0:
                    break;
                  case 1:
                    _openFeature(
                      context,
                      controller.data.value!.features.firstWhere(
                        (item) => item.feature == HomeFeature.schedule,
                      ),
                    );
                  case 2:
                    _openRequests();
                  case 3:
                    HomeSheets.profile(context, controller);
                }
              },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: AppColors.primary),
            label: 'Trang chủ',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            label: 'Lịch làm',
          ),
          NavigationDestination(
            icon: Icon(Icons.description_outlined),
            label: 'Đơn từ',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            label: 'Cá nhân',
          ),
        ],
      ),
    ),
  );

  void _openRequests() {
    final data = controller.data.value;
    if (data == null) return;
    Get.toNamed(AppRoutes.createRequest);
  }

  Future<void> _openFeature(BuildContext context, FeatureItem item) async {
    if (item.permission != null && !controller.access.can(item.permission!)) {
      Get.toNamed(AppRoutes.accessDenied);
      return;
    }
    final module = switch (item.feature) {
      HomeFeature.regions => WorkspaceModule.regions,
      HomeFeature.stores => WorkspaceModule.stores,
      HomeFeature.employees => WorkspaceModule.employees,
      HomeFeature.assignShifts => WorkspaceModule.shifts,
      HomeFeature.timesheets => WorkspaceModule.timesheets,
      HomeFeature.payroll => WorkspaceModule.payroll,
      HomeFeature.reports => WorkspaceModule.reports,
      HomeFeature.closePayroll => WorkspaceModule.closePayroll,
      _ => null,
    };
    if (module != null) {
      Get.toNamed(module.route);
      return;
    }
    switch (item.feature) {
      case HomeFeature.training:
        if (controller.session.allowUserSwitch) {
          HomeSheets.detail(context, item);
        } else {
          Get.toNamed(AppRoutes.training);
        }
      case HomeFeature.kpi:
        if (controller.session.allowUserSwitch) {
          HomeSheets.detail(context, item);
        } else {
          await Get.toNamed(AppRoutes.kpi);
          if (!controller.isClosed) controller.kpiRevision.value++;
        }
      case HomeFeature.schedule:
        Get.toNamed(AppRoutes.schedule);
      case HomeFeature.approvals:
        Get.toNamed(AppRoutes.approvals);
      case HomeFeature.requests:
        _openRequests();
      case HomeFeature.attendance:
        HomeSheets.attendance(context, controller);
      default:
        HomeSheets.detail(context, item);
    }
  }

  Widget _centeredState(Widget child) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: child,
      ),
    ),
  );

  Widget _header(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
    child: Row(
      children: [
        const BrandMark(size: 32, radius: 10),
        const SizedBox(width: 9),
        const Expanded(
          child: Text(
            AppBrand.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -.5,
            ),
          ),
        ),
        TextButton(
          onPressed: () => HomeSheets.demo(context, controller),
          child: const Text(
            'DEMO',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
        ),
        if (!controller.session.allowUserSwitch) const NotificationBell(),
        if (controller.session.allowUserSwitch)
          Obx(
            () => IconButton(
              tooltip: 'Thông báo',
              onPressed: controller.status.value == HomeStatus.ready
                  ? () => HomeSheets.notifications(context, controller)
                  : null,
              icon: Badge(
                isLabelVisible:
                    controller.status.value == HomeStatus.ready &&
                    (controller.data.value?.notices.isNotEmpty ?? false),
                smallSize: 7,
                backgroundColor: AppColors.rose,
                child: const Icon(Icons.notifications_none_rounded),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _dashboard(BuildContext context, HomeData data) => RefreshIndicator(
    onRefresh: controller.load,
    child: ListView(
      key: const Key('home-scroll'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    data.dateLabel,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Xin chào, ${data.employeeName}!',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Semantics(
              label: 'Mở hồ sơ cá nhân',
              button: true,
              child: Material(
                color: AppColors.blueSoft,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => HomeSheets.profile(context, controller),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Center(
                      child: Text(
                        data.initials,
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '${data.role} • ${controller.session.current.value!.regionName}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 24),
        if (controller.session.allowUserSwitch ||
            controller.session.current.value!.role != UserRole.director)
          AttendanceCard(
            data: data,
            isDemo: controller.session.allowUserSwitch,
            onAttendance: () => HomeSheets.attendance(context, controller),
          )
        else
          OutlinedButton.icon(
            onPressed: () => HomeSheets.attendance(context, controller),
            icon: const Icon(Icons.face_outlined),
            label: const Text('Xác minh khuôn mặt nhân viên'),
          ),
        if (!controller.session.allowUserSwitch &&
            controller.session.current.value!.role == UserRole.regionalManager)
          OutlinedButton.icon(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => const FaceReviewsView()),
            ),
            icon: const Icon(Icons.face_outlined),
            label: const Text('Xác minh khuôn mặt nhân viên'),
          ),
        if (!controller.session.allowUserSwitch &&
            controller.session.current.value!.role == UserRole.director)
          OutlinedButton.icon(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => const AttendanceManagementView(),
              ),
            ),
            icon: const Icon(Icons.business_outlined),
            label: const Text('Văn phòng & lịch quản lý'),
          ),
        const SizedBox(height: 24),
        const SectionHeading(title: 'Tiện ích của bạn'),
        FeatureGrid(
          items: data.features,
          onSelected: (item) => _openFeature(context, item),
        ),
        const SizedBox(height: 24),
        if (controller.session.allowUserSwitch)
          KpiCard(
            data: data,
            onDetails: () => _openFeature(
              context,
              data.features.firstWhere(
                (item) => item.feature == HomeFeature.kpi,
              ),
            ),
          ),
        if (!controller.session.allowUserSwitch)
          LiveKpiCard(
            key: ValueKey(
              'kpi-${controller.session.current.value?.userId}-${controller.kpiRevision.value}',
            ),
            onDetails: () => _openFeature(
              context,
              data.features.firstWhere(
                (item) => item.feature == HomeFeature.kpi,
              ),
            ),
          ),
        const SizedBox(height: 24),
        SectionHeading(
          title: 'Công việc hôm nay',
          action:
              '${data.tasks.where((task) => task.done).length}/${data.tasks.length} hoàn tất',
          onAction: () => HomeSheets.detail(
            context,
            FeatureItem(
              HomeFeature.tasks,
              'Công việc hôm nay',
              'Danh sách công việc minh họa.',
              details: data.tasks
                  .map(
                    (task) =>
                        '${task.done ? '✓' : '○'} ${task.title} • ${task.tag}',
                  )
                  .toList(),
            ),
          ),
        ),
        TaskList(
          items: data.tasks,
          onSelected: (task) => HomeSheets.detail(
            context,
            FeatureItem(
              HomeFeature.tasks,
              task.title,
              task.subtitle,
              details: [
                'Nhóm: ${task.tag}',
                'Trạng thái: ${task.done ? 'Đã hoàn thành' : 'Cần thực hiện'}',
                'Công việc chỉ hiển thị trong bản demo.',
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        SectionHeading(
          title: controller.session.allowUserSwitch
              ? 'Bảng tin nội bộ'
              : 'Thông báo nội bộ',
          action: 'Xem tất cả',
          onAction: () => controller.session.allowUserSwitch
              ? HomeSheets.notifications(context, controller)
              : Get.toNamed(AppRoutes.notifications),
        ),
        if (!controller.session.allowUserSwitch)
          AppCard(
            child: TextButton.icon(
              onPressed: () => Get.toNamed(AppRoutes.notifications),
              icon: const Icon(Icons.notifications_none_rounded),
              label: const Text('Xem thông báo'),
            ),
          ),
        if (controller.session.allowUserSwitch && data.notices.isEmpty)
          const AppCard(child: Text('Chưa có thông báo mới.')),
        for (final notice
            in controller.session.allowUserSwitch
                ? data.notices.take(1)
                : <FeatureItem>[])
          AppCard(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => HomeSheets.detail(context, notice),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const PastelIcon(
                    icon: Icons.campaign_outlined,
                    color: AppColors.orange,
                    background: AppColors.orangeSoft,
                    size: 40,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          notice.title,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          notice.description,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 24),
        const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.science_outlined, size: 14, color: AppColors.muted),
            SizedBox(width: 6),
            Flexible(
              child: Text(
                'Không gian demo • Dữ liệu minh họa',
                style: TextStyle(fontSize: 10, color: AppColors.muted),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
