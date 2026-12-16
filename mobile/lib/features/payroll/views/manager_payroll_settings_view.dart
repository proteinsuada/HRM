import 'package:flutter/material.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/month_navigation.dart';
import '../../kpi/repositories/kpi_repository.dart';
import '../../sales/repositories/sales_repository.dart'
    show salesNow, salesMonth, salesDay, salesDate;
import '../repositories/payroll_repository.dart';

class _ManagerTier {
  _ManagerTier(int month, int? salary)
    : months = TextEditingController(text: '$month'),
      amount = TextEditingController(text: salary?.toString() ?? '');
  final TextEditingController months, amount;
  void dispose() {
    months.dispose();
    amount.dispose();
  }
}

class _ManagerEditor {
  _ManagerEditor(this.person, PayrollJson? parameters, {bool copy = false})
    : penalty = TextEditingController(
        text: copy ? '0' : '${parameters?['penalty'] ?? 0}',
      ),
      reason = TextEditingController(
        text: copy ? '' : parameters?['penalty_reason'] as String? ?? '',
      );
  final PayrollJson person;
  final TextEditingController penalty, reason;
  void dispose() {
    penalty.dispose();
    reason.dispose();
  }
}

class ManagerPayrollSettingsView extends StatefulWidget {
  const ManagerPayrollSettingsView({
    super.key,
    this.repository,
    this.initialMonth,
  });
  final PayrollRepository? repository;
  final DateTime? initialMonth;
  @override
  State<ManagerPayrollSettingsView> createState() =>
      _ManagerPayrollSettingsViewState();
}

class _ManagerPayrollSettingsViewState
    extends State<ManagerPayrollSettingsView> {
  late final _repo = widget.repository ?? PayrollRepository();
  late DateTime _month = widget.initialMonth ?? salesNow();
  final _tiers = <_ManagerTier>[];
  final _managers = <_ManagerEditor>[];
  final _search = TextEditingController();
  final _rate = TextEditingController();
  PayrollJson? _data;
  int _version = 0;
  bool _loading = false, _saving = false;
  String? _error, _savingUid;
  bool get _busy => _loading || _saving || _savingUid != null;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final t in _tiers) {
      t.dispose();
    }
    for (final m in _managers) {
      m.dispose();
    }
    _search.dispose();
    _rate.dispose();
    if (widget.repository == null) _repo.close();
    super.dispose();
  }

  void _populate(PayrollJson? settings, {bool copy = false}) {
    for (final t in _tiers) {
      t.dispose();
    }
    for (final m in _managers) {
      m.dispose();
    }
    _tiers.clear();
    _managers.clear();
    _rate.text = settings?['rate_bps'] == null
        ? ''
        : payrollRate(payrollNumber(settings!['rate_bps']));
    for (final t in payrollRows(settings?['tiers'])) {
      _tiers.add(
        _ManagerTier(
          payrollNumber(t['min_months']),
          payrollNumber(t['amount']),
        ),
      );
    }
    if (_tiers.isEmpty) _tiers.add(_ManagerTier(0, null));
    for (final person in payrollRows(_data?['managers'])) {
      final parameters = settings?['managers']?[person['uid']] as PayrollJson?;
      _managers.add(_ManagerEditor(person, parameters, copy: copy));
    }
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repo.managerSettings(salesMonth(_month));
      if (mounted) {
        setState(() {
          _data = data;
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
              'Nhập số tháng thâm niên và mức lương quản lý hợp lệ cho từng bậc.',
        );
        return;
      }
      tiers.add({'min_months': months, 'amount': amount});
    }
    if (!tiers.any((t) => t['min_months'] == 0) ||
        tiers.map((t) => t['min_months']).toSet().length != tiers.length) {
      setState(
        () => _error =
            'Cần bậc từ 0 tháng và các mốc thâm niên không trùng nhau.',
      );
      return;
    }
    final managers = <String, PayrollJson>{};
    final rate = parsePayrollRate(_rate.text);
    if (rate == null) {
      setState(
        () =>
            _error = 'Nhập hệ số hoa hồng chung cho tất cả quản lý từ 0–100%.',
      );
      return;
    }
    for (final m in _managers) {
      final penalty = parseKpiAmount(m.penalty.text);
      final reason = m.reason.text.trim();
      if (penalty == 0 && reason.isEmpty) {
        continue;
      }
      if (penalty == null || penalty > 1000000000000000) {
        setState(
          () => _error = '${m.person['name']}: nhập tiền phạt không âm.',
        );
        return;
      }
      if (penalty > 0 && reason.length < 5) {
        setState(
          () => _error = '${m.person['name']}: cần lý do phạt từ 5 ký tự.',
        );
        return;
      }
      managers[m.person['uid'] as String] = {
        'penalty': penalty,
        'penalty_reason': reason,
      };
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _repo.saveManagerSettings({
        'month': salesMonth(_month),
        'expected_version': _version,
        'tiers': tiers,
        'rate_bps': rate,
        'managers': managers,
      });
      if (mounted) {
        setState(() => _saving = false);
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Đã lưu cấu hình lương quản lý.')),
          );
        }
      }
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _profile(_ManagerEditor manager) async {
    if (_busy) return;
    final person = manager.person;
    final now = salesNow();
    final selected = await showDatePicker(
      context: context,
      helpText: 'Ngày bắt đầu làm việc',
      initialDate:
          DateTime.tryParse(person['started_on'] as String? ?? '') ?? now,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _savingUid = person['uid'] as String;
      _error = null;
    });
    try {
      await _repo.saveProfile(
        person['uid'] as String,
        salesDay(selected),
        payrollNumber(person['version']),
      );
      if (mounted) {
        setState(() {
          person['started_on'] = salesDay(selected);
          person['version'] = payrollNumber(person['version']) + 1;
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
  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final visible = _managers.where(
      (m) => '${m.person['name']} ${m.person['region_name']}'
          .toLowerCase()
          .contains(query),
    );
    return PopScope(
      canPop: !_saving && _savingUid == null,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Cấu hình lương quản lý'),
          actions: [
            IconButton(
              tooltip: 'Tải lại',
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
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
                    child: ListView(
                      key: const Key('manager-salary-scroll'),
                      padding: const EdgeInsets.all(16),
                      children: [
                        const AppCard(
                          child: Text(
                            'Lương quản lý = lương cứng theo thâm niên + tổng doanh thu đã chốt trong khu vực × hệ số quản lý − tiền phạt tháng.\nThay đổi cấu hình áp dụng cho bảng lương chưa chốt của tháng đang xem.',
                          ),
                        ),
                        Text(
                          _version == 0
                              ? 'Tháng này chưa có chính sách lương quản lý.'
                              : 'Chính sách quản lý • Phiên bản $_version',
                        ),
                        if (_data?['policy']?['requires_review'] == true)
                          const Text(
                            'Giám đốc cần chọn và lưu hệ số hoa hồng chung để áp dụng cho tất cả quản lý.',
                          ),
                        if (_version == 0 && _data?['previous_policy'] != null)
                          TextButton.icon(
                            key: const Key('copy-manager-salary'),
                            onPressed: _busy
                                ? null
                                : () => setState(
                                    () => _populate(
                                      _data!['previous_policy']['settings']
                                          as PayrollJson,
                                      copy: true,
                                    ),
                                  ),
                            icon: const Icon(Icons.copy_outlined),
                            label: const Text(
                              'Sao chép bậc lương và hệ số tháng trước',
                            ),
                          ),
                        const SizedBox(height: 16),
                        Text(
                          'Lương cứng theo thâm niên',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Text(
                          'Áp dụng bậc cao nhất đã đạt tại ngày cuối tháng. Các bậc này dùng riêng cho quản lý.',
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
                                              : () => setState(
                                                  () => _tiers
                                                      .removeAt(i)
                                                      .dispose(),
                                                ),
                                          icon: const Icon(
                                            Icons.delete_outline,
                                          ),
                                        ),
                                    ],
                                  ),
                                  _field(
                                    _tiers[i].months,
                                    'Từ số tháng thâm niên',
                                    ValueKey('manager-salary-months-$i'),
                                  ),
                                  _field(
                                    _tiers[i].amount,
                                    'Lương cứng (VND)',
                                    ValueKey('manager-salary-base-$i'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        TextButton.icon(
                          key: const Key('add-manager-salary-tier'),
                          onPressed: _busy || _tiers.length >= 30
                              ? null
                              : () => setState(
                                  () => _tiers.add(_ManagerTier(0, null)),
                                ),
                          icon: const Icon(Icons.add),
                          label: const Text('Thêm bậc lương'),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'Hệ số hoa hồng chung',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        _field(
                          _rate,
                          'Hệ số hoa hồng chung cho tất cả quản lý (%)',
                          const Key('manager-salary-common-rate'),
                          decimal: true,
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'Tiền phạt từng quản lý',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Text(
                          'Cùng một hệ số hoa hồng áp dụng cho tất cả quản lý. Tiền phạt được nhập riêng từng người, từng tháng, kèm lý do. Khi sao chép sang tháng mới, tiền phạt bắt đầu từ 0.',
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const Key('manager-salary-search'),
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Tìm quản lý hoặc khu vực',
                            prefixIcon: Icon(Icons.search),
                          ),
                        ),
                        if (_managers.isEmpty)
                          const AppCard(
                            child: Text('Chưa có tài khoản quản lý khu vực.'),
                          ),
                        if (_managers.isNotEmpty && visible.isEmpty)
                          const AppCard(
                            child: Text('Không có quản lý phù hợp.'),
                          ),
                        for (final m in visible)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: AppCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    m.person['name'] as String,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  Text(
                                    m.person['region_name'] as String? ?? '',
                                  ),
                                  Text(
                                    m.person['started_on'] == null
                                        ? 'Chưa nhập ngày vào làm'
                                        : 'Ngày vào làm: ${salesDate(m.person['started_on'] as String)}',
                                  ),
                                  TextButton.icon(
                                    key: ValueKey(
                                      'manager-salary-start-${m.person['uid']}',
                                    ),
                                    onPressed: _busy ? null : () => _profile(m),
                                    icon: _savingUid == m.person['uid']
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.edit_calendar_outlined,
                                          ),
                                    label: const Text('Ngày vào làm'),
                                  ),
                                  _field(
                                    m.penalty,
                                    'Tiền phạt tháng (VND)',
                                    ValueKey(
                                      'manager-salary-penalty-${m.person['uid']}',
                                    ),
                                  ),
                                  _field(
                                    m.reason,
                                    'Lý do phạt',
                                    ValueKey(
                                      'manager-salary-reason-${m.person['uid']}',
                                    ),
                                    lines: 3,
                                    maxLength: 500,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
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
              key: const Key('save-manager-salary'),
              onPressed: _busy || _data == null ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: Text(_saving ? 'Đang lưu…' : 'Lưu lương quản lý tháng'),
            ),
          ),
        ),
      ),
    );
  }
}
