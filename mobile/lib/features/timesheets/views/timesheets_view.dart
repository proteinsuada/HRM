import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../../core/widgets/month_navigation.dart';
import '../../../core/widgets/pastel_icon.dart';
import '../../requests/models/employee_request.dart';
import '../controllers/timesheets_controller.dart';
import '../models/month_timesheet.dart';

class TimesheetsView extends GetView<TimesheetsController> {
  const TimesheetsView({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Bảng công'),
      leading: IconButton(
        tooltip: 'Quay lại',
        onPressed: () => Get.back(),
        icon: const Icon(Icons.arrow_back_rounded),
      ),
      actions: [
        IconButton(
          tooltip: 'Tháng hiện tại',
          onPressed: controller.currentMonth,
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
            final report = controller.report.value;
            final status = controller.status.value;
            return RefreshIndicator(
              onRefresh: controller.load,
              child: ListView(
                key: const Key('timesheets-scroll'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  MonthNavigation(
                    label: controller.monthLabel,
                    onPrevious: () => controller.moveMonth(-1),
                    onNext: () => controller.moveMonth(1),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Phạm vi: ${controller.access.scopeLabel(AppPermission.viewTimesheets)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  if (status == TimesheetsStatus.loading)
                    const AppCard(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Column(
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 16),
                            Text('Đang tải bảng công…'),
                          ],
                        ),
                      ),
                    ),
                  if (status == TimesheetsStatus.error)
                    AppStateView(
                      title: 'Chưa tải được bảng công',
                      message: 'Vui lòng thử lại.',
                      onRetry: controller.load,
                      isError: true,
                    ),
                  if (status == TimesheetsStatus.forbidden)
                    const AppCard(
                      child: Text('Bạn không có quyền xem bảng công này.'),
                    ),
                  if (report != null) ...[
                    if (report.employees.length > 1) ...[
                      DropdownButtonFormField<String>(
                        key: ValueKey(
                          'timesheet-employee-${report.employeeId ?? 'all'}',
                        ),
                        initialValue: report.employeeId ?? '',
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Nhân viên',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text(
                              'Tất cả nhân viên',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          for (final employee in report.employees)
                            DropdownMenuItem(
                              value: employee.id,
                              child: Text(
                                '${employee.name} • ${employee.regionName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) => controller.selectEmployee(
                          value == '' ? null : value,
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final days = _metric(
                          context,
                          label: 'Ngày làm việc',
                          value: '${report.workedDays}',
                          unit: report.aggregatesPeople ? 'ngày-người' : 'ngày',
                          icon: Icons.calendar_month_outlined,
                          background: AppColors.blueSoft,
                          color: AppColors.primary,
                          valueKey: 'timesheet-worked-days',
                        );
                        final credits = _metric(
                          context,
                          label: 'Tổng số công',
                          value: workCredits(report.totalCreditHundredths),
                          unit: 'công',
                          icon: Icons.task_alt_rounded,
                          background: AppColors.greenSoft,
                          color: AppColors.green,
                          valueKey: 'timesheet-total-credits',
                        );
                        if (constraints.maxWidth < 300 ||
                            MediaQuery.textScalerOf(context).scale(13) > 18) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              days,
                              const SizedBox(height: 12),
                              credits,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: days),
                            const SizedBox(width: 12),
                            Expanded(child: credits),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      report.aggregatesPeople
                          ? 'Ngày làm việc là tổng ngày-người có đủ chấm công trong phạm vi đã chọn.'
                          : 'Ngày làm việc là ngày có đủ check in/out và có thời gian làm trong ca.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _badge(
                          'Thiếu chấm công: ${report.missingDays}',
                          AppColors.orange,
                          AppColors.orangeSoft,
                        ),
                        if (report.reviewDays > 0)
                          _badge(
                            'Cần đối soát: ${report.reviewDays}',
                            AppColors.rose,
                            AppColors.roseSoft,
                          ),
                      ],
                    ),
                    if (report.inProgressDays > 0)
                      _badge(
                        'Đang trong ca: ${report.inProgressDays}',
                        AppColors.primary,
                        AppColors.blueSoft,
                      ),
                    const SizedBox(height: 20),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Cách tính công',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            report.calculationNote,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Chi tiết chấm công',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    if (report.days.isEmpty)
                      const AppCard(
                        child: Text(
                          'Chưa có dữ liệu chấm công trong tháng này.',
                        ),
                      ),
                    for (final day in report.days)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _dayCard(
                          context,
                          day,
                          showEmployee: report.aggregatesPeople,
                        ),
                      ),
                    const SizedBox(height: 12),
                    const Text(
                      'Dữ liệu demo trong phiên chạy; không dùng để chốt lương thực tế.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: AppColors.muted),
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

  Widget _metric(
    BuildContext context, {
    required String label,
    required String value,
    required String unit,
    required IconData icon,
    required Color color,
    required Color background,
    required String valueKey,
  }) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PastelIcon(icon: icon, color: color, background: background, size: 36),
        const SizedBox(height: 14),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 6),
        Text(
          value,
          key: Key(valueKey),
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        Text(unit, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );

  Widget _badge(String label, Color color, Color background) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(label, style: TextStyle(fontSize: 12, color: color)),
  );

  Widget _dayCard(
    BuildContext context,
    TimesheetDay day, {
    required bool showEmployee,
  }) {
    final color = day.status == TimesheetDayStatus.inProgress
        ? AppColors.primary
        : day.status != TimesheetDayStatus.complete
        ? AppColors.rose
        : day.missingMinutes == 0
        ? AppColors.green
        : AppColors.orange;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showEmployee) ...[
            Text(
              '${day.employee.name} • ${day.employee.regionName}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                requestDate(day.date),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '${workCredits(day.creditHundredths)} công',
                style: TextStyle(fontWeight: FontWeight.w700, color: color),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Ca: ${attendanceTime(day.plannedStart)} – ${attendanceTime(day.plannedEnd)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 20,
            runSpacing: 6,
            children: [
              Text('Vào: ${attendanceTime(day.record.checkIn)}'),
              Text('Ra: ${attendanceTime(day.record.checkOut)}'),
            ],
          ),
          if (day.record.checkInLocation != null)
            Text(
              'Vào tại: ${day.record.checkInLocation}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (day.record.checkOutLocation != null)
            Text(
              'Ra tại: ${day.record.checkOutLocation}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          const SizedBox(height: 8),
          Text(
            day.statusLabel,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (day.status == TimesheetDayStatus.complete)
            Text(
              'Trong ca: ${workDuration(day.coveredMinutes)} / ${workDuration(day.plannedMinutes)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (day.issue != null)
            Text(day.issue!, style: Theme.of(context).textTheme.bodySmall),
          if (day.correctionIds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Đã bổ sung theo đơn: ${day.correctionIds.join(', ')}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}
