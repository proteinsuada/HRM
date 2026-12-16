import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hrm_mobile/app/app_routes.dart';
import 'package:hrm_mobile/core/access/access_service.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/core/demo/demo_store.dart';
import 'package:hrm_mobile/core/network/hrm_api_client.dart';
import 'package:hrm_mobile/features/requests/models/employee_request.dart';
import 'package:hrm_mobile/features/requests/repositories/api_requests_repository.dart';
import 'package:hrm_mobile/features/requests/views/request_detail_view.dart';
import 'package:hrm_mobile/features/notifications/controllers/notification_service.dart';
import 'package:hrm_mobile/features/notifications/repositories/notification_repository.dart';
import 'package:hrm_mobile/features/notifications/views/notifications_view.dart';

import 'notification_service_test.dart' show PushStub, NotificationStub;

Map<String, dynamic> requestJson({String status = 'pending'}) => {
  'id': 'request-1',
  'owner_id': DemoAccounts.employee.userId,
  'owner_name': 'Nhân viên An',
  'owner_role': 'employee',
  'region_id': 'south',
  'region_name': 'Miền Nam',
  'store_id': 'q7',
  'store_name': 'Quận 7',
  'kind': 'leave',
  'draft': {
    'kind': 'leave',
    'date': '2026-12-20',
    'end_date': '2026-12-21',
    'reason': 'Cần giải quyết việc gia đình.',
  },
  'created_at': '2026-12-16T02:00:00Z',
  'status': status,
  'reviewed_by': status == 'pending' ? null : 'Quản lý Bình',
  'reviewed_at': status == 'pending' ? null : '2026-12-16T03:00:00Z',
  'review_note': '',
};

class RequestInboxStub extends NotificationRepository {
  final reads = <String>[];
  @override
  Future<NotificationInbox> load({int offset = 0}) async => NotificationInbox([
    HrmNotification(
      id: 'notice-1',
      requestId: 'request-1',
      kind: 'requestApproval',
      title: 'Đơn từ mới cần duyệt',
      body: 'Nhân viên An đã gửi đơn xin nghỉ • Quận 7',
      createdAt: DateTime.utc(2026, 12, 16),
      isRead: reads.isNotEmpty,
    ),
  ], reads.isEmpty ? 1 : 0);
  @override
  Future<void> markRead(String id) async {
    reads.add(id);
  }
}

class PushRequestStub extends PushStub {
  @override
  Future<RemoteMessage?> getInitialMessage() async => RemoteMessage(
    data: {
      'kind': 'requestApproval',
      'request_id': 'request-1',
      'notification_id': 'notice-1',
      'uid': DemoAccounts.manager.userId,
    },
  );
}

class PushInboxStub extends NotificationStub {
  final reads = <String>[];
  @override
  Future<void> markRead(String id) async {
    reads.add(id);
  }
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

  test(
    'Request notification with nullable course id routes to the request; training still works',
    () {
      final notice = HrmNotification.fromJson({
        'id': 'n',
        'kind': 'requestApproval',
        'course_id': null,
        'request_id': 'r',
        'title': 'Đơn từ mới cần duyệt',
        'body': 'Đơn xin nghỉ',
        'created_at': '2026-12-16T00:00:00Z',
        'read_at': null,
      });
      expect(notice.destination, '${AppRoutes.requestDetail}/r');
      expect(
        notificationDestination('training', courseId: 'c'),
        '${AppRoutes.training}/c',
      );
      expect(notificationDestination('unknown'), isNull);
    },
  );

  test(
    'Submission retry reuses key and does not supply owner or manager identities',
    () async {
      final session = SessionService(
        initial: DemoAccounts.employee,
        allowUserSwitch: false,
      );
      final access = AccessService(session);
      final store = DemoStore(seedAttendance: false);
      final calls = <Map<String, dynamic>>[];
      final repo = ApiRequestsRepository(
        session,
        access,
        store,
        api: HrmApiClient(
          tokenProvider: () async => 'token',
          client: MockClient((r) async {
            calls.add(jsonDecode(r.body) as Map<String, dynamic>);
            return http.Response(
              jsonEncode({'request': requestJson()}),
              201,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        ),
      );
      final draft = RequestDraft(
        kind: RequestKind.leave,
        date: DateTime(2026, 12, 20),
        endDate: DateTime(2026, 12, 21),
        reason: 'Việc gia đình',
      );
      await repo.submit(draft);
      await repo.submit(draft);
      expect(calls[0]['submission_key'], calls[1]['submission_key']);
      expect(calls[0]['date'], '2026-12-20');
      expect(calls[0].containsKey('owner_id'), isFalse);
      expect(calls[0].containsKey('recipients'), isFalse);
      expect(store.requests['request-1']?.status, RequestStatus.pending);
      repo.close();
    },
  );

  test('Approvals API loads all pages with the correct scope query', () async {
    final session = SessionService(
      initial: DemoAccounts.manager,
      allowUserSwitch: false,
    );
    final offsets = <String>[];
    final repo = ApiRequestsRepository(
      session,
      AccessService(session),
      DemoStore(seedAttendance: false),
      api: HrmApiClient(
        tokenProvider: () async => 'token',
        client: MockClient((r) async {
          expect(r.url.queryParameters['approvals'], 'true');
          final offset = r.url.queryParameters['offset']!;
          offsets.add(offset);
          return http.Response(
            jsonEncode({
              'requests': [requestJson()..['id'] = 'request-$offset'],
              'has_more': offset == '0',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      ),
    );
    expect((await repo.fetch(approvals: true)).length, 2);
    expect(offsets, ['0', '1']);
    repo.close();
  });

  testWidgets(
    'Tapping request inbox notification opens that request and marks it read',
    (tester) async {
      final repo = RequestInboxStub();
      await tester.pumpWidget(
        GetMaterialApp(
          home: NotificationsView(repository: repo),
          getPages: [
            GetPage(
              name: '${AppRoutes.requestDetail}/:requestId',
              page: () =>
                  Scaffold(body: Text('Đơn ${Get.parameters['requestId']}')),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('notification-notice-1')));
      await tester.pumpAndSettle();
      expect(find.text('Đơn request-1'), findsOneWidget);
      expect(repo.reads, ['notice-1']);
      repo.close();
    },
  );

  testWidgets(
    'Request opened from notification can be reviewed using the live API repository',
    (tester) async {
      final session = Get.put(
        SessionService(initial: DemoAccounts.manager, allowUserSwitch: false),
      );
      final access = Get.put(AccessService(session));
      final store = Get.put(DemoStore(seedAttendance: false));
      int writes = 0;
      final repo = ApiRequestsRepository(
        session,
        access,
        store,
        api: HrmApiClient(
          tokenProvider: () async => 'token',
          client: MockClient((r) async {
            expect(r.url.path, startsWith('/api/requests/request-1'));
            if (r.method == 'PATCH') {
              expect(jsonDecode(r.body)['approve'], isTrue);
              writes++;
            }
            return http.Response(
              jsonEncode({
                'request': requestJson(
                  status: writes == 0 ? 'pending' : 'approved',
                ),
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        ),
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: TextButton(
              onPressed: () => Get.to(
                () =>
                    RequestDetailView(requestId: 'request-1', repository: repo),
              ),
              child: const Text('Mở đơn'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Mở đơn'));
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('approve-request'));
      await tester.scrollUntilVisible(
        button,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(writes, 1);
      expect(store.requests['request-1']?.status, RequestStatus.approved);
      expect(find.text('Mở đơn'), findsOneWidget);
      repo.close();
    },
  );

  testWidgets(
    'Background request push opens request detail rather than training',
    (tester) async {
      final session = SessionService(initial: DemoAccounts.manager);
      final push = PushRequestStub();
      final repo = PushInboxStub();
      final service = NotificationService(
        session,
        repository: repo,
        messaging: push,
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: const Scaffold(body: Text('Trang chủ')),
          getPages: [
            GetPage(
              name: '${AppRoutes.requestDetail}/:requestId',
              page: () =>
                  Scaffold(body: Text('Đơn ${Get.parameters['requestId']}')),
            ),
          ],
        ),
      );
      try {
        await service.start();
        await tester.pumpAndSettle();
        expect(find.text('Đơn request-1'), findsOneWidget);
        expect(repo.reads, ['notice-1']);
      } finally {
        service.onClose();
        await push.registered.close();
      }
    },
  );
}
