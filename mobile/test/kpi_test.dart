import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/core/network/hrm_api_client.dart';
import 'package:hrm_mobile/features/kpi/repositories/kpi_repository.dart';
import 'package:hrm_mobile/features/kpi/views/kpi_view.dart';

class KpiStub implements KpiRepository {
  KpiStub(this.role);
  final String role;
  int total = 1000;
  final amounts = <String, int>{'one': 200, 'two': 0};
  bool fail = false;
  int writes = 0;
  final loaded = <String>[];
  bool? allocatedToManager;
  @override
  Future<MonthlyKpi> load(String month) async {
    loaded.add(month);
    final exists = month == '2026-12';
    return MonthlyKpi(
      month: month,
      role: role,
      exists: exists,
      total: exists ? total : 0,
      allocated: exists && role != 'employee'
          ? amounts.values.fold(0, (a, b) => a + b)
          : 0,
      remaining: exists && role != 'employee'
          ? total - amounts.values.fold(0, (a, b) => a + b)
          : 0,
      recipients: role == 'employee'
          ? []
          : [
              KpiRecipient(
                uid: 'one',
                name: 'Nguyễn Văn An',
                regionName: 'Miền Nam',
                storeName: 'Quận 7',
                amount: exists ? amounts['one']! : 0,
                allocated: role == 'director' ? 100 : 0,
                available: true,
              ),
              KpiRecipient(
                uid: 'two',
                name: 'Trần Thị Bình',
                regionName: 'Miền Nam',
                storeName: 'Quận 1',
                amount: exists ? amounts['two']! : 0,
                allocated: 0,
                available: true,
              ),
            ],
      sources: role == 'employee' && exists
          ? [
              KpiSource(
                name: 'Quản lý A',
                storeName: 'Quận 7',
                regionName: 'Miền Nam',
                amount: total,
              ),
            ]
          : [],
    );
  }

  @override
  Future<void> setTotal(String month, int amount) async {
    if (fail) throw const ApiFailure('KPI đã thay đổi. Vui lòng tải lại.');
    writes++;
    total = amount;
  }

  @override
  Future<void> allocate(
    String month,
    String uid,
    int amount, {
    required bool toManager,
  }) async {
    if (fail) throw const ApiFailure('KPI đã thay đổi. Vui lòng tải lại.');
    writes++;
    amounts[uid] = amount;
    allocatedToManager = toManager;
  }
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

  test(
    'Currency input preserves whole VND and rejects negative/fractional values',
    () {
      expect(parseKpiAmount('100.000.000'), 100000000);
      expect(parseKpiAmount('100000000'), 100000000);
      expect(parseKpiAmount('-100'), isNull);
      expect(parseKpiAmount('1.5'), isNull);
      expect(parseKpiAmount('abc'), isNull);
    },
  );

  test('API uses requested month and role-specific allocation path', () async {
    final api = HrmApiClient(
      tokenProvider: () async => 'token',
      client: MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer token');
        if (request.method == 'GET') {
          expect(request.url.queryParameters['month'], '2026-12');
          return http.Response(
            jsonEncode({
              'month': '2026-12',
              'role': 'employee',
              'exists': false,
              'total': 0,
              'allocated': 0,
              'remaining': 0,
              'recipients': [],
              'sources': [],
            }),
            200,
          );
        }
        expect(request.url.path, '/api/kpi/employees/employee-1');
        expect(jsonDecode(request.body)['amount'], 500000);
        return http.Response('{"saved":true}', 200);
      }),
    );
    final repo = ApiKpiRepository(api: api);
    expect((await repo.load('2026-12')).total, 0);
    await repo.allocate('2026-12', 'employee-1', 500000, toManager: false);
    repo.close();
  });

  Future<KpiStub> mount(WidgetTester tester, String role) async {
    Get.put(
      SessionService(
        initial: UserSession(
          userId: 'test-user',
          name: 'Test',
          initials: 'TE',
          role: role == 'director'
              ? UserRole.director
              : role == 'regionalManager'
              ? UserRole.regionalManager
              : UserRole.employee,
          regionId: 'south',
          regionName: 'Miền Nam',
          location: 'Quận 7',
          schedule: const WorkSchedule(
            type: ScheduleType.fixed,
            label: 'Giờ hành chính',
            hours: '8–17',
            days: 'Thứ 2–6',
          ),
        ),
        allowUserSwitch: false,
      ),
    );
    final repo = KpiStub(role);
    await tester.pumpWidget(
      GetMaterialApp(
        home: KpiView(repository: repo, initialMonth: DateTime(2026, 12)),
      ),
    );
    await tester.pumpAndSettle();
    return repo;
  }

  Future<void> saveAmount(WidgetTester tester, String amount) async {
    await tester.enterText(find.byKey(const Key('kpi-amount')), amount);
    await tester.tap(find.byKey(const Key('kpi-save')));
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, String uid) async {
    final finder = find.byKey(ValueKey('kpi-allocate-$uid'));
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Director sets monthly total and freely allocates within budget',
    (tester) async {
      final repo = await mount(tester, 'director');
      await tester.tap(find.byKey(const Key('kpi-set-total')));
      await tester.pumpAndSettle();
      await saveAmount(tester, '2.000');
      expect(repo.total, 2000);
      await reveal(tester, 'one');
      await tester.tap(find.byKey(const ValueKey('kpi-allocate-one')));
      await tester.pumpAndSettle();
      await saveAmount(tester, '1.500');
      expect(repo.amounts['one'], 1500);
      expect(repo.allocatedToManager, isTrue);
      await tester.scrollUntilVisible(
        find.byKey(const Key('kpi-remaining')),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Chưa phân bổ: 500 đ'), findsOneWidget);
    },
  );

  testWidgets(
    'Manager sees stores and cannot overallocate or edit company total',
    (tester) async {
      final repo = await mount(tester, 'regionalManager');
      expect(find.byKey(const Key('kpi-set-total')), findsNothing);
      await reveal(tester, 'one');
      expect(find.text('Quận 7'), findsWidgets);
      await reveal(tester, 'two');
      await tester.tap(find.byKey(const ValueKey('kpi-allocate-two')));
      await tester.pumpAndSettle();
      await saveAmount(tester, '900');
      expect(repo.writes, 0);
      expect(find.textContaining('Vượt mức'), findsOneWidget);
      await saveAmount(tester, '600');
      expect(repo.amounts['two'], 600);
      expect(repo.allocatedToManager, isFalse);
      await tester.scrollUntilVisible(
        find.byKey(const Key('kpi-remaining')),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Chưa phân bổ: 200 đ'), findsOneWidget);
    },
  );

  testWidgets('Employee reads own target without allocation controls', (
    tester,
  ) async {
    await mount(tester, 'employee');
    expect(find.text('Quản lý giao: Quản lý A'), findsOneWidget);
    expect(find.byKey(const Key('kpi-set-total')), findsNothing);
    expect(find.text('Giao KPI'), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('kpi-total'))).data,
      '1.000 đ',
    );
  });

  testWidgets('Conflict keeps dialog open and allows a successful retry', (
    tester,
  ) async {
    final repo = await mount(tester, 'director');
    repo.fail = true;
    await tester.tap(find.byKey(const Key('kpi-set-total')));
    await tester.pumpAndSettle();
    await saveAmount(tester, '1200');
    expect(find.text('KPI đã thay đổi. Vui lòng tải lại.'), findsOneWidget);
    expect(repo.total, 1000);
    repo.fail = false;
    await tester.tap(find.byKey(const Key('kpi-save')));
    await tester.pumpAndSettle();
    expect(repo.total, 1200);
    await tester.tap(find.byTooltip('Tháng sau'));
    await tester.pumpAndSettle();
    expect(repo.loaded.last, '2027-01');
    expect(find.text('Chưa đặt KPI tổng cho tháng này.'), findsOneWidget);
  });

  testWidgets('KPI remains usable on narrow screens with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await mount(tester, 'regionalManager');
    await reveal(tester, 'one');
    await tester.tap(find.byKey(const ValueKey('kpi-allocate-one')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('kpi-save')).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
