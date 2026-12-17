import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hrm_mobile/core/access/access_service.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/features/employees/repositories/employee_repository.dart';
import 'package:hrm_mobile/features/employees/views/employee_management_view.dart';
import 'support/organization_stub.dart';

const account = EmployeeAccount(
  uid: 'employee-1',
  employeeCode: 'NV000001',
  username: 'nv001',
  name: 'Nguyễn Văn An',
  regionId: 'south',
  regionName: 'Miền Nam',
  location: 'Cửa hàng Quận 7',
  enabled: true,
  storeId: 'q7',
);
const admin = UserSession(
  userId: 'admin-uid',
  name: 'Admin',
  initials: 'AD',
  role: UserRole.director,
  regionId: 'head-office',
  regionName: 'Trụ sở',
  location: 'Trụ sở',
  isAdmin: true,
  schedule: WorkSchedule(
    type: ScheduleType.fixed,
    label: 'Giờ hành chính',
    hours: '08:00–17:00',
    days: 'Thứ 2–6',
  ),
);

class EmployeesStub implements EmployeeRepository {
  @override
  Future<EmployeeAccount> update(String uid, NewEmployee employee) async {
    final index = rows.indexWhere((r) => r.uid == uid);
    final old = rows[index];
    final updated = EmployeeAccount(
      uid: uid,
      employeeCode: old.employeeCode,
      username: employee.username,
      name: employee.name,
      regionId: employee.regionId,
      regionName: old.regionName,
      location: old.location,
      role: employee.role,
      storeId: employee.storeId ?? '',
      enabled: old.enabled,
    );
    rows[index] = updated;
    return updated;
  }

  @override
  Future<void> delete(String uid) async {
    rows.removeWhere((r) => r.uid == uid);
  }

  final rows = <EmployeeAccount>[];
  bool failCreate = false;
  int creates = 0;
  NewEmployee? lastCreated;
  @override
  Future<EmployeePage> list({String? pageToken}) async =>
      EmployeePage(List.of(rows), null);
  @override
  Future<EmployeeAccount> create(NewEmployee employee) async {
    creates++;
    lastCreated = employee;
    if (failCreate) {
      throw const EmployeeFailure(
        'Tên đăng nhập đã tồn tại. Vui lòng chọn tên khác.',
      );
    }
    rows.add(account);
    return account;
  }

  @override
  Future<EmployeeAccount> setEnabled(String uid, bool enabled) async {
    final row = EmployeeAccount(
      uid: uid,
      employeeCode: account.employeeCode,
      username: account.username,
      name: account.name,
      regionId: account.regionId,
      regionName: account.regionName,
      location: account.location,
      enabled: enabled,
    );
    rows[0] = row;
    return row;
  }
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

  test('Production business role alone cannot manage employee accounts', () {
    final director = SessionService(
      initial: DemoAccounts.director,
      allowUserSwitch: false,
    );
    expect(AccessService(director).can(AppPermission.manageEmployees), isFalse);
    expect(
      AccessService(
        SessionService(initial: admin, allowUserSwitch: false),
      ).can(AppPermission.manageEmployees),
      isTrue,
    );
  });

  test(
    'API sends Firebase ID token and preserves password in create body',
    () async {
      final client = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer firebase-test-token');
        expect(request.method, 'POST');
        expect(request.url.path, '/api/admin/employees');
        expect(jsonDecode(request.body)['password'], ' test-password ');
        return http.Response(
          jsonEncode({
            'uid': 'employee-1',
            'employee_code': 'NV000001',
            'username': 'nv001',
            'name': 'Nguyễn Văn An',
            'region_id': 'south',
            'region_name': 'Miền Nam',
            'location': 'Cửa hàng Quận 7',
            'enabled': true,
          }),
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final repository = ApiEmployeeRepository(
        client: client,
        baseUrl: 'http://localhost:8000',
        tokenProvider: () async => 'firebase-test-token',
      );
      final employee = await repository.create(
        const NewEmployee(
          username: 'nv001',
          name: 'Nguyễn Văn An',
          password: ' test-password ',
          regionId: 'south',
          location: 'Cửa hàng Quận 7',
        ),
      );
      expect(employee.uid, 'employee-1');
      expect(employee.employeeCode, 'NV000001');
    },
  );

  test('Missing session never calls the employee API', () async {
    final repository = ApiEmployeeRepository(
      client: MockClient((r) async => throw StateError('Must not call API')),
      tokenProvider: () async => null,
    );
    await expectLater(repository.list(), throwsA(isA<EmployeeFailure>()));
  });

  Future<EmployeesStub> mount(
    WidgetTester tester, {
    bool fail = false,
    List<EmployeeAccount> initialRows = const [],
  }) async {
    Get.put(SessionService(initial: admin, allowUserSwitch: false));
    final repository = EmployeesStub()..failCreate = fail;
    repository.rows.addAll(initialRows);
    await tester.pumpWidget(
      GetMaterialApp(
        home: EmployeeManagementView(
          repository: repository,
          organizationRepository: OrganizationStub(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return repository;
  }

  Future<void> fillForm(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('employee-add')));
    await tester.pumpAndSettle();
    for (final entry in {
      'employee-name': 'Nguyễn Văn An',
      'employee-username': 'nv001',
      'employee-password': 'test-password',
      'employee-confirm-password': 'test-password',
    }.entries) {
      await tester.ensureVisible(find.byKey(Key(entry.key)));
      await tester.enterText(find.byKey(Key(entry.key)), entry.value);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('employee-region')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('employee-region')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Miền Nam').last);
    await tester.pumpAndSettle();
    final store = find.byType(DropdownButtonFormField<String>).last;
    await tester.ensureVisible(store);
    await tester.tap(store);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cửa hàng Quận 7').last);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('employee-attendance-location')),
      findsOneWidget,
    );
    expect(
      find.textContaining('GPS theo điểm bán: 10.729000, 106.721000'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const Key('employee-create-submit')));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Admin creates employee, keeps own session, locks and unlocks employee',
    (tester) async {
      final repository = await mount(tester);
      await fillForm(tester);
      await tester.tap(find.byKey(const Key('employee-create-submit')));
      await tester.pumpAndSettle();
      expect(repository.creates, 1);
      expect(find.text('Nguyễn Văn An'), findsOneWidget);
      expect(find.text('Mã nhân viên: NV000001'), findsOneWidget);
      expect(Get.find<SessionService>().current.value!.userId, admin.userId);
      await tester.ensureVisible(
        find.byKey(const Key('employee-status-employee-1')),
      );
      await tester.tap(find.byKey(const Key('employee-status-employee-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(find.text('Đã khóa'), findsOneWidget);
      await tester.tap(find.byKey(const Key('employee-status-employee-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(find.text('Đang hoạt động'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Employee codes can be used to find an account', (tester) async {
    await mount(tester, initialRows: const [account]);
    await tester.enterText(find.byType(TextField).first, 'nv000001');
    await tester.pumpAndSettle();
    expect(find.text('Nguyễn Văn An'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'NV999999');
    await tester.pumpAndSettle();
    expect(find.text('Nguyễn Văn An'), findsNothing);
    expect(find.text('Không tìm thấy nhân viên phù hợp.'), findsOneWidget);
  });

  testWidgets('Duplicate username keeps form open for correction', (
    tester,
  ) async {
    final repository = await mount(tester, fail: true);
    await fillForm(tester);
    await tester.tap(find.byKey(const Key('employee-create-submit')));
    await tester.pumpAndSettle();
    expect(
      find.text('Tên đăng nhập đã tồn tại. Vui lòng chọn tên khác.'),
      findsOneWidget,
    );
    expect(repository.rows, isEmpty);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('employee-username')))
          .controller!
          .text,
      'nv001',
    );
  });

  testWidgets('Selecting manager assigns a region without a store', (
    tester,
  ) async {
    final repository = await mount(tester);
    await fillForm(tester);
    await tester.ensureVisible(find.byKey(const Key('employee-role')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('employee-role')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quản lý khu vực').last);
    await tester.pumpAndSettle();
    expect(find.text('Điểm bán'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('employee-create-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('employee-create-submit')));
    await tester.pumpAndSettle();
    expect(repository.lastCreated!.role, 'regionalManager');
    expect(repository.lastCreated!.regionId, 'south');
    expect(repository.lastCreated!.storeId, isNull);
  });

  testWidgets(
    'Admin edits an employee without entering a password and confirms deletion',
    (tester) async {
      final repository = await mount(tester, initialRows: [account]);
      await tester.ensureVisible(
        find.byKey(const ValueKey('employee-edit-employee-1')),
      );
      await tester.tap(find.byKey(const ValueKey('employee-edit-employee-1')));
      await tester.pumpAndSettle();
      expect(find.text('Sửa nhân viên'), findsOneWidget);
      expect(find.byKey(const Key('employee-password')), findsNothing);
      await tester.enterText(
        find.byKey(const Key('employee-name')),
        'Tên đã sửa',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('employee-create-submit')),
      );
      await tester.tap(find.byKey(const Key('employee-create-submit')));
      await tester.pumpAndSettle();
      expect(repository.rows.single.uid, 'employee-1');
      expect(repository.rows.single.name, 'Tên đã sửa');
      expect(repository.creates, 0);
      await tester.ensureVisible(
        find.byKey(const ValueKey('employee-delete-employee-1')),
      );
      await tester.tap(
        find.byKey(const ValueKey('employee-delete-employee-1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(repository.rows, hasLength(1));
      await tester.tap(
        find.byKey(const ValueKey('employee-delete-employee-1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Xóa'));
      await tester.pumpAndSettle();
      expect(repository.rows, isEmpty);
      expect(find.text('Tên đã sửa'), findsNothing);
    },
  );

  testWidgets('Large text on narrow phone remains scrollable', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await mount(tester);
    await fillForm(tester);
    expect(
      find.byKey(const Key('employee-create-submit')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
