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
    return detail(
      context,
      FeatureItem(
        HomeFeature.profile,
        'Hồ sơ của bạn',
        data.role,
        details: [
          'Nhân viên demo: ${data.employeeName}',
          'Khu vực: ${controller.session.current.value.regionName}',
          'Lịch làm việc: ${controller.session.current.value.schedule.label}',
          data.store,
          'Ngôn ngữ: Tiếng Việt',
          'Thông tin giả lập • Không kết nối backend',
        ],
      ),
    );
  }

  static Future<void> attendance(
    BuildContext context,
    HomeController controller,
  ) {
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
        Text('Tài khoản demo', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final account in DemoAccounts.visible)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(account.role.label),
            subtitle: Text('${account.name} • ${account.regionName}'),
            trailing: Icon(
              controller.session.current.value.userId == account.userId
                  ? Icons.check_circle_rounded
                  : Icons.chevron_right_rounded,
            ),
            onTap: controller.isRecording.value
                ? null
                : () {
                    Navigator.pop(context);
                    controller.session.switchUser(account);
                  },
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
