import 'package:flutter/material.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/month_navigation.dart';
import '../../kpi/repositories/kpi_repository.dart';
import '../../sales/repositories/sales_repository.dart'
    show salesNow, salesMonth, salesDay, salesDate;
import '../repositories/payroll_repository.dart';

class _TierEditor {
  _TierEditor({int months = 0, int? amount})
    : months = TextEditingController(text: '$months'),
      amount = TextEditingController(text: amount?.toString() ?? '');
  final TextEditingController months, amount;
  void dispose() {
    months.dispose();
    amount.dispose();
  }
}

class _EmployeePenalty {
  _EmployeePenalty(PayrollJson? value, {bool copy = false})
    : amount = TextEditingController(
        text: copy ? '0' : '${value?['penalty'] ?? 0}',
      ),
      reason = TextEditingController(
        text: copy ? '' : value?['penalty_reason'] as String? ?? '',
      );
  final TextEditingController amount, reason;
  void dispose() {
    amount.dispose();
    reason.dispose();
  }
}

class PayrollSettingsView extends StatefulWidget {
  const PayrollSettingsView({super.key, this.repository, this.initialMonth});
  final PayrollRepository? repository;
  final DateTime? initialMonth;
  @override
  State<PayrollSettingsView> createState() => _PayrollSettingsViewState();
}

class _PayrollSettingsViewState extends State<PayrollSettingsView> {
  late final _repo = widget.repository ?? PayrollRepository();
  late DateTime _month = widget.initialMonth ?? salesNow();
  final _rates = {
    for (final grade in ['A', 'B', 'C']) grade: TextEditingController(),
  };
  final _penalties = <String, _EmployeePenalty>{};
  final _tiers = <_TierEditor>[];
  final _grades = <String, String>{};
  PayrollJson? _data;
  List<PayrollJson> _employees = [], _stores = [];
  String? _error, _savingUid;
  bool _loading = false, _saving = false;
  int _version = 0;
  bool get _busy => _loading || _saving || _savingUid != null;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _rates.values) {
      c.dispose();
    }
    for (final t in _tiers) {
      t.dispose();
    }
    for (final value in _penalties.values) {
      value.dispose();
    }
    if (widget.repository == null) _repo.close();
    super.dispose();
  }

  void _populate(PayrollJson? settings, {bool copy = false}) {
    for (final t in _tiers) {
      t.dispose();
    }
    _tiers.clear();
    for (final t in payrollRows(settings?['tiers'])) {
      _tiers.add(
        _TierEditor(
          months: payrollNumber(t['min_months']),
          amount: payrollNumber(t['amount']),
        ),
      );
    }
    if (_tiers.isEmpty) _tiers.add(_TierEditor());
    for (final grade in _rates.keys) {
      _rates[grade]!.text = settings == null
          ? ''
          : payrollRate(payrollNumber(settings['rates'][grade]));
    }
    for (final value in _penalties.values) {
      value.dispose();
    }
    _penalties.clear();
    for (final employee in _employees) {
      final uid = employee['uid'] as String;
      _penalties[uid] = _EmployeePenalty(
        settings?['employees']?[uid] as PayrollJson?,
        copy: copy,
      );
    }
    _grades.clear();
    if (settings != null) {
      final source = Map<String, dynamic>.from(settings['store_grades'] as Map);
      final valid = _stores.map((s) => s['id']).toSet();
      for (final e in source.entries) {
        if (valid.contains(e.key)) _grades[e.key] = e.value as String;
      }
    }
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repo.settings(salesMonth(_month));
      if (mounted) {
        setState(() {
          _data = data;
          _stores = payrollRows(data['stores']);
          _employees = payrollRows(data['employees']);
          _version = payrollNumber(data['policy']?['version']);
          _populate(data['policy']?['settings'] as PayrollJson?);
        });
      }
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _move(int delta) {
    if (_busy) return;
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _data = null;
    });
    _load();
  }

  Future<void> _save() async {
    if (_busy || _data == null) return;
    final tiers = <PayrollJson>[];
    for (final t in _tiers) {
      final months = int.tryParse(t.months.text.trim());
      final amount = parseKpiAmount(t.amount.text);
      if (months == null ||
          months < 0 ||
          months > 1200 ||
          amount == null ||
          amount > 1000000000000000) {
        setState(
          () => _error =
              'Nhập số tháng thâm niên và mức lương hợp lệ cho từng bậc.',
        );
        return;
      }
      tiers.add({'min_months': months, 'amount': amount});
    }
    if (!tiers.any((t) => t['min_months'] == 0) ||
        tiers.map((t) => t['min_months']).toSet().length != tiers.length) {
      setState(
        () => _error =
            'Cần có bậc từ 0 tháng; các mốc thâm niên không được trùng nhau.',
      );
      return;
    }
    final rates = {
      for (final e in _rates.entries) e.key: parsePayrollRate(e.value.text),
    };
    if (rates.values.any((v) => v == null)) {
      setState(
        () => _error = 'Nhập đủ hệ số A/B/C từ 0–100% (tối đa 2 số lẻ).',
      );
      return;
    }
    final employees = <String, PayrollJson>{};
    for (final employee in _employees) {
      final uid = employee['uid'] as String;
      final editor = _penalties[uid]!;
      final amount = parseKpiAmount(editor.amount.text);
      final reason = editor.reason.text.trim();
      if (amount == null || amount > 1000000000000000) {
        setState(
          () => _error = '${employee['name']}: nhập tiền phạt không âm.',
        );
        return;
      }
      if (amount > 0 && reason.length < 5) {
        setState(
          () => _error = '${employee['name']}: cần lý do phạt từ 5 ký tự.',
        );
        return;
      }
      if (amount > 0 || reason.isNotEmpty) {
        employees[uid] = {'penalty': amount, 'penalty_reason': reason};
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _repo.saveSettings({
        'month': salesMonth(_month),
        'expected_version': _version,
        'tiers': tiers,
        'rates': rates,
        'store_grades': _grades,
        'employees': employees,
      });
      if (mounted) {
        setState(() => _saving = false);
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Đã lưu chính sách lương tháng.')),
          );
        }
      }
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _profile(PayrollJson employee) async {
    if (_busy) return;
    final current = DateTime.tryParse(employee['started_on'] as String? ?? '');
    final vn = salesNow();
    final selected = await showDatePicker(
      context: context,
      helpText: 'Ngày bắt đầu làm việc',
      initialDate: current ?? vn,
      firstDate: DateTime(1900),
      lastDate: DateTime(vn.year + 1, 12, 31),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _savingUid = employee['uid'] as String;
      _error = null;
    });
    try {
      await _repo.saveProfile(
        employee['uid'] as String,
        salesDay(selected),
        payrollNumber(employee['version']),
      );
      if (mounted) {
        setState(() {
          employee['started_on'] = salesDay(selected);
          employee['version'] = payrollNumber(employee['version']) + 1;
        });
      }
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _savingUid = null);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label,
    Key key, {
    bool decimal = false,
    int lines = 1,
    int? maxLength,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextField(
      key: key,
      controller: controller,
      enabled: !_busy,
      maxLines: lines,
      maxLength: maxLength,
      keyboardType: lines > 1
          ? TextInputType.multiline
          : TextInputType.numberWithOptions(decimal: decimal),
      decoration: InputDecoration(labelText: label),
    ),
  );
  Widget _policy() => ListView(
    key: const Key('salary-policy-scroll'),
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        _version == 0
            ? 'Tháng này chưa có chính sách lương.'
            : 'Chính sách tháng • Phiên bản $_version',
      ),
      const Text(
        'Thay đổi áp dụng cho bảng lương chưa chốt của tháng đang xem. Bảng lương đã chốt giữ nguyên.',
      ),
      if (_data?['policy']?['requires_review'] == true)
        const Text(
          'Giám đốc cần lưu lại chính sách tháng để áp dụng tiền phạt riêng từng nhân viên.',
        ),
      if (_version == 0 && _data?['previous_policy'] != null)
        TextButton.icon(
          key: const Key('copy-salary-policy'),
          onPressed: _busy
              ? null
              : () => setState(
                  () => _populate(
                    _data!['previous_policy']['settings'] as PayrollJson,
                    copy: true,
                  ),
                ),
          icon: const Icon(Icons.copy_outlined),
          label: const Text('Sao chép chính sách tháng trước'),
        ),
      const SizedBox(height: 20),
      Text(
        'Lương cứng theo thâm niên',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const Text(
        'Tính số tháng thâm niên tại ngày cuối tháng. Áp dụng bậc cao nhất đã đạt.',
      ),
      for (var i = 0; i < _tiers.length; i++)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Bậc ${i + 1}')),
                    if (_tiers.length > 1)
                      IconButton(
                        tooltip: 'Xóa bậc ${i + 1}',
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _tiers.removeAt(i).dispose();
                              }),
                        icon: const Icon(Icons.delete_outline),
                      ),
                  ],
                ),
                _field(
                  _tiers[i].months,
                  'Từ số tháng thâm niên',
                  ValueKey('salary-months-$i'),
                ),
                _field(
                  _tiers[i].amount,
                  'Lương cứng (VND)',
                  ValueKey('salary-base-$i'),
                ),
              ],
            ),
          ),
        ),
      TextButton.icon(
        key: const Key('add-salary-tier'),
        onPressed: _busy || _tiers.length >= 30
            ? null
            : () => setState(() => _tiers.add(_TierEditor())),
        icon: const Icon(Icons.add),
        label: const Text('Thêm bậc lương'),
      ),
      const SizedBox(height: 20),
      Text(
        'Hệ số hoa hồng điểm bán',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const Text('Nhập phần trăm. Ví dụ 2,5 nghĩa là 2,5% doanh thu đã chốt.'),
      for (final grade in _rates.keys)
        _field(
          _rates[grade]!,
          'Cấp $grade (%)',
          ValueKey('salary-rate-$grade'),
          decimal: true,
        ),
      const SizedBox(height: 20),
      const Text(
        'Tiền phạt và lý do được nhập riêng cho từng người tại tab Nhân viên. Mặc định tiền phạt mỗi tháng là 0 đ.',
      ),
      const SizedBox(height: 24),
    ],
  );
  Widget _storesTab() => ListView(
    key: const Key('salary-stores-scroll'),
    padding: const EdgeInsets.all(16),
    children: [
      const Text(
        'Chọn cấp điểm bán áp dụng trong tháng đang xem. Hoa hồng tính riêng theo doanh thu đã chốt tại từng điểm bán.',
      ),
      if (_stores.isEmpty) const AppCard(child: Text('Chưa có điểm bán.')),
      for (final store in _stores)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  store['name'] as String,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(store['region_name'] as String? ?? 'Chưa phân khu vực'),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  key: ValueKey(
                    'salary-grade-${store['id']}-${_grades[store['id']]}',
                  ),
                  initialValue: _grades[store['id']],
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Cấp điểm bán'),
                  items: const [
                    DropdownMenuItem(value: 'A', child: Text('Cấp A')),
                    DropdownMenuItem(value: 'B', child: Text('Cấp B')),
                    DropdownMenuItem(value: 'C', child: Text('Cấp C')),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) {
                          if (v != null) {
                            setState(() => _grades[store['id'] as String] = v);
                          }
                        },
                ),
              ],
            ),
          ),
        ),
    ],
  );
  Widget _staffTab() => ListView(
    key: const Key('salary-staff-scroll'),
    padding: const EdgeInsets.all(16),
    children: [
      const Text(
        'Nhập ngày vào làm để tính thâm niên và tiền phạt riêng cho từng nhân viên trong tháng đang xem. Khoản phạt lớn hơn 0 cần có lý do. Bảng lương đã chốt giữ nguyên.',
      ),
      if (_employees.isEmpty)
        const AppCard(child: Text('Chưa có nhân viên bán hàng.')),
      for (final e in _employees)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e['name'] as String,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(e['store_name'] as String),
                Text(
                  e['started_on'] == null
                      ? 'Chưa nhập ngày vào làm'
                      : 'Ngày vào làm: ${salesDate(e['started_on'] as String)}',
                ),
                TextButton.icon(
                  key: ValueKey('salary-start-${e['uid']}'),
                  onPressed: _busy ? null : () => _profile(e),
                  icon: _savingUid == e['uid']
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.edit_calendar_outlined),
                  label: const Text('Ngày vào làm'),
                ),
                _field(
                  _penalties[e['uid']]!.amount,
                  'Tiền phạt tháng (VND)',
                  ValueKey('employee-salary-penalty-${e['uid']}'),
                ),
                _field(
                  _penalties[e['uid']]!.reason,
                  'Lý do phạt',
                  ValueKey('employee-salary-reason-${e['uid']}'),
                  lines: 3,
                  maxLength: 500,
                ),
              ],
            ),
          ),
        ),
    ],
  );
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: PopScope(
      canPop: !_saving && _savingUid == null,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Cấu hình lương'),
          actions: [
            IconButton(
              tooltip: 'Tải lại',
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Chính sách'),
              Tab(text: 'Cấp điểm bán'),
              Tab(text: 'Nhân viên'),
            ],
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: MonthNavigation(
                    label: 'Tháng ${_month.month}/${_month.year}',
                    onPrevious: () => _move(-1),
                    onNext: () => _move(1),
                  ),
                ),
                if (_loading) const LinearProgressIndicator(),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (_data != null)
                  Expanded(
                    child: TabBarView(
                      children: [_policy(), _storesTab(), _staffTab()],
                    ),
                  ),
                if (!_loading && _data == null && _error != null)
                  TextButton(onPressed: _load, child: const Text('Thử lại')),
              ],
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              key: const Key('save-salary-policy'),
              onPressed: _busy || _data == null ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: Text(_saving ? 'Đang lưu…' : 'Lưu chính sách tháng'),
            ),
          ),
        ),
      ),
    ),
  );
}
