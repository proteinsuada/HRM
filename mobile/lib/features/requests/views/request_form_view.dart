import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../controllers/request_form_controller.dart';
import '../models/employee_request.dart';
import 'shift_registration_fields.dart';

class RequestFormView extends StatefulWidget {
  const RequestFormView({super.key});
  @override
  State<RequestFormView> createState() => _RequestFormViewState();
}

class _RequestFormViewState extends State<RequestFormView> {
  late final controller = Get.find<RequestFormController>();
  final _formKey = GlobalKey<FormState>();
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _date(BuildContext context, {bool end = false}) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: end ? controller.endDate.value : controller.date.value,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected == null) return;
    if (end) {
      controller.endDate.value = selected;
    } else {
      controller.date.value = selected;
      if (controller.endDate.value.isBefore(selected)) {
        controller.endDate.value = selected;
      }
    }
  }

  Future<void> _time(BuildContext context, {required bool isIn}) async {
    final current =
        (isIn ? controller.inMinutes.value : controller.outMinutes.value) ??
        (isIn ? controller.initialInMinutes : controller.initialOutMinutes);
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (selected != null) {
      (isIn ? controller.inMinutes : controller.outMinutes).value =
          selected.hour * 60 + selected.minute;
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final type = controller.type;
    final allowed = controller.canCreate;
    return PopScope(
      canPop: !controller.busy.value,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Quay lại',
            onPressed: controller.busy.value ? null : () => Get.back(),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            type?.title ?? 'Tạo đơn',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSpacing.maxContentWidth,
              ),
              child: !allowed
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('Bạn không có quyền tạo loại đơn này.'),
                      ),
                    )
                  : Form(
                      key: _formKey,
                      child: ListView(
                        key: const Key('request-form-scroll'),
                        padding: const EdgeInsets.all(20),
                        children: [
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  type!.description,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                for (final detail in type.details)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text(
                                      detail,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          AbsorbPointer(
                            absorbing: controller.busy.value,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (controller.isShiftRegistration)
                                  ShiftRegistrationFields(
                                    controller: controller,
                                  ),
                                if (!controller.isShiftRegistration)
                                  _picker(
                                    label: controller.needsEndDate
                                        ? 'Ngày bắt đầu'
                                        : 'Ngày làm việc',
                                    value: requestDate(controller.date.value),
                                    icon: Icons.calendar_today_outlined,
                                    onTap: () => _date(context),
                                  ),
                                if (controller.needsEndDate)
                                  _picker(
                                    label: 'Ngày kết thúc',
                                    value: requestDate(
                                      controller.endDate.value,
                                    ),
                                    icon: Icons.event_outlined,
                                    onTap: () => _date(context, end: true),
                                  ),
                                if (controller.needsShift)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 16),
                                    child: DropdownButtonFormField<String>(
                                      initialValue: controller.shiftId.value,
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                        labelText: 'Ca làm việc mong muốn',
                                        border: OutlineInputBorder(),
                                      ),
                                      items: [
                                        for (final shift in controller.shifts)
                                          DropdownMenuItem(
                                            value: shift.id,
                                            child: Text(
                                              shift.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                      ],
                                      onChanged: (value) =>
                                          controller.shiftId.value = value,
                                      validator: (value) => value == null
                                          ? 'Vui lòng chọn ca làm việc.'
                                          : null,
                                    ),
                                  ),
                                if (controller.kind ==
                                    RequestKind.attendanceCorrection)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 16),
                                    child:
                                        DropdownButtonFormField<CorrectionKind>(
                                          initialValue:
                                              controller.correction.value,
                                          isExpanded: true,
                                          decoration: const InputDecoration(
                                            labelText: 'Loại bổ sung',
                                            border: OutlineInputBorder(),
                                          ),
                                          items: const [
                                            DropdownMenuItem(
                                              value: CorrectionKind.checkIn,
                                              child: Text(
                                                'Quên check in',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            DropdownMenuItem(
                                              value: CorrectionKind.checkOut,
                                              child: Text(
                                                'Quên check out',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            DropdownMenuItem(
                                              value: CorrectionKind.both,
                                              child: Text(
                                                'Quên cả hai',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                          onChanged: (value) {
                                            if (value != null) {
                                              controller.correction.value =
                                                  value;
                                            }
                                          },
                                        ),
                                  ),
                                if (controller.needsInTime)
                                  _picker(
                                    label:
                                        controller.kind == RequestKind.overtime
                                        ? 'Giờ bắt đầu làm thêm'
                                        : 'Giờ check in thực tế',
                                    value: controller.inMinutes.value == null
                                        ? 'Chọn giờ'
                                        : requestTime(
                                            controller.inMinutes.value!,
                                          ),
                                    icon: Icons.schedule_rounded,
                                    onTap: () => _time(context, isIn: true),
                                  ),
                                if (controller.needsOutTime)
                                  _picker(
                                    label:
                                        controller.kind == RequestKind.overtime
                                        ? 'Giờ kết thúc làm thêm'
                                        : 'Giờ check out thực tế',
                                    value: controller.outMinutes.value == null
                                        ? 'Chọn giờ'
                                        : requestTime(
                                            controller.outMinutes.value!,
                                          ),
                                    icon: Icons.schedule_rounded,
                                    onTap: () => _time(context, isIn: false),
                                  ),
                                Text(
                                  'Lịch hiện tại: ${controller.access.session.current.value!.schedule.label} • ${controller.access.session.current.value!.schedule.hours}',
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Địa điểm: ${controller.access.session.current.value!.location}',
                                ),
                                const SizedBox(height: 16),
                                TextFormField(
                                  key: const Key('request-reason'),
                                  controller: _reason,
                                  onChanged: (value) =>
                                      controller.reason = value,
                                  minLines: 3,
                                  maxLines: 6,
                                  maxLength: 500,
                                  decoration: const InputDecoration(
                                    labelText: 'Lý do / nội dung đề nghị',
                                    alignLabelWithHint: true,
                                    border: OutlineInputBorder(),
                                  ),
                                  validator: controller.validateReason,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Đơn được gửi ở trạng thái chờ duyệt. Quản lý khu vực hoặc Giám đốc sẽ xử lý.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.muted,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (controller.error.value != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                controller.error.value!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          FilledButton.icon(
                            key: const Key('submit-request'),
                            onPressed: controller.busy.value
                                ? null
                                : () async {
                                    if (!_formKey.currentState!.validate()) {
                                      return;
                                    }
                                    final result = await controller.submit();
                                    if (result != null && context.mounted) {
                                      Get.offNamed('/requests/mine');
                                    }
                                  },
                            icon: controller.busy.value
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.send_outlined),
                            label: Text(
                              controller.busy.value
                                  ? 'Đang gửi…'
                                  : controller.access.session.allowUserSwitch
                                  ? 'Gửi đơn demo'
                                  : 'Gửi đơn',
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            !controller.access.session.allowUserSwitch
                                ? 'Đơn được lưu và chuyển đến người có quyền duyệt. Bạn có thể theo dõi trạng thái trong Đơn của tôi.'
                                : controller.isShiftRegistration
                                ? 'Dữ liệu chỉ lưu trong phiên chạy. Ca đã được duyệt sẽ hiển thị trong Lịch làm việc.'
                                : 'Dữ liệu chỉ lưu trong phiên chạy. Việc duyệt đơn demo chưa áp dụng thay đổi vào lịch hoặc bảng công.',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  });

  Widget _picker({
    required String label,
    required String value,
    required IconData icon,
    required VoidCallback onTap,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: OutlinedButton(
      onPressed: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                  Text(value),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
