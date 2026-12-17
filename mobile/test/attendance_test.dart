import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hrm_mobile/core/network/hrm_api_client.dart';
import 'package:hrm_mobile/features/attendance/repositories/attendance_repository.dart';
import 'package:hrm_mobile/features/attendance/services/gps_service.dart';
import 'package:hrm_mobile/features/attendance/views/attendance_view.dart';
import 'package:hrm_mobile/features/attendance/views/face_reviews_view.dart';
import 'package:hrm_mobile/features/timesheets/repositories/api_timesheets_repository.dart';

class _Attendance implements AttendanceRepository {
  @override
  Future<List<Map<String, dynamic>>> resolveLocation(
    String challengeId,
    Map<String, dynamic> gps,
  ) async => locations;
  _Attendance({
    this.approved = true,
    this.failOnce = false,
    this.manager = false,
  });
  final bool manager;
  final locations = <Map<String, dynamic>>[
    {
      'key': 'office:hq',
      'kind': 'office',
      'name': 'Văn phòng chính',
      'distance_meters': 3.0,
    },
    {
      'key': 'store:q7',
      'kind': 'store',
      'name': 'Điểm bán Quận 7',
      'distance_meters': 5.0,
    },
  ];
  final bool approved;
  bool failOnce;
  int sent = 0;
  String? purpose;
  final bodies = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> load() async => {
    'is_manager': manager,
    'store': {'name': 'Cầu Giấy', 'attendance_radius_meters': 100},
    'face': {
      'status': approved
          ? 'approved'
          : sent > 0
          ? 'pending'
          : 'missing',
      'approved_id': approved ? 'face-1' : null,
    },
    'plan': {
      'shift_label': 'Ca sáng',
      'starts_at': '2026-12-17T08:00:00+07:00',
      'ends_at': '2026-12-17T17:00:00+07:00',
    },
    'record': sent > 0 && approved
        ? {'check_in': '2026-12-17T10:00:00+07:00', 'check_out': null}
        : null,
    'action': approved ? (sent > 0 ? 'out' : 'in') : null,
    'blocked_reason': approved
        ? null
        : 'Cần đăng ký khuôn mặt và được quản lý xác minh trước khi chấm công.',
  };
  @override
  Future<Map<String, dynamic>> challenge(String purpose) async {
    this.purpose = purpose;
    return {
      'id': 'challenge-1',
      'poses': ['front', 'turn', 'opposite'],
    };
  }

  @override
  Future<Map<String, dynamic>> complete(Map<String, dynamic> body) async {
    bodies.add(body);
    if (failOnce) {
      failOnce = false;
      throw const ApiFailure('Mất kết nối.');
    }
    sent++;
    return {'message': 'Đã ghi nhận.'};
  }
}

class _Gps implements AttendanceGps {
  int calls = 0;
  bool failed = false;
  @override
  Future<Map<String, dynamic>> current() async {
    calls++;
    if (failed) throw const ApiFailure('GPS chưa đủ chính xác.');
    return {
      'latitude': 21.03,
      'longitude': 105.8,
      'accuracy': 5.0,
      'captured_at': '2026-12-17T03:00:00Z',
      'is_mocked': false,
    };
  }
}

void main() {
  Future<void> mount(
    WidgetTester tester,
    _Attendance repo,
    _Gps gps, {
    bool cancel = false,
    bool android = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AttendanceView(
          repository: repo,
          gps: gps,
          androidSupported: android,
          capture: (context, poses) async {
            expect(poses, ['front', 'turn', 'opposite']);
            return cancel ? null : ['frame-1', 'frame-2', 'frame-3'];
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Manager chooses an overlapping allowed location and refreshes GPS before submission',
    (tester) async {
      final repo = _Attendance(manager: true), gps = _Gps();
      await mount(tester, repo, gps);
      await tap(tester, find.byKey(const Key('attendance-real-submit')));
      expect(find.text('Bạn đang chấm công tại đâu?'), findsOneWidget);
      await tap(tester, find.textContaining('Điểm bán Quận 7'));
      expect(repo.bodies.single['location_key'], 'store:q7');
      expect(gps.calls, 2);
    },
  );
  testWidgets(
    'Enrollment requires consent and sends camera frames without requesting GPS',
    (tester) async {
      final repo = _Attendance(approved: false), gps = _Gps();
      await mount(tester, repo, gps);
      expect(find.byKey(const Key('attendance-real-submit')), findsNothing);
      await tap(tester, find.byKey(const Key('attendance-enroll')));
      await tap(tester, find.text('Đồng ý đăng ký'));
      expect(repo.purpose, 'enroll');
      expect(gps.calls, 0);
      expect(repo.bodies.single['consent'], isTrue);
      expect(repo.bodies.single.containsKey('gps'), isFalse);
      expect(find.text('Chờ quản lý xác minh'), findsOneWidget);
    },
  );
  testWidgets(
    'GPS and captured frames go to server; resulting state uses persisted checkin',
    (tester) async {
      final repo = _Attendance(), gps = _Gps();
      await mount(tester, repo, gps);
      await tap(tester, find.byKey(const Key('attendance-real-submit')));
      expect(repo.purpose, 'in');
      expect(gps.calls, 1);
      expect(repo.bodies.single['images'], ['frame-1', 'frame-2', 'frame-3']);
      expect((repo.bodies.single['gps'] as Map)['latitude'], 21.03);
      expect(find.text('Xác thực ra ca'), findsOneWidget);
    },
  );
  testWidgets('Camera cancellation and GPS failure never submit attendance', (
    tester,
  ) async {
    final repo = _Attendance(), gps = _Gps();
    await mount(tester, repo, gps, cancel: true);
    await tap(tester, find.byKey(const Key('attendance-real-submit')));
    expect(repo.bodies, isEmpty);
    expect(gps.calls, 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    gps.failed = true;
    await mount(tester, repo, gps);
    await tap(tester, find.byKey(const Key('attendance-real-submit')));
    expect(find.text('GPS chưa đủ chính xác.'), findsOneWidget);
    expect(repo.bodies, isEmpty);
  });
  testWidgets(
    'Network retry preserves the same challenge frames and GPS sample',
    (tester) async {
      final repo = _Attendance(failOnce: true), gps = _Gps();
      await mount(tester, repo, gps);
      await tap(tester, find.byKey(const Key('attendance-real-submit')));
      expect(repo.sent, 0);
      expect(find.text('Thử gửi lại kết quả'), findsOneWidget);
      await tap(tester, find.text('Thử gửi lại kết quả'));
      expect(gps.calls, 1);
      expect(repo.sent, 1);
      expect(repo.bodies[0], repo.bodies[1]);
    },
  );
  testWidgets('Web shows real state but cannot use a simulated punch', (
    tester,
  ) async {
    final repo = _Attendance(), gps = _Gps();
    await mount(tester, repo, gps, android: false);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('attendance-real-submit')))
          .onPressed,
      isNull,
    );
    expect(find.textContaining('Dùng APK Android'), findsOneWidget);
    expect(repo.bodies, isEmpty);
  });
  testWidgets(
    'Manager must explicitly confirm a physical identity check before approval',
    (tester) async {
      Map<String, dynamic>? decision;
      final bytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      final api = HrmApiClient(
        baseUrl: 'http://localhost:8000',
        tokenProvider: () async => 'manager',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/portrait')) {
            return http.Response.bytes(bytes, 200);
          }
          if (request.method == 'POST') {
            decision = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response('{}', 200);
          }
          return http.Response(
            jsonEncode({
              'faces': [
                {
                  'id': 'face-1',
                  'uid': 'employee-1',
                  'name': 'Employee',
                  'status': 'pending',
                  'employee_code': 'NV000001',
                  'store_name': 'Store',
                  'region_name': 'Region',
                },
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      await tester.pumpWidget(MaterialApp(home: FaceReviewsView(api: api)));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Kiểm tra và duyệt'));
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Duyệt'))
            .onPressed,
        isNull,
      );
      await tap(tester, find.byType(CheckboxListTile));
      await tap(tester, find.widgetWithText(FilledButton, 'Duyệt'));
      expect(decision?['identity_verified'], isTrue);
      expect(decision?['approve'], isTrue);
    },
  );
  test(
    'Timesheet API maps server punches and approved corrections to real work credits',
    () async {
      final api = HrmApiClient(
        baseUrl: 'http://localhost:8000',
        tokenProvider: () async => 'token',
        client: MockClient((request) async {
          expect(request.url.queryParameters['month'], '2026-12');
          return http.Response(
            jsonEncode({
              'server_time': '2026-12-17T18:00:00+07:00',
              'employees': [
                {'id': 'e', 'name': 'Employee', 'region_name': 'Region'},
              ],
              'days': [
                {
                  'employee_id': 'e',
                  'work_date': '2026-12-17',
                  'shift_label': 'Morning',
                  'starts_at': '2026-12-17T08:00:00+07:00',
                  'ends_at': '2026-12-17T17:00:00+07:00',
                  'check_in': '2026-12-17T08:00:00+07:00',
                  'check_out': '2026-12-17T17:00:00+07:00',
                  'correction_ids': ['r'],
                },
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      final report = await ApiTimesheetsRepository(
        api: api,
      ).fetchMonth(DateTime(2026, 12));
      expect(report.totalCreditHundredths, 100);
      expect(report.days.single.correctionIds, ['r']);
    },
  );
}
