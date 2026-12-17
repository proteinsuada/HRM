import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../organization/views/store_location_picker_view.dart';
import '../repositories/attendance_management_repository.dart';

class OfficeFormView extends StatefulWidget {
  const OfficeFormView({
    super.key,
    required this.repository,
    required this.managers,
    this.office,
  });
  final AttendanceManagementRepository repository;
  final List<Map<String, dynamic>> managers;
  final Map<String, dynamic>? office;
  @override
  State<OfficeFormView> createState() => _OfficeFormViewState();
}

class _OfficeFormViewState extends State<OfficeFormView> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController(),
      _name = TextEditingController(),
      _address = TextEditingController(),
      _lat = TextEditingController(),
      _lon = TextEditingController(),
      _radius = TextEditingController();
  final _managers = <String>{};
  bool _busy = false, _enabled = true;
  String? _error;
  @override
  void initState() {
    super.initState();
    final office = widget.office;
    _code.text = office?['code'] as String? ?? '';
    _name.text = office?['name'] as String? ?? '';
    _address.text = office?['address'] as String? ?? '';
    _lat.text = office?['latitude']?.toString() ?? '';
    _lon.text = office?['longitude']?.toString() ?? '';
    _radius.text = (office?['attendance_radius_meters'] ?? 100).toString();
    _enabled = office?['enabled'] as bool? ?? true;
    final valid = widget.managers.map((m) => m['uid'] as String).toSet();
    _managers.addAll(
      (office?['manager_ids'] as List? ?? []).cast<String>().where(
        valid.contains,
      ),
    );
  }

  @override
  void dispose() {
    for (final c in [_code, _name, _address, _lat, _lon, _radius]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _number(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.'));
  String? _coordinate(String? raw, double limit) {
    final value = _number(raw ?? '');
    return value == null || !value.isFinite || value.abs() > limit
        ? 'Tọa độ chưa hợp lệ.'
        : null;
  }

  Future<void> _map() async {
    final lat = _number(_lat.text),
        lon = _number(_lon.text),
        radius = int.tryParse(_radius.text);
    final point = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(
        builder: (_) => StoreLocationPickerView(
          initialLocation:
              lat != null &&
                  lon != null &&
                  lat.isFinite &&
                  lon.isFinite &&
                  lat.abs() <= 90 &&
                  lon.abs() <= 180
              ? LatLng(lat, lon)
              : null,
          initialQuery: _address.text.trim(),
          radiusMeters: radius != null && radius >= 1 && radius <= 1000
              ? radius
              : 100,
          locationLabel: 'văn phòng',
        ),
      ),
    );
    if (point != null && mounted) {
      setState(() {
        _lat.text = point.latitude.toString();
        _lon.text = point.longitude.toString();
      });
    }
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.saveOffice({
        'code': _code.text.trim(),
        'name': _name.text.trim(),
        'address': _address.text.trim(),
        'latitude': _number(_lat.text),
        'longitude': _number(_lon.text),
        'attendance_radius_meters': int.parse(_radius.text.trim()),
        'manager_ids': _managers.toList()..sort(),
        'enabled': _enabled,
        'expected_revision': widget.office?['revision'] ?? 0,
      }, id: widget.office?['id'] as String?);
      if (mounted) Navigator.pop(context, true);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.office == null ? 'Tạo văn phòng' : 'Sửa văn phòng'),
        automaticallyImplyLeading: !_busy,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    key: const Key('office-code'),
                    controller: _code,
                    enabled: !_busy && widget.office == null,
                    maxLength: 30,
                    decoration: const InputDecoration(
                      labelText: 'Mã văn phòng',
                    ),
                    validator: (v) =>
                        RegExp(
                          r'^[A-Za-z0-9_-]{2,30}$',
                        ).hasMatch(v?.trim() ?? '')
                        ? null
                        : 'Mã gồm 2–30 chữ không dấu, số, gạch dưới/gạch ngang.',
                  ),
                  TextFormField(
                    key: const Key('office-name'),
                    controller: _name,
                    enabled: !_busy,
                    maxLength: 80,
                    decoration: const InputDecoration(
                      labelText: 'Tên văn phòng',
                    ),
                    validator: (v) => (v?.trim().length ?? 0) < 2
                        ? 'Nhập tên văn phòng.'
                        : null,
                  ),
                  TextFormField(
                    key: const Key('office-address'),
                    controller: _address,
                    enabled: !_busy,
                    maxLength: 160,
                    decoration: const InputDecoration(labelText: 'Địa chỉ'),
                    validator: (v) =>
                        (v?.trim().length ?? 0) < 2 ? 'Nhập địa chỉ.' : null,
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _map,
                    icon: const Icon(Icons.map_outlined),
                    label: const Text('Chọn văn phòng trên bản đồ'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('office-latitude'),
                    controller: _lat,
                    enabled: !_busy,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Vĩ độ'),
                    validator: (v) => _coordinate(v, 90),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('office-longitude'),
                    controller: _lon,
                    enabled: !_busy,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Kinh độ'),
                    validator: (v) => _coordinate(v, 180),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('office-radius'),
                    controller: _radius,
                    enabled: !_busy,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Bán kính chấm công',
                      suffixText: 'm',
                    ),
                    validator: (v) {
                      final n = int.tryParse(v?.trim() ?? '');
                      return n == null || n < 1 || n > 1000
                          ? 'Nhập từ 1 đến 1.000 m.'
                          : null;
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Cho phép chấm công tại văn phòng'),
                    value: _enabled,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _enabled = v),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Quản lý được cấp quyền',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (widget.managers.isEmpty)
                    const Text('Chưa có tài khoản quản lý khu vực.'),
                  for (final manager in widget.managers)
                    CheckboxListTile(
                      key: ValueKey('office-manager-${manager['uid']}'),
                      contentPadding: EdgeInsets.zero,
                      value: _managers.contains(manager['uid']),
                      title: Text(manager['name'] as String),
                      subtitle: Text(manager['region_name'] as String? ?? ''),
                      onChanged: _busy
                          ? null
                          : (value) => setState(() {
                              if (value == true) {
                                _managers.add(manager['uid'] as String);
                              } else {
                                _managers.remove(manager['uid']);
                              }
                            }),
                    ),
                  if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 20),
                  FilledButton(
                    key: const Key('office-save'),
                    onPressed: _busy ? null : _save,
                    child: Text(_busy ? 'Đang lưu…' : 'Lưu văn phòng'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
