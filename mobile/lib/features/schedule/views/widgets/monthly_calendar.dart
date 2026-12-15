import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../requests/models/employee_request.dart';
import '../../models/month_schedule.dart';

({Color foreground, Color background}) calendarColors(
  CalendarShiftStatus status,
) => switch (status) {
  CalendarShiftStatus.approved => (
    foreground: AppColors.primary,
    background: AppColors.blueSoft,
  ),
  CalendarShiftStatus.pending => (
    foreground: AppColors.orange,
    background: AppColors.orangeSoft,
  ),
  CalendarShiftStatus.fixed => (
    foreground: AppColors.teal,
    background: AppColors.tealSoft,
  ),
};

class MonthlyCalendar extends StatefulWidget {
  const MonthlyCalendar({
    super.key,
    required this.schedule,
    required this.selectedDay,
    required this.today,
    required this.onSelected,
  });
  final MonthSchedule schedule;
  final DateTime selectedDay;
  final DateTime today;
  final ValueChanged<DateTime> onSelected;
  @override
  State<MonthlyCalendar> createState() => _MonthlyCalendarState();
}

class _MonthlyCalendarState extends State<MonthlyCalendar> {
  final _scroll = ScrollController();
  static const _weekdays = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context);
    final dateStyle = Theme.of(context).textTheme.bodyMedium!.copyWith(
      fontSize: 13,
      height: 1.3,
      fontWeight: FontWeight.w600,
    );
    final shiftStyle = dateStyle.copyWith(
      fontSize: 10,
      fontWeight: FontWeight.w500,
    );
    final countStyle = shiftStyle.copyWith(fontSize: 9);
    Size measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: textScale,
      )..layout();
      final size = painter.size;
      painter.dispose();
      return size;
    }

    var minimum = math.max(36.0, measure('31', dateStyle).width + 12);
    for (final label in [
      ..._weekdays,
      ...widget.schedule.shifts.map((shift) => shift.shortLabel),
    ]) {
      minimum = math.max(minimum, measure(label, shiftStyle).width + 12);
    }
    final cellHeight = math.max(
      76.0,
      measure('31', dateStyle).height +
          measure('Ca', shiftStyle).height +
          measure('+1', countStyle).height +
          34,
    );
    final first = widget.schedule.month;
    final offset = first.weekday - 1;
    final days = DateTime(first.year, first.month + 1, 0).day;
    final cells = ((offset + days + 6) ~/ 7) * 7;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(constraints.maxWidth, minimum * 7);
        final scrolls = width > constraints.maxWidth + 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Scrollbar(
              controller: _scroll,
              thumbVisibility: scrolls,
              child: SingleChildScrollView(
                key: const Key('calendar-horizontal-scroll'),
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.only(bottom: scrolls ? 12 : 0),
                child: SizedBox(
                  width: width,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          for (var index = 0; index < 7; index++)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Text(
                                  _weekdays[index],
                                  textAlign: TextAlign.center,
                                  style: shiftStyle.copyWith(
                                    color: index >= 5
                                        ? AppColors.rose
                                        : AppColors.muted,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          mainAxisExtent: cellHeight,
                        ),
                        itemCount: cells,
                        itemBuilder: (context, index) {
                          final number = index - offset + 1;
                          if (number < 1 || number > days) {
                            return const SizedBox.shrink();
                          }
                          final day = DateTime(first.year, first.month, number);
                          final shifts = widget.schedule.onDay(day);
                          final selected = day == widget.selectedDay;
                          final today = day == widget.today;
                          final colors = shifts.isEmpty
                              ? null
                              : calendarColors(shifts.first.status);
                          final description = shifts.isEmpty
                              ? 'Chưa có ca'
                              : shifts
                                    .map(
                                      (shift) =>
                                          '${shift.label}, ${shift.hours}, ${shift.status.label}',
                                    )
                                    .join('; ');
                          return Semantics(
                            label: '${requestDate(day)}, $description',
                            button: true,
                            selected: selected,
                            child: ExcludeSemantics(
                              child: Tooltip(
                                message: '${requestDate(day)} • $description',
                                child: Material(
                                  color: selected
                                      ? AppColors.blueSoft
                                      : Colors.transparent,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    side: BorderSide(
                                      color: selected
                                          ? AppColors.primary
                                          : Colors.transparent,
                                    ),
                                  ),
                                  child: InkWell(
                                    key: Key(
                                      'calendar-day-${day.year}-${day.month}-${day.day}',
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () => widget.onSelected(day),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                        vertical: 4,
                                      ),
                                      child: Column(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: selected
                                                  ? AppColors.primary
                                                  : today
                                                  ? AppColors.blueSoft
                                                  : Colors.transparent,
                                              borderRadius:
                                                  BorderRadius.circular(7),
                                            ),
                                            child: Text(
                                              '$number',
                                              style: dateStyle.copyWith(
                                                color: selected
                                                    ? Colors.white
                                                    : today
                                                    ? AppColors.primary
                                                    : day.weekday >= 6
                                                    ? AppColors.rose
                                                    : AppColors.ink,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          if (shifts.isEmpty)
                                            Text(
                                              '—',
                                              style: shiftStyle.copyWith(
                                                color: AppColors.muted,
                                              ),
                                            )
                                          else
                                            Container(
                                              width: double.infinity,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 2,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: colors!.background,
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                              ),
                                              child: Text(
                                                shifts.first.shortLabel,
                                                textAlign: TextAlign.center,
                                                style: shiftStyle.copyWith(
                                                  color: colors.foreground,
                                                ),
                                              ),
                                            ),
                                          if (shifts.length > 1)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: 2,
                                              ),
                                              child: Text(
                                                '+${shifts.length - 1}',
                                                style: countStyle.copyWith(
                                                  color: AppColors.muted,
                                                ),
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
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (scrolls)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Vuốt ngang để xem đủ tuần.',
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ),
          ],
        );
      },
    );
  }
}
