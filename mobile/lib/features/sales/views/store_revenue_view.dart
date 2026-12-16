import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../kpi/repositories/kpi_repository.dart';
import '../repositories/sales_repository.dart';
import 'sale_detail_view.dart';
import 'sales_dialog.dart';
import 'sales_view.dart' show SalesOrderCard;

class StoreRevenueView extends StatefulWidget {
  const StoreRevenueView({
    super.key,
    required this.storeId,
    required this.month,
    this.repository,
  });
  final String storeId, month;
  final SalesRepository? repository;
  @override
  State<StoreRevenueView> createState() => _StoreRevenueViewState();
}

class _StoreRevenueViewState extends State<StoreRevenueView> {
  late final _repo = widget.repository ?? SalesRepository();
  StoreMonthRevenue? _data;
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
        _repo.store(widget.storeId, widget.month),
        _repo.orders(widget.month, storeId: widget.storeId),
      ]);
      if (mounted) {
        setState(() {
          _data = result[0] as StoreMonthRevenue;
          _orders = result[1] as OrderPage;
        });
      }
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _more() async {
    if (_loading || _moreLoading) return;
    setState(() => _moreLoading = true);
    try {
      final next = await _repo.orders(
        widget.month,
        storeId: widget.storeId,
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

  Future<void> _confirmEmployee(EmployeeRevenue employee) async {
    final data = _data!;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SalesActionDialog(
        title: 'Chốt doanh thu nhân viên',
        message:
            '${employee.name} • ${data.storeName} • ${widget.month}\n'
            '${employee.pendingOrderCount} đơn chưa chốt: ${kpiMoney(employee.pendingRevenue)}\n\n'
            'Xác nhận tất cả đơn chưa chốt của nhân viên này trong tháng đang xem. '
            'Các đơn này sẽ được khóa. Nhân viên vẫn có thể nhập đơn bán mới.',
        actionLabel: 'Chốt doanh thu',
        onConfirm: (_) => _repo.confirmEmployee(
          widget.storeId,
          employee.uid,
          widget.month,
          data.revision,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _reopen() async {
    final data = _data!;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SalesActionDialog(
        title: 'Bỏ chốt doanh thu điểm bán',
        message:
            'Tất cả đơn đã chốt tại điểm bán trong tháng này sẽ chờ xác nhận lại. '
            'Lịch sử xác nhận được giữ lại. Để điều chỉnh một đơn, hãy mở chi tiết đơn đó.',
        requireReason: true,
        actionLabel: 'Bỏ chốt tất cả',
        onConfirm: (reason) =>
            _repo.reopen(widget.storeId, widget.month, data.revision, reason),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _order(SalesOrder order) async {
    await Get.to(() => SaleDetailView(orderId: order.id, repository: _repo));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Doanh thu điểm bán'),
      actions: [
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
        child: _data == null && _loading
            ? const Center(child: CircularProgressIndicator())
            : _data == null && _error != null
            ? SingleChildScrollView(
                child: AppStateView(
                  title: 'Chưa thể tải doanh thu',
                  message: _error!,
                  onRetry: _load,
                  isError: true,
                  retryLabel: 'Thử lại',
                ),
              )
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_loading) const LinearProgressIndicator(),
                    if (_error != null) AppCard(child: Text(_error!)),
                    if (_data != null) ...[
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _data!.storeName,
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            Text(_data!.regionName),
                            Text('Tháng ${widget.month}'),
                            const SizedBox(height: 12),
                            Text(
                              kpiMoney(_data!.revenue),
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            Text(
                              _data!.status == 'confirmed'
                                  ? 'Đã chốt tất cả đơn hiện có'
                                  : _data!.status == 'partial'
                                  ? 'Đã chốt một phần'
                                  : 'Chưa chốt doanh thu',
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Đã chốt: ${kpiMoney(_data!.confirmedRevenue)}',
                            ),
                            Text(
                              'Chờ chốt: ${kpiMoney(_data!.pendingRevenue)} • ${_data!.pendingOrderCount} đơn',
                            ),
                            if (_data!.confirmedBy.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text('Xác nhận gần nhất: ${_data!.confirmedBy}'),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Doanh thu từng nhân viên',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (_data!.employees.isEmpty)
                        const AppCard(
                          child: Text(
                            'Chưa có nhân viên hoặc đơn bán tại điểm bán.',
                          ),
                        ),
                      for (final e in _data!.employees)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  e.name,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                Text(
                                  '${e.orderCount} đơn • ${e.quantity} sản phẩm',
                                ),
                                Text(kpiMoney(e.total)),
                                Text(
                                  'Đã chốt: ${kpiMoney(e.confirmedRevenue)}',
                                ),
                                Text(
                                  'Chờ chốt: ${kpiMoney(e.pendingRevenue)} • ${e.pendingOrderCount} đơn',
                                ),
                                if (e.canConfirm) ...[
                                  const SizedBox(height: 8),
                                  FilledButton.icon(
                                    key: ValueKey('confirm-employee-${e.uid}'),
                                    onPressed: _loading
                                        ? null
                                        : () => _confirmEmployee(e),
                                    icon: const Icon(Icons.verified_outlined),
                                    label: const Text(
                                      'Chốt tất cả',
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 16),
                      if (_data!.role == 'regionalManager')
                        const Text(
                          'Có thể chốt bất kỳ lúc nào: mở từng đơn để chốt riêng, hoặc chốt các đơn chưa xác nhận theo từng nhân viên ở trên.',
                        ),
                      if (_data!.role == 'director')
                        const Text(
                          'Quản lý khu vực xác nhận doanh thu sau khi kiểm tra các đơn bán.',
                        ),
                      if (_data!.canReopen)
                        OutlinedButton.icon(
                          key: const Key('reopen-store-revenue'),
                          onPressed: _loading ? null : _reopen,
                          icon: const Icon(Icons.lock_open_outlined),
                          label: const Text('Bỏ chốt toàn bộ điểm bán'),
                        ),
                      const SizedBox(height: 24),
                      Text(
                        'Đơn bán trong tháng',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (_orders.orders.isEmpty)
                        const AppCard(child: Text('Không có đơn bán.')),
                      for (final o in _orders.orders)
                        SalesOrderCard(order: o, onTap: () => _order(o)),
                      if (_orders.hasMore)
                        TextButton(
                          onPressed: _loading || _moreLoading ? null : _more,
                          child: const Text('Xem thêm đơn'),
                        ),
                    ],
                  ],
                ),
              ),
      ),
    ),
  );
}
