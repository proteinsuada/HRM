import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import 'request_detail_sheet.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../controllers/requests_controller.dart';
import '../models/employee_request.dart';

class RequestsView extends StatelessWidget {
  const RequestsView({super.key, required this.approvals});
  final bool approvals;
  @override
  Widget build(BuildContext context) {
    final controller = Get.find<RequestsController>(
      tag: approvals ? 'approvals' : 'mine',
    );
    return Scaffold(
      appBar: AppBar(title: Text(approvals ? 'Duyệt đơn' : 'Đơn của tôi')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSpacing.maxContentWidth,
            ),
            child: Obx(() {
              final status = controller.status.value;
              if (status == RequestsStatus.loading) {
                return const Center(child: CircularProgressIndicator());
              }
              if (status == RequestsStatus.forbidden) {
                return const Center(
                  child: Text('Bạn không có quyền duyệt đơn.'),
                );
              }
              if (status == RequestsStatus.error) {
                return AppStateView(
                  title: 'Chưa tải được đơn',
                  message: 'Vui lòng thử lại.',
                  onRetry: controller.load,
                  isError: true,
                  retryLabel: controller.access.session.allowUserSwitch
                      ? 'Tải lại dữ liệu demo'
                      : 'Thử lại',
                );
              }
              final visible = controller.visibleRequests;
              return RefreshIndicator(
                onRefresh: controller.load,
                child: ListView(
                  key: const Key('requests-list'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text(
                      approvals
                          ? 'Phạm vi: ${controller.access.scopeLabel(AppPermission.approveRequests)}'
                          : 'Các đơn do bạn tạo',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Tất cả'),
                          selected: controller.filter.value == null,
                          onSelected: (_) => controller.filter.value = null,
                        ),
                        for (final state in RequestStatus.values)
                          ChoiceChip(
                            label: Text(state.label),
                            selected: controller.filter.value == state,
                            onSelected: (_) => controller.filter.value = state,
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (visible.isEmpty)
                      const AppCard(
                        child: Text('Chưa có đơn trong danh sách này.'),
                      ),
                    for (final request in visible)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: AppCard(
                          padding: EdgeInsets.zero,
                          child: ListTile(
                            contentPadding: const EdgeInsets.all(16),
                            key: Key('request-${request.id}'),
                            title: Text(
                              request.type.title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${request.ownerName} • ${request.regionName}',
                                  ),
                                  if (request.storeName.isNotEmpty)
                                    Text(request.storeName),
                                  Text(
                                    request.draft.kind ==
                                            RequestKind.shiftRegistration
                                        ? 'Đăng ký ${request.draft.shiftDays.length} ngày'
                                        : 'Ngày: ${requestDate(request.draft.date)}',
                                  ),
                                  const SizedBox(height: 8),
                                  RequestStatusText(request.status),
                                ],
                              ),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => _detail(context, controller, request),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  Future<void> _detail(
    BuildContext context,
    RequestsController controller,
    EmployeeRequest request,
  ) {
    controller.actionError.value = null;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
      builder: (_) =>
          RequestDetailSheet(controller: controller, request: request),
    );
  }
}
