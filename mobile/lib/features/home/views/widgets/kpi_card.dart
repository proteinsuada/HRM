import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/pastel_icon.dart';
import '../../models/home_data.dart';

class KpiCard extends StatelessWidget {
  const KpiCard({super.key, required this.data, required this.onDetails});
  final HomeData data;
  final VoidCallback onDetails;
  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.blueSoft,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      onTap: onDetails,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const PastelIcon(
                  icon: Icons.trending_up_rounded,
                  color: AppColors.primary,
                  background: Colors.white,
                  size: 36,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Mục tiêu tháng này',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.primary,
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: data.sales,
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.6,
                      color: AppColors.primary,
                    ),
                  ),
                  const TextSpan(
                    text: ' đ',
                    style: TextStyle(fontSize: 14, color: AppColors.primary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Mục tiêu ${data.target}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Semantics(
              label: 'Tiến độ KPI',
              value: '${(data.kpiProgress * 100).toStringAsFixed(1)} phần trăm',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: data.kpiProgress,
                  minHeight: 7,
                  backgroundColor: const Color(0xFFD9E5FC),
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              data.kpiHint,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.primary,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
