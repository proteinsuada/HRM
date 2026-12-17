import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/core/network/hrm_api_client.dart';
import 'package:hrm_mobile/features/organization/repositories/organization_repository.dart';
import 'package:hrm_mobile/features/organization/views/organization_view.dart';
import 'support/organization_stub.dart';

UserSession user({bool admin = true}) => UserSession(
  userId: 'test-user',
  name: 'Admin',
  initials: 'AD',
  role: admin ? UserRole.director : UserRole.regionalManager,
  isAdmin: admin,
  regionId: 'south',
  regionName: 'Miền Nam',
  location: 'Trụ sở',
  managedRegionIds: const ['south'],
  schedule: const WorkSchedule(
    type: ScheduleType.fixed,
    label: 'Giờ hành chính',
    hours: '08–17',
    days: 'Thứ 2–6',
  ),
);

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

  Future<void> mount(
    WidgetTester tester,
    OrganizationStub repo, {
    bool regions = true,
    bool admin = true,
  }) async {
    Get.put(
      SessionService(initial: user(admin: admin), allowUserSwitch: false),
    );
    await tester.pumpWidget(
      GetMaterialApp(
        home: OrganizationView(regions: regions, repository: repo),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Admin creates a persisted region from the region screen', (
    tester,
  ) async {
    final repo = OrganizationStub()
      ..regions.clear()
      ..stores.clear();
    await mount(tester, repo);
    await tester.tap(find.byKey(const Key('organization-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('organization-code')), 'NORTH');
    await tester.enterText(
      find.byKey(const Key('organization-name')),
      'Miền Bắc',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('organization-save')));
    await tester.tap(find.byKey(const Key('organization-save')));
    await tester.pumpAndSettle();
    expect(repo.regions.single.name, 'Miền Bắc');
    expect(find.text('NORTH • Miền Bắc'), findsOneWidget);
  });

  testWidgets(
    'Admin creates unassigned store and confirms adding it to a region',
    (tester) async {
      final repo = OrganizationStub()..stores.clear();
      await mount(tester, repo, regions: false);
      await tester.tap(find.byKey(const Key('organization-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('organization-code')), 'Q1');
      await tester.enterText(
        find.byKey(const Key('organization-name')),
        'Cửa hàng Quận 1',
      );
      await tester.enterText(
        find.byKey(const Key('organization-address')),
        'Quận 1',
      );
      for (final entry in {
        'organization-latitude': '10,77',
        'organization-longitude': '106.7',
        'organization-attendance-radius': '150',
      }.entries) {
        await tester.ensureVisible(find.byKey(Key(entry.key)));
        await tester.enterText(find.byKey(Key(entry.key)), entry.value);
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('organization-save')));
      await tester.tap(find.byKey(const Key('organization-save')));
      await tester.pumpAndSettle();
      expect(repo.stores.single.regionId, isNull);
      expect(repo.stores.single.latitude, 10.77);
      expect(repo.stores.single.longitude, 106.7);
      expect(repo.stores.single.attendanceRadiusMeters, 150);
      await tester.tap(find.byKey(const ValueKey('store-region-q1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Miền Nam').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(repo.stores.single.regionId, isNull);
      await tester.tap(find.byKey(const ValueKey('store-region-q1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Miền Nam').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(repo.stores.single.regionId, 'south');
      expect(repo.stores.single.latitude, 10.77);
      expect(find.text('Khu vực: Miền Nam'), findsOneWidget);
    },
  );

  testWidgets(
    'Manager reads region stores without create or assignment controls',
    (tester) async {
      await mount(tester, OrganizationStub(), regions: false, admin: false);
      expect(find.text('Q7 • Cửa hàng Quận 7'), findsOneWidget);
      expect(find.byKey(const Key('organization-add')), findsNothing);
      expect(find.byType(DropdownButton<String>), findsNothing);
    },
  );

  testWidgets('Admin edits and deletes a region after confirmation', (
    tester,
  ) async {
    final repository = OrganizationStub()..stores.clear();
    await mount(tester, repository);
    await tester.tap(find.byKey(const ValueKey('region-edit-south')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('organization-code')))
          .enabled,
      isFalse,
    );
    await tester.enterText(
      find.byKey(const Key('organization-name')),
      'Khu vực mới',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('organization-save')));
    await tester.tap(find.byKey(const Key('organization-save')));
    await tester.pumpAndSettle();
    expect(repository.regions.single.id, 'south');
    expect(find.text('SOUTH • Khu vực mới'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('region-delete-south')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(repository.regions, hasLength(1));
    await tester.tap(find.byKey(const ValueKey('region-delete-south')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Xóa'));
    await tester.pumpAndSettle();
    expect(repository.regions, isEmpty);
  });

  testWidgets('Admin edits store name and address then deletes the store', (
    tester,
  ) async {
    final repository = OrganizationStub();
    await mount(tester, repository, regions: false);
    await tester.tap(find.byKey(const ValueKey('store-edit-q7')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('organization-name')),
      'Điểm bán đổi tên',
    );
    await tester.enterText(
      find.byKey(const Key('organization-address')),
      'Địa chỉ đổi',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('organization-latitude')))
          .controller!
          .text,
      '10.729',
    );
    await tester.ensureVisible(find.byKey(const Key('organization-latitude')));
    await tester.enterText(
      find.byKey(const Key('organization-latitude')),
      '10.731',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('organization-save')));
    await tester.tap(find.byKey(const Key('organization-save')));
    await tester.pumpAndSettle();
    expect(repository.stores.single.id, 'q7');
    expect(repository.stores.single.latitude, 10.731);
    expect(repository.stores.single.longitude, 106.721);
    expect(find.text('Địa chỉ đổi'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('store-delete-q7')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Xóa'));
    await tester.pumpAndSettle();
    expect(repository.stores, isEmpty);
  });

  testWidgets('New stores require valid GPS and reject nonfinite coordinates', (
    tester,
  ) async {
    final repository = OrganizationStub()..stores.clear();
    await mount(tester, repository, regions: false);
    await tester.tap(find.byKey(const Key('organization-add')));
    await tester.pumpAndSettle();
    for (final entry in {
      'organization-code': 'GPS01',
      'organization-name': 'Điểm bán GPS',
      'organization-address': 'Địa chỉ điểm bán',
    }.entries) {
      await tester.ensureVisible(find.byKey(Key(entry.key)));
      await tester.enterText(find.byKey(Key(entry.key)), entry.value);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.ensureVisible(find.byKey(const Key('organization-save')));
    await tester.tap(find.byKey(const Key('organization-save')));
    await tester.pumpAndSettle();
    expect(repository.stores, isEmpty);
    expect(find.text('Vĩ độ phải từ -90 đến 90.'), findsOneWidget);
    expect(find.text('Kinh độ phải từ -180 đến 180.'), findsOneWidget);
    for (final entry in {
      'organization-latitude': 'NaN',
      'organization-longitude': '181',
      'organization-attendance-radius': '0',
    }.entries) {
      await tester.ensureVisible(find.byKey(Key(entry.key)));
      await tester.enterText(find.byKey(Key(entry.key)), entry.value);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.ensureVisible(find.byKey(const Key('organization-save')));
    await tester.tap(find.byKey(const Key('organization-save')));
    await tester.pumpAndSettle();
    expect(repository.stores, isEmpty);
    expect(find.text('Vĩ độ phải từ -90 đến 90.'), findsOneWidget);
    expect(find.text('Nhập bán kính từ 1 đến 1.000 m.'), findsOneWidget);
  });

  test(
    'Store API sends and reads GPS without rounding stored coordinates',
    () async {
      final requests = <http.Request>[];
      final repository = ApiOrganizationRepository(
        api: HrmApiClient(
          baseUrl: 'http://localhost:8000',
          tokenProvider: () async => 'test-token',
          client: MockClient((request) async {
            requests.add(request);
            if (request.method != 'GET') return http.Response('{}', 200);
            return http.Response(
              jsonEncode({
                'regions': [],
                'stores': [
                  {
                    'id': 'gps01',
                    'code': 'GPS01',
                    'name': 'GPS store',
                    'address': 'Address',
                    'latitude': 21.02851123,
                    'longitude': 105.80481789,
                    'attendance_radius_meters': 125,
                  },
                ],
              }),
              200,
            );
          }),
        ),
      );
      addTearDown(repository.close);
      await repository.createStore(
        'GPS01',
        'GPS store',
        'Address',
        null,
        latitude: 21.02851123,
        longitude: 105.80481789,
        attendanceRadiusMeters: 125,
      );
      await repository.updateStore(
        'gps01',
        'GPS01',
        'GPS store',
        'Address',
        null,
        latitude: 21.02851123,
        longitude: 105.80481789,
        attendanceRadiusMeters: 125,
      );
      for (final request in requests) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['latitude'], 21.02851123);
        expect(body['longitude'], 105.80481789);
        expect(body['attendance_radius_meters'], 125);
        expect(request.headers['Authorization'], 'Bearer test-token');
      }
      final data = await repository.load();
      expect(data.stores.single.latitude, 21.02851123);
      expect(data.stores.single.longitude, 105.80481789);
      expect(data.stores.single.attendanceRadiusMeters, 125);
    },
  );
}
