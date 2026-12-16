import '../../../core/network/hrm_api_client.dart';

DateTime salesNow() => DateTime.now().toUtc().add(const Duration(hours: 7));
String salesMonth(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
String salesDay(DateTime d) =>
    '${salesMonth(d)}-${d.day.toString().padLeft(2, '0')}';
String salesDate(String value) {
  final parsed = DateTime.tryParse(value);
  final d = parsed != null && parsed.isUtc
      ? parsed.add(const Duration(hours: 7))
      : parsed;
  return d == null
      ? value
      : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

int _number(dynamic v) => (v as num?)?.toInt() ?? 0;

class SalesProduct {
  const SalesProduct({
    required this.id,
    required this.code,
    required this.name,
    required this.price,
    required this.version,
    this.active = true,
  });
  factory SalesProduct.fromJson(Map<String, dynamic> v) => SalesProduct(
    id: v['id'] as String,
    code: v['code'] as String,
    name: v['name'] as String,
    price: _number(v['price']),
    version: _number(v['version']),
    active: v['active'] as bool,
  );
  final String id, code, name;
  final int price, version;
  final bool active;
}

class ProductPage {
  const ProductPage(this.role, this.products, this.hasMore);
  final String role;
  final List<SalesProduct> products;
  final bool hasMore;
}

class SalesOrder {
  const SalesOrder({
    required this.id,
    required this.code,
    required this.soldOn,
    required this.employeeName,
    required this.storeName,
    required this.total,
    required this.status,
    this.invoiceCode = '',
    this.cancelReason = '',
    this.confirmationId,
    this.confirmedBy = '',
    this.confirmedAt = '',
  });
  factory SalesOrder.fromJson(Map<String, dynamic> v) => SalesOrder(
    id: v['id'] as String,
    code: v['code'] as String,
    soldOn: v['sold_on'] as String,
    employeeName: v['employee_name'] as String,
    storeName: v['store_name'] as String,
    total: _number(v['total']),
    status: v['status'] as String,
    invoiceCode: v['invoice_code'] as String? ?? '',
    cancelReason: v['cancel_reason'] as String? ?? '',
    confirmationId: v['confirmation_id'] as String?,
    confirmedBy: v['confirmed_by_name'] as String? ?? '',
    confirmedAt: v['confirmed_at'] as String? ?? '',
  );
  final String id,
      code,
      soldOn,
      employeeName,
      storeName,
      status,
      invoiceCode,
      cancelReason;
  final int total;
  final String? confirmationId;
  final String confirmedBy, confirmedAt;
  bool get isConfirmed => confirmationId != null;
}

class SalesOrderLine {
  const SalesOrderLine(
    this.code,
    this.name,
    this.unitPrice,
    this.quantity,
    this.total,
  );
  factory SalesOrderLine.fromJson(Map<String, dynamic> v) => SalesOrderLine(
    v['product_code'] as String,
    v['product_name'] as String,
    _number(v['unit_price']),
    _number(v['quantity']),
    _number(v['total']),
  );
  final String code, name;
  final int unitPrice, quantity, total;
}

class OrderDetail {
  const OrderDetail(
    this.order,
    this.lines,
    this.canCancel, {
    this.canConfirm = false,
    this.canReopen = false,
  });
  final SalesOrder order;
  final List<SalesOrderLine> lines;
  final bool canCancel;
  final bool canConfirm, canReopen;
}

class OrderPage {
  const OrderPage(this.orders, this.hasMore);
  final List<SalesOrder> orders;
  final bool hasMore;
}

class SalesStore {
  const SalesStore({
    required this.id,
    required this.name,
    required this.regionName,
    required this.revenue,
    required this.confirmedRevenue,
    required this.status,
  });
  factory SalesStore.fromJson(Map<String, dynamic> v) => SalesStore(
    id: v['id'] as String,
    name: v['name'] as String,
    regionName: v['region_name'] as String? ?? 'Chưa phân khu vực',
    revenue: _number(v['revenue']),
    confirmedRevenue: _number(v['confirmed_revenue']),
    status: v['status'] as String,
  );
  final String id, name, regionName, status;
  final int revenue, confirmedRevenue;
}

class SalesSummary {
  const SalesSummary(
    this.role,
    this.revenue,
    this.confirmedRevenue,
    this.stores,
  );
  factory SalesSummary.fromJson(Map<String, dynamic> v) => SalesSummary(
    v['role'] as String,
    _number(v['revenue']),
    _number(v['confirmed_revenue']),
    (v['stores'] as List)
        .map((s) => SalesStore.fromJson(s as Map<String, dynamic>))
        .toList(),
  );
  final String role;
  final int revenue, confirmedRevenue;
  final List<SalesStore> stores;
}

class EmployeeRevenue {
  const EmployeeRevenue(
    this.uid,
    this.name,
    this.total,
    this.orderCount,
    this.quantity, {
    this.confirmedRevenue = 0,
    this.pendingRevenue = 0,
    this.pendingOrderCount = 0,
    this.canConfirm = false,
  });
  factory EmployeeRevenue.fromJson(Map<String, dynamic> v) => EmployeeRevenue(
    v['employee_uid'] as String,
    v['employee_name'] as String,
    _number(v['total']),
    _number(v['order_count']),
    _number(v['quantity']),
    confirmedRevenue: _number(v['confirmed_revenue']),
    pendingRevenue: _number(v['pending_revenue']),
    pendingOrderCount: _number(v['pending_order_count']),
    canConfirm: v['can_confirm'] as bool? ?? false,
  );
  final String uid, name;
  final int total, orderCount, quantity;
  final int confirmedRevenue, pendingRevenue, pendingOrderCount;
  final bool canConfirm;
}

class StoreMonthRevenue {
  const StoreMonthRevenue({
    required this.role,
    required this.storeName,
    required this.regionName,
    required this.revenue,
    required this.status,
    required this.revision,
    required this.employees,
    required this.canConfirm,
    required this.canReopen,
    this.confirmedBy = '',
    this.confirmedAt = '',
    this.closeVersion = 0,
    this.confirmedRevenue = 0,
    this.pendingRevenue = 0,
    this.pendingOrderCount = 0,
  });
  factory StoreMonthRevenue.fromJson(Map<String, dynamic> v) =>
      StoreMonthRevenue(
        role: v['role'] as String,
        storeName: v['store']['name'] as String,
        regionName: v['store']['region_name'] as String? ?? '',
        revenue: _number(v['revenue']),
        confirmedRevenue: _number(v['confirmed_revenue']),
        pendingRevenue: _number(v['pending_revenue']),
        pendingOrderCount: _number(v['pending_order_count']),
        status: v['period']['status'] as String,
        revision: _number(v['period']['revision']),
        employees: (v['employees'] as List)
            .map((e) => EmployeeRevenue.fromJson(e as Map<String, dynamic>))
            .toList(),
        canConfirm: v['can_confirm'] as bool,
        canReopen: v['can_reopen'] as bool,
        confirmedBy: v['closure']?['confirmed_by_name'] as String? ?? '',
        confirmedAt: v['closure']?['confirmed_at'] as String? ?? '',
        closeVersion: _number(v['closure']?['version']),
      );
  final String role, storeName, regionName, status, confirmedBy, confirmedAt;
  final int revenue, revision, closeVersion;
  final int confirmedRevenue, pendingRevenue, pendingOrderCount;
  final bool canConfirm, canReopen;
  final List<EmployeeRevenue> employees;
}

class PayrollRevenueEntry {
  const PayrollRevenueEntry(
    this.name,
    this.storeName,
    this.total,
    this.quantity,
    this.orderCount,
    this.confirmedBy,
    this.version,
  );
  factory PayrollRevenueEntry.fromJson(Map<String, dynamic> v) =>
      PayrollRevenueEntry(
        v['employee_name'] as String,
        v['store_name'] as String,
        _number(v['total']),
        _number(v['quantity']),
        _number(v['order_count']),
        v['confirmed_by_name'] as String,
        _number(v['version']),
      );
  final String name, storeName, confirmedBy;
  final int total, quantity, orderCount, version;
}

class PayrollRevenue {
  const PayrollRevenue(this.total, this.entries);
  final int total;
  final List<PayrollRevenueEntry> entries;
}

class SalesRepository {
  SalesRepository({HrmApiClient? api}) : _api = api ?? HrmApiClient();
  final HrmApiClient _api;
  void close() => _api.close();
  Future<ProductPage> products({
    String query = '',
    bool includeInactive = false,
    int offset = 0,
  }) async {
    final v = await _api.request(
      'GET',
      '/api/products?q=${Uri.encodeQueryComponent(query)}&include_inactive=$includeInactive&offset=$offset',
    );
    return ProductPage(
      v['role'] as String,
      (v['products'] as List)
          .map((p) => SalesProduct.fromJson(p as Map<String, dynamic>))
          .toList(),
      v['has_more'] as bool,
    );
  }

  Future<void> saveProduct({
    SalesProduct? product,
    required String code,
    required String name,
    required int price,
    required bool active,
  }) async {
    await _api.request(
      product == null ? 'POST' : 'PATCH',
      product == null
          ? '/api/products'
          : '/api/products/${Uri.encodeComponent(product.id)}',
      body: {
        if (product == null) 'code': code,
        if (product != null) 'version': product.version,
        'name': name,
        'price': price,
        'active': active,
      },
    );
  }

  Future<SalesSummary> summary(String month) async => SalesSummary.fromJson(
    await _api.request('GET', '/api/sales/summary?month=$month'),
  );
  Future<OrderPage> orders(
    String month, {
    String? storeId,
    int offset = 0,
  }) async {
    final v = await _api.request(
      'GET',
      '/api/sales/orders?month=$month&offset=$offset${storeId == null ? '' : '&store_id=${Uri.encodeQueryComponent(storeId)}'}',
    );
    return OrderPage(
      (v['orders'] as List)
          .map((o) => SalesOrder.fromJson(o as Map<String, dynamic>))
          .toList(),
      v['has_more'] as bool,
    );
  }

  Future<String> sell(Map<String, dynamic> body) async =>
      (await _api.request('POST', '/api/sales/orders', body: body))['id']
          as String;
  Future<OrderDetail> order(String id) async {
    final v = await _api.request(
      'GET',
      '/api/sales/orders/${Uri.encodeComponent(id)}',
    );
    return OrderDetail(
      SalesOrder.fromJson(v['order'] as Map<String, dynamic>),
      (v['lines'] as List)
          .map((l) => SalesOrderLine.fromJson(l as Map<String, dynamic>))
          .toList(),
      v['can_cancel'] as bool,
      canConfirm: v['can_confirm'] as bool? ?? false,
      canReopen: v['can_reopen'] as bool? ?? false,
    );
  }

  Future<void> cancel(String id, String reason) async {
    await _api.request(
      'POST',
      '/api/sales/orders/${Uri.encodeComponent(id)}/cancel',
      body: {'reason': reason},
    );
  }

  Future<StoreMonthRevenue> store(String id, String month) async =>
      StoreMonthRevenue.fromJson(
        await _api.request(
          'GET',
          '/api/sales/stores/${Uri.encodeComponent(id)}?month=$month',
        ),
      );
  Future<void> confirm(String id, String month, int revision) async {
    await _api.request(
      'POST',
      '/api/sales/stores/${Uri.encodeComponent(id)}/confirm',
      body: {'month': month, 'expected_revision': revision},
    );
  }

  Future<void> confirmEmployee(
    String id,
    String uid,
    String month,
    int revision,
  ) async {
    await _api.request(
      'POST',
      '/api/sales/stores/${Uri.encodeComponent(id)}/employees/${Uri.encodeComponent(uid)}/confirm',
      body: {'month': month, 'expected_revision': revision},
    );
  }

  Future<void> confirmOrder(String id) async {
    await _api.request(
      'POST',
      '/api/sales/orders/${Uri.encodeComponent(id)}/confirm',
      body: {},
    );
  }

  Future<void> reopenOrder(String id, String reason) async {
    await _api.request(
      'POST',
      '/api/sales/orders/${Uri.encodeComponent(id)}/reopen',
      body: {'reason': reason},
    );
  }

  Future<void> reopen(
    String id,
    String month,
    int revision,
    String reason,
  ) async {
    await _api.request(
      'POST',
      '/api/sales/stores/${Uri.encodeComponent(id)}/reopen',
      body: {'month': month, 'expected_revision': revision, 'reason': reason},
    );
  }

  Future<PayrollRevenue> payroll(String month) async {
    final v = await _api.request(
      'GET',
      '/api/sales/payroll-input?month=$month',
    );
    return PayrollRevenue(
      _number(v['total']),
      (v['entries'] as List)
          .map((e) => PayrollRevenueEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
