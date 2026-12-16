import 'package:flutter/material.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/month_navigation.dart';
import '../../kpi/repositories/kpi_repository.dart';
import '../repositories/sales_repository.dart';

class PayrollRevenueView extends StatefulWidget {
  const PayrollRevenueView({super.key, this.repository, this.initialMonth});
  final SalesRepository? repository;
  final DateTime? initialMonth;
  @override
  State<PayrollRevenueView> createState() => _PayrollRevenueViewState();
}

class _PayrollRevenueViewState extends State<PayrollRevenueView> {
  late final _repo = widget.repository ?? SalesRepository();
  late DateTime _month = widget.initialMonth ?? salesNow();
  PayrollRevenue? _data;
  bool _loading = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    if (widget.repository == null) _repo.close();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repo.payroll(salesMonth(_month));
      if (mounted) setState(() => _data = data);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _move(int d) {
    if (_loading) return;
    setState(() {
      _month = DateTime(_month.year, _month.month + d);
      _data = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Doanh thu đã chốt')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              MonthNavigation(
                label: 'Tháng ${_month.month}/${_month.year}',
                onPrevious: () => _move(-1),
                onNext: () => _move(1),
              ),
              const SizedBox(height: 16),
              const Text(
                'Tổng hợp các đơn bán đã được quản lý chốt, theo từng nhân viên và điểm bán.',
              ),
              if (_loading) const LinearProgressIndicator(),
              if (_error != null)
                AppCard(
                  child: Column(
                    children: [
                      Text(_error!),
                      TextButton(
                        onPressed: _load,
                        child: const Text('Thử lại'),
                      ),
                    ],
                  ),
                ),
              if (_data != null) ...[
                const SizedBox(height: 16),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Tổng doanh thu đã chốt trong phạm vi của bạn',
                      ),
                      Text(
                        kpiMoney(_data!.total),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ],
                  ),
                ),
                if (_data!.entries.isEmpty)
                  const AppCard(
                    child: Text(
                      'Chưa có doanh thu được xác nhận cho tháng này.',
                    ),
                  ),
                for (final e in _data!.entries)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.name,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(e.storeName),
                          const SizedBox(height: 8),
                          Text(
                            kpiMoney(e.total),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text('${e.orderCount} đơn • ${e.quantity} sản phẩm'),
                          Text('Xác nhận gần nhất: ${e.confirmedBy}'),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
