import 'package:flutter_test/flutter_test.dart';
import 'package:hrm_mobile/core/access/access_service.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/core/demo/demo_store.dart';
import 'package:hrm_mobile/features/home/models/home_data.dart';
import 'package:hrm_mobile/features/home/repositories/mock_home_repository.dart';
import 'package:hrm_mobile/features/requests/models/employee_request.dart';
import 'package:hrm_mobile/features/requests/repositories/requests_repository.dart';
import 'package:hrm_mobile/features/workspace/models/workspace_module.dart';
import 'package:hrm_mobile/features/workspace/repositories/workspace_repository.dart';

void main() {
  late SessionService session;
  late AccessService access;
  late DemoStore store;
  late MockRequestsRepository requests;
  late MockWorkspaceRepository workspace;
  final date = DateTime(2026, 12, 15, 8, 15);
  setUp(() {
    session = SessionService(initial: DemoAccounts.employee);
    access = AccessService(session);
    store = DemoStore(clock: () => date);
    requests = MockRequestsRepository(
      session,
      access,
      store,
      delay: Duration.zero,
    );
    workspace = MockWorkspaceRepository(
      session,
      access,
      store,
      delay: Duration.zero,
    );
  });

  test(
    'Explicit grants: employee cannot approve; managers and directors cannot register shifts',
    () {
      expect(access.can(AppPermission.registerShifts), isTrue);
      expect(access.can(AppPermission.approveRequests), isFalse);
      expect(access.can(AppPermission.manageRegions), isFalse);
      session.switchUser(DemoAccounts.manager);
      expect(access.can(AppPermission.registerShifts), isFalse);
      expect(access.grants[AppPermission.approveRequests], AccessScope.region);
      expect(access.can(AppPermission.manageRegions), isFalse);
      expect(access.can(AppPermission.closePayroll), isFalse);
      session.switchUser(DemoAccounts.director);
      expect(access.can(AppPermission.registerShifts), isFalse);
      expect(access.grants[AppPermission.approveRequests], AccessScope.all);
      expect(access.can(AppPermission.manageRegions), isTrue);
      expect(access.can(AppPermission.closePayroll), isTrue);
    },
  );

  test(
    'Request submission is pending and employee cannot approve any request',
    () async {
      final submitted = await requests.submit(
        RequestDraft(
          kind: RequestKind.shiftRegistration,
          date: date,
          reason: 'Đăng ký ca sáng theo lịch cá nhân.',
          shiftDays: [ShiftRegistrationDay(date: date, shiftId: 'morning')],
        ),
      );
      expect(submitted.status, RequestStatus.pending);
      expect(submitted.ownerId, DemoAccounts.employee.userId);
      expect(submitted.regionId, 'south');
      expect(
        (await requests.fetch(
          approvals: false,
        )).every((row) => row.ownerId == DemoAccounts.employee.userId),
        isTrue,
      );
      await expectLater(
        requests.review(submitted.id, approve: true),
        throwsA(isA<AccessDenied>()),
      );
      await expectLater(
        requests.fetch(approvals: true),
        throwsA(isA<AccessDenied>()),
      );
      final other = store.requests.values.firstWhere(
        (row) => row.regionId == 'north',
      );
      await expectLater(
        requests.review(other.id, approve: true),
        throwsA(isA<AccessDenied>()),
      );
    },
  );

  test(
    'Manager can process only own region; director can process other regions',
    () async {
      final south = store.requests.values.firstWhere(
        (row) => row.ownerId == DemoAccounts.employee.userId,
      );
      final north = store.requests.values.firstWhere(
        (row) => row.regionId == 'north',
      );
      session.switchUser(DemoAccounts.manager);
      expect(
        (await requests.fetch(
          approvals: true,
        )).every((row) => row.regionId == 'south'),
        isTrue,
      );
      await expectLater(
        requests.review(north.id, approve: true),
        throwsA(isA<AccessDenied>()),
      );
      final approved = await requests.review(south.id, approve: true);
      expect(approved.status, RequestStatus.approved);
      expect(approved.reviewedBy, DemoAccounts.manager.name);
      await expectLater(
        requests.review(
          south.id,
          approve: false,
          note: 'Thử xử lý đơn đã duyệt.',
        ),
        throwsA(isA<FormatException>()),
      );
      session.switchUser(DemoAccounts.director);
      expect(
        (await requests.fetch(
          approvals: true,
        )).any((row) => row.regionId == 'north'),
        isTrue,
      );
      await expectLater(
        requests.review(north.id, approve: false),
        throwsA(isA<FormatException>()),
      );
      final rejected = await requests.review(
        north.id,
        approve: false,
        note: 'Thời gian đề nghị cần được xác minh lại.',
      );
      expect(rejected.status, RequestStatus.rejected);
      expect(rejected.reviewNote, contains('xác minh'));
    },
  );

  test(
    'Administrative self approval has a separate default-deny policy',
    () async {
      session.switchUser(DemoAccounts.manager);
      final own = store.requests.values.firstWhere(
        (row) => row.ownerId == DemoAccounts.manager.userId,
      );
      await expectLater(
        requests.review(own.id, approve: true),
        throwsA(isA<AccessDenied>()),
      );
      final configured = MockRequestsRepository(
        session,
        AccessService(session, allowSelfApproval: true),
        store,
        delay: Duration.zero,
      );
      expect(
        (await configured.review(own.id, approve: true)).status,
        RequestStatus.approved,
      );
    },
  );

  test(
    'All roles may request attendance correction, shift registration is employee-only',
    () async {
      for (final account in DemoAccounts.visible) {
        session.switchUser(account);
        expect(
          requests.availableTypes.any(
            (type) => type.kind == RequestKind.attendanceCorrection,
          ),
          isTrue,
        );
        final result = await requests.submit(
          RequestDraft(
            kind: RequestKind.attendanceCorrection,
            date: date,
            reason: 'Quên chấm công khi bắt đầu ca làm việc.',
            correction: CorrectionKind.checkIn,
            inMinutes: 480,
          ),
        );
        expect(result.status, RequestStatus.pending);
        if (account.role != UserRole.employee) {
          expect(
            requests.availableTypes.any(
              (type) => type.kind == RequestKind.shiftRegistration,
            ),
            isFalse,
          );
          await expectLater(
            requests.submit(
              RequestDraft(
                kind: RequestKind.shiftRegistration,
                date: date,
                reason: 'Đăng ký ca không hợp lệ.',
                shiftDays: [
                  ShiftRegistrationDay(date: date, shiftId: 'morning'),
                ],
              ),
            ),
            throwsA(isA<AccessDenied>()),
          );
        }
      }
    },
  );

  test('Repository validates draft even when called outside a form', () async {
    for (final draft in [
      RequestDraft(
        kind: RequestKind.leave,
        date: date,
        endDate: date.subtract(const Duration(days: 1)),
        reason: 'Xin nghỉ phép một ngày.',
      ),
      RequestDraft(
        kind: RequestKind.shiftRegistration,
        date: date,
        shiftDays: [ShiftRegistrationDay(date: date, shiftId: 'unknown')],
        reason: 'Đăng ký ca mới.',
      ),
      RequestDraft(
        kind: RequestKind.attendanceCorrection,
        date: date,
        reason: 'Quên chấm công vào ca.',
        correction: CorrectionKind.checkIn,
      ),
      RequestDraft(
        kind: RequestKind.attendanceCorrection,
        date: date,
        reason: 'Quên chấm công cả hai lần.',
        correction: CorrectionKind.both,
        inMinutes: 1020,
        outMinutes: 480,
      ),
      RequestDraft(
        kind: RequestKind.overtime,
        date: date,
        reason: 'Làm thêm để kiểm tra hàng.',
        inMinutes: -1,
        outMinutes: 1400,
      ),
      RequestDraft(kind: RequestKind.leave, date: date, reason: 'a'),
    ]) {
      await expectLater(
        requests.submit(draft),
        throwsA(isA<FormatException>()),
      );
    }
    expect(store.requests.length, 3);
  });

  test(
    'Session change cancels an in-flight write without impersonating another user',
    () async {
      final delayed = MockRequestsRepository(
        session,
        access,
        store,
        delay: const Duration(milliseconds: 10),
      );
      final future = delayed.submit(
        RequestDraft(
          kind: RequestKind.leave,
          date: date,
          reason: 'Xin nghỉ phép để giải quyết việc riêng.',
        ),
      );
      final assertion = expectLater(future, throwsA(isA<AccessDenied>()));
      session.switchUser(DemoAccounts.manager);
      await assertion;
      expect(store.requests.length, 3);
    },
  );

  test('Two reviewers cannot process the same pending request twice', () async {
    session.switchUser(DemoAccounts.director);
    final id = store.requests.values.first.id;
    final results = await Future.wait([
      requests
          .review(id, approve: true)
          .then<Object>((value) => value)
          .catchError((Object error) => error),
      requests
          .review(
            id,
            approve: false,
            note: 'Không duyệt vì cần bổ sung thông tin.',
          )
          .then<Object>((value) => value)
          .catchError((Object error) => error),
    ]);
    expect(results.whereType<EmployeeRequest>().length, 1);
    expect(results.whereType<FormatException>().length, 1);
  });

  test(
    'Scoped records: personal for employee, regional for manager, global for director',
    () async {
      expect(
        (await workspace.fetch(WorkspaceModule.timesheets)).single.ownerId,
        DemoAccounts.employee.userId,
      );
      await expectLater(
        workspace.fetch(WorkspaceModule.employees),
        throwsA(isA<AccessDenied>()),
      );
      session.switchUser(DemoAccounts.manager);
      final regional = await workspace.fetch(WorkspaceModule.employees);
      expect(regional, isNotEmpty);
      expect(regional.every((row) => row.regionId == 'south'), isTrue);
      expect(
        (await workspace.fetch(WorkspaceModule.payroll)).single.ownerId,
        DemoAccounts.manager.userId,
      );
      await expectLater(workspace.closePayroll(), throwsA(isA<AccessDenied>()));
      session.switchUser(DemoAccounts.director);
      expect(
        (await workspace.fetch(
          WorkspaceModule.employees,
        )).any((row) => row.regionId == 'north'),
        isTrue,
      );
      // Director salary access remains personal until additional salary grants are agreed.
      expect(
        (await workspace.fetch(WorkspaceModule.payroll)).single.ownerId,
        DemoAccounts.director.userId,
      );
      await workspace.closePayroll();
      expect(store.payrollClosed, isTrue);
    },
  );

  test(
    'Fixed schedules and attendance are isolated between demo accounts',
    () async {
      final home = MockHomeRepository(
        session: session,
        delay: Duration.zero,
        clock: () => date,
      );
      final employeeHome = await home.recordAttendance();
      expect(employeeHome.attendance, AttendanceStatus.checkedIn);
      session.switchUser(DemoAccounts.manager);
      expect(session.current.value!.schedule.type, ScheduleType.fixed);
      final managerHome = (await home.fetchHome())!;
      expect(managerHome.attendance, AttendanceStatus.notStarted);
      expect(managerHome.shiftLabel, 'Lịch làm việc cố định');
      expect(
        managerHome.features.any(
          (feature) => feature.feature == HomeFeature.approvals,
        ),
        isTrue,
      );
      expect(
        managerHome.requestTypes.any(
          (type) => type.requestKind == RequestKind.shiftRegistration,
        ),
        isFalse,
      );
      session.switchUser(DemoAccounts.director);
      expect(session.current.value!.schedule.type, ScheduleType.fixed);
      expect(
        (await home.fetchHome())!.features.any(
          (feature) => feature.feature == HomeFeature.regions,
        ),
        isTrue,
      );
      session.switchUser(DemoAccounts.employee);
      expect((await home.fetchHome())!.attendance, AttendanceStatus.checkedIn);
      expect(
        (await home.fetchHome())!.features.any(
          (feature) => feature.feature == HomeFeature.approvals,
        ),
        isFalse,
      );
    },
  );
}
