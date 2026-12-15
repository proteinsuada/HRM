import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/access/user_session.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../repositories/organization_repository.dart';
import 'organization_form_view.dart';

class OrganizationView extends StatefulWidget {
  const OrganizationView({super.key, required this.regions, this.repository});
  final bool regions;
  final OrganizationRepository? repository;
  @override
  State<OrganizationView> createState() => _OrganizationViewState();
}

class _OrganizationViewState extends State<OrganizationView> {
  late final _repository = widget.repository ?? ApiOrganizationRepository();
  late final _session = Get.find<SessionService>();
  late final Worker _worker;
  OrganizationData? _data;
  bool _busy = true;
  String? _error;
  int _generation = 0;
  bool get _admin => _session.current.value?.isAdmin == true;
  @override
  void initState() {
    super.initState();
    _worker = ever<UserSession?>(_session.current, (_) {
      if (mounted) {
        setState(() => _data = null);
        _load();
      }
    });
    _load();
  }

  @override
  void dispose() {
    _worker.dispose();
    if (widget.repository == null && _repository is ApiOrganizationRepository) {
      _repository.close();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    if (!_session.isAuthenticated) {
      setState(() {
        _data = null;
        _busy = false;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final value = await _repository.load();
      if (mounted && generation == _generation) setState(() => _data = value);
    } on ApiFailure catch (e) {
      if (mounted && generation == _generation) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    if (!_admin || _data == null) return;
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => OrganizationFormView(
          regions: widget.regions,
          repository: _repository,
          directory: _data!,
        ),
      ),
    );
    if (mounted && created == true) await _load();
  }

  Future<void> _assign(SalesStore store, String? region) async {
    if (!_admin || _busy) return;
    final revision = _session.revision;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Thay đổi khu vực của điểm bán?'),
        content: Text(
          '${store.name}. Nhân viên tiếp tục thuộc điểm bán này; quyền quản lý sẽ theo khu vực mới.',
        ),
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
    if (!mounted ||
        confirmed != true ||
        !_admin ||
        revision != _session.revision) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _repository.assignStore(store.id, region);
      if (mounted) await _load();
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addToRegion(SalesRegion region) async {
    final stores = _data!.stores.where((s) => s.regionId != region.id).toList();
    final selected = await showDialog<SalesStore>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Thêm điểm bán vào ${region.name}'),
        children: stores.isEmpty
            ? [
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Chưa có điểm bán để thêm. Hãy tạo điểm bán ở mục Điểm bán.',
                  ),
                ),
              ]
            : stores
                  .map(
                    (s) => SimpleDialogOption(
                      onPressed: () => Navigator.pop(context, s),
                      child: Text(
                        '${s.code} • ${s.name}\n${s.regionName ?? 'Chưa phân khu vực'}',
                      ),
                    ),
                  )
                  .toList(),
      ),
    );
    if (selected != null && mounted) await _assign(selected, region.id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.regions ? 'Khu vực' : 'Điểm bán'),
      actions: [
        IconButton(
          tooltip: 'Tải lại',
          onPressed: _busy ? null : _load,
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
                if (_admin)
                  FilledButton.icon(
                    key: const Key('organization-add'),
                    onPressed: _busy || _data == null ? null : _create,
                    icon: const Icon(Icons.add),
                    label: Text(
                      widget.regions ? 'Tạo khu vực' : 'Tạo điểm bán',
                    ),
                  ),
                const SizedBox(height: 16),
                if (_busy) const LinearProgressIndicator(),
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (_data != null && widget.regions) ...[
                  if (_data!.regions.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Chưa có khu vực. Hãy tạo khu vực đầu tiên.'),
                    ),
                  for (final r in _data!.regions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${r.code} • ${r.name}',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              '${_data!.stores.where((s) => s.regionId == r.id).length} điểm bán',
                            ),
                            for (final s in _data!.stores.where(
                              (s) => s.regionId == r.id,
                            ))
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.storefront_outlined),
                                title: Text(s.name),
                                subtitle: Text('${s.code} • ${s.address}'),
                              ),
                            if (_admin)
                              TextButton.icon(
                                onPressed: _busy ? null : () => _addToRegion(r),
                                icon: const Icon(Icons.add_business),
                                label: const Text('Thêm điểm bán'),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
                if (_data != null && !widget.regions) ...[
                  if (_data!.stores.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Chưa có điểm bán.'),
                    ),
                  for (final s in _data!.stores)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${s.code} • ${s.name}',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(s.address),
                            Text(
                              'Khu vực: ${s.regionName ?? 'Chưa phân khu vực'}',
                            ),
                            if (_admin)
                              InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'Phân khu vực',
                                ),
                                child: DropdownButtonHideUnderline(
                                  child: DropdownButton<String>(
                                    key: ValueKey('store-region-${s.id}'),
                                    value: s.regionId ?? '',
                                    isExpanded: true,
                                    items: [
                                      const DropdownMenuItem(
                                        value: '',
                                        child: Text('Chưa phân khu vực'),
                                      ),
                                      ..._data!.regions.map(
                                        (r) => DropdownMenuItem(
                                          value: r.id,
                                          child: Text(r.name),
                                        ),
                                      ),
                                    ],
                                    onChanged: _busy
                                        ? null
                                        : (v) {
                                            if (v != (s.regionId ?? '')) {
                                              _assign(s, v == '' ? null : v);
                                            }
                                          },
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
