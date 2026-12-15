import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../controllers/workspace_controller.dart';
import '../models/workspace_module.dart';

class WorkspaceView extends StatelessWidget {
  const WorkspaceView({super.key, required this.module});
  final WorkspaceModule module;
  @override
  Widget build(BuildContext context) {
    final controller = Get.find<WorkspaceController>(tag: module.name);
    return Scaffold(
      appBar: AppBar(title: Text(module.title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSpacing.maxContentWidth,
            ),
            child: Obx(() {
              final status = controller.status.value;
              if (status == WorkspaceStatus.loading) {
                return const Center(child: CircularProgressIndicator());
              }
              if (status == WorkspaceStatus.forbidden) {
                return const Center(
                  child: Text('Bạn không có quyền truy cập chức năng này.'),
                );
              }
              if (status == WorkspaceStatus.error) {
                return AppStateView(
                  title: 'Chưa thể tải dữ liệu',
                  message: 'Vui lòng thử lại.',
                  onRetry: controller.load,
                  isError: true,
                );
              }
              if (status == WorkspaceStatus.empty) {
                return AppStateView(
                  title: 'Chưa có dữ liệu',
                  message: 'Không có bản ghi trong phạm vi của bạn.',
                  onRetry: controller.load,
                );
              }
              return RefreshIndicator(
                onRefresh: controller.load,
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text(
                      'Phạm vi: ${controller.access.scopeLabel(module.permission)}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Dữ liệu minh họa theo quyền của tài khoản demo.',
                    ),
                    const SizedBox(height: 20),
                    for (final record in controller.records)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: AppCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                record.title,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                record.subtitle,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const Divider(),
                              for (final line in record.details)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Text(line),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (module == WorkspaceModule.closePayroll) ...[
                      if (controller.error.value != null)
                        Text(
                          controller.error.value!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      FilledButton(
                        onPressed:
                            controller.busy.value ||
                                controller.store.payrollClosed
                            ? null
                            : () async {
                                final confirmed = await showDialog<bool>(
                                  context: context,
                                  builder: (dialogContext) => AlertDialog(
                                    title: const Text('Chốt kỳ lương demo?'),
                                    content: const Text(
                                      'Thao tác chỉ áp dụng cho dữ liệu giả lập trong phiên chạy.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialogContext, false),
                                        child: const Text('Hủy'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(dialogContext, true),
                                        child: const Text('Xác nhận'),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed == true) {
                                  await controller.closePayroll();
                                }
                              },
                        child: Text(
                          controller.busy.value
                              ? 'Đang chốt…'
                              : controller.store.payrollClosed
                              ? 'Đã chốt kỳ lương demo'
                              : 'Chốt kỳ lương demo',
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
