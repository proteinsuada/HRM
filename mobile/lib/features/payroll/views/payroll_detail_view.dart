import 'package:flutter/material.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../kpi/repositories/kpi_repository.dart';
import '../../sales/repositories/sales_repository.dart' show salesDate;
import '../../sales/views/sales_dialog.dart';
import '../../training/repositories/training_repository.dart' show trainingDate;
import '../repositories/payroll_repository.dart';

class PayrollDetailView extends StatefulWidget {
  const PayrollDetailView({
    super.key,
    required this.uid,
    required this.month,
    this.repository,
  });
  final String uid, month;
  final PayrollRepository? repository;
  @override
  State<PayrollDetailView> createState() => _PayrollDetailViewState();
}

class _PayrollDetailViewState extends State<PayrollDetailView> {
  late final _repo = widget.repository ?? PayrollRepository();
  PayrollStatement? _data;
  String? _error;
  bool _loading = false;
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
      final (_, data) = await _repo.detail(widget.uid, widget.month);
      if (mounted) setState(() => _data = data);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _action(bool reopen) async {
    final s = _data!;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SalesActionDialog(
        title: reopen
            ? 'Mở lại bảng lương'
            : s.isManager
            ? 'Chốt lương quản lý'
            : 'Chốt lương nhân viên',
        message: reopen
            ? 'Bảng lương sẽ được tính lại theo dữ liệu hiện tại. Bản đã chốt được giữ trong lịch sử.'
            : '${s.text('employee_name')} • ${widget.month}\nTổng theo công thức: ${kpiMoney(s.amount('total'))}\n\nLưu cố định chính sách, hệ số, doanh thu và khoản giảm trừ đã dùng để tính lương.',
        requireReason: reopen,
        actionLabel: reopen ? 'Mở lại' : 'Chốt lương',
        onConfirm: (reason) => reopen
            ? _repo.reopen(
                widget.uid,
                widget.month,
                s.text('statement_id'),
                reason,
              )
            : _repo.closeSalary(
                widget.uid,
                widget.month,
                s.text('fingerprint'),
              ),
      ),
    );
    if (mounted) await _load();
  }

  Widget _line(String label, int value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(
      spacing: 8,
      children: [
        Text('$label:'),
        Text(
          kpiMoney(value),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Chi tiết lương'),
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
              if (_data case final s?) ...[
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.text('employee_name'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(s.isManager ? 'Quản lý khu vực' : 'Nhân viên'),
                      Text(s.locationName),
                      Text(
                        'Tháng ${widget.month} • ${s.closed ? 'Đã chốt' : 'Tạm tính'}',
                      ),
                      if (s.text('started_on').isNotEmpty)
                        Text(
                          'Ngày vào làm: ${salesDate(s.text('started_on'))}',
                        ),
                      if (s.data['tenure_months'] != null)
                        Text(
                          'Thâm niên cuối tháng: ${s.amount('tenure_months')} tháng',
                        ),
                      if (s.data['salary_tier_months'] != null)
                        Text(
                          'Bậc lương: từ ${s.amount('salary_tier_months')} tháng',
                        ),
                      const Divider(height: 24),
                      _line('Lương cứng', s.amount('base_salary')),
                      _line('Hoa hồng doanh thu', s.amount('commission')),
                      _line(
                        s.hasPersonalPenalty
                            ? 'Tiền phạt tháng'
                            : 'Giảm trừ đào tạo',
                        s.hasPersonalPenalty
                            ? s.personalPenalty
                            : s.amount('training_deduction'),
                      ),
                      if (s.hasPersonalPenalty &&
                          s.text('penalty_reason').isNotEmpty)
                        Text('Lý do phạt: ${s.text('penalty_reason')}'),
                      const Divider(),
                      Text(
                        'Tổng: ${kpiMoney(s.amount('total'))}',
                        key: const Key('salary-total'),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const Text('Chưa gồm bảo hiểm, thuế và các khoản khác.'),
                      if (s.closed)
                        Text(
                          'Chốt bởi ${s.text('closed_by_name')} • Lần ${s.amount('statement_version')}',
                        ),
                      if (s.data['policy_version'] != null)
                        Text(
                          'Chính sách tháng • Phiên bản ${s.amount('policy_version')}',
                        ),
                    ],
                  ),
                ),
                for (final error in s.errors)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: AppCard(
                      child: Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 20),
                Text(
                  s.isManager ? 'Hoa hồng khu vực' : 'Hoa hồng theo điểm bán',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                _line('Doanh thu đã chốt', s.amount('confirmed_revenue')),
                if (s.isManager && s.data['manager_rate_bps'] != null)
                  Text(
                    '${s.data['shared_manager_rate'] == true ? 'Hệ số quản lý chung' : 'Hệ số quản lý'}: ${payrollRate(s.amount('manager_rate_bps'))}%',
                  ),
                if (s.amount('pending_revenue') > 0)
                  _line('Doanh thu đang chờ chốt', s.amount('pending_revenue')),
                if (s.commissions.isEmpty)
                  const AppCard(
                    child: Text('Chưa có doanh thu đã chốt trong tháng.'),
                  ),
                for (final line in s.commissions)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(line['store_name'] as String),
                          if (!s.isManager)
                            Text(
                              line['grade'] == null
                                  ? 'Chưa phân cấp điểm bán'
                                  : 'Cấp ${line['grade']} • Hệ số ${payrollRate(payrollNumber(line['rate_bps']))}%',
                            ),
                          Text(
                            s.isManager
                                ? 'Doanh thu đã chốt: ${kpiMoney(payrollNumber(line['revenue']))}'
                                : '${kpiMoney(payrollNumber(line['revenue']))} × hệ số = ${kpiMoney(payrollNumber(line['commission']))}',
                          ),
                          Text(
                            '${(line['order_ids'] as List).length} đơn đã chốt',
                          ),
                        ],
                      ),
                    ),
                  ),
                if (!s.hasPersonalPenalty) ...[
                  const SizedBox(height: 20),
                  Text(
                    'Đào tạo đã kết thúc trong tháng',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (s.training.isEmpty)
                    const AppCard(
                      child: Text(
                        'Không có khóa đã kết thúc thuộc danh sách tham gia của nhân viên.',
                      ),
                    ),
                  for (final line in s.training)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(line['title'] as String),
                            Text(
                              'Kết thúc: ${trainingDate(DateTime.tryParse(line['ends_at'] as String))}',
                            ),
                            Text(
                              line['attended'] == true
                                  ? 'Đã xác nhận tham gia'
                                  : 'Chưa được xác nhận tham gia',
                            ),
                            _line('Giảm trừ', payrollNumber(line['deduction'])),
                          ],
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 20),
                if (s.canClose)
                  FilledButton.icon(
                    key: const Key('close-salary'),
                    onPressed: _loading ? null : () => _action(false),
                    icon: const Icon(Icons.lock_outline),
                    label: Text(
                      s.isManager
                          ? 'Chốt lương quản lý'
                          : 'Chốt lương nhân viên',
                    ),
                  ),
                if (s.canReopen)
                  OutlinedButton.icon(
                    key: const Key('reopen-salary'),
                    onPressed: _loading ? null : () => _action(true),
                    icon: const Icon(Icons.lock_open),
                    label: const Text('Mở lại để điều chỉnh'),
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
