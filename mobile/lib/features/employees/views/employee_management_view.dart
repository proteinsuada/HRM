import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/access/user_session.dart';
import '../../../core/widgets/app_card.dart';
import '../repositories/employee_repository.dart';
import 'employee_form_view.dart';
import '../../organization/repositories/organization_repository.dart';

class EmployeeManagementView extends StatefulWidget {
  const EmployeeManagementView({
    super.key,
    this.repository,
    this.organizationRepository,
  });
  final EmployeeRepository? repository;
  final OrganizationRepository? organizationRepository;
  @override
  State<EmployeeManagementView> createState() => _EmployeeManagementViewState();
}

class _EmployeeManagementViewState extends State<EmployeeManagementView> {
  late final _repository = widget.repository ?? ApiEmployeeRepository();
  late final _session = Get.find<SessionService>();
  late final Worker _worker;
  final List<EmployeeAccount> _employees = [];
  String? _next, _error;
  String _query = '';
  bool _loading = true, _mutating = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _worker = ever<UserSession?>(_session.current, (_) {
      _generation++;
      if (mounted) {
        setState(() {
          _employees.clear();
          _next = null;
        });
      }
    });
    _load();
  }

  @override
  void dispose() {
    _worker.dispose();
    if (widget.repository == null && _repository is ApiEmployeeRepository) {
      _repository.close();
    }
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (_session.current.value?.isAdmin != true &&
        _session.current.value?.role != UserRole.regionalManager) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Chỉ quản trị viên được quản lý tài khoản nhân viên.';
        });
      }
      return;
    }
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _repository.list(pageToken: more ? _next : null);
      if (!mounted || generation != _generation) return;
      setState(() {
        if (!more) _employees.clear();
        for (final row in page.employees) {
          _employees.removeWhere((e) => e.uid == row.uid);
          _employees.add(row);
        }
        _next = page.nextPageToken;
      });
    } on EmployeeFailure catch (e) {
      if (mounted && generation == _generation) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _create() async {
    if (_mutating || _session.current.value?.isAdmin != true) return;
    final revision = _session.revision;
    String? createdCode;
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => EmployeeFormView(
          organizationRepository: widget.organizationRepository,
          onSubmit: (draft) async {
            if (_session.revision != revision ||
                _session.current.value?.isAdmin != true) {
              throw const EmployeeFailure(
                'Phiên đăng nhập đã thay đổi. Vui lòng đăng nhập lại.',
              );
            }
            final account = await _repository.create(draft);
            createdCode = account.employeeCode;
            if (mounted && _session.revision == revision) {
              setState(() => _employees.insert(0, account));
            }
          },
        ),
      ),
    );
    if (mounted && created == true && _session.revision == revision) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            createdCode?.isNotEmpty == true
                ? 'Đã tạo tài khoản nhân viên • Mã $createdCode'
                : 'Đã tạo tài khoản nhân viên.',
          ),
        ),
      );
    }
  }

  Future<void> _toggle(EmployeeAccount employee) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(employee.enabled ? 'Khóa tài khoản?' : 'Mở lại tài khoản?'),
        content: Text('${employee.name} (${employee.username})'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        _mutating ||
        _session.current.value?.isAdmin != true) {
      return;
    }
    final revision = _session.revision;
    setState(() {
      _mutating = true;
      _error = null;
    });
    try {
      final updated = await _repository.setEnabled(
        employee.uid,
        !employee.enabled,
      );
      if (!mounted || _session.revision != revision) return;
      setState(() {
        final index = _employees.indexWhere((e) => e.uid == employee.uid);
        if (index >= 0) _employees[index] = updated;
      });
    } on EmployeeFailure catch (e) {
      if (mounted && _session.revision == revision) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _edit(EmployeeAccount employee) async {
    if (_mutating || _session.current.value?.isAdmin != true) return;
    final revision = _session.revision;
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => EmployeeFormView(
          existing: employee,
          organizationRepository: widget.organizationRepository,
          onSubmit: (draft) async {
            if (_session.revision != revision ||
                _session.current.value?.isAdmin != true) {
              throw const EmployeeFailure(
                'Phiên đăng nhập đã thay đổi. Vui lòng đăng nhập lại.',
              );
            }
            final updated = await _repository.update(employee.uid, draft);
            if (mounted && _session.revision == revision) {
              setState(() {
                final index = _employees.indexWhere(
                  (e) => e.uid == updated.uid,
                );
                if (index >= 0) _employees[index] = updated;
              });
            }
          },
        ),
      ),
    );
  }

  Future<void> _delete(EmployeeAccount employee) async {
    if (_mutating || _session.current.value?.isAdmin != true) return;
    final revision = _session.revision;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa tài khoản nhân viên?'),
        content: Text(
          'Xóa ${employee.name} (${employee.username})? Tài khoản sẽ không thể đăng nhập và thao tác này không thể hoàn tác.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        _session.revision != revision ||
        _session.current.value?.isAdmin != true) {
      return;
    }
    setState(() {
      _mutating = true;
      _error = null;
    });
    try {
      await _repository.delete(employee.uid);
      if (mounted && _session.revision == revision) {
        setState(() => _employees.removeWhere((e) => e.uid == employee.uid));
      }
    } on EmployeeFailure catch (e) {
      if (mounted && _session.revision == revision) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _employees
        .where(
          (e) => '${e.employeeCode} ${e.name} ${e.username} ${e.location}'
              .toLowerCase()
              .contains(_query.toLowerCase()),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quản lý nhân viên'),
        actions: [
          IconButton(
            tooltip: 'Tải lại',
            onPressed: _loading || _mutating ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: RefreshIndicator(
              onRefresh: () => _load(),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  if (_session.current.value?.isAdmin == true)
                    FilledButton.icon(
                      key: const Key('employee-add'),
                      onPressed:
                          _mutating || _session.current.value?.isAdmin != true
                          ? null
                          : _create,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('Thêm nhân viên'),
                    ),
                  const SizedBox(height: 16),
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Tìm trong danh sách đã tải',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: 20),
                  if (_loading || _mutating) const LinearProgressIndicator(),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (!_loading && _error == null && rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _query.isEmpty
                            ? 'Chưa có tài khoản nhân viên. Nhấn “Thêm nhân viên” để tạo.'
                            : 'Không tìm thấy nhân viên phù hợp.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final employee in rows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              employee.name,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text('Tên đăng nhập: ${employee.username}'),
                            if (employee.employeeCode.isNotEmpty)
                              Text('Mã nhân viên: ${employee.employeeCode}'),
                            Text(
                              employee.role == 'regionalManager'
                                  ? 'Quản lý khu vực'
                                  : 'Nhân viên',
                            ),
                            Text(
                              '${employee.regionName} • ${employee.location}',
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 12,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  employee.enabled
                                      ? 'Đang hoạt động'
                                      : 'Đã khóa',
                                ),
                                if (_session.current.value?.isAdmin ==
                                    true) ...[
                                  TextButton.icon(
                                    key: ValueKey(
                                      'employee-edit-${employee.uid}',
                                    ),
                                    onPressed: _mutating
                                        ? null
                                        : () => _edit(employee),
                                    icon: const Icon(Icons.edit_outlined),
                                    label: const Text('Sửa'),
                                  ),
                                  TextButton.icon(
                                    key: ValueKey(
                                      'employee-delete-${employee.uid}',
                                    ),
                                    onPressed: _mutating
                                        ? null
                                        : () => _delete(employee),
                                    icon: const Icon(Icons.delete_outline),
                                    label: const Text('Xóa'),
                                  ),
                                ],
                                if (_session.current.value?.isAdmin == true)
                                  TextButton.icon(
                                    key: Key('employee-status-${employee.uid}'),
                                    onPressed: _mutating
                                        ? null
                                        : () => _toggle(employee),
                                    icon: Icon(
                                      employee.enabled
                                          ? Icons.lock_outline
                                          : Icons.lock_open,
                                    ),
                                    label: Text(
                                      employee.enabled
                                          ? 'Khóa tài khoản'
                                          : 'Mở lại tài khoản',
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_next != null)
                    TextButton(
                      onPressed: _loading ? null : () => _load(more: true),
                      child: const Text('Tải thêm nhân viên'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
