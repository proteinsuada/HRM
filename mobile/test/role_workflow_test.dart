import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hrm_mobile/app/app.dart';
import 'package:hrm_mobile/app/app_routes.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/core/demo/demo_store.dart';
import 'package:hrm_mobile/features/home/controllers/home_controller.dart';
import 'package:hrm_mobile/features/home/repositories/home_repository.dart';
import 'package:hrm_mobile/features/home/repositories/mock_home_repository.dart';
import 'package:hrm_mobile/features/requests/models/employee_request.dart';
import 'package:hrm_mobile/features/requests/controllers/request_form_controller.dart';
import 'package:hrm_mobile/features/requests/views/create_request_view.dart';
import 'package:hrm_mobile/features/auth/repositories/auth_repository.dart';

void main() {
  setUp(() {
    Get.testMode = true;
    Get.put<AuthRepository>(MockAuthRepository());
  });
  tearDown(() => Get.reset());

  Future<void> ready(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = Get.put(SessionService(initial: DemoAccounts.employee));
    Get.put(DemoStore(clock: () => DateTime(2026, 12, 15, 8)));
    Get.put<HomeRepository>(
      MockHomeRepository(
        session: session,
        clock: () => DateTime(2026, 12, 15, 8),
      ),
    );
    await tester.pumpWidget(const HrmApp());
    await tester.pump();
    await ready(tester);
  }

  Future<void> switchRole(WidgetTester tester, String label) async {
    await tester.tap(find.text('DEMO'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đổi tài khoản'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đăng xuất'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    final username = Get.find<AuthRepository>().demoAccounts
        .firstWhere((account) => account.user.role.label == label)
        .username;
    expect(find.byKey(Key('demo-login-$username')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login-submit')));
    await ready(tester);
  }

  testWidgets(
    'Employee submits, manager approves, employee sees the reviewed status',
    (tester) async {
      await mount(tester);
      expect(Get.find<HomeController>().data.value!.role, 'Nhân viên bán hàng');
      Get.toNamed(AppRoutes.createRequest);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đơn xin nghỉ'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('request-reason')),
        250,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('request-form-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
        maxScrolls: 30,
      );
      await tester.enterText(
        find.byKey(const Key('request-reason')),
        'Xin nghỉ phép để giải quyết việc cá nhân trong ngày.',
      );
      await tester.ensureVisible(find.byKey(const Key('submit-request')));
      await tester.tap(find.byKey(const Key('submit-request')));
      await ready(tester);
      final submitted = Get.find<DemoStore>().requests.values.last;
      expect(submitted.status, RequestStatus.pending);
      expect(find.text('Đơn của tôi'), findsOneWidget);
      await tester.tap(find.byKey(Key('request-${submitted.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('approve-request')), findsNothing);
      await tester.tap(find.byTooltip('Đóng'));
      await tester.pumpAndSettle();
      Get.back();
      await tester.pumpAndSettle();
      expect(find.byType(CreateRequestView), findsOneWidget);
      Get.back();
      await tester.pumpAndSettle();

      await switchRole(tester, 'Quản lý khu vực');
      expect(find.text('Lịch làm việc cố định'), findsOneWidget);
      Get.toNamed(AppRoutes.approvals);
      await ready(tester);
      expect(find.text('Chi • Miền Bắc'), findsNothing);
      await tester.ensureVisible(find.byKey(Key('request-${submitted.id}')));
      await tester.tap(find.byKey(Key('request-${submitted.id}')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('approve-request')));
      await tester.tap(find.byKey(const Key('approve-request')));
      await ready(tester);
      expect(
        Get.find<DemoStore>().requests[submitted.id]!.status,
        RequestStatus.approved,
      );
      Get.back();
      await tester.pumpAndSettle();
      await switchRole(tester, 'Nhân viên bán hàng');
      Get.toNamed(AppRoutes.myRequests);
      await ready(tester);
      expect(find.text('Đã duyệt'), findsWidgets);
      expect(Get.find<DemoStore>().requests[submitted.id]!.reviewedBy, 'Bình');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Deep links are guarded; managers cannot open shift registration forms',
    (tester) async {
      await mount(tester);
      Get.toNamed(AppRoutes.approvals);
      await tester.pumpAndSettle();
      expect(
        find.text('Bạn không có quyền truy cập chức năng này.'),
        findsOneWidget,
      );
      Get.back();
      await tester.pumpAndSettle();
      await switchRole(tester, 'Quản lý khu vực');
      Get.toNamed(AppRoutes.createRequest);
      await tester.pumpAndSettle();
      expect(find.text('Đơn đăng ký ca làm việc'), findsNothing);
      expect(find.text('Đơn check in/out'), findsOneWidget);
      Get.toNamed(
        AppRoutes.requestForm,
        arguments: RequestKind.shiftRegistration,
      );
      await tester.pumpAndSettle();
      expect(find.text('Bạn không có quyền tạo loại đơn này.'), findsOneWidget);
      expect(find.byKey(const Key('submit-request')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final kind in [
    RequestKind.shiftRegistration,
    RequestKind.attendanceCorrection,
  ]) {
    testWidgets('Form remains usable on small screens with large text: $kind', (
      tester,
    ) async {
      await mount(tester);
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      Get.toNamed(AppRoutes.requestForm, arguments: kind);
      await tester.pumpAndSettle();
      final controller = Get.find<RequestFormController>();
      if (kind == RequestKind.attendanceCorrection) {
        controller.correction.value = CorrectionKind.both;
      } else {
        controller.updateShiftDay(0, shiftId: 'morning');
        controller.addShiftDay(DateTime(2026, 12, 17));
        controller.updateShiftDay(1, shiftId: 'afternoon');
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const Key('request-reason')),
        250,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('request-form-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
        maxScrolls: 30,
      );
      await tester.enterText(
        find.byKey(const Key('request-reason')),
        'Lý do kiểm tra biểu mẫu trên màn hình nhỏ.',
      );
      await tester.ensureVisible(find.byKey(const Key('submit-request')));
      await tester.tap(find.byKey(const Key('submit-request')));
      await ready(tester);
      expect(tester.takeException(), isNull);
      if (kind == RequestKind.attendanceCorrection) {
        expect(controller.error.value, isNotNull);
      } else {
        expect(find.text('Đơn của tôi'), findsOneWidget);
      }
    });
  }
}
