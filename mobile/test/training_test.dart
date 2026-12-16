import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hrm_mobile/core/network/hrm_api_client.dart';
import 'package:hrm_mobile/features/training/repositories/training_repository.dart';
import 'package:hrm_mobile/features/training/views/training_detail_view.dart';
import 'package:hrm_mobile/features/training/views/training_form_view.dart';
import 'package:hrm_mobile/features/training/views/training_view.dart';
import 'package:hrm_mobile/features/notifications/repositories/notification_repository.dart';
import 'package:hrm_mobile/features/notifications/views/notifications_view.dart';

const course = TrainingCourse(
  id: 'course-1',
  title: 'Kiến thức sản phẩm mới',
  description: 'Nội dung đào tạo về sản phẩm.',
  location: 'Phòng họp',
  total: 2,
);

class TrainingStub implements TrainingRepository {
  TrainingStub(this.role);
  final String role;
  bool attended = false, fail = false, failCreate = false;
  int writes = 0;
  final requests = <Map<String, dynamic>>[];
  @override
  Future<void> finish(String id, DateTime endsAt) async {
    writes++;
  }

  @override
  Future<TrainingCatalog> load({int offset = 0}) async {
    if (fail) throw const ApiFailure('Không kết nối được máy chủ.');
    return TrainingCatalog(role, [course]);
  }

  @override
  Future<TrainingDetail> detail(String id) async =>
      TrainingDetail(role, course, [
        TrainingAttendee(
          uid: 'one',
          name: 'Nguyễn Văn An',
          regionId: 'south',
          regionName: 'Miền Nam',
          storeId: 'q7',
          storeName: 'Quận 7',
          attended: attended,
          confirmedByName: attended ? 'Quản lý Bình' : null,
          confirmedAt: attended ? DateTime.utc(2026, 12, 15, 2) : null,
        ),
        if (role != 'employee')
          const TrainingAttendee(
            uid: 'two',
            name: 'Trần Thị Bình',
            regionId: 'south',
            regionName: 'Miền Nam',
            storeId: 'q1',
            storeName: 'Quận 1',
            attended: false,
          ),
      ]);
  @override
  Future<void> confirm(String id, String uid, bool value) async {
    if (fail) {
      throw const ApiFailure('Nhân viên không thuộc khu vực bạn quản lý.');
    }
    writes++;
    attended = value;
  }

  @override
  Future<String> create(Map<String, dynamic> body) async {
    requests.add(body);
    if (failCreate) {
      throw const ApiFailure('Máy chủ phản hồi chậm. Vui lòng thử lại.');
    }
    return 'course-1';
  }
}

class InboxStub extends NotificationRepository {
  bool read = false;
  int reads = 0;
  @override
  Future<NotificationInbox> load({int offset = 0}) async => NotificationInbox([
    HrmNotification(
      id: 'n1',
      courseId: 'course-1',
      title: 'Khóa đào tạo mới',
      body: course.title,
      createdAt: DateTime.utc(2026, 12, 15, 2),
      isRead: read,
    ),
  ], read ? 0 : 1);
  @override
  Future<void> readAll() async {
    read = true;
    reads++;
  }
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

  test(
    'Training completion API preserves the actual end time in UTC',
    () async {
      final calls = <http.Request>[];
      final api = HrmApiClient(
        baseUrl: 'http://localhost:8000',
        tokenProvider: () async => 'session-token',
        client: MockClient((request) async {
          calls.add(request);
          return http.Response(
            jsonEncode(
              request.method == 'GET'
                  ? {
                      'role': 'director',
                      'course': {
                        'id': 'c1',
                        'title': 'Course',
                        'description': 'Details',
                        'ends_at': '2026-11-15T03:00:00Z',
                      },
                      'attendees': [],
                    }
                  : {'updated': true},
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final repo = ApiTrainingRepository(api: api);
      addTearDown(repo.close);
      final detail = await repo.detail('c1');
      expect(detail.course.endsAt, DateTime.utc(2026, 11, 15, 3));
      await repo.finish('c1', DateTime.utc(2026, 11, 15, 3));
      expect(calls.last.url.path, '/api/training/c1/finish');
      expect(calls.last.method, 'POST');
      expect(jsonDecode(calls.last.body), {
        'ends_at': '2026-11-15T03:00:00.000Z',
      });
    },
  );

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  test('Training times are always displayed in Vietnam time', () {
    expect(
      trainingDate(DateTime.utc(2026, 12, 31, 18, 30)),
      '01/01/2027 • 01:30',
    );
    expect(trainingDate(null), 'Chưa ấn định thời gian');
  });

  test(
    'API preserves publication idempotency and attendance request',
    () async {
      final requests = <http.Request>[];
      final api = HrmApiClient(
        tokenProvider: () async => 'token',
        client: MockClient((r) async {
          requests.add(r);
          return http.Response(
            jsonEncode(
              r.method == 'POST' ? {'id': 'course-1'} : {'updated': true},
            ),
            200,
          );
        }),
      );
      final repo = ApiTrainingRepository(api: api);
      final body = {
        'request_id': trainingRequestId(),
        'title': course.title,
        'description': course.description,
      };
      expect(await repo.create(body), 'course-1');
      await repo.confirm('course-1', 'one', true);
      expect(jsonDecode(requests[0].body)['request_id'], body['request_id']);
      expect(requests[1].url.path, '/api/training/course-1/attendance/one');
      expect(jsonDecode(requests[1].body), {'attended': true});
      repo.close();
    },
  );

  for (final role in ['director', 'regionalManager', 'employee']) {
    testWidgets('Only director can create courses: $role', (tester) async {
      await tester.pumpWidget(
        GetMaterialApp(home: TrainingView(repository: TrainingStub(role))),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('add-training')),
        role == 'director' ? findsOneWidget : findsNothing,
      );
      expect(find.text(course.title), findsOneWidget);
    });
  }

  testWidgets('Manager confirms and must approve revoking attendance', (
    tester,
  ) async {
    final repo = TrainingStub('regionalManager');
    await tester.pumpWidget(
      GetMaterialApp(
        home: TrainingDetailView(courseId: 'course-1', repository: repo),
      ),
    );
    await tester.pumpAndSettle();
    final checkbox = find.byKey(const Key('confirm-one'));
    await reveal(tester, checkbox);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    expect(repo.attended, isTrue);
    expect(repo.writes, 1);
    expect(tester.widget<Checkbox>(checkbox).value, isTrue);
    await tester.ensureVisible(checkbox);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    expect(repo.writes, 1);
    await tester.tap(find.widgetWithText(FilledButton, 'Bỏ xác nhận'));
    await tester.pumpAndSettle();
    expect(repo.attended, isFalse);
    expect(repo.writes, 2);
  });

  testWidgets('Employee page is read only and has no peer directory', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: TrainingDetailView(
          courseId: 'course-1',
          repository: TrainingStub('employee'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(find.text('Trần Thị Bình'), findsNothing);
    expect(find.text('Trạng thái của bạn'), findsOneWidget);
  });

  testWidgets(
    'Publish validates required content and reuses request id on retry',
    (tester) async {
      final repo = TrainingStub('director')..failCreate = true;
      await tester.pumpWidget(
        GetMaterialApp(home: TrainingFormView(repository: repo)),
      );
      await tester.pumpAndSettle();
      final publish = find.byKey(const Key('publish-training'));
      await reveal(tester, publish);
      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(repo.requests, isEmpty);
      final title = find.byKey(const Key('training-title'));
      await reveal(tester, title);
      await tester.enterText(title, '  Đào tạo tháng 12  ');
      final description = find.byKey(const Key('training-description'));
      await reveal(tester, description);
      await tester.enterText(description, 'Nội dung đào tạo');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await reveal(tester, publish);
      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(repo.requests.length, 1);
      await reveal(tester, publish);
      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(repo.requests.length, 2);
      expect(repo.requests[0]['request_id'], repo.requests[1]['request_id']);
      expect(repo.requests[0]['title'], 'Đào tạo tháng 12');
    },
  );

  testWidgets('Catalog recovers after API failure', (tester) async {
    final repo = TrainingStub('director')..fail = true;
    await tester.pumpWidget(
      GetMaterialApp(home: TrainingView(repository: repo)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Chưa thể tải đào tạo'), findsOneWidget);
    repo.fail = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text(course.title), findsOneWidget);
  });

  testWidgets('Inbox can mark notifications read and refresh its state', (
    tester,
  ) async {
    final repo = InboxStub();
    await tester.pumpWidget(
      GetMaterialApp(home: NotificationsView(repository: repo)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Khóa đào tạo mới'), findsOneWidget);
    await tester.tap(find.byTooltip('Đánh dấu tất cả đã đọc'));
    await tester.pumpAndSettle();
    expect(repo.reads, 1);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (w) => w is IconButton && w.tooltip == 'Đánh dấu tất cả đã đọc',
            ),
          )
          .onPressed,
      isNull,
    );
    repo.close();
  });

  testWidgets('Director attendance filters fit small screens with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      GetMaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: TrainingDetailView(
          courseId: 'course-1',
          repository: TrainingStub('director'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Trần Thị Bình'));
    expect(find.byType(Checkbox), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
