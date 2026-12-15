import 'package:flutter/material.dart';
import '../../../core/network/hrm_api_client.dart';
import '../repositories/organization_repository.dart';

class OrganizationFormView extends StatefulWidget {
  const OrganizationFormView({
    super.key,
    required this.regions,
    required this.repository,
    required this.directory,
    this.region,
    this.store,
  });
  final bool regions;
  final OrganizationRepository repository;
  final OrganizationData directory;
  final SalesRegion? region;
  final SalesStore? store;
  @override
  State<OrganizationFormView> createState() => _OrganizationFormViewState();
}

class _OrganizationFormViewState extends State<OrganizationFormView> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController(),
      _name = TextEditingController(),
      _address = TextEditingController();
  String? _region, _error;
  bool _busy = false;
  bool get _editing => widget.region != null || widget.store != null;
  @override
  void initState() {
    super.initState();
    _code.text = widget.region?.code ?? widget.store?.code ?? '';
    _name.text = widget.region?.name ?? widget.store?.name ?? '';
    _address.text = widget.store?.address ?? '';
    _region = widget.store?.regionId;
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.region != null) {
        await widget.repository.updateRegion(
          widget.region!.id,
          _code.text.trim(),
          _name.text.trim(),
        );
      } else if (widget.store != null) {
        await widget.repository.updateStore(
          widget.store!.id,
          _code.text.trim(),
          _name.text.trim(),
          _address.text.trim(),
          _region,
        );
      } else if (widget.regions) {
        await widget.repository.createRegion(
          _code.text.trim(),
          _name.text.trim(),
        );
      } else {
        await widget.repository.createStore(
          _code.text.trim(),
          _name.text.trim(),
          _address.text.trim(),
          _region,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa lưu được thông tin. Vui lòng thử lại.');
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
        title: Text(
          _editing
              ? (widget.regions ? 'Sửa khu vực' : 'Sửa điểm bán')
              : (widget.regions ? 'Tạo khu vực' : 'Tạo điểm bán'),
        ),
        automaticallyImplyLeading: !_busy,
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
                    TextFormField(
                      key: const Key('organization-code'),
                      controller: _code,
                      enabled: !_busy && !_editing,
                      maxLength: 30,
                      decoration: InputDecoration(
                        labelText: widget.regions
                            ? 'Mã khu vực'
                            : 'Mã điểm bán',
                        helperText:
                            '2–30 ký tự: chữ không dấu, số, gạch dưới hoặc gạch ngang.',
                      ),
                      validator: (v) =>
                          RegExp(
                            r'^[A-Za-z0-9_-]{2,30}$',
                          ).hasMatch(v?.trim() ?? '')
                          ? null
                          : 'Mã chưa hợp lệ.',
                    ),
                    TextFormField(
                      key: const Key('organization-name'),
                      controller: _name,
                      enabled: !_busy,
                      maxLength: 80,
                      decoration: InputDecoration(
                        labelText: widget.regions
                            ? 'Tên khu vực'
                            : 'Tên điểm bán',
                      ),
                      validator: (v) => (v?.trim().length ?? 0) < 2
                          ? 'Vui lòng nhập tên.'
                          : null,
                    ),
                    if (!widget.regions) ...[
                      TextFormField(
                        key: const Key('organization-address'),
                        controller: _address,
                        enabled: !_busy,
                        maxLength: 160,
                        decoration: const InputDecoration(labelText: 'Địa chỉ'),
                        validator: (v) => (v?.trim().length ?? 0) < 2
                            ? 'Vui lòng nhập địa chỉ.'
                            : null,
                      ),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Khu vực'),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Chưa phân khu vực'),
                          ),
                          ...widget.directory.regions.map(
                            (r) => DropdownMenuItem(
                              value: r.id,
                              child: Text(r.name),
                            ),
                          ),
                        ],
                        initialValue: _region ?? '',
                        onChanged: _busy
                            ? null
                            : (v) => _region = v == '' ? null : v,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Có thể tạo điểm bán trước, sau đó thêm vào khu vực. Điểm bán phải thuộc khu vực trước khi cấp tài khoản nhân viên.',
                      ),
                    ],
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
                    const SizedBox(height: 20),
                    FilledButton(
                      key: const Key('organization-save'),
                      onPressed: _busy ? null : _save,
                      child: Text(_busy ? 'Đang lưu…' : 'Lưu'),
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
