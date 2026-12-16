import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/month_navigation.dart';
import '../../kpi/repositories/kpi_repository.dart';
import '../repositories/sales_repository.dart';
import 'products_view.dart';
import 'sale_form_view.dart';
import 'sale_detail_view.dart';
import 'store_revenue_view.dart';
import 'payroll_revenue_view.dart';

class SalesView extends StatefulWidget {
  const SalesView({super.key, this.repository, this.initialMonth});
  final SalesRepository? repository;
  final DateTime? initialMonth;
  @override
  State<SalesView> createState() => _SalesViewState();
}

class _SalesViewState extends State<SalesView> {
  late final _repo = widget.repository ?? SalesRepository();
  late DateTime _month = widget.initialMonth ?? salesNow();
  SalesSummary? _data;
  OrderPage _orders = const OrderPage([], false);
  bool _loading = false, _moreLoading = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    if (widget.repository == null) _repo.close();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading || _moreLoading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await Future.wait<Object>([
        _repo.summary(salesMonth(_month)),
        _repo.orders(salesMonth(_month)),
      ]);
      if (mounted) {
        setState(() {
          _data = result[0] as SalesSummary;
          _orders = result[1] as OrderPage;
        });
      }
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _move(int delta) {
    if (_loading || _moreLoading) return;
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _data = null;
      _orders = const OrderPage([], false);
    });
    _load();
  }

  Future<void> _more() async {
    if (_loading || _moreLoading) return;
    setState(() => _moreLoading = true);
    try {
      final next = await _repo.orders(
        salesMonth(_month),
        offset: _orders.orders.length,
      );
      if (mounted) {
        setState(
          () => _orders = OrderPage([
            ..._orders.orders,
            ...next.orders,
          ], next.hasMore),
        );
      }
    } on ApiFailure catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _moreLoading = false);
    }
  }

  Future<void> _create() async {
    final now = salesNow();
    final initial = salesMonth(_month) == salesMonth(now)
        ? now
        : DateTime(_month.year, _month.month);
    final id = await Get.to<String>(
      () => SaleFormView(repository: _repo, initialDate: initial),
    );
    if (!mounted || id == null) return;
    await Get.to(() => SaleDetailView(orderId: id, repository: _repo));
    if (mounted) await _load();
  }

  Future<void> _openOrder(SalesOrder order) async {
    await Get.to(() => SaleDetailView(orderId: order.id, repository: _repo));
    if (mounted) await _load();
  }

  Future<void> _store(SalesStore store) async {
    await Get.to(
      () => StoreRevenueView(
        storeId: store.id,
        month: salesMonth(_month),
        repository: _repo,
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Doanh thu bán hàng'),
      actions: [
        if (_data?.role == 'director')
          IconButton(
            tooltip: 'Danh mục sản phẩm',
            onPressed: () async {
              await Get.to(() => ProductsView(repository: _repo));
              if (mounted) await _load();
            },
            icon: const Icon(Icons.inventory_2_outlined),
          ),
        IconButton(
          tooltip: 'Tải lại',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              MonthNavigation(
                label: 'Tháng ${_month.month}/${_month.year}',
                onPrevious: () => _move(-1),
                onNext: () => _move(1),
              ),
              const SizedBox(height: 12),
              if (_loading) const LinearProgressIndicator(),
              if (_error != null)
                AppCard(
                  child: Column(
                    children: [
                      Text(_error!),
                      TextButton(
                        onPressed: _load,
                        child: const Text('Thử lại'),
                      ),
                    ],
                  ),
                ),
              if (_data != null) ...[
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Doanh thu đã ghi nhận'),
                      Text(
                        kpiMoney(_data!.revenue),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Doanh thu đã chốt: ${kpiMoney(_data!.confirmedRevenue)}',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Doanh thu chưa chốt dùng để theo dõi tiến độ KPI trong tháng.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_data!.role == 'employee')
                      FilledButton.icon(
                        key: const Key('new-sale'),
                        onPressed:
                            _loading ||
                                salesMonth(
                                      _month,
                                    ).compareTo(salesMonth(salesNow())) >
                                    0
                            ? null
                            : _create,
                        icon: const Icon(Icons.add_shopping_cart),
                        label: const Text('Lập đơn bán'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => Get.to(
                        () => PayrollRevenueView(
                          repository: _repo,
                          initialMonth: _month,
                        ),
                      ),
                      icon: const Icon(Icons.fact_check_outlined),
                      label: const Text('Doanh thu đã chốt'),
                    ),
                  ],
                ),
                if (_data!.role != 'employee') ...[
                  const SizedBox(height: 20),
                  Text(
                    'Doanh thu theo điểm bán',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (_data!.stores.isEmpty)
                    const AppCard(
                      child: Text('Chưa có điểm bán trong phạm vi quản lý.'),
                    ),
                  for (final store in _data!.stores)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: AppCard(
                        child: InkWell(
                          key: ValueKey('revenue-store-${store.id}'),
                          onTap: () => _store(store),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      store.name,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                                  ),
                                  const Icon(Icons.chevron_right),
                                ],
                              ),
                              Text(store.regionName),
                              const SizedBox(height: 8),
                              Text(kpiMoney(store.revenue)),
                              Text(
                                store.status == 'confirmed'
                                    ? 'Đã chốt tất cả đơn hiện có'
                                    : store.status == 'partial'
                                    ? 'Đã chốt một phần'
                                    : 'Chưa chốt',
                                style: TextStyle(
                                  color: store.status == 'confirmed'
                                      ? Colors.green.shade700
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 24),
                Text(
                  'Lịch sử đơn bán',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (_orders.orders.isEmpty)
                  const AppCard(
                    child: Text('Chưa có đơn bán trong tháng này.'),
                  ),
                for (final order in _orders.orders)
                  SalesOrderCard(order: order, onTap: () => _openOrder(order)),
                if (_orders.hasMore)
                  TextButton(
                    onPressed: _loading || _moreLoading ? null : _more,
                    child: Text(_moreLoading ? 'Đang tải…' : 'Xem thêm đơn'),
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class SalesOrderCard extends StatelessWidget {
  const SalesOrderCard({super.key, required this.order, required this.onTap});
  final SalesOrder order;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: AppCard(
      child: InkWell(
        key: ValueKey('sales-order-${order.id}'),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    order.code,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
            Text('${order.employeeName} • ${order.storeName}'),
            Text(salesDate(order.soldOn)),
            const SizedBox(height: 8),
            Text(
              kpiMoney(order.total),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              order.status == 'cancelled'
                  ? 'Đã hủy • Không tính doanh thu'
                  : order.isConfirmed
                  ? 'Đã chốt doanh thu'
                  : 'Chờ chốt doanh thu',
            ),
          ],
        ),
      ),
    ),
  );
}
