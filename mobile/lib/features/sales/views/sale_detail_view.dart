import 'package:flutter/material.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../kpi/repositories/kpi_repository.dart';
import '../repositories/sales_repository.dart';
import 'sales_dialog.dart';

class SaleDetailView extends StatefulWidget {
  const SaleDetailView({super.key, required this.orderId, this.repository});
  final String orderId;
  final SalesRepository? repository;
  @override
  State<SaleDetailView> createState() => _SaleDetailViewState();
}

class _SaleDetailViewState extends State<SaleDetailView> {
  late final _repo = widget.repository ?? SalesRepository();
  OrderDetail? _data;
  String? _error;
  bool _loading = false;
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
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repo.order(widget.orderId);
      if (mounted) setState(() => _data = data);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _cancel() async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SalesActionDialog(
        title: 'Hủy đơn bán hàng',
        message:
            'Đơn đã hủy sẽ được loại khỏi doanh thu. Lịch sử đơn và lý do hủy được lưu lại.',
        requireReason: true,
        actionLabel: 'Hủy đơn bán',
        onConfirm: (reason) => _repo.cancel(widget.orderId, reason),
      ),
    );
    if (result == true && mounted) await _load();
  }

  Future<void> _confirm() async {
    final order = _data!.order;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SalesActionDialog(
        title: 'Chốt đơn bán',
        message:
            '${order.code} • ${order.employeeName}\n'
            'Doanh thu: ${kpiMoney(order.total)}\n\n'
            'Xác nhận doanh thu của đơn này đã chính xác. Đơn đã chốt sẽ được khóa.',
        actionLabel: 'Chốt đơn',
        onConfirm: (_) => _repo.confirmOrder(widget.orderId),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _reopen() async {
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SalesActionDialog(
        title: 'Bỏ chốt đơn bán',
        message:
            'Doanh thu của đơn này sẽ trở về chờ xác nhận. Lịch sử chốt được giữ lại.',
        requireReason: true,
        actionLabel: 'Bỏ chốt đơn',
        onConfirm: (reason) => _repo.reopenOrder(widget.orderId, reason),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Chi tiết đơn bán'),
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
        constraints: const BoxConstraints(maxWidth: 800),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? SingleChildScrollView(
                child: AppStateView(
                  title: 'Chưa thể tải đơn bán',
                  message: _error!,
                  onRetry: _load,
                  isError: true,
                  retryLabel: 'Thử lại',
                ),
              )
            : _data == null
            ? const SizedBox.shrink()
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(
                          _data!.order.code,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text('Ngày bán: ${salesDate(_data!.order.soldOn)}'),
                        Text('Nhân viên: ${_data!.order.employeeName}'),
                        Text('Điểm bán: ${_data!.order.storeName}'),
                        if (_data!.order.invoiceCode.isNotEmpty)
                          Text('Hóa đơn: ${_data!.order.invoiceCode}'),
                        const SizedBox(height: 12),
                        Text(
                          _data!.order.status == 'cancelled'
                              ? 'Đã hủy'
                              : _data!.order.isConfirmed
                              ? 'Đã chốt doanh thu'
                              : 'Chờ chốt doanh thu',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (_data!.order.cancelReason.isNotEmpty)
                          Text('Lý do: ${_data!.order.cancelReason}'),
                        if (_data!.order.isConfirmed) ...[
                          Text('Xác nhận bởi: ${_data!.order.confirmedBy}'),
                          if (_data!.order.confirmedAt.isNotEmpty)
                            Text(
                              'Ngày chốt: ${salesDate(_data!.order.confirmedAt)}',
                            ),
                          const Text(
                            'Đơn đã khóa. Giám đốc có thể bỏ chốt khi cần điều chỉnh.',
                          ),
                        ],
                      ],
                    ),
                  ),
                  for (final line in _data!.lines)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${line.code} • ${line.name}',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              '${line.quantity} × ${kpiMoney(line.unitPrice)}',
                            ),
                            Text(
                              kpiMoney(line.total),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  Text(
                    'Tổng: ${kpiMoney(_data!.order.total)}',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  if (_data!.canConfirm)
                    FilledButton.icon(
                      key: const Key('confirm-sale'),
                      onPressed: _confirm,
                      icon: const Icon(Icons.verified_outlined),
                      label: const Text('Chốt đơn bán'),
                    ),
                  if (_data!.canReopen)
                    OutlinedButton.icon(
                      key: const Key('reopen-sale'),
                      onPressed: _reopen,
                      icon: const Icon(Icons.lock_open_outlined),
                      label: const Text('Bỏ chốt để điều chỉnh'),
                    ),
                  if (_data!.canCancel)
                    OutlinedButton.icon(
                      key: const Key('cancel-sale'),
                      onPressed: _cancel,
                      icon: const Icon(Icons.cancel_outlined),
                      label: const Text('Hủy đơn bán hàng'),
                    ),
                ],
              ),
      ),
    ),
  );
}
