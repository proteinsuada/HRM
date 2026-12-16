import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/core/network/hrm_api_client.dart';
import 'package:hrm_mobile/features/sales/repositories/sales_repository.dart';
import 'package:hrm_mobile/features/sales/views/products_view.dart';
import 'package:hrm_mobile/features/sales/views/sale_form_view.dart';
import 'package:hrm_mobile/features/sales/views/sale_detail_view.dart';
import 'package:hrm_mobile/features/sales/views/store_revenue_view.dart';
import 'package:hrm_mobile/features/sales/views/payroll_revenue_view.dart';
import 'package:hrm_mobile/features/kpi/repositories/kpi_repository.dart';
import 'package:hrm_mobile/features/kpi/views/kpi_view.dart';

class SalesStub extends SalesRepository {
  SalesStub(this.role);
  final String role;
  bool closed = false, failSell = false, additionalEmployee = false;
  int revision = 1, confirmCalls = 0;
  String? reopenReason;
  List<Object>? employeeConfirmation;
  final bodies = <Map<String, dynamic>>[];
  final catalog = <SalesProduct>[
    const SalesProduct(
      id: 'p1',
      code: 'TV01',
      name: 'Tivi 55 inch',
      price: 100,
      version: 1,
    ),
    const SalesProduct(
      id: 'p2',
      code: 'TL01',
      name: 'Tủ lạnh',
      price: 300,
      version: 1,
    ),
  ];
  @override
  Future<ProductPage> products({
    String query = '',
    bool includeInactive = false,
    int offset = 0,
  }) async => ProductPage(
    role,
    catalog
        .where(
          (p) =>
              '${p.code} ${p.name}'.toLowerCase().contains(query.toLowerCase()),
        )
        .toList(),
    false,
  );
  @override
  Future<void> saveProduct({
    SalesProduct? product,
    required String code,
    required String name,
    required int price,
    required bool active,
  }) async {
    final p = SalesProduct(
      id: product?.id ?? 'p3',
      code: product?.code ?? code,
      name: name,
      price: price,
      version: (product?.version ?? 0) + 1,
      active: active,
    );
    catalog.removeWhere((v) => v.id == p.id);
    catalog.add(p);
  }

  @override
  Future<String> sell(Map<String, dynamic> body) async {
    bodies.add(body);
    if (failSell) {
      throw const ApiFailure('Chưa kết nối được máy chủ. Vui lòng thử lại.');
    }
    return 'order1';
  }

  @override
  Future<OrderPage> orders(
    String month, {
    String? storeId,
    int offset = 0,
  }) async => const OrderPage([], false);
  @override
  Future<StoreMonthRevenue> store(String id, String month) async =>
      StoreMonthRevenue(
        role: role,
        storeName: 'Điện máy Quận 7',
        regionName: 'Miền Nam',
        revenue: additionalEmployee ? 500 : 200,
        confirmedRevenue: closed ? 200 : 0,
        pendingRevenue: (closed ? 0 : 200) + (additionalEmployee ? 300 : 0),
        pendingOrderCount: (closed ? 0 : 1) + (additionalEmployee ? 1 : 0),
        status: closed
            ? (additionalEmployee ? 'partial' : 'confirmed')
            : 'open',
        revision: revision,
        employees: [
          EmployeeRevenue(
            'one',
            'Nguyễn Văn An',
            200,
            1,
            2,
            confirmedRevenue: closed ? 200 : 0,
            pendingRevenue: closed ? 0 : 200,
            pendingOrderCount: closed ? 0 : 1,
            canConfirm: role == 'regionalManager' && !closed,
          ),
          if (additionalEmployee)
            EmployeeRevenue(
              'two',
              'Trần Văn Ba',
              300,
              1,
              1,
              pendingRevenue: 300,
              pendingOrderCount: 1,
              canConfirm: role == 'regionalManager',
            ),
        ],
        canConfirm: role == 'regionalManager' && !closed,
        canReopen: role == 'director' && closed,
        confirmedBy: closed ? 'Quản lý Bình' : '',
        closeVersion: closed ? 1 : 0,
      );
  @override
  Future<void> confirmEmployee(
    String id,
    String uid,
    String month,
    int expected,
  ) async {
    expect(expected, revision);
    employeeConfirmation = [id, uid, month, expected];
    confirmCalls++;
    closed = true;
    revision++;
  }

  @override
  Future<OrderDetail> order(String id) async => OrderDetail(
    SalesOrder(
      id: id,
      code: 'BH-20261216-001',
      soldOn: '2026-12-16',
      employeeName: 'Nguyễn Văn An',
      storeName: 'Điện máy Quận 7',
      total: 200,
      status: 'active',
      confirmationId: closed ? 'confirmation-1' : null,
      confirmedBy: closed ? 'Quản lý Bình' : '',
    ),
    const [SalesOrderLine('TV01', 'Tivi', 100, 2, 200)],
    !closed,
    canConfirm: role == 'regionalManager' && !closed,
    canReopen: role == 'director' && closed,
  );

  @override
  Future<void> confirmOrder(String id) async {
    expect(id, 'order1');
    confirmCalls++;
    closed = true;
    revision++;
  }

  @override
  Future<void> reopenOrder(String id, String reason) async {
    expect(id, 'order1');
    reopenReason = reason;
    closed = false;
    revision++;
  }

  @override
  Future<void> reopen(
    String id,
    String month,
    int expected,
    String reason,
  ) async {
    expect(expected, revision);
    reopenReason = reason;
    closed = false;
    revision++;
  }

  @override
  Future<PayrollRevenue> payroll(String month) async => PayrollRevenue(
    closed ? 200 : 0,
    closed
        ? const [
            PayrollRevenueEntry(
              'Nguyễn Văn An',
              'Điện máy Quận 7',
              200,
              2,
              1,
              'Quản lý Bình',
              1,
            ),
          ]
        : [],
  );
}

class RevenueKpiStub implements KpiRepository {
  @override
  Future<MonthlyKpi> load(String month) async => MonthlyKpi(
    month: month,
    role: 'employee',
    exists: true,
    total: 1000,
    allocated: 0,
    remaining: 0,
    revenue: 650,
    confirmedRevenue: 500,
  );
  @override
  Future<void> setTotal(String month, int amount) async {}
  @override
  Future<void> allocate(
    String month,
    String uid,
    int amount, {
    required bool toManager,
  }) async {}
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());
  Future<void> reveal(
    WidgetTester tester,
    Finder finder, {
    double delta = 220,
  }) async {
    await tester.scrollUntilVisible(
      finder,
      delta,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  void session(UserSession user) {
    Get.put(SessionService(initial: user, allowUserSwitch: false));
  }

  testWidgets('Director creates product with code and whole VND price', (
    tester,
  ) async {
    final repo = SalesStub('director');
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(home: ProductsView(repository: repo)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-product')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('product-code')), 'MAY01');
    await tester.enterText(find.byKey(const Key('product-name')), 'Máy giặt');
    await tester.enterText(find.byKey(const Key('product-price')), '1.500.000');
    await tester.tap(find.byKey(const Key('save-product')));
    await tester.pumpAndSettle();
    expect(repo.catalog.last.price, 1500000);
    expect(find.text('MAY01 • Máy giặt'), findsOneWidget);
  });

  testWidgets('Employee catalog has no product editing controls', (
    tester,
  ) async {
    final repo = SalesStub('employee');
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(home: ProductsView(repository: repo)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('add-product')), findsNothing);
    expect(find.byTooltip('Sửa TV01'), findsNothing);
    expect(find.text('TV01 • Tivi 55 inch'), findsOneWidget);
  });

  testWidgets(
    'Employee order calculates product quantities and retries with the same key',
    (tester) async {
      session(DemoAccounts.employee);
      final repo = SalesStub('employee')..failSell = true;
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(
          home: SaleFormView(
            repository: repo,
            initialDate: DateTime(2026, 11, 15),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('select-product-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick-p1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('sale-quantity-0')), '2');
      await reveal(tester, find.byKey(const Key('add-sale-line')));
      await tester.tap(find.byKey(const Key('add-sale-line')));
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const Key('select-product-1')));
      await tester.tap(find.byKey(const Key('select-product-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick-p2')));
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const Key('sale-quantity-1')));
      await tester.enterText(find.byKey(const Key('sale-quantity-1')), '3');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const Key('sale-total')));
      expect(
        tester.widget<Text>(find.byKey(const Key('sale-total'))).data,
        '1.100 đ',
      );
      await reveal(tester, find.byKey(const Key('save-sale')));
      await tester.tap(find.byKey(const Key('save-sale')));
      await tester.pumpAndSettle();
      expect(repo.bodies.length, 1);
      expect(repo.bodies[0]['sold_on'], '2026-11-15');
      expect((repo.bodies[0]['lines'] as List)[0]['product_version'], 1);
      expect(
        (repo.bodies[0]['lines'] as List)[0].containsKey('unit_price'),
        isFalse,
      );
      repo.failSell = false;
      await reveal(tester, find.byKey(const Key('save-sale')));
      await tester.tap(find.byKey(const Key('save-sale')));
      await tester.pumpAndSettle();
      expect(repo.bodies.length, 2);
      expect(
        repo.bodies[0]['submission_key'],
        repo.bodies[1]['submission_key'],
      );
    },
  );

  testWidgets('Invalid quantity is rejected before saving', (tester) async {
    session(DemoAccounts.employee);
    final repo = SalesStub('employee');
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(home: SaleFormView(repository: repo)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('select-product-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-p1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('sale-quantity-0')), '1.5');
    await reveal(tester, find.byKey(const Key('save-sale')));
    await tester.tap(find.byKey(const Key('save-sale')));
    await tester.pumpAndSettle();
    expect(repo.bodies, isEmpty);
    expect(find.textContaining('số lượng nguyên'), findsOneWidget);
  });

  testWidgets(
    'Manager confirms pending orders for one employee in the current month',
    (tester) async {
      final repo = SalesStub('regionalManager');
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(
          home: StoreRevenueView(
            storeId: 'q7',
            month: '2026-12',
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nguyễn Văn An'), findsOneWidget);
      await reveal(tester, find.byKey(const Key('confirm-employee-one')));
      await tester.tap(find.byKey(const Key('confirm-employee-one')));
      await tester.pumpAndSettle();
      expect(repo.confirmCalls, 0);
      await tester.tap(find.byKey(const Key('confirm-sales-action')));
      await tester.pumpAndSettle();
      expect(repo.confirmCalls, 1);
      expect(repo.employeeConfirmation, ['q7', 'one', '2026-12', 1]);
      expect(repo.closed, isTrue);
      expect(find.byKey(const Key('confirm-employee-one')), findsNothing);
      await tester.drag(find.byType(ListView).first, const Offset(0, 1000));
      await tester.pumpAndSettle();
      expect(find.text('Đã chốt tất cả đơn hiện có'), findsOneWidget);
    },
  );

  testWidgets(
    'Partial store revenue shows pending amounts and employee actions',
    (tester) async {
      final repo = SalesStub('regionalManager')
        ..closed = true
        ..additionalEmployee = true;
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(
          home: StoreRevenueView(
            storeId: 'q7',
            month: '2026-12',
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Đã chốt một phần'), findsOneWidget);
      expect(find.text('Chờ chốt: 300 đ • 1 đơn'), findsWidgets);
      expect(find.byKey(const Key('confirm-employee-one')), findsNothing);
      await reveal(tester, find.byKey(const Key('confirm-employee-two')));
      expect(find.byKey(const Key('confirm-employee-two')), findsOneWidget);
    },
  );

  testWidgets('Manager confirms a single order and it becomes locked', (
    tester,
  ) async {
    final repo = SalesStub('regionalManager');
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(
        home: SaleDetailView(orderId: 'order1', repository: repo),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Chờ chốt doanh thu'), findsOneWidget);
    await reveal(tester, find.byKey(const Key('confirm-sale')));
    await tester.tap(find.byKey(const Key('confirm-sale')));
    await tester.pumpAndSettle();
    expect(repo.confirmCalls, 0);
    await tester.tap(find.byKey(const Key('confirm-sales-action')));
    await tester.pumpAndSettle();
    expect(repo.confirmCalls, 1);
    expect(find.text('Đã chốt doanh thu'), findsOneWidget);
    expect(find.byKey(const Key('confirm-sale')), findsNothing);
    expect(find.byKey(const Key('cancel-sale')), findsNothing);
  });

  testWidgets('Employee sees confirmation without management actions', (
    tester,
  ) async {
    final repo = SalesStub('employee')..closed = true;
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(
        home: SaleDetailView(orderId: 'order1', repository: repo),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Đã chốt doanh thu'), findsOneWidget);
    expect(find.text('Xác nhận bởi: Quản lý Bình'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('confirm-sale')), findsNothing);
    expect(find.byKey(const Key('reopen-sale')), findsNothing);
    expect(find.byKey(const Key('cancel-sale')), findsNothing);
  });

  testWidgets('Director can revoke just one order with a reason', (
    tester,
  ) async {
    final repo = SalesStub('director')..closed = true;
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(
        home: SaleDetailView(orderId: 'order1', repository: repo),
      ),
    );
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const Key('reopen-sale')));
    await tester.tap(find.byKey(const Key('reopen-sale')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-sales-action')));
    await tester.pumpAndSettle();
    expect(repo.reopenReason, isNull);
    await tester.enterText(find.byType(TextField), 'Cần kiểm tra lại đơn bán');
    await tester.tap(find.byKey(const Key('confirm-sales-action')));
    await tester.pumpAndSettle();
    expect(repo.reopenReason, 'Cần kiểm tra lại đơn bán');
    expect(repo.closed, isFalse);
    expect(find.text('Chờ chốt doanh thu'), findsOneWidget);
  });

  testWidgets('Director cannot confirm; reopening requires a reason', (
    tester,
  ) async {
    final repo = SalesStub('director')..closed = true;
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(
        home: StoreRevenueView(
          storeId: 'q7',
          month: '2026-11',
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('confirm-store-revenue')), findsNothing);
    await reveal(tester, find.byKey(const Key('reopen-store-revenue')));
    await tester.tap(find.byKey(const Key('reopen-store-revenue')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-sales-action')));
    await tester.pumpAndSettle();
    expect(repo.reopenReason, isNull);
    await tester.enterText(
      find.byType(TextField),
      'Bổ sung một hóa đơn bị thiếu',
    );
    await tester.tap(find.byKey(const Key('confirm-sales-action')));
    await tester.pumpAndSettle();
    expect(repo.reopenReason, 'Bổ sung một hóa đơn bị thiếu');
    expect(repo.closed, isFalse);
  });

  testWidgets('Confirmed revenue is shown with its source', (tester) async {
    final repo = SalesStub('employee')..closed = true;
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(
        home: PayrollRevenueView(
          repository: repo,
          initialMonth: DateTime(2026, 11),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nguyễn Văn An'), findsOneWidget);
    expect(find.text('200 đ'), findsWidgets);
    expect(find.textContaining('Quản lý Bình'), findsOneWidget);
    expect(find.byKey(const Key('confirm-store-revenue')), findsNothing);
  });

  testWidgets(
    'KPI displays actual sales percentage separately from confirmed revenue',
    (tester) async {
      session(DemoAccounts.employee);
      await tester.pumpWidget(
        GetMaterialApp(
          home: KpiView(
            repository: RevenueKpiStub(),
            initialMonth: DateTime(2026, 11),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Đạt 65.0% KPI tháng'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('kpi-revenue'))).data,
        '650 đ',
      );
      expect(find.text('Doanh thu đã chốt: 500 đ'), findsOneWidget);
    },
  );

  testWidgets('Order and product picker fit narrow screens with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    session(DemoAccounts.employee);
    final repo = SalesStub('employee');
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: SaleFormView(repository: repo),
      ),
    );
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const Key('select-product-0')));
    await tester.tap(find.byKey(const Key('select-product-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pick-p1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
