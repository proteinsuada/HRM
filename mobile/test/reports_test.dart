import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hrm_mobile/app/app_routes.dart';
import 'package:hrm_mobile/core/network/hrm_api_client.dart';
import 'package:hrm_mobile/features/reports/repositories/reports_repository.dart';
import 'package:hrm_mobile/features/reports/views/reports_view.dart';
import 'package:hrm_mobile/features/reports/views/report_form_view.dart';
import 'package:hrm_mobile/features/reports/views/report_detail_view.dart';
import 'package:hrm_mobile/features/reports/views/report_person_view.dart';
import 'package:hrm_mobile/features/reports/views/report_submit_view.dart';
import 'package:hrm_mobile/features/reports/views/report_widgets.dart';
import 'package:hrm_mobile/features/notifications/repositories/notification_repository.dart';

final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);
ReportJson task() => {
  'id': 'r1',
  'title': 'Hình ảnh quầy kệ',
  'instructions': 'Chụp toàn cảnh và bảng giá.',
  'due_at': '2099-12-20T11:00:00Z',
  'min_images': 1,
  'max_images': 3,
  'created_by_name': 'Giám đốc',
};

class ReportsStub extends ReportsRepository {
  ReportsStub([this.role = 'employee']);
  final String role;
  ReportJson draft = {
    'content': 'Bản nháp đã lưu',
    'revision': 0,
    'images': <ReportJson>[],
  };
  bool failUpload = false,
      lostUploadResponse = false,
      failSubmit = false,
      submitted = false;
  bool lostSubmitResponse = false;
  final edits = <String>[], history = <ReportJson>[];
  final uploads = <String>[],
      submissions = <ReportJson>[],
      reviews = <ReportJson>[],
      created = <ReportJson>[];
  String status = 'all', query = '';
  ReportJson target() => {
    'employee_uid': 'e1',
    'employee_name': 'Nhân viên An',
    'store_name': 'Quận 7',
    'current_store_name': 'Quận 7',
    'last_submission_id': submitted
        ? (history.isEmpty ? 's1' : history.first['id'])
        : null,
    'status': submitted
        ? (history.isEmpty ? 'submitted' : history.first['status'])
        : 'pending',
  };
  @override
  Future<ReportJson> list({
    String query = '',
    String? from,
    String? to,
    int offset = 0,
  }) async => {
    'role': role,
    'reports': [
      {
        ...task(),
        'stats': {
          'total': 1,
          'submitted': submitted ? 1 : 0,
          'accepted': 0,
          'needs_revision': 0,
        },
      },
    ],
    'has_more': false,
  };
  @override
  Future<ReportJson> recipients() async => {
    'regions': [
      {'id': 'south', 'name': 'Miền Nam'},
    ],
    'stores': [
      {'id': 'q7', 'name': 'Quận 7', 'region_name': 'Miền Nam'},
    ],
    'employees': [
      {'uid': 'e1', 'store_id': 'q7', 'region_id': 'south'},
    ],
  };
  @override
  Future<String> create(ReportJson body) async {
    created.add(body);
    return 'r1';
  }

  @override
  Future<ReportJson> detail(
    String id, {
    String query = '',
    String store = '',
    String status = 'all',
    int offset = 0,
  }) async {
    this.status = status;
    this.query = query;
    return {
      'role': role,
      'viewer_uid': 'e1',
      'report': task(),
      'stats': {
        'total': 1,
        'submitted': submitted ? 1 : 0,
        'accepted': 0,
        'needs_revision': 0,
      },
      'stores': [
        {'id': 'q7', 'name': 'Quận 7'},
      ],
      'targets': [target()],
      'has_more': false,
    };
  }

  @override
  Future<ReportJson> person(String id, String uid, {int offset = 0}) async => {
    'role': role,
    'report': task(),
    'target': target(),
    'draft': Map<String, dynamic>.from(draft),
    'can_submit': role == 'employee',
    'can_review': role != 'employee',
    'has_more': false,
    'submissions': history.isNotEmpty
        ? history
        : submitted
        ? [
            {
              'id': 's1',
              'version': 1,
              'content': 'Đã bố trí bảng giá',
              'store_name': 'Quận 7',
              'submitted_at': '2026-12-16T02:00:00Z',
              'status': 'submitted',
              'images': draft['images'],
              'reviews': <ReportJson>[],
            },
          ]
        : <ReportJson>[],
  };
  @override
  Future<ReportJson> edit(String id, String submissionId) async {
    edits.add(submissionId);
    if (draft['base_submission_id'] != submissionId) {
      final latest = reportRows((await person(id, 'e1'))['submissions']).first;
      draft = {
        'content': latest['content'],
        'revision': (draft['revision'] as int) + 1,
        'base_submission_id': submissionId,
        'images': reportRows(latest['images']),
      };
    }
    return draft;
  }

  @override
  Future<ReportJson> save(String id, String content, int revision) async {
    draft = {...draft, 'content': content, 'revision': revision + 1};
    return draft;
  }

  @override
  Future<ReportJson> upload(String id, String key, Uint8List bytes) async {
    uploads.add(key);
    if (failUpload) throw const ApiFailure('Mất kết nối khi tải ảnh.');
    draft = {
      ...draft,
      'revision': (draft['revision'] as int) + 1,
      'images': [
        ...reportRows(draft['images']),
        {'id': 'photo-$key', 'upload_key': key},
      ],
    };
    if (lostUploadResponse) {
      lostUploadResponse = false;
      throw const ApiFailure('Mất phản hồi.');
    }
    return draft;
  }

  @override
  Future<ReportJson> remove(String id, String imageId) async {
    draft = {
      ...draft,
      'revision': (draft['revision'] as int) + 1,
      'images': reportRows(
        draft['images'],
      ).where((i) => i['id'] != imageId).toList(),
    };
    return draft;
  }

  @override
  Future<void> submit(String id, ReportJson body) async {
    submissions.add(body);
    if (failSubmit) throw const ApiFailure('Chưa nhận được phản hồi gửi.');
    if (submitted && history.isEmpty) {
      history.addAll(reportRows((await person(id, 'e1'))['submissions']));
    }
    history.insert(0, {
      'id': 's${history.length + 1}',
      'version': history.length + 1,
      'request_key': body['request_key'],
      'content': body['content'],
      'store_name': 'Quận 7',
      'submitted_at': '2026-12-16T03:00:00Z',
      'status': 'submitted',
      'images': reportRows(draft['images']),
      'reviews': <ReportJson>[],
    });
    submitted = true;
    draft = {
      'content': '',
      'revision': (draft['revision'] as int) + 1,
      'base_submission_id': null,
      'images': <ReportJson>[],
    };
    if (lostSubmitResponse) {
      lostSubmitResponse = false;
      throw const ApiFailure('Mất phản hồi gửi.');
    }
  }

  @override
  Future<void> review(String id, String uid, ReportJson body) async {
    reviews.add(body);
  }

  @override
  Future<Uint8List> image(String id) async => png;
}

class PickerStub extends ReportPhotoPicker {
  bool? usedCamera;
  @override
  Future<List<ReportLocalImage>> pick({
    required bool camera,
    required int remaining,
  }) async {
    usedCamera = camera;
    return [ReportLocalImage(png, key: 'stable-photo-upload-key')];
  }
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());
  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> editor(
    WidgetTester tester,
    ReportsStub repo,
    PickerStub picker,
  ) async {
    final data = await repo.person('r1', 'e1');
    await tester.pumpWidget(
      GetMaterialApp(
        home: ReportSubmitView(
          reportId: 'r1',
          employeeUid: 'e1',
          initialData: data,
          repository: repo,
          picker: picker,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test(
    'Private uploads/downloads use bearer authentication and raw bytes',
    () async {
      final calls = <http.Request>[];
      final api = HrmApiClient(
        baseUrl: 'https://example.test',
        tokenProvider: () async => 'secret',
        client: MockClient((request) async {
          calls.add(request);
          if (request.url.path == '/api/reports/images/photo') {
            return http.Response.bytes(png, 200);
          }
          return http.Response('{"revision":1,"images":[]}', 201);
        }),
      );
      final repo = ApiReportsRepository(api: api);
      await repo.upload('r1', 'photo-key-123456789', png);
      expect(calls.first.headers['Authorization'], 'Bearer secret');
      expect(calls.first.headers['Content-Type'], 'application/octet-stream');
      expect(calls.first.bodyBytes, png);
      expect(await repo.image('photo'), png);
      expect(calls.last.url.query, isEmpty);
      expect(calls.last.headers['Authorization'], 'Bearer secret');
      repo.close();
    },
  );

  test(
    'Report inbox links open assignment or the relevant employee report',
    () {
      expect(
        notificationDestination('reportAssigned', reportId: 'r1'),
        '/reports/r1',
      );
      expect(
        notificationDestination(
          'reportSubmitted',
          reportId: 'r1',
          reportEmployeeUid: 'e1',
        ),
        '/reports/r1/people/e1',
      );
      final notice = HrmNotification.fromJson({
        'id': 'n1',
        'kind': 'reportFeedback',
        'report_id': 'r1',
        'report_employee_uid': 'e1',
        'title': 'Bổ sung',
        'body': 'Chụp lại',
        'created_at': '2026-12-16T00:00:00Z',
        'read_at': null,
      });
      expect(notice.destination, '/reports/r1/people/e1');
      expect(
        notificationDestination('reportSubmitted', reportId: 'r1'),
        isNull,
      );
    },
  );

  testWidgets('Director can create requests; employee cannot', (tester) async {
    await tester.pumpWidget(
      GetMaterialApp(home: ReportsView(repository: ReportsStub('director'))),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('create-report')), findsOneWidget);
    await tester.pumpWidget(
      GetMaterialApp(
        home: ReportsView(
          key: const ValueKey('employee'),
          repository: ReportsStub(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('create-report')), findsNothing);
    expect(find.text('Hình ảnh quầy kệ'), findsOneWidget);
  });

  testWidgets(
    'Creation validates instructions and displays employee audience',
    (tester) async {
      final repo = ReportsStub('director');
      await tester.pumpWidget(
        GetMaterialApp(home: ReportFormView(repository: repo)),
      );
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const Key('publish-report')));
      expect(
        find.text('Sẽ giao cho 1 nhân viên. Tối đa 5 MB mỗi ảnh.'),
        findsOneWidget,
      );
      await reveal(tester, find.byKey(const Key('publish-report')));
      await tester.tap(find.byKey(const Key('publish-report')));
      await tester.pumpAndSettle();
      expect(repo.created, isEmpty);
      await tester.drag(find.byType(ListView), const Offset(0, 1000));
      await tester.pumpAndSettle();
      expect(find.text('Nhập ít nhất 3 ký tự'), findsOneWidget);
      expect(find.text('Nhập hướng dẫn cho nhân viên'), findsOneWidget);
    },
  );

  testWidgets('Employee requires images and preserves server draft text', (
    tester,
  ) async {
    final repo = ReportsStub();
    await editor(tester, repo, PickerStub());
    expect(find.text('Bản nháp đã lưu'), findsOneWidget);
    await reveal(tester, find.byKey(const Key('send-report')));
    await tester.tap(find.byKey(const Key('send-report')));
    await tester.pumpAndSettle();
    expect(repo.submissions, isEmpty);
    await tester.drag(find.byType(ListView), const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(find.text('Cần ít nhất 1 ảnh.'), findsOneWidget);
  });

  testWidgets(
    'Failed image upload retries with the same key then saves draft',
    (tester) async {
      final repo = ReportsStub()..failUpload = true;
      final picker = PickerStub();
      await editor(tester, repo, picker);
      await reveal(tester, find.byKey(const Key('report-gallery')));
      await tester.tap(find.byKey(const Key('report-gallery')));
      await tester.pumpAndSettle();
      expect(picker.usedCamera, false);
      expect(repo.uploads, ['stable-photo-upload-key']);
      await reveal(tester, find.byKey(const Key('retry-report-images')));
      expect(find.byKey(const Key('retry-report-images')), findsOneWidget);
      repo.failUpload = false;
      await reveal(tester, find.byKey(const Key('retry-report-images')));
      await tester.tap(find.byKey(const Key('retry-report-images')));
      await tester.pumpAndSettle();
      expect(repo.uploads, [
        'stable-photo-upload-key',
        'stable-photo-upload-key',
      ]);
      expect(reportRows(repo.draft['images']), hasLength(1));
      await reveal(tester, find.byKey(const Key('save-report-draft')));
      await tester.tap(find.byKey(const Key('save-report-draft')));
      await tester.pumpAndSettle();
      expect(repo.draft['content'], 'Bản nháp đã lưu');
      expect(find.text('Đã lưu bản nháp'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Lost upload response reconciles without duplicate pictures', (
    tester,
  ) async {
    final repo = ReportsStub()..lostUploadResponse = true;
    await editor(tester, repo, PickerStub());
    await reveal(tester, find.byKey(const Key('report-camera')));
    await tester.tap(find.byKey(const Key('report-camera')));
    await tester.pumpAndSettle();
    expect(repo.uploads, hasLength(1));
    expect(reportRows(repo.draft['images']), hasLength(1));
    expect(find.byKey(const Key('retry-report-images')), findsNothing);
    expect(find.text('Mất phản hồi.'), findsNothing);
  });

  testWidgets(
    'Submitting again after network failure keeps original submission key',
    (tester) async {
      final repo = ReportsStub()..failSubmit = true;
      repo.draft = {
        'content': 'Đủ bảng giá',
        'revision': 1,
        'images': [
          {'id': 'photo1', 'upload_key': 'upload1'},
        ],
      };
      await editor(tester, repo, PickerStub());
      for (var attempt = 0; attempt < 2; attempt++) {
        await reveal(tester, find.byKey(const Key('send-report')));
        await tester.tap(find.byKey(const Key('send-report')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Gửi'));
        await tester.pumpAndSettle();
      }
      expect(repo.submissions, hasLength(2));
      expect(repo.submissions[0], repo.submissions[1]);
    },
  );

  testWidgets(
    'Manager requires a reason for revision and can confirm reports',
    (tester) async {
      final repo = ReportsStub('regionalManager')..submitted = true;
      await tester.pumpWidget(
        GetMaterialApp(
          home: ReportPersonView(
            reportId: 'r1',
            employeeUid: 'e1',
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('edit-report')), findsNothing);
      await reveal(tester, find.byKey(const Key('revise-report')));
      await tester.tap(find.byKey(const Key('revise-report')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Yêu cầu bổ sung'));
      await tester.pumpAndSettle();
      expect(repo.reviews, isEmpty);
      await tester.enterText(
        find.byKey(const Key('report-review-note')),
        'Chụp thêm bảng giá.',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Yêu cầu bổ sung'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(repo.reviews.single['action'], 'revise');
      expect(repo.reviews.single['note'], 'Chụp thêm bảng giá.');
      await reveal(tester, find.byKey(const Key('accept-report')));
      await tester.tap(find.byKey(const Key('accept-report')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Xác nhận báo cáo'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(repo.reviews.last['action'], 'accept');
    },
  );

  testWidgets('Private photo can open a full screen zoom preview', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: ReportPrivateImage(id: 'photo', repository: ReportsStub()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('Ảnh báo cáo'), findsOneWidget);
    await tester.tap(find.byKey(const Key('close-report-photo')));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
    expect(find.byType(ReportPrivateImage), findsOneWidget);
  });

  testWidgets(
    'After sending from a directly opened report, back opens the report list',
    (tester) async {
      final repo = ReportsStub();
      repo.draft = {
        'content': 'Đã chụp đủ',
        'revision': 1,
        'images': [
          {'id': 'photo1', 'upload_key': 'upload1'},
        ],
      };
      await tester.pumpWidget(
        GetMaterialApp(
          home: ReportPersonView(
            reportId: 'r1',
            employeeUid: 'e1',
            repository: repo,
          ),
          getPages: [
            GetPage(
              name: AppRoutes.reports,
              page: () => ReportsView(repository: repo),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const Key('edit-report')));
      await tester.tap(find.byKey(const Key('edit-report')));
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const Key('send-report')));
      await tester.tap(find.byKey(const Key('send-report')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Gửi'));
      await tester.pumpAndSettle();
      expect(repo.submitted, isTrue);
      expect(find.byType(ReportPersonView), findsOneWidget);
      expect(find.byKey(const Key('report-back')), findsOneWidget);
      await tester.tap(find.byKey(const Key('report-back')));
      await tester.pumpAndSettle();
      expect(find.byType(ReportsView), findsOneWidget);
      expect(find.byType(ReportPersonView), findsNothing);
    },
  );

  testWidgets(
    'Back preserves the previous page when a report has a navigation history',
    (tester) async {
      final repo = ReportsStub()..submitted = true;
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: TextButton(
              onPressed: () => Get.to(
                () => ReportPersonView(
                  reportId: 'r1',
                  employeeUid: 'e1',
                  repository: repo,
                ),
              ),
              child: const Text('Trang trước'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Trang trước'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-back')));
      await tester.pumpAndSettle();
      expect(find.text('Trang trước'), findsOneWidget);
      expect(find.byType(ReportPersonView), findsNothing);
    },
  );

  testWidgets(
    'A directly opened report request can return to the report list',
    (tester) async {
      final repo = ReportsStub();
      await tester.pumpWidget(
        GetMaterialApp(
          home: ReportDetailView(reportId: 'r1', repository: repo),
          getPages: [
            GetPage(
              name: AppRoutes.reports,
              page: () => ReportsView(repository: repo),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-back')));
      await tester.pumpAndSettle();
      expect(find.byType(ReportsView), findsOneWidget);
      expect(find.byType(ReportDetailView), findsNothing);
    },
  );

  testWidgets('A directly opened report list has a back button to home', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        initialRoute: AppRoutes.reports,
        getPages: [
          GetPage(
            name: AppRoutes.reports,
            page: () => ReportsView(repository: ReportsStub()),
          ),
          GetPage(
            name: AppRoutes.home,
            page: () => const Scaffold(body: Text('Trang chủ để trở về')),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('report-back')));
    await tester.pumpAndSettle();
    expect(find.text('Trang chủ để trở về'), findsOneWidget);
    expect(find.byType(ReportsView), findsNothing);
  });

  testWidgets(
    'Employee edits an accepted report, resumes its draft, and submits a new version with the original photo',
    (tester) async {
      final repo = ReportsStub()..submitted = true;
      repo.history.add({
        'id': 's1',
        'version': 1,
        'request_key': 'first-request',
        'content': 'Ghi chú ban đầu',
        'store_name': 'Quận 7',
        'submitted_at': '2026-12-16T02:00:00Z',
        'status': 'accepted',
        'images': [
          {'id': 'original-photo', 'upload_key': 'original-upload'},
        ],
        'reviews': <ReportJson>[],
      });
      await tester.pumpWidget(
        GetMaterialApp(
          home: ReportPersonView(
            reportId: 'r1',
            employeeUid: 'e1',
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Sửa báo cáo'), findsOneWidget);
      await tester.tap(find.byKey(const Key('edit-report')));
      await tester.pumpAndSettle();
      expect(repo.edits, ['s1']);
      expect(find.text('Ghi chú ban đầu'), findsOneWidget);
      expect(find.byType(ReportPrivateImage), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('report-content')),
        'Nội dung sau chỉnh sửa',
      );
      await reveal(tester, find.byKey(const Key('save-report-draft')));
      await tester.tap(find.byKey(const Key('save-report-draft')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('edit-report')));
      await tester.pumpAndSettle();
      expect(find.text('Nội dung sau chỉnh sửa'), findsOneWidget);
      expect(repo.edits, ['s1', 's1']);
      await reveal(tester, find.byKey(const Key('send-report')));
      await tester.tap(find.byKey(const Key('send-report')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Gửi'));
      await tester.pumpAndSettle();
      expect(repo.history, hasLength(2));
      expect(repo.history.first['content'], 'Nội dung sau chỉnh sửa');
      expect(repo.history.first['status'], 'submitted');
      expect(repo.history.last['content'], 'Ghi chú ban đầu');
      expect(repo.history.last['status'], 'accepted');
      expect(
        reportRows(repo.history.first['images']).single['id'],
        'original-photo',
      );
      expect(find.byTooltip('Sửa báo cáo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'A recorded submission with a lost response succeeds even though editing stays available',
    (tester) async {
      final repo = ReportsStub()..lostSubmitResponse = true;
      repo.draft = {
        'content': 'Đã chụp đủ',
        'revision': 1,
        'images': [
          {'id': 'photo1', 'upload_key': 'upload1'},
        ],
      };
      final data = await repo.person('r1', 'e1');
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: TextButton(
              onPressed: () => Get.to(
                () => ReportSubmitView(
                  reportId: 'r1',
                  employeeUid: 'e1',
                  initialData: data,
                  repository: repo,
                ),
              ),
              child: const Text('Trang trước khi gửi'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Trang trước khi gửi'));
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const Key('send-report')));
      await tester.tap(find.byKey(const Key('send-report')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Gửi'));
      await tester.pumpAndSettle();
      expect(repo.history, hasLength(1));
      expect(find.byType(ReportSubmitView), findsNothing);
      expect(find.text('Trang trước khi gửi'), findsOneWidget);
      expect((await repo.person('r1', 'e1'))['can_submit'], isTrue);
    },
  );

  testWidgets('A successful submission returns to the previous screen', (
    tester,
  ) async {
    final repo = ReportsStub();
    repo.draft = {
      'content': 'Đã chụp đủ',
      'revision': 1,
      'images': [
        {'id': 'photo1', 'upload_key': 'upload1'},
      ],
    };
    final data = await repo.person('r1', 'e1');
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: TextButton(
            onPressed: () => Get.to(
              () => ReportSubmitView(
                reportId: 'r1',
                employeeUid: 'e1',
                initialData: data,
                repository: repo,
              ),
            ),
            child: const Text('Mở trình soạn'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở trình soạn'));
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const Key('send-report')));
    await tester.tap(find.byKey(const Key('send-report')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Gửi'));
    await tester.pumpAndSettle();
    expect(repo.submitted, isTrue);
    expect(find.text('Mở trình soạn'), findsOneWidget);
    expect(find.byType(ReportSubmitView), findsNothing);
  });

  testWidgets('Report screens fit a narrow phone with enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = ReportsStub('director')..submitted = true;
    final pages = <Widget>[
      ReportsView(repository: repo),
      ReportDetailView(reportId: 'r1', repository: repo),
      ReportPersonView(reportId: 'r1', employeeUid: 'e1', repository: repo),
      ReportFormView(repository: repo),
    ];
    for (final page in pages) {
      await tester.pumpWidget(
        GetMaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: page,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: page.runtimeType.toString(),
      );
      for (var n = 0; n < 5; n++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -350));
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: page.runtimeType.toString(),
        );
      }
    }
  });
}
