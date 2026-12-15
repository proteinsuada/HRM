import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hrm_mobile/app/app.dart';
import 'package:hrm_mobile/features/home/controllers/home_controller.dart';
import 'package:hrm_mobile/features/home/models/home_data.dart';
import 'package:hrm_mobile/features/home/repositories/home_repository.dart';
import 'package:hrm_mobile/features/home/repositories/mock_home_repository.dart';
import 'package:hrm_mobile/features/requests/views/create_request_view.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/core/demo/demo_store.dart';

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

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
    final session = Get.put(SessionService());
    Get.put(DemoStore(clock: () => DateTime(2026, 12, 15, 8, 0)));
    Get.put<HomeRepository>(
      MockHomeRepository(
        clock: () => DateTime(2026, 12, 15, 8, 0),
        session: session,
      ),
    );
    await tester.pumpWidget(
      const RepaintBoundary(key: Key('preview'), child: HrmApp()),
    );
    await tester.pump();
  }

  Future<void> ready(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Loads home and completes check-in and check-out through confirmation',
    (tester) async {
      await mount(tester);
      expect(find.text('Đang chuẩn bị ngày làm việc…'), findsOneWidget);
      await ready(tester);
      expect(find.text('Xin chào, An!'), findsOneWidget);
      expect(find.text('Chưa vào ca'), findsOneWidget);
      await tester.tap(find.byKey(const Key('attendance-action')));
      await tester.pumpAndSettle();
      expect(
        Get.find<HomeController>().data.value!.attendance,
        AttendanceStatus.notStarted,
      );
      await tester.tap(find.byKey(const Key('confirm-attendance')));
      await ready(tester);
      expect(find.text('Đang trong ca'), findsOneWidget);
      await tester.tap(find.byKey(const Key('attendance-action')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-attendance')));
      await ready(tester);
      expect(find.text('Đã kết thúc ca'), findsOneWidget);
      Get.find<HomeController>().load();
      await ready(tester);
      expect(find.text('Đã kết thúc ca'), findsOneWidget);
    },
  );

  testWidgets('Demo selector supports empty, error, and recovery states', (
    tester,
  ) async {
    await mount(tester);
    await ready(tester);
    for (final option in ['Trạng thái rỗng', 'Trạng thái lỗi']) {
      await tester.tap(find.text('DEMO'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(option));
      await tester.tap(find.text(option));
      await ready(tester);
      expect(
        find.text(
          option == 'Trạng thái rỗng'
              ? 'Chưa có dữ liệu'
              : 'Chưa thể tải trang chủ',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Tải lại dữ liệu demo'));
      await ready(tester);
      expect(find.text('Xin chào, An!'), findsOneWidget);
    }
  });

  testWidgets('Both request entry points open a page and return to home', (
    tester,
  ) async {
    await mount(tester);
    await ready(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Đơn từ'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tạo đơn từ'), findsOneWidget);
    expect(find.byType(CreateRequestView), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Đơn đăng ký ca làm việc'), findsOneWidget);
    expect(find.text('Đơn đổi ca'), findsOneWidget);
    expect(find.text('Đơn check in/out'), findsOneWidget);
    expect(find.text('Đơn làm thêm'), findsOneWidget);
    await tester.tap(find.text('Đơn xin nghỉ'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Thông tin cần có: ngày bắt đầu, ngày kết thúc, lý do và người duyệt.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cá nhân'));
    await tester.pumpAndSettle();
    expect(find.text('Hồ sơ của bạn'), findsOneWidget);
    expect(find.text('Nhân viên demo: An'), findsOneWidget);
    await tester.tap(find.byTooltip('Đóng'));
    await tester.pumpAndSettle();
    final homeController = Get.find<HomeController>();
    await tester.ensureVisible(find.text('Đơn từ').first);
    await tester.tap(find.text('Đơn từ').first);
    await tester.pumpAndSettle();
    expect(find.byType(CreateRequestView), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(find.text('Đơn đăng ký ca làm việc'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Thông tin cần có: ngày hoặc khoảng thời gian đăng ký, ca làm việc mong muốn, địa điểm làm việc và người duyệt.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Đơn check in/out'));
    await tester.tap(find.text('Đơn check in/out'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Dùng khi bạn quên check in, quên check out hoặc quên cả hai trong ca làm việc.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    expect(find.byType(CreateRequestView), findsNothing);
    expect(Get.find<HomeController>(), same(homeController));
  });

  for (final layout in [
    (const Size(320, 640), 1.0),
    (const Size(390, 844), 1.0),
    (const Size(430, 932), 1.0),
    (const Size(320, 640), 1.8),
    (const Size(640, 360), 1.0),
    (const Size(768, 1024), 2.0),
  ]) {
    testWidgets('No overflow at ${layout.$1} with text scale ${layout.$2}', (
      tester,
    ) async {
      await mount(tester, size: layout.$1, scale: layout.$2);
      await ready(tester);
      expect(tester.takeException(), isNull);
      for (var step = 0; step < 5; step++) {
        await tester.drag(
          find.byKey(const Key('home-scroll')),
          const Offset(0, -320),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.text('DEMO'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Đóng'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Đơn từ'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CreateRequestView), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Đơn làm thêm'),
        250,
        scrollable: find.descendant(
          of: find.byKey(const Key('request-types-list')),
          matching: find.byType(Scrollable),
        ),
        maxScrolls: 30,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Đơn làm thêm').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('Optional design preview export', (tester) async {
    if (!const bool.fromEnvironment('CAPTURE_PREVIEW')) return;
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final loader = FontLoader('BeVietnamPro')
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-$weight.ttf'));
      await loader.load();
    }
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await iconLoader.load();
    await mount(tester, size: const Size(390, 1800));
    await ready(tester);
    Future<void> capture(String name) => tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('preview')),
      );
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('docs/previews/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
    await capture('home-full');
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await capture('home');
    await tester.tap(find.byKey(const Key('attendance-action')));
    await tester.pumpAndSettle();
    await capture('attendance');
    await tester.tap(find.byTooltip('Đóng'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Đơn từ'),
      ),
    );
    await tester.pumpAndSettle();
    await capture('create-request');
  });
}
