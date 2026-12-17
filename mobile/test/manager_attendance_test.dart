import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hrm_mobile/core/network/hrm_api_client.dart';
import 'package:hrm_mobile/features/attendance/repositories/attendance_management_repository.dart';
import 'package:hrm_mobile/features/attendance/views/attendance_management_view.dart';
import 'package:hrm_mobile/features/schedule/repositories/api_schedule_repository.dart';
import 'package:hrm_mobile/features/schedule/models/month_schedule.dart';
import 'package:hrm_mobile/features/timesheets/models/attendance_record.dart';
import 'package:hrm_mobile/features/timesheets/models/month_timesheet.dart';

class _Management implements AttendanceManagementRepository {
  Map<String, dynamic>? officeBody, weeklyBody, dayBody;
  final offices = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> load() async => {
    'today': '2026-12-17',
    'offices': List.of(offices),
    'managers': [
      {
        'uid': 'manager',
        'name': 'Quản lý miền Bắc',
        'region_name': 'Miền Bắc',
        'employee_code': 'NV000002',
        'schedule': null,
        'day_shifts': [
          {
            'work_date': '2026-12-17',
            'is_day_off': false,
            'start_minutes': 480,
            'end_minutes': 1020,
            'label': 'Lịch riêng',
            'revision': 2,
          },
        ],
      },
    ],
  };
  @override
  Future<void> saveOffice(Map<String, dynamic> body, {String? id}) async {
    officeBody = body;
    offices.add({...body, 'id': id ?? 'vp', 'revision': 1});
  }

  @override
  Future<void> deleteOffice(String id, int revision) async =>
      offices.removeWhere((o) => o['id'] == id);
  @override
  Future<void> saveWeekly(String uid, Map<String, dynamic> body) async {
    weeklyBody = body;
  }

  @override
  Future<void> saveDay(String uid, Map<String, dynamic> body) async {
    dayBody = body;
  }
}

void main() {
  Future<void> mount(WidgetTester tester, _Management repo) async {
    await tester.pumpWidget(
      MaterialApp(home: AttendanceManagementView(repository: repo)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Director creates an office with GPS and explicit manager grants',
    (tester) async {
      final repo = _Management();
      await mount(tester, repo);
      await tap(tester, find.byKey(const Key('attendance-office-add')));
      for (final e in {
        'office-code': 'VP01',
        'office-name': 'Văn phòng Hà Nội',
        'office-address': 'Cầu Giấy',
        'office-latitude': '21,03',
        'office-longitude': '105.8',
        'office-radius': '150',
      }.entries) {
        await tester.ensureVisible(find.byKey(Key(e.key)));
        await tester.enterText(find.byKey(Key(e.key)), e.value);
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('office-manager-manager')));
      await tap(tester, find.byKey(const Key('office-save')));
      expect(repo.officeBody?['latitude'], 21.03);
      expect(repo.officeBody?['attendance_radius_meters'], 150);
      expect(repo.officeBody?['manager_ids'], ['manager']);
      expect(find.text('VP01 • Văn phòng Hà Nội'), findsOneWidget);
    },
  );
  testWidgets(
    'Weekly schedule is saved only by explicit action with selected weekdays and hours',
    (tester) async {
      final repo = _Management();
      await mount(tester, repo);
      expect(repo.weeklyBody, isNull);
      await tap(tester, find.text('Lịch quản lý'));
      await tap(tester, find.text('Thiết lập lịch tuần'));
      await tap(tester, find.byKey(const ValueKey('manager-weekday-6')));
      await tester.ensureVisible(find.byKey(const Key('manager-shift-start')));
      await tester.enterText(
        find.byKey(const Key('manager-shift-start')),
        '09:00',
      );
      await tester.enterText(
        find.byKey(const Key('manager-shift-end')),
        '18:00',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const Key('manager-schedule-save')));
      expect(repo.weeklyBody?['weekdays'], [1, 2, 3, 4, 5, 6]);
      expect(repo.weeklyBody?['start_minutes'], 540);
      expect(repo.weeklyBody?['end_minutes'], 1080);
      expect(repo.weeklyBody?['effective_from'], '2026-12-17');
    },
  );
  testWidgets(
    'Director can mark an individual day off while preserving its revision',
    (tester) async {
      final repo = _Management();
      await mount(tester, repo);
      await tap(tester, find.text('Lịch quản lý'));
      await tap(tester, find.text('Ca riêng / ngày nghỉ'));
      await tap(tester, find.byType(SwitchListTile));
      expect(find.byKey(const Key('manager-shift-start')), findsNothing);
      await tap(tester, find.byKey(const Key('manager-schedule-save')));
      expect(repo.dayBody?['is_day_off'], isTrue);
      expect(repo.dayBody?['start_minutes'], isNull);
      expect(repo.dayBody?['expected_revision'], 2);
    },
  );
  test(
    'Manager schedule uses director-approved fixed shifts without linking them to employee request IDs',
    () async {
      final api = HrmApiClient(
        baseUrl: 'http://localhost:8000',
        tokenProvider: () async => 'token',
        client: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'server_time': '2026-12-17T03:00:00Z',
              'is_fixed': true,
              'shifts': [
                {
                  'work_date': '2026-12-17',
                  'shift_key': 'manager',
                  'shift_label': 'Office hours',
                  'starts_at': '2026-12-17T08:00:00+07:00',
                  'ends_at': '2026-12-17T17:00:00+07:00',
                  'source_request_id': 'manager-week:version1',
                  'status': 'fixed',
                },
              ],
            }),
            200,
          ),
        ),
      );
      addTearDown(api.close);
      final month = await ApiScheduleRepository(
        () => 'manager',
        api: api,
      ).fetchMonth(DateTime(2026, 12));
      expect(month.isFixed, isTrue);
      expect(month.shifts.single.status, CalendarShiftStatus.fixed);
      expect(month.shifts.single.requestId, isNull);
    },
  );
  test('A manager overnight shift remains in progress after midnight', () {
    final shift = TimesheetDay(
      employee: const TimesheetEmployee(
        id: 'manager',
        name: 'Manager',
        regionName: 'North',
      ),
      record: AttendanceRecord(
        employeeId: 'manager',
        date: DateTime(2026, 12, 17),
        checkIn: DateTime(2026, 12, 17, 22),
      ),
      plannedStart: DateTime(2026, 12, 17, 22),
      plannedEnd: DateTime(2026, 12, 18, 6),
      shiftLabel: 'Night',
      asOf: DateTime(2026, 12, 18, 1),
    );
    expect(shift.status, TimesheetDayStatus.inProgress);
  });
}
