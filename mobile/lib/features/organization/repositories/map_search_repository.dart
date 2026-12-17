import '../../../core/network/hrm_api_client.dart';

class MapPlace {
  const MapPlace({
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
  });
  factory MapPlace.fromJson(Map<String, dynamic> value) => MapPlace(
    name: value['name'] as String,
    address: value['address'] as String,
    latitude: (value['latitude'] as num).toDouble(),
    longitude: (value['longitude'] as num).toDouble(),
  );
  final String name, address;
  final double latitude, longitude;
}

abstract class MapSearchRepository {
  Future<List<MapPlace>> search(String query);
}

class ApiMapSearchRepository implements MapSearchRepository {
  ApiMapSearchRepository({HrmApiClient? api}) : _api = api ?? HrmApiClient();
  final HrmApiClient _api;
  void close() => _api.close();
  @override
  Future<List<MapPlace>> search(String query) async {
    final response = await _api.request(
      'POST',
      '/api/admin/map/search',
      body: {'query': query.trim()},
    );
    return (response['places'] as List)
        .map((p) => MapPlace.fromJson(p as Map<String, dynamic>))
        .toList();
  }
}
