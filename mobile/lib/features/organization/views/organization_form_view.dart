import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/network/hrm_api_client.dart';
import '../repositories/organization_repository.dart';
import 'store_location_picker_view.dart';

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
      _address = TextEditingController(),
      _latitude = TextEditingController(),
      _longitude = TextEditingController(),
      _radius = TextEditingController();
  String? _region, _error;
  bool _busy = false;
  bool get _editing => widget.region != null || widget.store != null;
  @override
  void initState() {
    super.initState();
    _code.text = widget.region?.code ?? widget.store?.code ?? '';
    _name.text = widget.region?.name ?? widget.store?.name ?? '';
    _address.text = widget.store?.address ?? '';
    _latitude.text = widget.store?.latitude?.toString() ?? '';
    _longitude.text = widget.store?.longitude?.toString() ?? '';
    _radius.text = (widget.store?.attendanceRadiusMeters ?? 100).toString();
    _region = widget.store?.regionId;
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _address.dispose();
    _latitude.dispose();
    _longitude.dispose();
    _radius.dispose();
    super.dispose();
  }

  double? _coordinate(String? value) =>
      double.tryParse((value ?? '').trim().replaceAll(',', '.'));

  String? _validateCoordinate(String? value, double limit, String label) {
    final coordinate = _coordinate(value);
    return coordinate == null ||
            !coordinate.isFinite ||
            coordinate.abs() > limit
        ? '$label phải từ -${limit.toInt()} đến ${limit.toInt()}.'
        : null;
  }

  Future<void> _chooseLocation() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final latitude = _coordinate(_latitude.text);
    final longitude = _coordinate(_longitude.text);
    final valid =
        latitude != null &&
        longitude != null &&
        latitude.isFinite &&
        longitude.isFinite &&
        latitude.abs() <= 90 &&
        longitude.abs() <= 180;
    final radius = int.tryParse(_radius.text.trim());
    final point = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(
        builder: (_) => StoreLocationPickerView(
          initialLocation: valid ? LatLng(latitude, longitude) : null,
          initialQuery: _address.text.trim(),
          radiusMeters: radius != null && radius >= 1 && radius <= 1000
              ? radius
              : 100,
        ),
      ),
    );
    if (!mounted || point == null) return;
    setState(() {
      _latitude.text = point.latitude.toString();
      _longitude.text = point.longitude.toString();
    });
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
          latitude: _coordinate(_latitude.text)!,
          longitude: _coordinate(_longitude.text)!,
          attendanceRadiusMeters: int.parse(_radius.text.trim()),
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
          latitude: _coordinate(_latitude.text)!,
          longitude: _coordinate(_longitude.text)!,
          attendanceRadiusMeters: int.parse(_radius.text.trim()),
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
                      const SizedBox(height: 24),
                      Text(
                        'Vị trí chấm công',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Chọn vị trí trên bản đồ. Nhân viên được phân vào điểm bán sẽ dùng chung vị trí và bán kính này.',
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        key: const Key('organization-choose-location'),
                        onPressed: _busy ? null : _chooseLocation,
                        icon: const Icon(Icons.map_outlined),
                        label: const Text('Chọn trên bản đồ'),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('organization-latitude'),
                        controller: _latitude,
                        enabled: !_busy,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Vĩ độ',
                          hintText: 'Ví dụ: 21.028511',
                        ),
                        validator: (v) => _validateCoordinate(v, 90, 'Vĩ độ'),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('organization-longitude'),
                        controller: _longitude,
                        enabled: !_busy,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Kinh độ',
                          hintText: 'Ví dụ: 105.804817',
                        ),
                        validator: (v) =>
                            _validateCoordinate(v, 180, 'Kinh độ'),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('organization-attendance-radius'),
                        controller: _radius,
                        enabled: !_busy,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Bán kính chấm công',
                          suffixText: 'm',
                          helperText: 'Từ 1 đến 1.000 m; mặc định 100 m.',
                        ),
                        validator: (v) {
                          final radius = int.tryParse(v?.trim() ?? '');
                          return radius == null || radius < 1 || radius > 1000
                              ? 'Nhập bán kính từ 1 đến 1.000 m.'
                              : null;
                        },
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
