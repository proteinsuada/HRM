import 'package:flutter_test/flutter_test.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/features/home/controllers/home_controller.dart';
import 'package:hrm_mobile/features/home/models/home_data.dart';
import 'package:hrm_mobile/features/home/repositories/home_repository.dart';
import 'package:hrm_mobile/features/home/repositories/mock_home_repository.dart';

class FailingAttendanceRepository extends MockHomeRepository {
  FailingAttendanceRepository()
    : super(
        delay: Duration.zero,
        session: SessionService(initial: DemoAccounts.employee),
      );
  int attempts = 0;
  @override
  Future<HomeData> recordAttendance() async {
    attempts++;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    throw StateError('Simulated write failure');
  }
}

void main() {
  late HomeRepository repository;
  late HomeController controller;
  setUp(() {
    final session = SessionService(initial: DemoAccounts.employee);
    repository = MockHomeRepository(
      session: session,
      delay: Duration.zero,
      clock: () => DateTime(2026, 12, 15, 8, 15),
    );
    controller = HomeController(repository, session: session);
  });

  test('Loading, empty, error and retry are explicit states', () async {
    final loading = controller.load();
    expect(controller.status.value, HomeStatus.loading);
    await loading;
    expect(controller.status.value, HomeStatus.ready);
    expect(controller.data.value!.dateLabel, 'Thứ 3, 15/12/2026');
    await controller.load(demoScenario: DemoScenario.empty);
    expect(controller.status.value, HomeStatus.empty);
    expect(controller.data.value, isNull);
    await controller.load(demoScenario: DemoScenario.error);
    expect(controller.status.value, HomeStatus.error);
    await controller.restoreDemo();
    expect(controller.status.value, HomeStatus.ready);
  });

  test('Attendance persists on refresh and stops after checkout', () async {
    await controller.load();
    expect(await controller.recordAttendance(), isTrue);
    expect(controller.data.value!.attendance, AttendanceStatus.checkedIn);
    expect(controller.data.value!.checkInTime, '08:15');
    await controller.load();
    expect(controller.data.value!.attendance, AttendanceStatus.checkedIn);
    await controller.recordAttendance();
    expect(controller.data.value!.attendance, AttendanceStatus.checkedOut);
    final finished = await repository.recordAttendance();
    expect(finished.attendance, AttendanceStatus.checkedOut);
    expect(finished.checkOutTime, '08:15');
  });

  test(
    'Failed attendance preserves state and prevents duplicate submission',
    () async {
      final failing = FailingAttendanceRepository();
      final controller = HomeController(failing, session: failing.session);
      await controller.load();
      final first = controller.recordAttendance();
      expect(controller.isRecording.value, isTrue);
      expect(await controller.recordAttendance(), isFalse);
      expect(await first, isFalse);
      expect(failing.attempts, 1);
      expect(controller.data.value!.attendance, AttendanceStatus.notStarted);
      expect(controller.actionError.value, isNotNull);
      expect(controller.isRecording.value, isFalse);
    },
  );
}
