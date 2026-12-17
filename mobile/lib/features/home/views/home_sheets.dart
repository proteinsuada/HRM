import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/pastel_icon.dart';
import '../controllers/home_controller.dart';
import '../models/home_data.dart';
import 'widgets/attendance_card.dart';
import 'widgets/feature_style.dart';
import '../../../core/access/user_session.dart';
import '../../../app/app_routes.dart';
import '../../attendance/views/attendance_view.dart';
import '../../attendance/views/face_reviews_view.dart';

abstract final class HomeSheets {
  static Future<void> _show(BuildContext context, String title, Widget child) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        constraints: const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
        builder: (sheetContext) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * .85,
          ),
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
            ),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: Theme.of(sheetContext).textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Đóng',
                          onPressed: () => Navigator.pop(sheetContext),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    child,
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  static Future<void> detail(BuildContext context, FeatureItem item) {
    final style = styleFor(item.feature);
    return _show(
      context,
      item.title,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PastelIcon(
            icon: style.icon,
            color: style.color,
            background: style.background,
            size: 56,
          ),
          const SizedBox(height: 16),
          Text(item.description),
          for (final line in item.details)
            Padding(padding: const EdgeInsets.only(top: 12), child: Text(line)),
          const SizedBox(height: 24),
          const Text(
            'Nội dung minh họa trong bản demo.',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  static Future<void> notifications(
    BuildContext context,
    HomeController controller,
  ) => _show(
    context,
    'Thông báo',
    Column(
      children: [
        for (final item in controller.data.value!.notices)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const PastelIcon(
              icon: Icons.notifications_none_rounded,
              color: AppColors.orange,
              background: AppColors.orangeSoft,
            ),
            title: Text(
              item.title,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            subtitle: Text(item.description),
            onTap: () => detail(context, item),
          ),
      ],
    ),
  );

  static Future<void> profile(BuildContext context, HomeController controller) {
    final data = controller.data.value!;
    return _show(
      context,
      'Hồ sơ của bạn',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(data.role, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 16),
          Text('Nhân viên demo: ${data.employeeName}'),
          if (controller.session.current.value!.employeeCode.isNotEmpty)
            Text(
              'Mã nhân viên: ${controller.session.current.value!.employeeCode}',
            ),
          Text('Khu vực: ${controller.session.current.value!.regionName}'),
          Text(
            'Lịch làm việc: ${controller.session.current.value!.schedule.label}',
          ),
          Text(data.store),
          const SizedBox(height: 8),
          const Text('Ngôn ngữ: Tiếng Việt'),
          const Divider(),
          if (!controller.session.allowUserSwitch)
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                Get.toNamed(AppRoutes.changePassword);
              },
              icon: const Icon(Icons.password_rounded),
              label: const Text('Đổi mật khẩu'),
            ),
          OutlinedButton.icon(
            key: const Key('logout-action'),
            onPressed: () => _confirmLogout(context, controller),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Đăng xuất'),
          ),
        ],
      ),
    );
  }

  static Future<void> _confirmLogout(
    BuildContext context,
    HomeController controller,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Đăng xuất tài khoản?'),
        content: const Text('Bạn sẽ quay lại màn hình đăng nhập.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      Navigator.pop(context);
      controller.logout();
    }
  }

  static Future<void> attendance(
    BuildContext context,
    HomeController controller,
  ) async {
    if (!controller.session.allowUserSwitch) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              controller.session.current.value?.role != UserRole.director
              ? const AttendanceView()
              : const FaceReviewsView(),
        ),
      );
      await controller.load();
      return;
    }
    controller.actionError.value = null;
    return _show(
      context,
      'Chấm công hôm nay',
      Obx(() {
        final data = controller.data.value;
        if (data == null) return const Text('Đang chuyển tài khoản demo…');
        final finished = data.attendance == AttendanceStatus.checkedOut;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PastelIcon(
              icon: Icons.fingerprint_rounded,
              color: AppColors.primary,
              background: AppColors.blueSoft,
              size: 64,
            ),
            const SizedBox(height: 20),
            Text(
              attendanceLabel(data.attendance),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              '${data.dateLabel}\n${data.shiftLabel} • ${data.shift}\n${data.store}',
            ),
            if (data.checkInTime != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('Vào ca: ${data.checkInTime}'),
              ),
            if (data.checkOutTime != null) Text('Ra ca: ${data.checkOutTime}'),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.blueSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Chế độ mô phỏng: giờ được lấy từ thiết bị, không xác minh GPS/Wi-Fi. Dữ liệu chỉ lưu trong phiên chạy.',
                style: TextStyle(fontSize: 12, color: AppColors.primary),
              ),
            ),
            if (controller.actionError.value != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  controller.actionError.value!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('confirm-attendance'),
                onPressed: controller.isRecording.value
                    ? null
                    : () async {
                        if (finished) {
                          Navigator.pop(context);
                          return;
                        }
                        final success = await controller.recordAttendance();
                        if (success && context.mounted) Navigator.pop(context);
                      },
                icon: controller.isRecording.value
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        finished
                            ? Icons.check_rounded
                            : Icons.fingerprint_rounded,
                      ),
                label: Text(
                  controller.isRecording.value
                      ? 'Đang ghi nhận…'
                      : finished
                      ? 'Đã hiểu'
                      : data.attendance == AttendanceStatus.notStarted
                      ? 'Xác nhận vào ca (demo)'
                      : 'Xác nhận ra ca (demo)',
                ),
              ),
            ),
          ],
        );
      }),
    );
  }

  static Future<void> demo(
    BuildContext context,
    HomeController controller,
  ) => _show(
    context,
    'Trải nghiệm bản demo',
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tài khoản hiện tại',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(controller.session.current.value!.role.label),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(
            Icons.switch_account_outlined,
            color: AppColors.primary,
          ),
          title: const Text('Đổi tài khoản'),
          subtitle: const Text('Đăng xuất và đăng nhập bằng tài khoản khác.'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: controller.isRecording.value
              ? null
              : () => _confirmLogout(context, controller),
        ),
        const Divider(),
        const Text(
          'Dữ liệu giả lập dành cho việc xem và đánh giá giao diện. Chọn trạng thái muốn kiểm tra.',
        ),
        const SizedBox(height: 16),
        for (final option in const [
          (
            DemoScenario.populated,
            Icons.dashboard_outlined,
            'Có dữ liệu',
            'Trang chủ đầy đủ; có bước tải dữ liệu.',
          ),
          (
            DemoScenario.empty,
            Icons.inbox_outlined,
            'Trạng thái rỗng',
            'Khi chưa có dữ liệu trang chủ.',
          ),
          (
            DemoScenario.error,
            Icons.cloud_off_outlined,
            'Trạng thái lỗi',
            'Mô phỏng lỗi tải và thao tác thử lại.',
          ),
        ])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(option.$2, color: AppColors.primary),
            title: Text(option.$3),
            subtitle: Text(option.$4),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () {
              Navigator.pop(context);
              controller.load(demoScenario: option.$1);
            },
          ),
      ],
    ),
  );
}
