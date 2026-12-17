import 'package:flutter/material.dart';
import '../repositories/employee_repository.dart';
import '../../organization/repositories/organization_repository.dart';
import '../../organization/views/organization_view.dart';

class EmployeeFormView extends StatefulWidget {
  const EmployeeFormView({
    super.key,
    required this.onSubmit,
    this.organizationRepository,
    this.existing,
  });
  final Future<void> Function(NewEmployee) onSubmit;
  final OrganizationRepository? organizationRepository;
  final EmployeeAccount? existing;
  @override
  State<EmployeeFormView> createState() => _EmployeeFormViewState();
}

class _EmployeeFormViewState extends State<EmployeeFormView> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  late final _organization =
      widget.organizationRepository ?? ApiOrganizationRepository();
  final _storeField = GlobalKey<FormFieldState<String>>();
  final _regionField = GlobalKey<FormFieldState<String>>();
  OrganizationData? _directory;
  String? _region, _store;
  String _role = 'employee';
  bool _loadingOrganization = true;
  bool _busy = false, _obscure = true;
  String? _error;
  bool get _editing => widget.existing != null;
  SalesStore? get _selectedStore =>
      _directory?.stores.where((s) => s.id == _store).firstOrNull;
  @override
  void dispose() {
    for (final c in [_name, _username, _password, _confirm]) {
      c.dispose();
    }
    if (widget.organizationRepository == null &&
        _organization is ApiOrganizationRepository) {
      _organization.close();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _name.text = existing.name;
      _username.text = existing.username;
      _role = existing.role;
      _region = existing.regionId.isEmpty ? null : existing.regionId;
      _store = existing.storeId.isEmpty ? null : existing.storeId;
    }
    _loadOrganization();
  }

  Future<void> _loadOrganization() async {
    setState(() {
      _loadingOrganization = true;
      _error = null;
    });
    try {
      final data = await _organization.load();
      if (mounted) {
        setState(() {
          _directory = data;
          if (!data.regions.any((r) => r.id == _region)) _region = null;
          _regionField.currentState?.didChange(_region);
          if (!data.stores.any(
            (s) => s.id == _store && s.regionId == _region,
          )) {
            _store = null;
            _storeField.currentState?.didChange(null);
          }
          _storeField.currentState?.didChange(_store);
        });
      }
    } on EmployeeFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loadingOrganization = false);
    }
  }

  Future<void> _openOrganization(bool regions) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            OrganizationView(regions: regions, repository: _organization),
      ),
    );
    if (mounted) await _loadOrganization();
  }

  Future<void> _save() async {
    if (_busy || _loadingOrganization || !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSubmit(
        NewEmployee(
          username: _username.text.trim().toLowerCase(),
          name: _name.text.trim(),
          password: _password.text,
          regionId: _region!,
          storeId: _role == 'employee' ? _store : null,
          role: _role,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } on EmployeeFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa thêm được nhân viên. Vui lòng thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Sửa nhân viên' : 'Thêm nhân viên'),
        automaticallyImplyLeading: !_busy,
        actions: [
          IconButton(
            tooltip: 'Tải lại khu vực và điểm bán',
            onPressed: _busy || _loadingOrganization ? null : _loadOrganization,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _editing
                          ? 'Cập nhật thông tin và phân công. Mật khẩu hiện tại được giữ nguyên.'
                          : 'Mã nhân viên được tự động cấp khi tạo tài khoản. Bạn cung cấp tên đăng nhập và mật khẩu ban đầu cho nhân viên sau khi tạo.',
                    ),
                    if (_editing && widget.existing!.employeeCode.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          'Mã nhân viên: ${widget.existing!.employeeCode}',
                        ),
                      ),
                    const SizedBox(height: 20),
                    TextFormField(
                      key: const Key('employee-name'),
                      controller: _name,
                      enabled: !_busy,
                      maxLength: 80,
                      decoration: const InputDecoration(labelText: 'Họ và tên'),
                      validator: (v) => (v?.trim().length ?? 0) < 2
                          ? 'Vui lòng nhập họ và tên.'
                          : null,
                    ),
                    TextFormField(
                      key: const Key('employee-username'),
                      controller: _username,
                      enabled: !_busy,
                      maxLength: 40,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: 'Tên đăng nhập',
                        helperText:
                            '3–40 ký tự: chữ không dấu, số, dấu chấm, gạch dưới hoặc gạch ngang.',
                      ),
                      validator: (v) {
                        final value = v?.trim().toLowerCase() ?? '';
                        if (!RegExp(
                          r'^[a-z0-9][a-z0-9._-]{2,39}$',
                        ).hasMatch(value)) {
                          return 'Tên đăng nhập chưa hợp lệ.';
                        }
                        return value == 'admin'
                            ? 'Tên đăng nhập này dành cho quản trị viên.'
                            : null;
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: const Key('employee-role'),
                      initialValue: _role,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Vai trò'),
                      items: const [
                        DropdownMenuItem(
                          value: 'employee',
                          child: Text('Nhân viên'),
                        ),
                        DropdownMenuItem(
                          value: 'regionalManager',
                          child: Text('Quản lý khu vực'),
                        ),
                      ],
                      onChanged: _busy
                          ? null
                          : (value) => setState(() {
                              _role = value!;
                              _store = null;
                              _storeField.currentState?.didChange(null);
                            }),
                    ),
                    const SizedBox(height: 12),
                    if (_loadingOrganization) const LinearProgressIndicator(),
                    KeyedSubtree(
                      key: const Key('employee-region'),
                      child: DropdownButtonFormField<String>(
                        key: _regionField,
                        initialValue: _region,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Khu vực'),
                        items: (_directory?.regions ?? [])
                            .map(
                              (r) => DropdownMenuItem(
                                value: r.id,
                                child: Text(r.name),
                              ),
                            )
                            .toList(),
                        validator: (v) =>
                            v == null ? 'Vui lòng chọn khu vực.' : null,
                        onChanged: _busy || _loadingOrganization
                            ? null
                            : (value) => setState(() {
                                _region = value;
                                _store = null;
                                _storeField.currentState?.didChange(null);
                              }),
                      ),
                    ),
                    if (!_loadingOrganization &&
                        (_directory?.regions.isEmpty ?? true))
                      TextButton(
                        onPressed: _busy ? null : () => _openOrganization(true),
                        child: const Text(
                          'Tạo khu vực trước khi cấp tài khoản',
                        ),
                      ),
                    if (_role == 'employee') ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: _storeField,
                        initialValue: _store,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Điểm bán',
                        ),
                        items: (_directory?.stores ?? [])
                            .where(
                              (s) => s.regionId == _region && _region != null,
                            )
                            .map(
                              (s) => DropdownMenuItem(
                                value: s.id,
                                child: Text(s.name),
                              ),
                            )
                            .toList(),
                        validator: (v) =>
                            v == null ? 'Vui lòng chọn điểm bán.' : null,
                        onChanged:
                            _busy || _loadingOrganization || _region == null
                            ? null
                            : (v) => setState(() => _store = v),
                      ),
                      if (_selectedStore case final store?)
                        Padding(
                          key: const Key('employee-attendance-location'),
                          padding: const EdgeInsets.only(top: 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.location_on_outlined, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  store.hasAttendanceLocation
                                      ? 'GPS theo điểm bán: ${store.attendanceLocationLabel}'
                                      : 'Điểm bán chưa cấu hình GPS chấm công. Hãy bổ sung tọa độ tại mục Điểm bán.',
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (!_loadingOrganization &&
                          _region != null &&
                          !(_directory?.stores.any(
                                (s) => s.regionId == _region,
                              ) ??
                              false))
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _openOrganization(false),
                          child: const Text('Tạo điểm bán cho khu vực này'),
                        ),
                    ] else ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Quản lý phụ trách tất cả điểm bán trong khu vực đã chọn, kể cả điểm bán được thêm sau này.',
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (!_editing) ...[
                      TextFormField(
                        key: const Key('employee-password'),
                        controller: _password,
                        enabled: !_busy,
                        obscureText: _obscure,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: 'Mật khẩu ban đầu',
                          suffixIcon: IconButton(
                            tooltip: _obscure ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                            onPressed: _busy
                                ? null
                                : () => setState(() => _obscure = !_obscure),
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (v) =>
                            (v?.length ?? 0) < 6 || (v?.length ?? 0) > 128
                            ? 'Mật khẩu cần từ 6 đến 128 ký tự.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        key: const Key('employee-confirm-password'),
                        controller: _confirm,
                        enabled: !_busy,
                        obscureText: _obscure,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          labelText: 'Nhập lại mật khẩu',
                        ),
                        validator: (v) => v != _password.text
                            ? 'Mật khẩu nhập lại chưa khớp.'
                            : null,
                      ),
                    ],
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      key: const Key('employee-create-submit'),
                      onPressed:
                          _busy || _loadingOrganization || _directory == null
                          ? null
                          : _save,
                      icon: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.person_add_alt_1),
                      label: Text(
                        _busy
                            ? 'Đang lưu…'
                            : (_editing
                                  ? 'Lưu thay đổi'
                                  : 'Tạo tài khoản nhân viên'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
