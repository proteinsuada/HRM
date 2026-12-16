import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/month_navigation.dart';
import '../../kpi/repositories/kpi_repository.dart';
import '../../sales/repositories/sales_repository.dart'
    show salesMonth, salesNow;
import '../repositories/payroll_repository.dart';
import 'payroll_detail_view.dart';
import 'payroll_settings_view.dart';
import 'manager_payroll_settings_view.dart';

class PayrollView extends StatefulWidget {
  const PayrollView({super.key, this.repository, this.initialMonth});
  final PayrollRepository? repository;
  final DateTime? initialMonth;
  @override
  State<PayrollView> createState() => _PayrollViewState();
}

class _PayrollViewState extends State<PayrollView> {
  late final _repo = widget.repository ?? PayrollRepository();
  late DateTime _month = widget.initialMonth ?? salesNow();
  PayrollPage? _data;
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
      final data = await _repo.load(salesMonth(_month));
      if (mounted) setState(() => _data = data);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _move(int delta) {
    if (_loading) return;
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _data = null;
    });
    _load();
  }

  Future<void> _settings() async {
    await Get.to(
      () => PayrollSettingsView(repository: _repo, initialMonth: _month),
    );
    if (mounted) await _load();
  }

  Future<void> _managerSettings() async {
    await Get.to(
      () => ManagerPayrollSettingsView(repository: _repo, initialMonth: _month),
    );
    if (mounted) await _load();
  }

  Future<void> _detail(PayrollStatement s) async {
    await Get.to(
      () => PayrollDetailView(
        uid: s.uid,
        month: salesMonth(_month),
        repository: _repo,
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Bảng lương'),
      actions: [
        IconButton(
          tooltip: 'Tải lại',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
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
              const SizedBox(height: 12),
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
              if (_data?.role == 'director')
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: FilledButton.icon(
                    key: const Key('payroll-settings'),
                    onPressed: _settings,
                    icon: const Icon(Icons.tune),
                    label: const Text('Cấu hình lương nhân viên'),
                  ),
                ),
              if (_data?.role == 'director')
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: OutlinedButton.icon(
                    key: const Key('manager-payroll-settings'),
                    onPressed: _managerSettings,
                    icon: const Icon(Icons.supervisor_account_outlined),
                    label: const Text('Cấu hình lương quản lý'),
                  ),
                ),
              const AppCard(
                child: Text(
                  'Lương cứng theo thâm niên + hoa hồng doanh thu đã chốt − khoản giảm trừ theo chính sách.\nSố tiền theo công thức nội bộ, chưa gồm bảo hiểm, thuế và các khoản khác.',
                ),
              ),
              if (_data != null && _data!.statements.isEmpty)
                const AppCard(
                  child: Text('Chưa có bảng lương trong phạm vi của bạn.'),
                ),
              for (final s in _data?.statements ?? <PayrollStatement>[])
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: AppCard(
                    child: InkWell(
                      key: ValueKey('salary-${s.uid}'),
                      onTap: () => _detail(s),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  s.text('employee_name'),
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ),
                              const Icon(Icons.chevron_right),
                            ],
                          ),
                          Text(
                            s.isManager
                                ? (_data!.role == 'regionalManager'
                                      ? 'Lương của tôi • Quản lý khu vực'
                                      : 'Quản lý khu vực')
                                : 'Nhân viên',
                          ),
                          Text(s.locationName),
                          const SizedBox(height: 8),
                          Text(
                            kpiMoney(s.amount('total')),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(s.closed ? 'Đã chốt lương' : 'Tạm tính'),
                          if (s.errors.isNotEmpty)
                            Text(
                              s.errors.first,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
