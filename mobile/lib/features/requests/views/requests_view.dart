import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../controllers/requests_controller.dart';
import '../models/employee_request.dart';
import '../repositories/request_catalog.dart';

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
                                  Text(
                                    'Ngày: ${requestDate(request.draft.date)}',
                                  ),
                                  const SizedBox(height: 8),
                                  _status(request.status),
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

  Widget _status(RequestStatus status) => Text(
    status.label,
    style: TextStyle(
      fontWeight: FontWeight.w600,
      color: switch (status) {
        RequestStatus.pending => AppColors.orange,
        RequestStatus.approved => AppColors.green,
        RequestStatus.rejected => AppColors.rose,
      },
    ),
  );

  Future<void> _detail(
    BuildContext context,
    RequestsController controller,
    EmployeeRequest request,
  ) async {
    final note = TextEditingController();
    controller.actionError.value = null;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
      builder: (sheetContext) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * .9,
        ),
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Obx(() {
                final canReview = controller.canReview(request);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            request.type.title,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Đóng',
                          onPressed: controller.busy.value
                              ? null
                              : () => Navigator.pop(sheetContext),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _status(request.status),
                    const SizedBox(height: 12),
                    Text('Mã đơn: ${request.id}'),
                    Text(
                      'Người tạo: ${request.ownerName} • ${request.regionName}',
                    ),
                    Text(
                      'Ngày: ${requestDate(request.draft.date)}${request.draft.endDate == null ? '' : ' – ${requestDate(request.draft.endDate!)}'}',
                    ),
                    if (request.draft.shiftId != null)
                      Text(
                        'Ca đề nghị: ${RequestCatalog.shifts.firstWhere((shift) => shift.id == request.draft.shiftId).label}',
                      ),
                    if (request.draft.inMinutes != null)
                      Text(
                        'Giờ vào / bắt đầu: ${requestTime(request.draft.inMinutes!)}',
                      ),
                    if (request.draft.outMinutes != null)
                      Text(
                        'Giờ ra / kết thúc: ${requestTime(request.draft.outMinutes!)}',
                      ),
                    const Divider(),
                    Text(request.draft.reason),
                    if (request.reviewedBy != null) ...[
                      const Divider(),
                      Text('Người xử lý: ${request.reviewedBy}'),
                      Text('Thời gian: ${requestDate(request.reviewedAt!)}'),
                      if (request.reviewNote?.isNotEmpty ?? false)
                        Text('Ghi chú: ${request.reviewNote}'),
                    ],
                    if (approvals &&
                        !canReview &&
                        request.status == RequestStatus.pending) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Tài khoản hiện tại không được duyệt đơn này.',
                        style: TextStyle(color: AppColors.muted),
                      ),
                    ],
                    if (canReview) ...[
                      const SizedBox(height: 24),
                      TextField(
                        controller: note,
                        maxLength: 500,
                        maxLines: 3,
                        enabled: !controller.busy.value,
                        decoration: const InputDecoration(
                          labelText: 'Ghi chú / lý do từ chối',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      if (controller.actionError.value != null)
                        Text(
                          controller.actionError.value!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        key: const Key('approve-request'),
                        onPressed: controller.busy.value
                            ? null
                            : () async {
                                final success = await controller.review(
                                  request,
                                  approve: true,
                                  note: note.text,
                                );
                                if (success && sheetContext.mounted) {
                                  Navigator.pop(sheetContext);
                                }
                              },
                        icon: const Icon(Icons.check_rounded),
                        label: Text(
                          controller.busy.value ? 'Đang xử lý…' : 'Duyệt đơn',
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        key: const Key('reject-request'),
                        onPressed: controller.busy.value
                            ? null
                            : () async {
                                final success = await controller.review(
                                  request,
                                  approve: false,
                                  note: note.text,
                                );
                                if (success && sheetContext.mounted) {
                                  Navigator.pop(sheetContext);
                                }
                              },
                        child: const Text('Từ chối đơn'),
                      ),
                    ],
                  ],
                );
              }),
            ),
          ),
        ),
      ),
    );
    note.dispose();
  }
}
