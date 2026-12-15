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

void main() {
  final today = DateTime(2026, 12, 15);
  late SessionService session;
  late DemoStore store;
  late MockRequestsRepository repository;
  late RequestFormController controller;

  setUp(() {
    Get.testMode = true;
    session = SessionService(initial: DemoAccounts.employee);
    final access = AccessService(session);
    store = DemoStore(clock: () => today);
    repository = MockRequestsRepository(
      session,
      access,
      store,
      delay: Duration.zero,
    );
    controller = RequestFormController(
      repository,
      access,
      store,
      RequestKind.shiftRegistration,
    );
  });
  tearDown(() => Get.reset());

  test(
    'A single request stores nonconsecutive days with independent shifts and retains them on review',
    () async {
      final result = await repository.submit(
        RequestDraft(
          kind: RequestKind.shiftRegistration,
          date: today,
          reason: 'Đăng ký các ngày làm việc phù hợp.',
          shiftDays: [
            ShiftRegistrationDay(
              date: DateTime(2026, 12, 20),
              shiftId: 'afternoon',
            ),
            ShiftRegistrationDay(date: today, shiftId: 'morning'),
          ],
        ),
      );
      expect(result.status, RequestStatus.pending);
      expect(result.draft.shiftDays.map((day) => day.date), [
        today,
        DateTime(2026, 12, 20),
      ]);
      expect(result.draft.shiftDays.map((day) => day.shiftId), [
        'morning',
        'afternoon',
      ]);
      expect(result.draft.date, today);
      expect(result.draft.shiftId, isNull);
      expect(result.draft.endDate, isNull);
      session.switchUser(DemoAccounts.manager);
      final reviewed = await repository.review(result.id, approve: true);
      expect(reviewed.status, RequestStatus.approved);
      expect(reviewed.draft.shiftDays.length, 2);
      expect(reviewed.draft.shiftDays.last.date, DateTime(2026, 12, 20));
    },
  );

  test(
    'Registration rejects missing days, missing or unknown shifts, and duplicate calendar days',
    () async {
      for (final days in <List<ShiftRegistrationDay>>[
        [],
        [ShiftRegistrationDay(date: today)],
        [ShiftRegistrationDay(date: today, shiftId: 'unknown')],
        [
          ShiftRegistrationDay(date: today, shiftId: 'morning'),
          ShiftRegistrationDay(
            date: DateTime(2026, 12, 15, 18),
            shiftId: 'afternoon',
          ),
        ],
      ]) {
        await expectLater(
          repository.submit(
            RequestDraft(
              kind: RequestKind.shiftRegistration,
              date: today,
              reason: 'Đăng ký ca làm việc hàng ngày.',
              shiftDays: days,
            ),
          ),
          throwsA(isA<FormatException>()),
        );
      }
      expect(store.requests.length, 3);
    },
  );

  test(
    'Controller prevents duplicate days, supports editing and removal, and preserves other selections',
    () async {
      expect(controller.shiftDays.single.date, today);
      controller.updateShiftDay(0, shiftId: 'morning');
      expect(controller.addShiftDay(DateTime(2026, 12, 17)), isTrue);
      controller.updateShiftDay(1, shiftId: 'afternoon');
      expect(controller.addShiftDay(DateTime(2026, 12, 15, 12)), isFalse);
      expect(controller.shiftDaysError.value, isNotNull);
      expect(controller.updateShiftDay(1, date: today), isFalse);
      expect(controller.shiftDays[1].date, DateTime(2026, 12, 17));
      expect(
        controller.updateShiftDay(1, date: DateTime(2026, 12, 20)),
        isTrue,
      );
      expect(controller.shiftDays[1].shiftId, 'afternoon');
      controller.removeShiftDay(0);
      expect(controller.shiftDays.single.date, DateTime(2026, 12, 20));
      expect(controller.shiftDays.single.shiftId, 'afternoon');
      expect(controller.needsEndDate, isFalse);
      expect(controller.needsShift, isFalse);
      controller.reason = 'Đăng ký ca chiều theo từng ngày.';
      final result = await controller.submit();
      expect(result!.draft.shiftDays.single.shiftId, 'afternoon');
      controller.removeShiftDay(0);
      expect(await controller.submit(), isNull);
      expect(controller.error.value, contains('ít nhất một ngày'));
    },
  );

  test('Submission captures an immutable snapshot before awaiting', () async {
    final source = [ShiftRegistrationDay(date: today, shiftId: 'morning')];
    final delayed = MockRequestsRepository(
      session,
      AccessService(session),
      store,
      delay: const Duration(milliseconds: 10),
    );
    final pending = delayed.submit(
      RequestDraft(
        kind: RequestKind.shiftRegistration,
        date: today,
        reason: 'Đăng ký ca sáng cho ngày đã chọn.',
        shiftDays: source,
      ),
    );
    source.clear();
    final result = await pending;
    expect(result.draft.shiftDays.single.date, today);
    expect(() => result.draft.shiftDays.clear(), throwsUnsupportedError);
  });

  testWidgets(
    'Add days, select separate shifts, remove a row and send one request with the remaining days',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Get.put(session);
      Get.put(store);
      Get.put<HomeRepository>(
        MockHomeRepository(
          session: session,
          clock: () => today,
          delay: Duration.zero,
        ),
      );
      await tester.pumpWidget(const HrmApp());
      await tester.pumpAndSettle();
      Get.toNamed(
        AppRoutes.requestForm,
        arguments: RequestKind.shiftRegistration,
      );
      await tester.pumpAndSettle();

      Future<void> reveal(Finder finder) async {
        await tester.scrollUntilVisible(
          finder,
          250,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('request-form-scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
          maxScrolls: 30,
        );
        await tester.pumpAndSettle();
      }

      Future<void> selectShift(int index, String label) async {
        final field = find.byKey(Key('shift-day-shift-$index'));
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      Future<void> addDay(int day) async {
        await reveal(find.byKey(const Key('add-shift-day')));
        await tester.tap(find.byKey(const Key('add-shift-day')));
        await tester.pumpAndSettle();
        final picker = find.byType(CalendarDatePicker);
        final confirm = MaterialLocalizations.of(
          tester.element(picker),
        ).okButtonLabel;
        await tester.tap(
          find.descendant(of: picker, matching: find.text('$day')),
        );
        await tester.tap(find.text(confirm));
        await tester.pumpAndSettle();
      }

      await reveal(find.byKey(const Key('shift-day-shift-0')));
      await selectShift(0, 'Ca sáng • 08:00 – 17:00');
      await addDay(17);
      await selectShift(1, 'Ca chiều • 13:00 – 21:00');
      await addDay(20);
      await selectShift(2, 'Ca sáng • 08:00 – 17:00');
      await tester.ensureVisible(find.byKey(const Key('remove-shift-day-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('remove-shift-day-0')));
      await tester.pumpAndSettle();
      final first = tester.widget<DropdownButtonFormField<String>>(
        find.byKey(const Key('shift-day-shift-0')),
      );
      expect(first.initialValue, 'afternoon');
      expect(find.text('Ngày bắt đầu'), findsNothing);
      expect(find.text('Ngày kết thúc'), findsNothing);

      await reveal(find.byKey(const Key('request-reason')));
      await tester.enterText(
        find.byKey(const Key('request-reason')),
        'Đăng ký ca khác nhau cho từng ngày làm việc.',
      );
      await reveal(find.byKey(const Key('submit-request')));
      await tester.tap(find.byKey(const Key('submit-request')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Đơn của tôi'), findsOneWidget);
      expect(find.text('Đăng ký 2 ngày'), findsOneWidget);
      final submitted = store.requests.values.last;
      expect(submitted.draft.shiftDays.map((day) => day.date), [
        DateTime(2026, 12, 17),
        DateTime(2026, 12, 20),
      ]);
      expect(submitted.draft.shiftDays.map((day) => day.shiftId), [
        'afternoon',
        'morning',
      ]);
      await tester.tap(find.byKey(Key('request-${submitted.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Lịch đăng ký (2 ngày)'), findsOneWidget);
      expect(find.text('17/12/2026'), findsOneWidget);
      expect(find.text('20/12/2026'), findsOneWidget);
      expect(find.text('Ca chiều • 13:00 – 21:00'), findsOneWidget);
      expect(find.text('Ca sáng • 08:00 – 17:00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
