import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hrm_mobile/features/payroll/repositories/payroll_repository.dart';
import 'package:hrm_mobile/features/payroll/views/payroll_view.dart';
import 'package:hrm_mobile/features/payroll/views/payroll_detail_view.dart';
import 'package:hrm_mobile/features/payroll/views/payroll_settings_view.dart';

class PayrollStub extends PayrollRepository {
  PayrollStub(this.role);
  final String role;
  bool closed = false;
  String? usedFingerprint, reason, startDate;
  PayrollJson? saved;
  PayrollJson? policy, previousPolicy;
  final employees = <PayrollJson>[
    {
      'uid': 'one',
      'name': 'Nguyễn Văn An',
      'store_name': 'Quận 7',
      'started_on': '2025-11-01',
      'version': 1,
    },
  ];
  PayrollStatement get statement => PayrollStatement({
    'employee_uid': 'one',
    'employee_name': 'Nguyễn Văn An',
    'store_name': 'Quận 7',
    'status': closed ? 'closed' : 'draft',
    'started_on': '2025-11-01',
    'tenure_months': 12,
    'salary_tier_months': 12,
    'policy_version': 1,
    'base_salary': 6000000,
    'commission': 20000,
    'training_deduction': 0,
    'employee_penalty': 200000,
    'penalty_reason': 'Nộp báo cáo tháng muộn',
    'deduction_mode': 'manual',
    'total': 5820000,
    'confirmed_revenue': 1000000,
    'pending_revenue': 0,
    'errors': <String>[],
    'fingerprint': 'a' * 64,
    'statement_id': 'salary-1',
    'statement_version': 1,
    'closed_by_name': 'Quản lý Bình',
    'can_close': !closed && role != 'employee',
    'can_reopen': closed && role == 'director',
    'commission_lines': [
      {
        'store_name': 'Quận 7',
        'grade': 'A',
        'rate_bps': 200,
        'revenue': 1000000,
        'commission': 20000,
        'order_ids': ['sale-1'],
      },
    ],
    'training_lines': [],
  });
  @override
  Future<PayrollPage> load(String month) async =>
      PayrollPage(role, [statement]);
  @override
  Future<(String, PayrollStatement)> detail(String uid, String month) async =>
      (role, statement);
  @override
  Future<PayrollJson> settings(String month) async => {
    'policy': policy,
    'previous_policy': previousPolicy,
    'defaults': {'penalty': 0},
    'stores': [
      {'id': 'q7', 'name': 'Quận 7', 'region_name': 'Miền Nam'},
    ],
    'employees': employees,
  };
  @override
  Future<void> saveSettings(PayrollJson body) async {
    saved = jsonDecode(jsonEncode(body)) as PayrollJson;
    policy = {'version': 1, 'settings': saved};
  }

  @override
  Future<void> saveProfile(String uid, String startedOn, int version) async {
    expect(uid, 'one');
    expect(version, 1);
    startDate = startedOn;
  }

  @override
  Future<void> closeSalary(String uid, String month, String fingerprint) async {
    expect(uid, 'one');
    expect(month, '2026-11');
    usedFingerprint = fingerprint;
    closed = true;
  }

  @override
  Future<void> reopen(
    String uid,
    String month,
    String statementId,
    String reason,
  ) async {
    expect(statementId, 'salary-1');
    this.reason = reason;
    closed = false;
  }
}

class LegacyTrainingPayrollStub extends PayrollStub {
  LegacyTrainingPayrollStub() : super('employee') {
    closed = true;
  }
  @override
  PayrollStatement get statement {
    final data = {...super.statement.data}
      ..remove('deduction_mode')
      ..remove('employee_penalty')
      ..remove('penalty_reason');
    data['training_deduction'] = 200000;
    data['training_lines'] = [
      {
        'title': 'Đào tạo sản phẩm cũ',
        'ends_at': '2026-11-15T03:00:00Z',
        'attended': false,
        'deduction': 200000,
      },
    ];
    return PayrollStatement(data);
  }
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

  testWidgets(
    'Archived training deductions retain their original explanation',
    (tester) async {
      final repo = LegacyTrainingPayrollStub();
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(
          home: PayrollDetailView(
            uid: 'one',
            month: '2026-11',
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Giảm trừ đào tạo:'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Đào tạo sản phẩm cũ'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Đào tạo sản phẩm cũ'), findsOneWidget);
      expect(find.text('Tổng: 5.820.000 đ'), findsOneWidget);
    },
  );

  testWidgets(
    'Employee penalties require reasons and remain separate for each person',
    (tester) async {
      final repo = PayrollStub('director')
        ..policy = {
          'version': 1,
          'settings': {
            'tiers': [
              {'min_months': 0, 'amount': 5000000},
            ],
            'rates': {'A': 250, 'B': 150, 'C': 100},
            'store_grades': {'q7': 'A'},
            'employees': {},
          },
        };
      repo.employees.add({
        'uid': 'two',
        'name': 'Trần Văn Bình',
        'store_name': 'Quận 7',
        'started_on': null,
        'version': 0,
      });
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(home: PayrollSettingsView(repository: repo)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nhân viên'));
      await tester.pumpAndSettle();
      final scroll = find
          .descendant(
            of: find.byKey(const Key('salary-staff-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      Future<void> fill(String key, String value) async {
        await tester.scrollUntilVisible(
          find.byKey(Key(key)),
          180,
          scrollable: scroll,
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(Key(key)), value);
      }

      await fill('employee-salary-penalty-one', '100000');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-salary-policy')));
      await tester.pumpAndSettle();
      expect(repo.saved, isNull);
      expect(find.textContaining('cần lý do phạt'), findsOneWidget);
      await fill('employee-salary-reason-one', 'Báo cáo tháng muộn');
      await fill('employee-salary-penalty-two', '50000');
      await fill('employee-salary-reason-two', 'Thiếu nội dung báo cáo');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-salary-policy')));
      await tester.pumpAndSettle();
      expect(repo.saved!['employees'], {
        'one': {'penalty': 100000, 'penalty_reason': 'Báo cáo tháng muộn'},
        'two': {'penalty': 50000, 'penalty_reason': 'Thiếu nội dung báo cáo'},
      });
    },
  );

  testWidgets(
    'Copying employee salary policy starts personal penalties at zero',
    (tester) async {
      final repo = PayrollStub('director')
        ..previousPolicy = {
          'settings': {
            'tiers': [
              {'min_months': 0, 'amount': 5000000},
            ],
            'rates': {'A': 200, 'B': 150, 'C': 100},
            'store_grades': {'q7': 'A'},
            'employees': {
              'one': {
                'penalty': 200000,
                'penalty_reason': 'Lý do của tháng trước',
              },
            },
          },
        };
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(home: PayrollSettingsView(repository: repo)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('copy-salary-policy')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-salary-policy')));
      await tester.pumpAndSettle();
      expect(repo.saved!['employees'], isEmpty);
      expect(repo.saved!['rates'], {'A': 200, 'B': 150, 'C': 100});
    },
  );
  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      220,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Director can open salary configuration; employee has no configuration action',
    (tester) async {
      final director = PayrollStub('director');
      addTearDown(director.close);
      await tester.pumpWidget(
        GetMaterialApp(home: PayrollView(repository: director)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('payroll-settings')), findsOneWidget);
      final employee = PayrollStub('employee');
      addTearDown(employee.close);
      await tester.pumpWidget(
        GetMaterialApp(
          home: PayrollView(key: const Key('employee'), repository: employee),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('payroll-settings')), findsNothing);
      expect(find.text('5.820.000 đ'), findsOneWidget);
    },
  );
  testWidgets(
    'Salary detail explains base, store commission and individual penalty reason',
    (tester) async {
      final repo = PayrollStub('employee');
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(
          home: PayrollDetailView(
            uid: 'one',
            month: '2026-11',
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Thâm niên cuối tháng: 12 tháng'), findsOneWidget);
      expect(find.text('Tổng: 5.820.000 đ'), findsOneWidget);
      expect(find.text('Lý do phạt: Nộp báo cáo tháng muộn'), findsOneWidget);
      await reveal(tester, find.text('Cấp A • Hệ số 2.00%'));
      expect(find.text('Cấp A • Hệ số 2.00%'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -1500));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('close-salary')), findsNothing);
      expect(find.byKey(const Key('reopen-salary')), findsNothing);
      expect(find.text('Đào tạo đã kết thúc trong tháng'), findsNothing);
    },
  );
  testWidgets(
    'Manager finalizes exactly the previewed fingerprint after confirmation',
    (tester) async {
      final repo = PayrollStub('regionalManager');
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(
          home: PayrollDetailView(
            uid: 'one',
            month: '2026-11',
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const Key('close-salary')));
      await tester.tap(find.byKey(const Key('close-salary')));
      await tester.pumpAndSettle();
      expect(repo.usedFingerprint, isNull);
      await tester.tap(find.byKey(const Key('confirm-sales-action')));
      await tester.pumpAndSettle();
      expect(repo.usedFingerprint, 'a' * 64);
      expect(repo.closed, isTrue);
      expect(find.byKey(const Key('close-salary')), findsNothing);
    },
  );
  testWidgets('Director reopens a frozen salary only with a reason', (
    tester,
  ) async {
    final repo = PayrollStub('director')..closed = true;
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(
        home: PayrollDetailView(uid: 'one', month: '2026-11', repository: repo),
      ),
    );
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const Key('reopen-salary')));
    await tester.tap(find.byKey(const Key('reopen-salary')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-sales-action')));
    await tester.pumpAndSettle();
    expect(repo.reason, isNull);
    await tester.enterText(
      find.byType(TextField),
      'Điều chỉnh xác nhận đào tạo',
    );
    await tester.tap(find.byKey(const Key('confirm-sales-action')));
    await tester.pumpAndSettle();
    expect(repo.reason, 'Điều chỉnh xác nhận đào tạo');
    expect(repo.closed, isFalse);
  });
  testWidgets(
    'Director saves tenure salary, precise percentage, grade and editable initial penalty',
    (tester) async {
      final repo = PayrollStub('director');
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(
          home: PayrollSettingsView(
            repository: repo,
            initialMonth: DateTime(2026, 11),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const Key('salary-base-0')));
      await tester.enterText(
        find.byKey(const Key('salary-base-0')),
        '5.000.000',
      );
      for (final e in {'A': '2,5', 'B': '1.5', 'C': '1'}.entries) {
        await reveal(tester, find.byKey(Key('salary-rate-${e.key}')));
        await tester.enterText(
          find.byKey(Key('salary-rate-${e.key}')),
          e.value,
        );
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cấp điểm bán'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cấp A').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nhân viên'));
      await tester.pumpAndSettle();
      final staffScroll = find
          .descendant(
            of: find.byKey(const Key('salary-staff-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('employee-salary-penalty-one')),
        180,
        scrollable: staffScroll,
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('employee-salary-penalty-one')),
            )
            .controller!
            .text,
        '0',
      );
      await tester.enterText(
        find.byKey(const Key('employee-salary-penalty-one')),
        '150.000',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('employee-salary-reason-one')),
        180,
        scrollable: staffScroll,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('employee-salary-reason-one')),
        'Chậm nộp báo cáo tháng',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-salary-policy')));
      await tester.pumpAndSettle();
      expect(repo.saved!['tiers'], [
        {'min_months': 0, 'amount': 5000000},
      ]);
      expect(repo.saved!['rates'], {'A': 250, 'B': 150, 'C': 100});
      expect(repo.saved!['employees'], {
        'one': {'penalty': 150000, 'penalty_reason': 'Chậm nộp báo cáo tháng'},
      });
      expect(repo.saved!['store_grades'], {'q7': 'A'});
      expect(repo.saved!['expected_version'], 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Missing financial amounts cannot save as implicit zero values', (
    tester,
  ) async {
    final repo = PayrollStub('director');
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(home: PayrollSettingsView(repository: repo)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-salary-policy')));
    await tester.pumpAndSettle();
    expect(repo.saved, isNull);
    expect(find.textContaining('mức lương hợp lệ'), findsOneWidget);
  });
  testWidgets(
    'Director records employment date separately from monthly policy',
    (tester) async {
      final repo = PayrollStub('director');
      addTearDown(repo.close);
      await tester.pumpWidget(
        GetMaterialApp(home: PayrollSettingsView(repository: repo)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nhân viên'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('salary-start-one')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(repo.startDate, '2025-11-01');
      expect(repo.saved, isNull);
    },
  );
  testWidgets('Salary configuration fits narrow screen and large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = PayrollStub('director');
    addTearDown(repo.close);
    await tester.pumpWidget(
      GetMaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: PayrollSettingsView(repository: repo),
      ),
    );
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const Key('salary-base-0')));
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Cấp điểm bán'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cấp điểm bán'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(DropdownButtonFormField<String>),
      150,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('salary-stores-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
