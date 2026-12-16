import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../app/app_routes.dart';
import '../../../core/access/user_session.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/month_navigation.dart';
import '../repositories/kpi_repository.dart';
import 'kpi_amount_dialog.dart';

class KpiView extends StatefulWidget {
  const KpiView({super.key, this.repository, this.initialMonth});
  final KpiRepository? repository;
  final DateTime? initialMonth;
  @override
  State<KpiView> createState() => _KpiViewState();
}

class _KpiViewState extends State<KpiView> {
  late final _repository = widget.repository ?? ApiKpiRepository();
  late final _session = Get.find<SessionService>();
  late final Worker _worker;
  late DateTime _month;
  MonthlyKpi? _data;
  String? _error;
  bool _loading = true, _editing = false;
  int _generation = 0;
  String get _monthKey =>
      '${_month.year.toString().padLeft(4, '0')}-${_month.month.toString().padLeft(2, '0')}';
  @override
  void initState() {
    super.initState();
    final now = widget.initialMonth ?? DateTime.now();
    _month = DateTime(now.year, now.month);
    _worker = ever<UserSession?>(_session.current, (_) {
      if (mounted) {
        _data = null;
        _load();
      }
    });
    _load();
  }

  @override
  void dispose() {
    _worker.dispose();
    if (widget.repository == null && _repository is ApiKpiRepository) {
      _repository.close();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    if (!_session.isAuthenticated) {
      setState(() {
        _data = null;
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repository.load(_monthKey);
      if (mounted && generation == _generation) setState(() => _data = data);
    } on ApiFailure catch (e) {
      if (mounted && generation == _generation) {
        setState(() => _error = e.message);
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error = 'Chưa tải được KPI. Vui lòng thử lại.');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  void _move(int offset) {
    if (_editing) return;
    setState(() {
      _month = DateTime(_month.year, _month.month + offset);
      _data = null;
    });
    _load();
  }

  Future<void> _open(String route) async {
    if (_loading || _editing) return;
    await Get.toNamed('$route?month=$_monthKey');
    if (mounted) await _load();
  }

  Future<void> _edit([KpiRecipient? recipient]) async {
    final data = _data;
    if (_editing || _loading || data == null || data.role == 'employee') return;
    final month = _monthKey;
    final revision = _session.revision;
    final isDirector = data.role == 'director';
    setState(() => _editing = true);
    try {
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => KpiAmountDialog(
          title: recipient == null
              ? 'KPI tổng tháng ${_month.month}/${_month.year}'
              : 'KPI của ${recipient.name}',
          initial: recipient?.amount ?? data.total,
          minimum: recipient?.allocated ?? data.allocated,
          maximum: recipient == null
              ? 1000000000000000
              : (recipient.available
                    ? recipient.amount + data.remaining
                    : recipient.amount),
          onSave: (amount) async {
            if (_session.revision != revision || _monthKey != month) {
              throw const ApiFailure(
                'Phiên làm việc đã thay đổi. Vui lòng tải lại.',
              );
            }
            if (recipient == null) {
              await _repository.setTotal(month, amount);
            } else {
              await _repository.allocate(
                month,
                recipient.uid,
                amount,
                toManager: isDirector,
              );
            }
          },
        ),
      );
      if (mounted && saved == true && _session.revision == revision) {
        await _load();
      }
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Widget _summary(MonthlyKpi data) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          data.role == 'director' ? 'KPI tổng tháng' : 'KPI được giao',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          kpiMoney(data.total),
          key: const Key('kpi-total'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const Divider(height: 28),
        const Text('Doanh thu đã ghi nhận'),
        Text(
          kpiMoney(data.revenue),
          key: const Key('kpi-revenue'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          data.completionPercent == null
              ? 'Chưa có KPI để tính tỷ lệ hoàn thành.'
              : 'Đạt ${data.completionPercent!.toStringAsFixed(1)}% KPI tháng',
          key: const Key('kpi-progress'),
        ),
        if (data.total > 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: LinearProgressIndicator(
              value: (data.revenue / data.total).clamp(0.0, 1.0).toDouble(),
              minHeight: 7,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        Text('Doanh thu đã chốt: ${kpiMoney(data.confirmedRevenue)}'),
        const Text('Doanh thu chưa chốt là số tạm tính.'),
        if (data.role != 'employee') ...[
          const SizedBox(height: 12),
          Text('Đã phân bổ: ${kpiMoney(data.allocated)}'),
          Text(
            'Chưa phân bổ: ${kpiMoney(data.remaining)}',
            key: const Key('kpi-remaining'),
          ),
        ],
        if (!data.exists)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              data.role == 'director'
                  ? 'Chưa đặt KPI tổng cho tháng này.'
                  : 'Bạn chưa được giao KPI trong tháng này.',
            ),
          ),
        if (data.role == 'director') ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('kpi-set-total'),
            onPressed: _editing || _loading ? null : () => _edit(),
            icon: const Icon(Icons.edit_outlined),
            label: Text(data.exists ? 'Sửa KPI tổng' : 'Đặt KPI tổng'),
          ),
        ],
      ],
    ),
  );
  Widget _recipient(KpiRecipient row, MonthlyKpi data) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(row.name, style: Theme.of(context).textTheme.titleMedium),
          Text(data.role == 'director' ? row.regionName : row.storeName),
          const SizedBox(height: 8),
          Text('KPI: ${kpiMoney(row.amount)}'),
          Text(
            'Đã bán: ${kpiMoney(row.revenue)}${row.completionPercent == null ? '' : ' • ${row.completionPercent!.toStringAsFixed(1)}%'}',
          ),
          if (data.role == 'director')
            Text('Đã chia cho nhân viên: ${kpiMoney(row.allocated)}'),
          if (!row.available)
            const Text(
              'Tài khoản không còn đủ điều kiện nhận thêm KPI. Bạn vẫn có thể thu hồi phần chưa chia.',
            ),
          TextButton.icon(
            key: ValueKey('kpi-allocate-${row.uid}'),
            onPressed:
                _loading ||
                    _editing ||
                    !data.exists ||
                    (!row.available && row.amount == 0)
                ? null
                : () => _edit(row),
            icon: const Icon(Icons.edit_outlined),
            label: Text(row.amount > 0 ? 'Điều chỉnh KPI' : 'Giao KPI'),
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final data = _data;
    final groups = <String>{...?data?.recipients.map((r) => r.storeName)};
    return Scaffold(
      appBar: AppBar(
        title: const Text('KPI bán hàng'),
        actions: [
          IconButton(
            tooltip: 'Tải lại',
            onPressed: _editing || _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  MonthNavigation(
                    label: 'Tháng ${_month.month}/${_month.year}',
                    onPrevious: () => _move(-1),
                    onNext: () => _move(1),
                  ),
                  const SizedBox(height: 16),
                  if (_loading) const LinearProgressIndicator(),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (data != null) ...[
                    _summary(data),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _loading || _editing
                              ? null
                              : () => _open(AppRoutes.sales),
                          icon: const Icon(Icons.point_of_sale_outlined),
                          label: Text(
                            data.role == 'employee'
                                ? 'Đơn bán hàng'
                                : 'Doanh thu điểm bán',
                          ),
                        ),
                        if (data.role == 'director')
                          OutlinedButton.icon(
                            onPressed: _loading || _editing
                                ? null
                                : () => _open(AppRoutes.products),
                            icon: const Icon(Icons.inventory_2_outlined),
                            label: const Text('Danh mục sản phẩm'),
                          ),
                        OutlinedButton.icon(
                          onPressed: _loading || _editing
                              ? null
                              : () => _open(AppRoutes.confirmedRevenue),
                          icon: const Icon(Icons.fact_check_outlined),
                          label: const Text('Doanh thu đã chốt'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    if (data.role == 'employee') ...[
                      for (final source in data.sources)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Quản lý giao: ${source.name}'),
                                Text(
                                  '${source.storeName} • ${source.regionName}',
                                ),
                                Text(kpiMoney(source.amount)),
                              ],
                            ),
                          ),
                        ),
                    ] else ...[
                      Text(
                        data.role == 'director'
                            ? 'Phân bổ cho quản lý'
                            : 'Phân bổ cho nhân viên theo điểm bán',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      if (data.recipients.isEmpty)
                        Text(
                          data.role == 'director'
                              ? 'Chưa có quản lý được phân khu vực.'
                              : 'Chưa có nhân viên tại các điểm bán trong khu vực.',
                        ),
                      if (data.role == 'director')
                        ...data.recipients.map((r) => _recipient(r, data)),
                      if (data.role == 'regionalManager')
                        for (final store in groups) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              store,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          ...data.recipients
                              .where((r) => r.storeName == store)
                              .map((r) => _recipient(r, data)),
                        ],
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
