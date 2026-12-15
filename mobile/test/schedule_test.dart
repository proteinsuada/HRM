import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hrm_mobile/app/app.dart';
import 'package:hrm_mobile/app/app_routes.dart';
import 'package:hrm_mobile/core/access/access_service.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/core/demo/demo_store.dart';
import 'package:hrm_mobile/features/home/repositories/home_repository.dart';
import 'package:hrm_mobile/features/home/repositories/mock_home_repository.dart';
import 'package:hrm_mobile/features/requests/controllers/request_form_controller.dart';
import 'package:hrm_mobile/features/requests/models/employee_request.dart';
import 'package:hrm_mobile/features/requests/repositories/requests_repository.dart';
import 'package:hrm_mobile/features/schedule/controllers/schedule_controller.dart';
import 'package:hrm_mobile/features/schedule/models/month_schedule.dart';
import 'package:hrm_mobile/features/schedule/repositories/schedule_repository.dart';
import 'package:hrm_mobile/features/schedule/views/schedule_view.dart';

class ControlledScheduleRepository implements ScheduleRepository {
  @override
  DateTime get today => DateTime(2026, 12, 15);
  final calls = <(DateTime, Completer<MonthSchedule>)>[];
  @override
  Future<MonthSchedule> fetchMonth(DateTime month) {
    final completer = Completer<MonthSchedule>();
    calls.add((month, completer));
    return completer.future;
  }
}

void main() {
  late SessionService session;
  late AccessService access;
  late DemoStore store;
  late MockScheduleRepository schedules;
  late MockRequestsRepository requests;
  final today = DateTime(2026, 12, 15);
  setUp(() {
    Get.testMode = true;
    session = SessionService(initial: DemoAccounts.employee);
    access = AccessService(session);
    store = DemoStore(clock: () => today);
    schedules = MockScheduleRepository(
      session,
      access,
      store,
      delay: Duration.zero,
    );
    requests = MockRequestsRepository(
      session,
      access,
      store,
      delay: Duration.zero,
    );
  });
  tearDown(() => Get.reset());

  RequestDraft registration(List<ShiftRegistrationDay> days) => RequestDraft(
    kind: RequestKind.shiftRegistration,
    date: today,
    reason: 'Đăng ký ca làm theo từng ngày.',
    shiftDays: days,
  );

  test(
    'Monthly calendar projects each registered day with pending, approved and rejected states',
    () async {
      final request = await requests.submit(
        registration([
          ShiftRegistrationDay(date: today, shiftId: 'morning'),
          ShiftRegistrationDay(
            date: DateTime(2026, 12, 17),
            shiftId: 'afternoon',
          ),
          ShiftRegistrationDay(date: DateTime(2027, 1, 2), shiftId: 'morning'),
        ]),
      );
      final rejected = await requests.submit(
        registration([
          ShiftRegistrationDay(
            date: DateTime(2026, 12, 20),
            shiftId: 'morning',
          ),
        ]),
      );
      final pending = await schedules.fetchMonth(today);
      expect(pending.pendingDays, 3);
      expect(pending.confirmedDays, 0);
      expect(
        (await schedules.fetchMonth(DateTime(2027, 1))).shifts.single.date,
        DateTime(2027, 1, 2),
      );
      session.switchUser(DemoAccounts.manager);
      await requests.review(request.id, approve: true);
      await requests.review(
        rejected.id,
        approve: false,
        note: 'Cần lựa chọn một ngày làm việc khác.',
      );
      session.switchUser(DemoAccounts.employee);
      final approved = await schedules.fetchMonth(today);
      expect(approved.confirmedDays, 2);
      expect(approved.pendingDays, 0);
      expect(approved.onDay(today).single.hours, '08:00 – 17:00');
      expect(approved.onDay(DateTime(2026, 12, 17)).single.shortLabel, 'Chiều');
      expect(approved.onDay(DateTime(2026, 12, 20)), isEmpty);
      expect(approved.onDay(DateTime(2026, 12, 16)), isEmpty);
    },
  );

  test(
    'Schedule access is personal and never reads another employee registrations',
    () async {
      await requests.submit(
        registration([ShiftRegistrationDay(date: today, shiftId: 'morning')]),
      );
      session.switchUser(DemoAccounts.northernEmployee);
      await requests.submit(
        registration([
          ShiftRegistrationDay(
            date: DateTime(2026, 12, 18),
            shiftId: 'afternoon',
          ),
        ]),
      );
      final north = await schedules.fetchMonth(today);
      expect(north.ownerId, DemoAccounts.northernEmployee.userId);
      expect(north.shifts.single.date, DateTime(2026, 12, 18));
      session.switchUser(DemoAccounts.employee);
      expect((await schedules.fetchMonth(today)).shifts.single.date, today);
      session.signOut();
      await expectLater(
        schedules.fetchMonth(today),
        throwsA(isA<AccessDenied>()),
      );
    },
  );

  test(
    'Fixed schedules respect weekdays and leap years for management accounts',
    () async {
      session.switchUser(DemoAccounts.manager);
      final february = await schedules.fetchMonth(DateTime(2024, 2));
      expect(february.isFixed, isTrue);
      expect(february.confirmedDays, 21);
      expect(february.onDay(DateTime(2024, 2, 4)), isEmpty);
      expect(
        february.onDay(DateTime(2024, 2, 29)).single.hours,
        '08:00 – 17:00',
      );
      session.switchUser(DemoAccounts.director);
      expect(
        (await schedules.fetchMonth(
          DateTime(2024, 2),
        )).onDay(DateTime(2024, 2, 29)).single.hours,
        '09:00 – 18:00',
      );
    },
  );

  test(
    'Several registrations for one day remain visible without silently replacing one another',
    () async {
      final first = await requests.submit(
        registration([ShiftRegistrationDay(date: today, shiftId: 'morning')]),
      );
      session.switchUser(DemoAccounts.manager);
      await requests.review(first.id, approve: true);
      session.switchUser(DemoAccounts.employee);
      await requests.submit(
        registration([ShiftRegistrationDay(date: today, shiftId: 'afternoon')]),
      );
      final month = await schedules.fetchMonth(today);
      expect(month.onDay(today).length, 2);
      expect(month.onDay(today).first.status, CalendarShiftStatus.approved);
      expect(month.confirmedDays, 1);
      expect(month.pendingDays, 1);
    },
  );

  test('Changing account cancels a calendar fetch in progress', () async {
    final delayed = MockScheduleRepository(
      session,
      access,
      store,
      delay: const Duration(milliseconds: 10),
    );
    final read = expectLater(
      delayed.fetchMonth(today),
      throwsA(isA<AccessDenied>()),
    );
    session.switchUser(DemoAccounts.manager);
    await read;
  });

  test(
    'Month navigation ignores old responses and retries an error without changing the month',
    () async {
      final controlled = ControlledScheduleRepository();
      final controller = ScheduleController(controlled, access, store);
      final decemberRead = controller.load();
      controller.moveMonth(1);
      expect(controller.month.value, DateTime(2027, 1));
      controlled.calls[1].$2.complete(
        MonthSchedule(
          month: DateTime(2027, 1),
          ownerId: 'employee-south',
          isFixed: false,
          shifts: [],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      controlled.calls[0].$2.complete(
        MonthSchedule(
          month: DateTime(2026, 12),
          ownerId: 'employee-south',
          isFixed: false,
          shifts: [],
        ),
      );
      await decemberRead;
      expect(controller.schedule.value!.month, DateTime(2027, 1));
      final errorRead = controller.load();
      controlled.calls.last.$2.completeError(StateError('Simulated failure'));
      await errorRead;
      expect(controller.status.value, ScheduleStatus.error);
      final retry = controller.load();
      controlled.calls.last.$2.complete(
        MonthSchedule(
          month: DateTime(2027, 1),
          ownerId: 'employee-south',
          isFixed: false,
          shifts: [],
        ),
      );
      await retry;
      expect(controller.status.value, ScheduleStatus.empty);
      controller.goToToday();
      controlled.calls.last.$2.complete(
        MonthSchedule(
          month: DateTime(2026, 12),
          ownerId: 'employee-south',
          isFixed: false,
          shifts: [],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.selectedDay.value, today);
    },
  );

  Future<void> ready(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  Future<void> mount(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    Get.put(session, permanent: true);
    Get.put(store, permanent: true);
    Get.put<RequestsRepository>(requests, permanent: true);
    Get.put<ScheduleRepository>(schedules, permanent: true);
    Get.put<HomeRepository>(
      MockHomeRepository(
        session: session,
        clock: () => today,
        delay: Duration.zero,
      ),
      permanent: true,
    );
    await tester.pumpWidget(const HrmApp());
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Both home entry points open the month page; registration starts at the selected day',
    (tester) async {
      await mount(tester);
      await tester.tap(find.text('Lịch làm'));
      await ready(tester);
      expect(find.byType(ScheduleView), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Tháng 12, 2026'), findsOneWidget);
      await tester.tap(find.byTooltip('Tháng sau'));
      await ready(tester);
      expect(find.text('Tháng 1, 2027'), findsOneWidget);
      await tester.tap(find.byTooltip('Về hôm nay'));
      await ready(tester);
      final day = find.byKey(const Key('calendar-day-2026-12-17'));
      await tester.ensureVisible(day);
      await tester.pumpAndSettle();
      await tester.tap(day);
      await tester.pumpAndSettle();
      final register = find.byKey(const Key('schedule-register'));
      await tester.ensureVisible(register);
      await tester.pumpAndSettle();
      await tester.tap(register);
      await tester.pumpAndSettle();
      expect(
        Get.find<RequestFormController>().shiftDays.single.date,
        DateTime(2026, 12, 17),
      );
      expect(
        Get.find<RequestFormController>().nextShiftDay,
        DateTime(2026, 12, 18),
      );
      Get.back();
      await tester.pumpAndSettle();
      Get.back();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Lịch làm việc'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lịch làm việc'));
      await ready(tester);
      expect(find.byType(ScheduleView), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Open calendar refreshes pending registrations after approval without leaking the changed account',
    (tester) async {
      await mount(tester);
      final submission = requests.submit(
        registration([ShiftRegistrationDay(date: today, shiftId: 'morning')]),
      );
      await tester.pump(const Duration(milliseconds: 1));
      final request = await submission;
      Get.toNamed(AppRoutes.schedule);
      await ready(tester);
      expect(find.text('1 ngày chờ duyệt'), findsOneWidget);
      session.switchUser(DemoAccounts.manager);
      final review = requests.review(request.id, approve: true);
      await tester.pump(const Duration(milliseconds: 1));
      await review;
      session.switchUser(DemoAccounts.employee);
      await ready(tester);
      expect(find.text('1 ngày đã duyệt'), findsOneWidget);
      expect(find.text('0 ngày chờ duyệt'), findsOneWidget);
      final detail = find.byKey(Key('schedule-entry-${request.id}-15'));
      await tester.ensureVisible(detail);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: detail, matching: find.text('Đã duyệt')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final layout in [
    (const Size(320, 640), 1.0),
    (const Size(390, 844), 1.0),
    (const Size(430, 932), 1.0),
    (const Size(640, 360), 1.0),
    (const Size(320, 640), 1.8),
  ]) {
    testWidgets(
      'Calendar supports six-week months, leap years and text scale: $layout',
      (tester) async {
        final seed = requests.submit(
          registration([
            ShiftRegistrationDay(
              date: DateTime(2026, 8, 30),
              shiftId: 'afternoon',
            ),
            ShiftRegistrationDay(
              date: DateTime(2026, 8, 31),
              shiftId: 'morning',
            ),
          ]),
        );
        await tester.pump(const Duration(milliseconds: 1));
        final seeded = await seed;
        session.switchUser(DemoAccounts.manager);
        final approval = requests.review(seeded.id, approve: true);
        await tester.pump(const Duration(milliseconds: 1));
        await approval;
        session.switchUser(DemoAccounts.employee);
        await mount(tester, size: layout.$1, scale: layout.$2);
        Get.toNamed(AppRoutes.schedule);
        await ready(tester);
        final controller = Get.find<ScheduleController>();
        controller.moveMonth(-4);
        await ready(tester);
        expect(find.text('Tháng 8, 2026'), findsOneWidget);
        final last = find.byKey(const Key('calendar-day-2026-8-31'));
        expect(last, findsOneWidget);
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        await tester.tap(last);
        await tester.pumpAndSettle();
        expect(controller.selectedDay.value, DateTime(2026, 8, 31));
        controller.moveMonth(-30);
        await ready(tester);
        expect(find.byKey(const Key('calendar-day-2024-2-29')), findsOneWidget);
        expect(find.byKey(const Key('calendar-day-2024-2-30')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
