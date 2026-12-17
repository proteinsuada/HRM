import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:hrm_mobile/core/network/hrm_api_client.dart';
import 'package:hrm_mobile/features/organization/repositories/map_search_repository.dart';
import 'package:hrm_mobile/features/organization/views/store_location_picker_view.dart';

class _Tiles extends TileProvider {
  final _image = MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ),
  );
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _image;
}

class _Search implements MapSearchRepository {
  final queries = <String>[];
  Completer<List<MapPlace>>? pending;
  @override
  Future<List<MapPlace>> search(String query) async {
    queries.add(query);
    if (pending != null) return pending!.future;
    return const [
      MapPlace(
        name: 'Điểm bán Cầu Giấy',
        address: 'Cầu Giấy, Hà Nội',
        latitude: 21.02851123,
        longitude: 105.80481789,
      ),
    ];
  }
}

void main() {
  Future<void> open(
    WidgetTester tester,
    _Search search, {
    LatLng? initial,
    int radius = 100,
    void Function(LatLng?)? onResult,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                final result = await Navigator.push<LatLng>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => StoreLocationPickerView(
                      initialLocation: initial,
                      radiusMeters: radius,
                      searchRepository: search,
                      tileProvider: _Tiles(),
                    ),
                  ),
                );
                onResult?.call(result);
              },
              child: const Text('Mở bản đồ'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở bản đồ'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'A new store has no implicit GPS; a real map tap selects a pin and returns it',
    (tester) async {
      LatLng? selected;
      final search = _Search();
      await open(tester, search, radius: 150, onResult: (p) => selected = p);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('store-location-confirm')),
            )
            .onPressed,
        isNull,
      );
      expect(search.queries, isEmpty);
      final map = find.byKey(const Key('store-location-map'));
      await tester.tapAt(tester.getCenter(map));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('store-location-pin')), findsOneWidget);
      final circle = tester
          .widget<CircleLayer>(find.byType(CircleLayer))
          .circles
          .single;
      expect(circle.radius, 150);
      expect(circle.useRadiusInMeter, isTrue);
      await tester.tap(find.byKey(const Key('store-location-confirm')));
      await tester.pumpAndSettle();
      expect(selected, isNotNull);
      expect(selected!.latitude, closeTo(16, 0.01));
      expect(selected!.longitude, closeTo(106, 0.01));
    },
  );

  testWidgets(
    'Search runs only on submit, selection previews the result and keeps precision',
    (tester) async {
      LatLng? selected;
      final search = _Search();
      await open(tester, search, onResult: (p) => selected = p);
      await tester.enterText(
        find.byKey(const Key('store-location-search')),
        'Cầu Giấy Hà Nội',
      );
      await tester.pumpAndSettle();
      expect(search.queries, isEmpty);
      await tester.tap(find.byKey(const Key('store-location-search-submit')));
      await tester.pumpAndSettle();
      expect(search.queries, ['Cầu Giấy Hà Nội']);
      await tester.tap(find.byKey(const ValueKey('store-location-result-0')));
      await tester.pumpAndSettle();
      expect(selected, isNull);
      expect(find.text('21.028511, 105.804818'), findsOneWidget);
      await tester.tap(find.byKey(const Key('store-location-confirm')));
      await tester.pumpAndSettle();
      expect(selected!.latitude, 21.02851123);
      expect(selected!.longitude, closeTo(105.80481789, 1e-12));
    },
  );

  testWidgets(
    'Cancelling an existing store location does not return a replacement',
    (tester) async {
      LatLng? result = const LatLng(0, 0);
      await open(
        tester,
        _Search(),
        initial: const LatLng(21.03, 105.8),
        onResult: (p) => result = p,
      );
      expect(find.text('21.030000, 105.800000'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(result, isNull);
    },
  );

  testWidgets(
    'A late search response cannot overwrite a manually selected pin',
    (tester) async {
      final search = _Search()..pending = Completer<List<MapPlace>>();
      await open(tester, search);
      await tester.enterText(
        find.byKey(const Key('store-location-search')),
        'Hà Nội',
      );
      await tester.tap(find.byKey(const Key('store-location-search-submit')));
      await tester.pump();
      await tester.tapAt(
        tester.getCenter(find.byKey(const Key('store-location-map'))),
      );
      await tester.pumpAndSettle();
      search.pending!.complete(const [
        MapPlace(
          name: 'Old result',
          address: 'Old address',
          latitude: 10,
          longitude: 106,
        ),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Old result'), findsNothing);
      expect(find.text('16.000000, 106.000000'), findsOneWidget);
    },
  );

  testWidgets(
    'Map controls and confirmation fit a narrow phone with large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, _Search(), initial: const LatLng(21.03, 105.8));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('store-location-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Mở bản đồ'), findsOneWidget);
    },
  );

  test(
    'Address search uses the authenticated backend and decodes longitude correctly',
    () async {
      final repository = ApiMapSearchRepository(
        api: HrmApiClient(
          baseUrl: 'http://localhost:8000',
          tokenProvider: () async => 'token',
          client: MockClient((request) async {
            expect(request.method, 'POST');
            expect(request.url.path, '/api/admin/map/search');
            expect(request.headers['Authorization'], 'Bearer token');
            expect(jsonDecode(request.body), {'query': 'Cầu Giấy'});
            return http.Response(
              jsonEncode({
                'places': [
                  {
                    'name': 'Điểm bán',
                    'address': 'Hà Nội',
                    'latitude': 21.03,
                    'longitude': 105.8,
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        ),
      );
      addTearDown(repository.close);
      final place = (await repository.search('  Cầu Giấy  ')).single;
      expect(place.latitude, 21.03);
      expect(place.longitude, 105.8);
    },
  );
}
