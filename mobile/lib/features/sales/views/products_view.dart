import 'package:flutter/material.dart';

import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../kpi/repositories/kpi_repository.dart';
import '../repositories/sales_repository.dart';

class ProductsView extends StatefulWidget {
  const ProductsView({super.key, this.repository});
  final SalesRepository? repository;
  @override
  State<ProductsView> createState() => _ProductsViewState();
}

class _ProductsViewState extends State<ProductsView> {
  late final _repo = widget.repository ?? SalesRepository();
  final _query = TextEditingController();
  ProductPage? _data;
  String? _error;
  bool _loading = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    if (widget.repository == null) _repo.close();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final next = await _repo.products(
        query: _query.text.trim(),
        includeInactive: true,
        offset: more ? _data!.products.length : 0,
      );
      if (mounted) {
        setState(
          () => _data = ProductPage(next.role, [
            if (more) ..._data!.products,
            ...next.products,
          ], next.hasMore),
        );
      }
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit([SalesProduct? product]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ProductFormDialog(repository: _repo, product: product),
    );
    if (saved == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Danh mục sản phẩm'),
      actions: [
        if (_data?.role == 'director')
          IconButton(
            key: const Key('add-product'),
            tooltip: 'Thêm sản phẩm',
            onPressed: () => _edit(),
            icon: const Icon(Icons.add),
          ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: _query,
                onSubmitted: (_) => _load(),
                decoration: InputDecoration(
                  labelText: 'Tìm mã hoặc tên sản phẩm',
                  suffixIcon: IconButton(
                    tooltip: 'Tìm kiếm',
                    onPressed: _loading ? null : () => _load(),
                    icon: const Icon(Icons.search),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Đơn bán đã ghi nhận giữ nguyên đơn giá khi bạn sửa giá trong danh mục.',
              ),
              if (_loading) const LinearProgressIndicator(),
              if (_error != null)
                AppCard(
                  child: Column(
                    children: [
                      Text(_error!),
                      TextButton(
                        onPressed: () => _load(),
                        child: const Text('Thử lại'),
                      ),
                    ],
                  ),
                ),
              if (_data?.products.isEmpty ?? false)
                const AppCard(child: Text('Chưa có sản phẩm phù hợp.')),
              for (final p in _data?.products ?? <SalesProduct>[])
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: AppCard(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${p.code} • ${p.name}',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 6),
                              Text(kpiMoney(p.price)),
                              if (!p.active) const Text('Ngừng bán'),
                            ],
                          ),
                        ),
                        if (_data!.role == 'director')
                          IconButton(
                            tooltip: 'Sửa ${p.code}',
                            onPressed: () => _edit(p),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                      ],
                    ),
                  ),
                ),
              if (_data?.hasMore ?? false)
                TextButton(
                  onPressed: _loading ? null : () => _load(more: true),
                  child: const Text('Xem thêm'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ProductFormDialog extends StatefulWidget {
  const ProductFormDialog({super.key, required this.repository, this.product});
  final SalesRepository repository;
  final SalesProduct? product;
  @override
  State<ProductFormDialog> createState() => _ProductFormDialogState();
}

class _ProductFormDialogState extends State<ProductFormDialog> {
  final _form = GlobalKey<FormState>();
  late final _code = TextEditingController(text: widget.product?.code ?? '');
  late final _name = TextEditingController(text: widget.product?.name ?? '');
  late final _price = TextEditingController(
    text: widget.product?.price.toString() ?? '',
  );
  late bool _active = widget.product?.active ?? true;
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.saveProduct(
        product: widget.product,
        code: _code.text.trim().toUpperCase(),
        name: _name.text.trim(),
        price: parseKpiAmount(_price.text)!,
        active: _active,
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(widget.product == null ? 'Thêm sản phẩm' : 'Sửa sản phẩm'),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('product-code'),
                controller: _code,
                enabled: !_saving && widget.product == null,
                maxLength: 40,
                decoration: const InputDecoration(labelText: 'Mã sản phẩm'),
                validator: (v) =>
                    RegExp(
                      r'^[A-Z0-9][A-Z0-9._-]{1,39}$',
                    ).hasMatch(v?.trim().toUpperCase() ?? '')
                    ? null
                    : 'Nhập mã từ 2–40 ký tự, gồm chữ, số, dấu chấm, gạch ngang hoặc gạch dưới.',
              ),
              TextFormField(
                key: const Key('product-name'),
                controller: _name,
                enabled: !_saving,
                maxLength: 160,
                decoration: const InputDecoration(labelText: 'Tên sản phẩm'),
                validator: (v) =>
                    (v?.trim().length ?? 0) < 2 ? 'Nhập tên sản phẩm.' : null,
              ),
              TextFormField(
                key: const Key('product-price'),
                controller: _price,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Giá bán (VND)'),
                validator: (v) {
                  final amount = parseKpiAmount(v ?? '');
                  return amount == null ||
                          amount < 1 ||
                          amount > 1000000000000000
                      ? 'Nhập giá bán nguyên dương hợp lệ.'
                      : null;
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Đang bán'),
                value: _active,
                onChanged: _saving ? null : (v) => setState(() => _active = v),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          key: const Key('save-product'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Đang lưu…' : 'Lưu'),
        ),
      ],
    ),
  );
}
