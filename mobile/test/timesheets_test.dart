import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hrm_mobile/app/app.dart';
import 'package:hrm_mobile/core/access/access_service.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/core/demo/demo_store.dart';
import 'package:hrm_mobile/features/home/controllers/home_controller.dart';
import 'package:hrm_mobile/features/home/repositories/home_repository.dart';
import 'package:hrm_mobile/features/home/repositories/mock_home_repository.dart';
import 'package:hrm_mobile/features/requests/models/employee_request.dart';
import 'package:hrm_mobile/features/requests/repositories/requests_repository.dart';
import 'package:hrm_mobile/features/timesheets/controllers/timesheets_controller.dart';
import 'package:hrm_mobile/features/timesheets/models/attendance_record.dart';
import 'package:hrm_mobile/features/timesheets/models/month_timesheet.dart';
import 'package:hrm_mobile/features/timesheets/repositories/timesheets_repository.dart';
import 'package:hrm_mobile/features/timesheets/views/timesheets_view.dart';
import 'package:hrm_mobile/features/workspace/models/workspace_module.dart';

void main() {
  final date = DateTime(2026, 12, 2);
  late SessionService session;
  late AccessService access;
  late DemoStore store;
  late MockTimesheetsRepository repository;
  setUp(() {
    Get.testMode = true;
    session = SessionService(initial: DemoAccounts.employee);
    access = AccessService(session);
    store = DemoStore(
      clock: () => DateTime(2026, 12, 15),
      seedAttendance: false,
    );
    repository = MockTimesheetsRepository(
      session,
      access,
      store,
      delay: Duration.zero,
    );
  });
  tearDown(() => Get.reset());

  TimesheetDay day(
    DateTime? checkIn,
    DateTime? checkOut, {
    DateTime? start,
    DateTime? end,
  }) => TimesheetDay(
    employee: const TimesheetEmployee(
      id: 'employee-south',
      name: 'An',
      regionName: 'Miền Nam',
    ),
    record: AttendanceRecord(
      employeeId: 'employee-south',
      date: date,
      checkIn: checkIn,
      checkOut: checkOut,
    ),
    plannedStart: start ?? DateTime(2026, 12, 2, 8),
    plannedEnd: end ?? DateTime(2026, 12, 2, 17),
    shiftLabel: 'Ca sáng',
  );
  DateTime at(int hour, [int minute = 0]) =>
      DateTime(2026, 12, 2, hour, minute);

  test(
    'Credits are proportional to the shift window: full day, 10% missing, half day and overtime',
    () {
      expect(day(at(8), at(17)).creditHundredths, 100);
      expect(day(at(8, 54), at(17)).creditHundredths, 90);
      expect(day(at(8), at(16, 6)).creditHundredths, 90);
      expect(day(at(8, 27), at(16, 33)).creditHundredths, 90);
      expect(day(at(8), at(12, 30)).creditHundredths, 50);
      expect(day(at(7), at(18)).creditHundredths, 100);
      expect(day(at(9), at(18)).creditHundredths, 89);
      expect(day(at(7), at(16)).creditHundredths, 89);
      expect(day(at(18), at(20)).creditHundredths, 0);
      expect(day(at(18), at(20)).worked, isFalse);
      expect(workCredits(90), '0,90');
    },
  );

  test(
    'Missing punches and invalid timestamps are not credited; overnight windows stay on their starting date',
    () {
      expect(day(at(8), null).creditHundredths, 0);
      expect(day(null, at(17)).creditHundredths, 0);
      expect(day(at(17), at(8)).status, TimesheetDayStatus.needsReview);
      expect(day(at(8), at(8)).worked, isFalse);
      final night = day(
        at(22),
        DateTime(2026, 12, 3, 6),
        start: at(22),
        end: DateTime(2026, 12, 3, 6),
      );
      expect(night.creditHundredths, 100);
    },
  );

  test(
    'Monthly totals count complete working dates once and sum rounded daily credits',
    () async {
      void add(int number, DateTime? start, DateTime? end) =>
          store.recordAttendance(
            AttendanceRecord(
              employeeId: DemoAccounts.employee.userId,
              date: DateTime(2026, 12, number),
              checkIn: start,
              checkOut: end,
            ),
          );
      add(1, DateTime(2026, 12, 1, 8), DateTime(2026, 12, 1, 17));
      add(2, at(8, 54), at(17));
      add(3, DateTime(2026, 12, 3, 8), DateTime(2026, 12, 3, 12, 30));
      add(4, DateTime(2026, 12, 4, 8), null);
      store.recordAttendance(
        AttendanceRecord(
          employeeId: DemoAccounts.employee.userId,
          date: DateTime(2027, 1, 2),
          checkIn: DateTime(2027, 1, 2, 8),
          checkOut: DateTime(2027, 1, 2, 17),
        ),
      );
      final report = await repository.fetchMonth(date);
      expect(report.workedDays, 3);
      expect(report.totalCreditHundredths, 240);
      expect(report.missingDays, 1);
      expect(report.days.length, 4);
      add(2, at(8), at(17));
      expect((await repository.fetchMonth(date)).days.length, 4);
      final empty = await repository.fetchMonth(DateTime(2026, 11));
      expect(empty.workedDays, 0);
      expect(empty.totalCreditHundredths, 0);
    },
  );

  test(
    'Approved registration supplies the correct shift duration; a pending one does not change credits',
    () async {
      final requests = MockRequestsRepository(
        session,
        access,
        store,
        delay: Duration.zero,
      );
      store.recordAttendance(
        AttendanceRecord(
          employeeId: DemoAccounts.employee.userId,
          date: date,
          checkIn: at(13, 48),
          checkOut: at(21),
        ),
      );
      final request = await requests.submit(
        RequestDraft(
          kind: RequestKind.shiftRegistration,
          date: date,
          reason: 'Đăng ký ca chiều của ngày làm việc.',
          shiftDays: [ShiftRegistrationDay(date: date, shiftId: 'afternoon')],
        ),
      );
      expect(
        (await repository.fetchMonth(date)).days.single.creditHundredths,
        36,
      );
      session.switchUser(DemoAccounts.manager);
      await requests.review(request.id, approve: true);
      session.switchUser(DemoAccounts.employee);
      final updated = (await repository.fetchMonth(date)).days.single;
      expect(updated.plannedMinutes, 480);
      expect(updated.creditHundredths, 90);
    },
  );

  test(
    'An approved correction updates computed credits and preserves the original clock records',
    () async {
      final requests = MockRequestsRepository(
        session,
        access,
        store,
        delay: Duration.zero,
      );
      store.recordAttendance(
        AttendanceRecord(
          employeeId: DemoAccounts.employee.userId,
          date: date,
          checkIn: at(8, 54),
          checkOut: at(17),
        ),
      );
      final request = await requests.submit(
        RequestDraft(
          kind: RequestKind.attendanceCorrection,
          date: date,
          reason: 'Đề nghị bổ sung giờ vào đã được xác minh.',
          correction: CorrectionKind.checkIn,
          inMinutes: 480,
        ),
      );
      expect((await repository.fetchMonth(date)).totalCreditHundredths, 90);
      session.switchUser(DemoAccounts.manager);
      await requests.review(request.id, approve: true);
      session.switchUser(DemoAccounts.employee);
      final report = await repository.fetchMonth(date);
      expect(report.totalCreditHundredths, 100);
      expect(report.days.single.correctionIds, [request.id]);
      expect(
        store
            .attendanceRecords[attendanceKey(
              DemoAccounts.employee.userId,
              date,
            )]!
            .checkIn,
        at(8, 54),
      );
    },
  );

  test(
    'Personal, regional and global scopes apply to records and employee filters',
    () async {
      for (final user in DemoAccounts.all) {
        store.recordAttendance(
          AttendanceRecord(
            employeeId: user.userId,
            date: date,
            checkIn: at(user.schedule.startMinutes ~/ 60),
            checkOut: at(user.schedule.endMinutes ~/ 60),
          ),
        );
      }
      expect(
        (await repository.fetchMonth(date)).days.single.employee.id,
        DemoAccounts.employee.userId,
      );
      await expectLater(
        repository.fetchMonth(
          date,
          employeeId: DemoAccounts.northernEmployee.userId,
        ),
        throwsA(isA<AccessDenied>()),
      );
      session.switchUser(DemoAccounts.manager);
      final region = await repository.fetchMonth(date);
      expect(
        region.employees.every((employee) => employee.regionName == 'Miền Nam'),
        isTrue,
      );
      await expectLater(
        repository.fetchMonth(
          date,
          employeeId: DemoAccounts.northernEmployee.userId,
        ),
        throwsA(isA<AccessDenied>()),
      );
      session.switchUser(DemoAccounts.director);
      expect((await repository.fetchMonth(date)).workedDays, 4);
      expect(
        (await repository.fetchMonth(
          date,
          employeeId: DemoAccounts.northernEmployee.userId,
        )).workedDays,
        1,
      );
      session.signOut();
      await expectLater(
        repository.fetchMonth(date),
        throwsA(isA<AccessDenied>()),
      );
    },
  );

  test(
    'An ongoing shift is not reported as a missing checkout until the shift has ended',
    () async {
      var now = DateTime(2026, 12, 2, 10);
      final liveStore = DemoStore(clock: () => now, seedAttendance: false);
      liveStore.recordAttendance(
        AttendanceRecord(
          employeeId: DemoAccounts.employee.userId,
          date: date,
          checkIn: at(8),
        ),
      );
      final live = MockTimesheetsRepository(
        session,
        access,
        liveStore,
        delay: Duration.zero,
      );
      var report = await live.fetchMonth(date);
      expect(report.inProgressDays, 1);
      expect(report.missingDays, 0);
      expect(report.totalCreditHundredths, 0);
      now = at(17);
      report = await live.fetchMonth(date);
      expect(report.inProgressDays, 0);
      expect(report.missingDays, 1);
    },
  );

  test('Logout invalidates a read in progress', () async {
    final delayed = MockTimesheetsRepository(
      session,
      access,
      store,
      delay: const Duration(milliseconds: 10),
    );
    final read = expectLater(
      delayed.fetchMonth(date),
      throwsA(isA<AccessDenied>()),
    );
    session.signOut();
    await read;
  });

  Future<void> ready(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  Future<void> mount(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double scale = 1,
    UserSession initial = DemoAccounts.employee,
    bool seed = true,
    DateTime Function()? clock,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    session = SessionService(initial: initial);
    access = AccessService(session);
    store = DemoStore(
      clock: clock ?? () => DateTime(2026, 12, 15),
      seedAttendance: seed,
    );
    Get.put(session, permanent: true);
    Get.put(store, permanent: true);
    Get.put<HomeRepository>(
      MockHomeRepository(
        session: session,
        store: store,
        clock: clock ?? () => DateTime(2026, 12, 15),
        delay: Duration.zero,
      ),
      permanent: true,
    );
    await tester.pumpWidget(const HrmApp());
    await tester.pumpAndSettle();
    Get.toNamed(WorkspaceModule.timesheets.route);
    await ready(tester);
  }

  testWidgets(
    'Monthly page shows days, fractional credits, missing punches and zero values in an empty month',
    (tester) async {
      await mount(tester);
      expect(find.byType(TimesheetsView), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('timesheet-worked-days')))
            .data,
        '5',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('timesheet-total-credits')))
            .data,
        '4,40',
      );
      final scroll = find
          .descendant(
            of: find.byKey(const Key('timesheets-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('0,90 công'),
        250,
        scrollable: scroll,
        maxScrolls: 40,
      );
      await tester.pumpAndSettle();
      expect(find.text('0,90 công'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byTooltip('Tháng sau'),
        -300,
        scrollable: scroll,
        maxScrolls: 40,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tháng sau'));
      await ready(tester);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('timesheet-total-credits')))
            .data,
        '0,00',
      );
      expect(
        find.text('Chưa có dữ liệu chấm công trong tháng này.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Check in and out from home feed the same monthly attendance records',
    (tester) async {
      var now = DateTime(2026, 12, 15, 8, 54);
      await mount(tester, seed: false, clock: () => now);
      Get.back();
      await tester.pumpAndSettle();
      final home = Get.find<HomeController>();
      final checkIn = home.recordAttendance();
      await tester.pump(const Duration(milliseconds: 1));
      await checkIn;
      now = DateTime(2026, 12, 15, 17);
      final checkOut = home.recordAttendance();
      await tester.pump(const Duration(milliseconds: 1));
      await checkOut;
      Get.toNamed(WorkspaceModule.timesheets.route);
      await ready(tester);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('timesheet-worked-days')))
            .data,
        '1',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('timesheet-total-credits')))
            .data,
        '0,90',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Manager can filter only people in their region', (tester) async {
    await mount(tester, initial: DemoAccounts.manager);
    final controller = Get.find<TimesheetsController>();
    expect(
      controller.report.value!.employees.any(
        (employee) => employee.regionName == 'Miền Bắc',
      ),
      isFalse,
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('An • Miền Nam').last);
    await ready(tester);
    expect(controller.report.value!.employeeId, DemoAccounts.employee.userId);
    expect(
      controller.report.value!.days.every(
        (day) => day.employee.id == DemoAccounts.employee.userId,
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  for (final layout in [
    (const Size(320, 640), 1.0),
    (const Size(390, 844), 1.0),
    (const Size(640, 360), 1.0),
    (const Size(320, 640), 1.8),
  ]) {
    testWidgets('Timesheet summary and rows remain readable: $layout', (
      tester,
    ) async {
      await mount(tester, size: layout.$1, scale: layout.$2);
      expect(tester.takeException(), isNull);
      for (var index = 0; index < 8; index++) {
        await tester.drag(
          find.byKey(const Key('timesheets-scroll')),
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }
}
