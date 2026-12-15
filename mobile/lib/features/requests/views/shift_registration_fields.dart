import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../controllers/request_form_controller.dart';
import '../models/employee_request.dart';

class ShiftRegistrationFields extends StatelessWidget {
  const ShiftRegistrationFields({super.key, required this.controller});
  final RequestFormController controller;

  Future<void> _pickDay(BuildContext context, {int? index}) async {
    // The dialog may rebuild during its closing animation, after the draft has
    // changed. Keep its selectable dates stable for the lifetime of the dialog.
    final unavailable = controller.shiftDays
        .asMap()
        .entries
        .where((entry) => entry.key != index)
        .map((entry) => requestDay(entry.value.date))
        .toSet();
    final selected = await showDatePicker(
      context: context,
      initialDate: index == null
          ? controller.nextShiftDay
          : controller.shiftDays[index].date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      selectableDayPredicate: (date) => !unavailable.contains(requestDay(date)),
    );
    if (selected == null || !context.mounted) return;
    if (index == null) {
      controller.addShiftDay(selected);
    } else {
      controller.updateShiftDay(index, date: selected);
    }
  }

  @override
  Widget build(BuildContext context) => Obx(
    () => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Lịch đăng ký (${controller.shiftDays.length} ngày)',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: AppSpacing.sm),
        const Text(
          'Thêm từng ngày và chọn ca làm việc tương ứng. Bạn có thể chọn các ngày không liên tiếp.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (controller.shiftDays.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: AppSpacing.lg),
            child: Text('Chưa có ngày đăng ký. Hãy thêm ít nhất một ngày.'),
          ),
        for (var index = 0; index < controller.shiftDays.length; index++)
          _dayCard(context, index, controller.shiftDays[index]),
        if (controller.shiftDaysError.value != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Text(
              controller.shiftDaysError.value!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        OutlinedButton.icon(
          key: const Key('add-shift-day'),
          onPressed: controller.busy.value ? null : () => _pickDay(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Thêm ngày đăng ký'),
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
    ),
  );

  Widget _dayCard(BuildContext context, int index, ShiftRegistrationDay day) {
    final selected = controller.shifts
        .where((shift) => shift.id == day.shiftId)
        .firstOrNull;
    return Padding(
      key: ValueKey(day.date),
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Ngày ${index + 1}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  key: Key('remove-shift-day-$index'),
                  tooltip: 'Xóa ngày ${index + 1}',
                  onPressed: controller.busy.value
                      ? null
                      : () => controller.removeShiftDay(index),
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              key: Key('shift-day-date-$index'),
              onPressed: controller.busy.value
                  ? null
                  : () => _pickDay(context, index: index),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Row(
                  children: [
                    const Icon(Icons.calendar_today_outlined, size: 20),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: Text(requestDate(day.date))),
                    const SizedBox(width: AppSpacing.xs),
                    const Icon(Icons.expand_more_rounded, size: 20),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            DropdownButtonFormField<String>(
              key: Key('shift-day-shift-$index'),
              initialValue: day.shiftId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Ca làm việc',
                border: const OutlineInputBorder(),
                errorMaxLines: 3,
                helperText: selected?.label,
                helperMaxLines: 3,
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
              onChanged: controller.busy.value
                  ? null
                  : (value) {
                      if (value != null) {
                        controller.updateShiftDay(index, shiftId: value);
                      }
                    },
              validator: (value) =>
                  value == null ? 'Chọn ca làm việc cho ngày này.' : null,
            ),
          ],
        ),
      ),
    );
  }
}
