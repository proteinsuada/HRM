import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/pastel_icon.dart';
import '../../models/home_data.dart';

String attendanceLabel(AttendanceStatus status) => switch (status) {
  AttendanceStatus.notStarted => 'Chưa vào ca',
  AttendanceStatus.checkedIn => 'Đang trong ca',
  AttendanceStatus.checkedOut => 'Đã kết thúc ca',
};

class AttendanceCard extends StatelessWidget {
  const AttendanceCard({
    super.key,
    required this.data,
    required this.onAttendance,
    required this.isDemo,
  });
  final HomeData data;
  final VoidCallback onAttendance;
  final bool isDemo;

  @override
  Widget build(BuildContext context) {
    final started = data.attendance != AttendanceStatus.notStarted;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Ca làm hôm nay',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: started ? AppColors.greenSoft : AppColors.orangeSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  attendanceLabel(data.attendance),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: started ? AppColors.green : AppColors.orange,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const PastelIcon(
                icon: Icons.schedule_rounded,
                color: AppColors.primary,
                background: AppColors.blueSoft,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.shift,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data.shiftLabel,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.location_on_outlined,
                size: 17,
                color: AppColors.muted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  data.store,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          const Divider(),
          if (started) ...[
            Text(
              'Vào ca: ${data.checkInTime ?? '—'}${data.checkOutTime == null ? '' : '   •   Ra ca: ${data.checkOutTime}'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('attendance-action'),
              onPressed: onAttendance,
              icon: Icon(
                data.attendance == AttendanceStatus.checkedOut
                    ? Icons.check_circle_outline_rounded
                    : Icons.fingerprint_rounded,
              ),
              label: Text(switch (data.attendance) {
                AttendanceStatus.notStarted => 'Chấm công vào ca',
                AttendanceStatus.checkedIn => 'Chấm công ra ca',
                AttendanceStatus.checkedOut => 'Xem chấm công hôm nay',
              }),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Text(
              isDemo
                  ? 'Chấm công mô phỏng • Không dùng GPS'
                  : 'Xác thực GPS và khuôn mặt',
              style: const TextStyle(fontSize: 10, color: AppColors.muted),
            ),
          ),
        ],
      ),
    );
  }
}
