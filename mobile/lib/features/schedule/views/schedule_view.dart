import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../app/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../../core/widgets/month_navigation.dart';
import '../controllers/schedule_controller.dart';
import '../models/month_schedule.dart';
import '../../requests/models/employee_request.dart';
import 'widgets/monthly_calendar.dart';

class ScheduleView extends GetView<ScheduleController> {
  const ScheduleView({super.key});

  void _register() => Get.toNamed(
    AppRoutes.requestForm,
    arguments: RequestFormArguments(
      RequestKind.shiftRegistration,
      initialDate: controller.selectedDay.value,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'Lịch làm việc',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      leading: IconButton(
        tooltip: 'Quay lại',
        onPressed: () => Get.back(),
        icon: const Icon(Icons.arrow_back_rounded),
      ),
      actions: [
        IconButton(
          tooltip: 'Về hôm nay',
          onPressed: controller.goToToday,
          icon: const Icon(Icons.today_outlined),
        ),
      ],
    ),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSpacing.maxContentWidth,
          ),
          child: Obx(() {
            final data = controller.schedule.value;
            final state = controller.status.value;
            return RefreshIndicator(
              onRefresh: controller.load,
              child: ListView(
                key: const Key('schedule-scroll'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  MonthNavigation(
                    label: controller.monthLabel,
                    onPrevious: () => controller.moveMonth(-1),
                    onNext: () => controller.moveMonth(1),
                  ),
                  const SizedBox(height: 16),
                  if (state == ScheduleStatus.loading)
                    const AppCard(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Column(
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 16),
                            Text('Đang tải lịch làm việc…'),
                          ],
                        ),
                      ),
                    ),
                  if (state == ScheduleStatus.error)
                    AppStateView(
                      title: 'Chưa tải được lịch',
                      message: 'Vui lòng thử lại để xem lịch trong tháng.',
                      onRetry: controller.load,
                      isError: true,
                    ),
                  if (state == ScheduleStatus.forbidden)
                    const AppCard(
                      child: Text('Bạn không có quyền xem lịch này.'),
                    ),
                  if (data != null) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _tag(
                          '${data.confirmedDays} ngày ${data.isFixed ? 'làm việc' : 'đã duyệt'}',
                          data.isFixed
                              ? CalendarShiftStatus.fixed
                              : CalendarShiftStatus.approved,
                        ),
                        if (!data.isFixed)
                          _tag(
                            '${data.pendingDays} ngày chờ duyệt',
                            CalendarShiftStatus.pending,
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    AppCard(
                      padding: const EdgeInsets.all(12),
                      child: MonthlyCalendar(
                        schedule: data,
                        selectedDay: controller.selectedDay.value,
                        today: controller.today,
                        onSelected: controller.selectDay,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      children: [
                        if (data.isFixed)
                          _legend(CalendarShiftStatus.fixed)
                        else ...[
                          _legend(CalendarShiftStatus.approved),
                          _legend(CalendarShiftStatus.pending),
                        ],
                        const Text(
                          '— Chưa có ca',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (state == ScheduleStatus.empty) ...[
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              data.isFixed
                                  ? 'Tháng này chưa có lịch làm việc'
                                  : 'Tháng này chưa có ca đăng ký',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Bạn có thể chọn tháng khác để xem lịch.',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    _dayDetails(context, data),
                    const SizedBox(height: 16),
                    if (!data.isFixed)
                      const Text(
                        'Ca chờ duyệt là lịch dự kiến. Ca chính thức sẽ hiển thị trạng thái Đã duyệt sau khi người quản lý phê duyệt đơn.',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    if (controller.canRegister) ...[
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        key: const Key('schedule-register'),
                        onPressed: _register,
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Đăng ký ca làm việc'),
                      ),
                    ],
                  ],
                ],
              ),
            );
          }),
        ),
      ),
    ),
  );

  Widget _dayDetails(BuildContext context, MonthSchedule data) {
    final shifts = controller.selectedShifts;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Ngày ${requestDate(controller.selectedDay.value)}',
            key: const Key('schedule-selected-date'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          if (shifts.isEmpty)
            Text(
              data.isFixed
                  ? 'Không có lịch cố định trong ngày này.'
                  : 'Chưa có ca đăng ký trong ngày này.',
              style: const TextStyle(color: AppColors.muted),
            ),
          for (final shift in shifts)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                key: Key(
                  'schedule-entry-${shift.requestId ?? 'fixed'}-${shift.date.day}',
                ),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: calendarColors(shift.status).background,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shift.label,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(shift.hours),
                    const SizedBox(height: 8),
                    Text(
                      shift.status.label,
                      style: TextStyle(
                        color: calendarColors(shift.status).foreground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (shift.requestId != null)
                      Text(
                        'Đơn: ${shift.requestId}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tag(String label, CalendarShiftStatus status) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: calendarColors(status).background,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 12,
        color: calendarColors(status).foreground,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
  Widget _legend(CalendarShiftStatus status) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          color: calendarColors(status).foreground,
          shape: BoxShape.circle,
        ),
      ),
      const SizedBox(width: 6),
      Text(
        status.label,
        style: const TextStyle(fontSize: 11, color: AppColors.muted),
      ),
    ],
  );
}
