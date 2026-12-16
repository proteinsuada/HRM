import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../repositories/kpi_repository.dart';

class LiveKpiCard extends StatefulWidget {
  const LiveKpiCard({super.key, required this.onDetails});
  final VoidCallback onDetails;
  @override
  State<LiveKpiCard> createState() => _LiveKpiCardState();
}

class _LiveKpiCardState extends State<LiveKpiCard> {
  final _repository = ApiKpiRepository();
  MonthlyKpi? _data;
  bool _error = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _repository.close();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _error = false);
    final now = DateTime.now();
    try {
      final data = await _repository.load(
        '${now.year}-${now.month.toString().padLeft(2, '0')}',
      );
      if (mounted) setState(() => _data = data);
    } catch (_) {
      if (mounted) setState(() => _error = true);
    }
  }

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.blueSoft,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      onTap: widget.onDetails,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.trending_up_rounded, color: AppColors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'KPI doanh thu tháng này',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.primary),
              ],
            ),
            const SizedBox(height: 16),
            if (_error)
              TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: const Text('Chưa tải được KPI. Thử lại'),
              )
            else if (_data == null)
              const LinearProgressIndicator()
            else ...[
              Text(
                kpiMoney(_data!.revenue),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text('KPI tháng: ${kpiMoney(_data!.total)}'),
              if (_data!.completionPercent != null) ...[
                Text(
                  'Đạt ${_data!.completionPercent!.toStringAsFixed(1)}% KPI tháng',
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: (_data!.revenue / _data!.total)
                      .clamp(0.0, 1.0)
                      .toDouble(),
                  minHeight: 6,
                ),
                const SizedBox(height: 8),
              ],
              Text('Đã chốt: ${kpiMoney(_data!.confirmedRevenue)}'),
              const SizedBox(height: 8),
              Text(
                !_data!.exists
                    ? 'Chưa có KPI tháng này.'
                    : _data!.role == 'employee'
                    ? 'KPI được giao cho bạn.'
                    : 'Đã phân bổ ${kpiMoney(_data!.allocated)} • Còn ${kpiMoney(_data!.remaining)}',
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
