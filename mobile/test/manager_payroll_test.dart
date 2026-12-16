import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hrm_mobile/features/payroll/repositories/payroll_repository.dart';
import 'package:hrm_mobile/features/payroll/views/manager_payroll_settings_view.dart';
import 'package:hrm_mobile/features/payroll/views/payroll_detail_view.dart';
import 'package:hrm_mobile/features/payroll/views/payroll_view.dart';

class ManagerPayrollStub extends PayrollRepository {
  ManagerPayrollStub(this.role);
  final String role;
  bool closed = false;
  PayrollJson? saved, policy, previousPolicy;
  String? usedFingerprint, startDate;
  PayrollStatement get statement => PayrollStatement({
    'target_role': 'regionalManager',
    'employee_uid': 'manager-a',
    'employee_name': 'Quản lý Bình',
    'region_name': 'Miền Nam',
    'store_name': '',
    'started_on': '2025-11-01',
    'tenure_months': 12,
    'salary_tier_months': 12,
    'base_salary': 10000000,
    'commission': 30000,
    'manager_penalty': 200000,
    'penalty_reason': 'Nộp báo cáo tổng hợp muộn',
    'confirmed_revenue': 4000000,
    'pending_revenue': 0,
    'manager_rate_bps': 75,
    'shared_manager_rate': true,
    'total': 9830000,
    'errors': <String>[],
    'training_lines': [],
    'commission_lines': [
      {
        'store_name': 'Quận 7',
        'revenue': 1000000,
        'order_ids': ['one'],
      },
      {
        'store_name': 'Quận 1',
        'revenue': 3000000,
        'order_ids': ['two'],
      },
    ],
    'status': closed ? 'closed' : 'draft',
    'fingerprint': 'b' * 64,
    'policy_version': 1,
    'statement_id': 'manager-salary-1',
    'statement_version': 1,
    'closed_by_name': 'Giám đốc',
    'can_close': role == 'director' && !closed,
    'can_reopen': role == 'director' && closed,
  });
  @override
  Future<PayrollPage> load(String month) async =>
      PayrollPage(role, [statement]);
  @override
  Future<(String, PayrollStatement)> detail(String uid, String month) async =>
      (role, statement);
  @override
  Future<PayrollJson> managerSettings(String month) async => {
    'policy': policy,
    'previous_policy': previousPolicy,
    'managers': [
      {
        'uid': 'manager-a',
        'name': 'Quản lý Bình',
        'region_name': 'Miền Nam',
        'started_on': '2025-11-01',
        'version': 1,
      },
      {
        'uid': 'manager-b',
        'name': 'Quản lý An',
        'region_name': 'Miền Bắc',
        'started_on': null,
        'version': 0,
      },
    ],
  };
  @override
  Future<void> saveManagerSettings(PayrollJson body) async {
    saved = jsonDecode(jsonEncode(body)) as PayrollJson;
    policy = {
      'version': payrollNumber(policy?['version']) + 1,
      'settings': saved,
    };
  }

  @override
  Future<void> saveProfile(String uid, String startedOn, int version) async {
    expect(uid, 'manager-a');
    expect(version, 1);
    startDate = startedOn;
  }

  @override
  Future<void> closeSalary(String uid, String month, String fingerprint) async {
    expect(uid, 'manager-a');
    expect(month, '2026-11');
    usedFingerprint = fingerprint;
    closed = true;
  }
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

  testWidgets(
    'Legacy conflicting rates need an explicit common rate while keeping personal penalties',
    (tester) async {
      final repo = ManagerPayrollStub('director')
        ..policy = {
          'version': 1,
          'requires_review': true,
          'settings': {
            'tiers': [
              {'min_months': 0, 'amount': 8000000},
            ],
            'rate_bps': null,
            'managers': {
              'manager-a': {
                'penalty': 100000,
                'penalty_reason': 'Khoản phạt cũ',
              },
            },
          },
        };
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(home: ManagerPayrollSettingsView(repository: repo)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-manager-salary')));
      await tester.pumpAndSettle();
      expect(repo.saved, isNull);
      expect(find.textContaining('Nhập hệ số hoa hồng chung'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('manager-salary-common-rate')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('manager-salary-common-rate')),
        '0,75',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-manager-salary')));
      await tester.pumpAndSettle();
      expect(repo.saved!['rate_bps'], 75);
      expect(repo.saved!['expected_version'], 1);
      expect(repo.saved!['managers'], {
        'manager-a': {'penalty': 100000, 'penalty_reason': 'Khoản phạt cũ'},
      });
    },
  );
  Future<void> reveal(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      230,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  Future<void> fill(WidgetTester tester, String key, String value) async {
    final finder = find.byKey(Key(key));
    await reveal(tester, finder);
    await tester.enterText(finder, value);
  }

  testWidgets(
    'Director sees a distinct manager configuration entry; manager sees own salary',
    (tester) async {
      final director = ManagerPayrollStub('director');
      addTearDown(director.close);
      await tester.pumpWidget(
        GetMaterialApp(home: PayrollView(repository: director)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manager-payroll-settings')), findsOneWidget);
      await tester.tap(find.byKey(const Key('manager-payroll-settings')));
      await tester.pumpAndSettle();
      expect(find.byType(ManagerPayrollSettingsView), findsOneWidget);
      Get.back<void>();
      await tester.pumpAndSettle();
      final manager = ManagerPayrollStub('regionalManager');
      addTearDown(manager.close);
      await tester.pumpWidget(
        GetMaterialApp(
          home: PayrollView(key: const Key('manager'), repository: manager),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manager-payroll-settings')), findsNothing);
      await reveal(tester, find.text('Lương của tôi • Quản lý khu vực'));
      expect(find.text('Miền Nam'), findsOneWidget);
    },
  );
  testWidgets(
    'Manager salary shows regional rate and manual penalty without staff grading or training',
    (tester) async {
      final repo = ManagerPayrollStub('regionalManager');
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(
          home: PayrollDetailView(
            uid: 'manager-a',
            month: '2026-11',
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tổng: 9.830.000 đ'), findsOneWidget);
      expect(
        find.text('Lý do phạt: Nộp báo cáo tổng hợp muộn'),
        findsOneWidget,
      );
      await reveal(tester, find.text('Hệ số quản lý chung: 0.75%'));
      expect(find.text('Hệ số quản lý chung: 0.75%'), findsOneWidget);
      await reveal(tester, find.text('Quận 1'));
      await tester.drag(find.byType(ListView).first, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.textContaining('Chưa phân cấp'), findsNothing);
      expect(find.text('Đào tạo đã kết thúc trong tháng'), findsNothing);
      expect(find.byKey(const Key('close-salary')), findsNothing);
    },
  );
  testWidgets(
    'Director finalizes manager salary after reviewing the current preview',
    (tester) async {
      final repo = ManagerPayrollStub('director');
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(
          home: PayrollDetailView(
            uid: 'manager-a',
            month: '2026-11',
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const Key('close-salary')));
      expect(find.text('Chốt lương quản lý'), findsOneWidget);
      await tester.tap(find.byKey(const Key('close-salary')));
      await tester.pumpAndSettle();
      expect(repo.usedFingerprint, isNull);
      await tester.tap(find.byKey(const Key('confirm-sales-action')));
      await tester.pumpAndSettle();
      expect(repo.usedFingerprint, 'b' * 64);
      expect(repo.closed, isTrue);
    },
  );
  testWidgets(
    'Director configures tenure tiers, one shared percentage and individual monthly penalties',
    (tester) async {
      final repo = ManagerPayrollStub('director');
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(
          home: ManagerPayrollSettingsView(
            repository: repo,
            initialMonth: DateTime(2026, 11),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await fill(tester, 'manager-salary-base-0', '7.000.000');
      await reveal(tester, find.byKey(const Key('add-manager-salary-tier')));
      await tester.tap(find.byKey(const Key('add-manager-salary-tier')));
      await tester.pumpAndSettle();
      await fill(tester, 'manager-salary-months-1', '12');
      await fill(tester, 'manager-salary-base-1', '10.000.000');
      await fill(tester, 'manager-salary-common-rate', '0,75');
      await fill(tester, 'manager-salary-penalty-manager-a', '200.000');
      await fill(
        tester,
        'manager-salary-reason-manager-a',
        'Nộp báo cáo tổng hợp muộn',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-manager-salary')));
      await tester.pumpAndSettle();
      expect(repo.saved!['tiers'], [
        {'min_months': 0, 'amount': 7000000},
        {'min_months': 12, 'amount': 10000000},
      ]);
      expect(repo.saved!['managers'], {
        'manager-a': {
          'penalty': 200000,
          'penalty_reason': 'Nộp báo cáo tổng hợp muộn',
        },
      });
      expect(repo.saved!['rate_bps'], 75);
      expect(repo.saved!['expected_version'], 0);
    },
  );
  testWidgets('A manager monthly penalty cannot save without a reason', (
    tester,
  ) async {
    final repo = ManagerPayrollStub('director');
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(home: ManagerPayrollSettingsView(repository: repo)),
    );
    await tester.pumpAndSettle();
    await fill(tester, 'manager-salary-base-0', '7000000');
    await fill(tester, 'manager-salary-common-rate', '1');
    await fill(tester, 'manager-salary-penalty-manager-a', '100000');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-manager-salary')));
    await tester.pumpAndSettle();
    expect(repo.saved, isNull);
    expect(find.textContaining('cần lý do phạt'), findsOneWidget);
  });
  testWidgets(
    'Copying a prior month copies salary tiers and rates and resets monthly penalties',
    (tester) async {
      final repo = ManagerPayrollStub('director')
        ..previousPolicy = {
          'settings': {
            'tiers': [
              {'min_months': 0, 'amount': 8000000},
            ],
            'rate_bps': 75,
            'managers': {
              'manager-a': {
                'penalty': 400000,
                'penalty_reason': 'Khoản phạt của tháng cũ',
              },
            },
          },
        };
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(home: ManagerPayrollSettingsView(repository: repo)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('copy-manager-salary')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-manager-salary')));
      await tester.pumpAndSettle();
      expect(repo.saved!['tiers'], [
        {'min_months': 0, 'amount': 8000000},
      ]);
      expect(repo.saved!['managers'], isEmpty);
      expect(repo.saved!['rate_bps'], 75);
    },
  );
  testWidgets(
    'Director records manager employment date without saving a monthly policy',
    (tester) async {
      final repo = ManagerPayrollStub('director');
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(home: ManagerPayrollSettingsView(repository: repo)),
      );
      await tester.pumpAndSettle();
      await reveal(
        tester,
        find.byKey(const Key('manager-salary-start-manager-a')),
      );
      await tester.tap(find.byKey(const Key('manager-salary-start-manager-a')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(repo.startDate, '2025-11-01');
      expect(repo.saved, isNull);
    },
  );
  testWidgets('Manager configuration fits a narrow screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = ManagerPayrollStub('director');
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: ManagerPayrollSettingsView(repository: repo),
      ),
    );
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const Key('manager-salary-common-rate')));
    expect(tester.takeException(), isNull);
  });
}
