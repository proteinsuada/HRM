import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hrm_mobile/app/app.dart';
import 'package:hrm_mobile/app/app_routes.dart';
import 'package:hrm_mobile/core/access/access_service.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/core/demo/demo_store.dart';
import 'package:hrm_mobile/features/auth/controllers/login_controller.dart';
import 'package:hrm_mobile/features/auth/models/demo_login_account.dart';
import 'package:hrm_mobile/features/auth/repositories/auth_repository.dart';
import 'package:hrm_mobile/features/auth/views/login_view.dart';
import 'package:hrm_mobile/features/home/controllers/home_controller.dart';
import 'package:hrm_mobile/features/home/models/home_data.dart';
import 'package:hrm_mobile/features/home/repositories/home_repository.dart';
import 'package:hrm_mobile/features/home/repositories/mock_home_repository.dart';
import 'package:hrm_mobile/features/requests/repositories/requests_repository.dart';
import 'package:hrm_mobile/features/workspace/models/workspace_module.dart';
import 'package:hrm_mobile/features/workspace/repositories/workspace_repository.dart';

class UnavailableAuthRepository extends MockAuthRepository {
  @override
  Future<UserSession> signIn({
    required String username,
    required String password,
  }) async => throw StateError('Simulated unavailable service');
}

void main() {
  setUp(() {
    Get.testMode = true;
    Get.put<AuthRepository>(MockAuthRepository());
  });
  tearDown(() => Get.reset());

  testWidgets(
    'App initializes its session before any workspace route binding is used',
    (tester) async {
      expect(Get.isRegistered<SessionService>(), isFalse);
      await tester.pumpWidget(const HrmApp());
      await tester.pumpAndSettle();
      expect(find.byType(LoginView), findsOneWidget);
      expect(Get.isRegistered<SessionService>(), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'Credentials map to the account role, invalid passwords cannot establish a session',
    () async {
      final session = SessionService();
      final repository = MockAuthRepository(delay: Duration.zero);
      final controller = LoginController(repository, session);
      expect(session.current.value, isNull);
      expect(
        await controller.login(username: 'giamdoc', password: 'wrong-password'),
        isFalse,
      );
      expect(session.current.value, isNull);
      expect(controller.error.value, 'Tên đăng nhập hoặc mật khẩu không đúng.');
      for (final account in repository.demoAccounts) {
        expect(
          await controller.login(
            username: '  ${account.username.toUpperCase()}  ',
            password: account.password,
          ),
          isTrue,
        );
        expect(session.current.value!.role, account.user.role);
        session.signOut();
      }
      await expectLater(
        repository.signIn(username: 'nhanvien', password: ' Demo@123 '),
        throwsA(isA<AuthFailure>()),
      );
    },
  );

  test(
    'Logout removes all access and unauthenticated repositories reject reads',
    () async {
      final session = SessionService(initial: DemoAccounts.director);
      final access = AccessService(session);
      final store = DemoStore();
      final revision = session.revision;
      session.signOut();
      expect(session.isAuthenticated, isFalse);
      expect(session.current.value, isNull);
      expect(access.grants, isEmpty);
      expect(
        () => access.requireSameSession(revision),
        throwsA(isA<AccessDenied>()),
      );
      await expectLater(
        MockHomeRepository(session: session, delay: Duration.zero).fetchHome(),
        throwsA(isA<AccessDenied>()),
      );
      final requests = MockRequestsRepository(
        session,
        access,
        store,
        delay: Duration.zero,
      );
      expect(requests.availableTypes, isEmpty);
      await expectLater(
        requests.fetch(approvals: false),
        throwsA(isA<AccessDenied>()),
      );
      await expectLater(
        MockWorkspaceRepository(
          session,
          access,
          store,
          delay: Duration.zero,
        ).fetch(WorkspaceModule.reports),
        throwsA(isA<AccessDenied>()),
      );
    },
  );

  test(
    'Login prevents double submission and ignores results after session invalidation',
    () async {
      final session = SessionService();
      final controller = LoginController(
        MockAuthRepository(delay: const Duration(milliseconds: 10)),
        session,
      );
      final first = controller.login(
        username: 'nhanvien',
        password: 'Demo@123',
      );
      expect(controller.busy.value, isTrue);
      expect(
        await controller.login(username: 'giamdoc', password: 'Demo@123'),
        isFalse,
      );
      session.signOut();
      expect(await first, isFalse);
      expect(session.current.value, isNull);
      expect(controller.busy.value, isFalse);
      expect(
        await controller.login(username: 'quanly', password: 'Demo@123'),
        isTrue,
      );
      expect(session.current.value!.role, UserRole.regionalManager);
    },
  );

  test(
    'Login service failure is recoverable and does not authenticate',
    () async {
      final session = SessionService();
      final controller = LoginController(UnavailableAuthRepository(), session);
      expect(
        await controller.login(username: 'nhanvien', password: 'Demo@123'),
        isFalse,
      );
      expect(session.isAuthenticated, isFalse);
      expect(controller.error.value, 'Chưa đăng nhập được. Vui lòng thử lại.');
      expect(controller.busy.value, isFalse);
    },
  );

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
    final session = Get.put(SessionService(), permanent: true);
    Get.put(DemoStore(clock: () => DateTime(2026, 12, 15, 8)), permanent: true);
    Get.put<HomeRepository>(
      MockHomeRepository(
        session: session,
        delay: Duration.zero,
        clock: () => DateTime(2026, 12, 15, 8),
      ),
      permanent: true,
    );
    await tester.pumpWidget(const HrmApp());
    await tester.pumpAndSettle();
    expect(find.byType(LoginView), findsOneWidget);
  }

  Future<void> reveal(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  Future<void> ready(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
  }

  Future<void> loginAs(WidgetTester tester, String username) async {
    final session = Get.find<SessionService>();
    await reveal(tester, find.byKey(Key('demo-login-$username')));
    await tester.tap(find.byKey(Key('demo-login-$username')));
    await tester.pumpAndSettle();
    expect(session.isAuthenticated, isFalse);
    await reveal(tester, find.byKey(const Key('login-submit')));
    await tester.tap(find.byKey(const Key('login-submit')));
    await ready(tester);
  }

  testWidgets(
    'Startup displays login, validates fields and supports retry after wrong credentials',
    (tester) async {
      await mount(tester);
      expect(Get.isRegistered<HomeController>(), isFalse);
      await reveal(tester, find.byKey(const Key('login-submit')));
      await tester.tap(find.byKey(const Key('login-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Vui lòng nhập tên đăng nhập.'), findsOneWidget);
      expect(find.text('Vui lòng nhập mật khẩu.'), findsOneWidget);
      await reveal(tester, find.byKey(const Key('login-username')));
      await tester.enterText(
        find.byKey(const Key('login-username')),
        'giamdoc',
      );
      await tester.enterText(
        find.byKey(const Key('login-password')),
        'wrong-password',
      );
      await tester.tap(find.byTooltip('Hiện mật khẩu'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('login-password')))
            .enabled,
        isTrue,
      );
      await reveal(tester, find.byKey(const Key('login-submit')));
      await tester.tap(find.byKey(const Key('login-submit')));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('login-submit')))
            .onPressed,
        isNull,
      );
      await ready(tester);
      expect(
        find.text('Tên đăng nhập hoặc mật khẩu không đúng.'),
        findsOneWidget,
      );
      expect(Get.find<SessionService>().current.value, isNull);
      await loginAs(tester, 'giamdoc');
      expect(Get.find<SessionService>().current.value!.role, UserRole.director);
      expect(find.text('Xin chào, Minh!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Login fields and submit remain reachable with the keyboard open',
    (tester) async {
      await mount(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const Key('login-username')));
      await tester.enterText(
        find.byKey(const Key('login-username')),
        'nhanvien',
      );
      await reveal(tester, find.byKey(const Key('login-password')));
      await tester.enterText(
        find.byKey(const Key('login-password')),
        'Demo@123',
      );
      await reveal(tester, find.byKey(const Key('login-submit')));
      await tester.tap(find.byKey(const Key('login-submit')));
      await ready(tester);
      expect(find.text('Xin chào, An!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final username in ['nhanvien', 'quanly', 'giamdoc']) {
    testWidgets(
      'Login maps $username to role; logout clears history and protects all feature routes',
      (tester) async {
        await mount(tester);
        await loginAs(tester, username);
        final account = Get.find<AuthRepository>().demoAccounts.firstWhere(
          (account) => account.username == username,
        );
        final session = Get.find<SessionService>();
        expect(session.current.value!.role, account.user.role);
        expect(find.text('Xin chào, ${account.user.name}!'), findsOneWidget);
        final features = Get.find<HomeController>().data.value!.features;
        expect(
          features.any((item) => item.feature == HomeFeature.approvals),
          account.user.role != UserRole.employee,
        );
        Get.toNamed(AppRoutes.login);
        await tester.pumpAndSettle();
        expect(find.byType(LoginView), findsNothing);
        await tester.tap(find.text('Cá nhân'));
        await tester.pumpAndSettle();
        await reveal(tester, find.byKey(const Key('logout-action')));
        await tester.tap(find.byKey(const Key('logout-action')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Đăng xuất'));
        await tester.pumpAndSettle();
        expect(find.byType(LoginView), findsOneWidget);
        expect(session.current.value, isNull);
        expect(Get.find<AccessService>().grants, isEmpty);
        expect(Get.key.currentState!.canPop(), isFalse);
        for (final route in [
          AppRoutes.home,
          AppRoutes.changePassword,
          AppRoutes.schedule,
          AppRoutes.createRequest,
          AppRoutes.approvals,
          WorkspaceModule.regions.route,
        ]) {
          Get.toNamed(route);
          await tester.pumpAndSettle();
          expect(find.byType(LoginView), findsOneWidget);
          expect(session.isAuthenticated, isFalse);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final layout in [
    (const Size(320, 640), 1.0),
    (const Size(390, 844), 1.0),
    (const Size(640, 360), 1.0),
    (const Size(320, 640), 1.8),
  ]) {
    testWidgets(
      'Login remains scrollable at ${layout.$1} with scale ${layout.$2}',
      (tester) async {
        await mount(tester, size: layout.$1, scale: layout.$2);
        expect(tester.takeException(), isNull);
        await reveal(tester, find.byKey(const Key('demo-login-giamdoc')));
        await tester.tap(find.byKey(const Key('demo-login-giamdoc')));
        await tester.pumpAndSettle();
        await reveal(tester, find.byKey(const Key('login-submit')));
        expect(
          find.byKey(const Key('login-submit')).hitTestable(),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
