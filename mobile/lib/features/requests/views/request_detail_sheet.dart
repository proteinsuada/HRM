import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/theme/app_colors.dart';
import '../controllers/requests_controller.dart';
import '../models/employee_request.dart';
import '../repositories/request_catalog.dart';

class RequestStatusText extends StatelessWidget {
  const RequestStatusText(this.status, {super.key});
  final RequestStatus status;
  @override
  Widget build(BuildContext context) => Text(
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
}

class RequestDetailSheet extends StatefulWidget {
  const RequestDetailSheet({
    super.key,
    required this.controller,
    required this.request,
  });
  final RequestsController controller;
  final EmployeeRequest request;
  @override
  State<RequestDetailSheet> createState() => _RequestDetailSheetState();
}

class _RequestDetailSheetState extends State<RequestDetailSheet> {
  final note = TextEditingController();
  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .9,
    ),
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Obx(() {
            final controller = widget.controller;
            // Observe changes while open and drop stale details after account changes.
            controller.store.changes.value;
            final request =
                controller.requests.firstWhereOrNull(
                  (r) => r.id == widget.request.id,
                ) ??
                controller.store.requests[widget.request.id] ??
                widget.request;
            final canRead = controller.approvals
                ? controller.access.allows(
                    AppPermission.approveRequests,
                    ownerId: request.ownerId,
                    regionId: request.regionId,
                  )
                : request.ownerId ==
                      controller.access.session.current.value?.userId;
            if (!canRead) {
              return Column(
                children: [
                  const Text('Bạn không có quyền xem đơn này.'),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Đóng'),
                  ),
                ],
              );
            }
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
                          : () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                RequestStatusText(request.status),
                const SizedBox(height: 12),
                Text('Mã đơn: ${request.id}'),
                Text('Người tạo: ${request.ownerName} • ${request.regionName}'),
                if (request.storeName.isNotEmpty)
                  Text('Điểm bán: ${request.storeName}'),
                if (request.draft.kind == RequestKind.shiftRegistration) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Lịch đăng ký (${request.draft.shiftDays.length} ngày)',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final day in request.draft.shiftDays)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.blueSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              requestDate(day.date),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              RequestCatalog.shifts
                                  .firstWhere(
                                    (shift) => shift.id == day.shiftId,
                                  )
                                  .label,
                            ),
                          ],
                        ),
                      ),
                    ),
                ] else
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
                if (controller.approvals &&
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
                            if (success && context.mounted) {
                              Navigator.pop(context);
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
                            if (success && context.mounted) {
                              Navigator.pop(context);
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
  );
}
