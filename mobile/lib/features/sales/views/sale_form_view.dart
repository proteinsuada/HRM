import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/access/user_session.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/network/request_key.dart';
import '../../../core/widgets/app_card.dart';
import '../../kpi/repositories/kpi_repository.dart';
import '../repositories/sales_repository.dart';

class _DraftLine {
  SalesProduct? product;
  final quantity = TextEditingController(text: '1');
  int get count => int.tryParse(quantity.text.trim()) ?? 0;
  int get total => (product?.price ?? 0) * count;
}

class SaleFormView extends StatefulWidget {
  const SaleFormView({super.key, this.repository, this.initialDate});
  final SalesRepository? repository;
  final DateTime? initialDate;
  @override
  State<SaleFormView> createState() => _SaleFormViewState();
}

class _SaleFormViewState extends State<SaleFormView> {
  late final _repo = widget.repository ?? SalesRepository();
  final _invoice = TextEditingController();
  final _key = newRequestKey();
  final _lines = <_DraftLine>[_DraftLine()];
  late DateTime _date = widget.initialDate ?? salesNow();
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    _invoice.dispose();
    for (final l in _lines) {
      l.quantity.dispose();
    }
    if (widget.repository == null) _repo.close();
    super.dispose();
  }

  Future<void> _choose(_DraftLine line) async {
    final product = await showDialog<SalesProduct>(
      context: context,
      builder: (_) => ProductPickerDialog(
        repository: _repo,
        excluded: _lines
            .where((l) => l != line && l.product != null)
            .map((l) => l.product!.id)
            .toSet(),
      ),
    );
    if (product != null && mounted) setState(() => line.product = product);
  }

  Future<void> _pickDate() async {
    final now = salesNow();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_lines.any(
      (l) =>
          l.product == null ||
          l.count < 1 ||
          l.count > 100000 ||
          !RegExp(r'^\d+$').hasMatch(l.quantity.text.trim()),
    )) {
      setState(
        () => _error =
            'Chọn sản phẩm và nhập số lượng nguyên từ 1 đến 100.000 cho từng dòng.',
      );
      return;
    }
    final total = _lines.fold<int>(0, (a, l) => a + l.total);
    if (total > 1000000000000000) {
      setState(() => _error = 'Tổng tiền vượt giới hạn cho phép.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await _repo.sell({
        'submission_key': _key,
        'sold_on': salesDay(_date),
        'invoice_code': _invoice.text.trim(),
        'lines': _lines
            .map(
              (l) => {
                'product_id': l.product!.id,
                'product_version': l.product!.version,
                'quantity': l.count,
              },
            )
            .toList(),
      });
      if (mounted) Get.back(result: id);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = Get.find<SessionService>().current.value;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Lập đơn bán hàng')),
        body: session?.role != UserRole.employee
            ? const Center(child: Text('Chỉ nhân viên được lập đơn bán hàng.'))
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text('Điểm bán: ${session!.storeName}'),
                      const SizedBox(height: 8),
                      const Text(
                        'Đơn giá lấy từ danh mục tại lúc ghi nhận. Hệ thống sẽ kiểm tra giá và tự tính doanh thu.',
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _pickDate,
                        icon: const Icon(Icons.event_outlined),
                        label: Text('Ngày bán: ${salesDate(salesDay(_date))}'),
                      ),
                      TextField(
                        controller: _invoice,
                        enabled: !_saving,
                        maxLength: 80,
                        decoration: const InputDecoration(
                          labelText: 'Mã hóa đơn thực tế (nếu có)',
                        ),
                      ),
                      for (var i = 0; i < _lines.length; i++)
                        _line(_lines[i], i),
                      TextButton.icon(
                        key: const Key('add-sale-line'),
                        onPressed: _saving || _lines.length >= 100
                            ? null
                            : () => setState(() => _lines.add(_DraftLine())),
                        icon: const Icon(Icons.add),
                        label: const Text('Thêm sản phẩm'),
                      ),
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Tổng doanh thu'),
                            Text(
                              kpiMoney(
                                _lines.fold<int>(0, (a, l) => a + l.total),
                              ),
                              key: const Key('sale-total'),
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                          ],
                        ),
                      ),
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
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        key: const Key('save-sale'),
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(
                          _saving ? 'Đang ghi nhận…' : 'Ghi nhận đơn bán',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _line(_DraftLine line, int index) => Padding(
    key: ObjectKey(line),
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Sản phẩm ${index + 1}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (_lines.length > 1)
                IconButton(
                  tooltip: 'Xóa dòng ${index + 1}',
                  onPressed: _saving
                      ? null
                      : () {
                          setState(() => _lines.remove(line));
                          line.quantity.dispose();
                        },
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
          OutlinedButton(
            key: ValueKey('select-product-$index'),
            onPressed: _saving ? null : () => _choose(line),
            child: Text(
              line.product == null
                  ? 'Chọn sản phẩm'
                  : '${line.product!.code} • ${line.product!.name}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (line.product != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Đơn giá: ${kpiMoney(line.product!.price)}'),
            ),
          const SizedBox(height: 12),
          TextField(
            key: ValueKey('sale-quantity-$index'),
            controller: line.quantity,
            enabled: !_saving,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: const InputDecoration(labelText: 'Số lượng'),
            onChanged: (_) => setState(() {}),
          ),
          Text('Thành tiền: ${kpiMoney(line.total)}'),
        ],
      ),
    ),
  );
}

class ProductPickerDialog extends StatefulWidget {
  const ProductPickerDialog({
    super.key,
    required this.repository,
    this.excluded = const {},
  });
  final SalesRepository repository;
  final Set<String> excluded;
  @override
  State<ProductPickerDialog> createState() => _ProductPickerDialogState();
}

class _ProductPickerDialogState extends State<ProductPickerDialog> {
  final _query = TextEditingController();
  final _products = <SalesProduct>[];
  bool _loading = false, _more = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.repository.products(
        query: _query.text.trim(),
        offset: more ? _products.length : 0,
      );
      if (mounted) {
        setState(() {
          if (!more) _products.clear();
          _products.addAll(page.products);
          _more = page.hasMore;
        });
      }
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Chọn sản phẩm'),
    content: SizedBox(
      width: 520,
      height: MediaQuery.sizeOf(context).height * .55,
      child: Column(
        children: [
          TextField(
            controller: _query,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              labelText: 'Mã / tên sản phẩm',
              suffixIcon: IconButton(
                tooltip: 'Tìm kiếm',
                onPressed: _loading ? null : () => _load(),
                icon: const Icon(Icons.search),
              ),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            TextButton(onPressed: () => _load(), child: Text(_error!)),
          Expanded(
            child: ListView(
              children: [
                if (!_loading && _products.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Chưa có sản phẩm đang bán. Liên hệ giám đốc để cập nhật danh mục.',
                    ),
                  ),
                for (final p in _products)
                  ListTile(
                    key: ValueKey('pick-${p.id}'),
                    title: Text('${p.code} • ${p.name}'),
                    subtitle: Text(kpiMoney(p.price)),
                    enabled: !widget.excluded.contains(p.id),
                    onTap: () => Navigator.pop(context, p),
                  ),
                if (_more)
                  TextButton(
                    onPressed: _loading ? null : () => _load(more: true),
                    child: const Text('Xem thêm'),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Đóng'),
      ),
    ],
  );
}
