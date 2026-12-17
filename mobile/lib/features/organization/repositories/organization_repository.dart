import '../../../core/network/hrm_api_client.dart';

class SalesRegion {
  const SalesRegion({required this.id, required this.code, required this.name});
  factory SalesRegion.fromJson(Map<String, dynamic> value) => SalesRegion(
    id: value['id'] as String,
    code: value['code'] as String,
    name: value['name'] as String,
  );
  final String id, code, name;
}

class SalesStore {
  const SalesStore({
    required this.id,
    required this.code,
    required this.name,
    required this.address,
    this.regionId,
    this.regionName,
    this.latitude,
    this.longitude,
    this.attendanceRadiusMeters = 100,
  });
  factory SalesStore.fromJson(Map<String, dynamic> value) => SalesStore(
    id: value['id'] as String,
    code: value['code'] as String,
    name: value['name'] as String,
    address: value['address'] as String,
    regionId: value['region_id'] as String?,
    regionName: value['region_name'] as String?,
    latitude: (value['latitude'] as num?)?.toDouble(),
    longitude: (value['longitude'] as num?)?.toDouble(),
    attendanceRadiusMeters: value['attendance_radius_meters'] as int? ?? 100,
  );
  final String id, code, name, address;
  final String? regionId, regionName;
  final double? latitude, longitude;
  final int attendanceRadiusMeters;
  bool get hasAttendanceLocation => latitude != null && longitude != null;
  String get attendanceLocationLabel => hasAttendanceLocation
      ? '${latitude!.toStringAsFixed(6)}, ${longitude!.toStringAsFixed(6)} • Bán kính $attendanceRadiusMeters m'
      : 'Chưa cấu hình GPS chấm công';
}

class OrganizationData {
  const OrganizationData({required this.regions, required this.stores});
  final List<SalesRegion> regions;
  final List<SalesStore> stores;
}

abstract class OrganizationRepository {
  Future<OrganizationData> load();
  Future<void> createRegion(String code, String name);
  Future<void> createStore(
    String code,
    String name,
    String address,
    String? regionId, {
    required double latitude,
    required double longitude,
    required int attendanceRadiusMeters,
  });
  Future<void> assignStore(String storeId, String? regionId);
  Future<void> updateRegion(String id, String code, String name);
  Future<void> updateStore(
    String id,
    String code,
    String name,
    String address,
    String? regionId, {
    required double latitude,
    required double longitude,
    required int attendanceRadiusMeters,
  });
  Future<void> deleteRegion(String id);
  Future<void> deleteStore(String id);
}

class ApiOrganizationRepository implements OrganizationRepository {
  ApiOrganizationRepository({HrmApiClient? api}) : _api = api ?? HrmApiClient();
  final HrmApiClient _api;
  void close() => _api.close();
  @override
  Future<void> updateRegion(String id, String code, String name) async {
    await _api.request(
      'PATCH',
      '/api/admin/regions/${Uri.encodeComponent(id)}',
      body: {'code': code, 'name': name},
    );
  }

  @override
  Future<void> updateStore(
    String id,
    String code,
    String name,
    String address,
    String? regionId, {
    required double latitude,
    required double longitude,
    required int attendanceRadiusMeters,
  }) async {
    await _api.request(
      'PATCH',
      '/api/admin/stores/${Uri.encodeComponent(id)}',
      body: {
        'code': code,
        'name': name,
        'address': address,
        'region_id': regionId,
        'latitude': latitude,
        'longitude': longitude,
        'attendance_radius_meters': attendanceRadiusMeters,
      },
    );
  }

  @override
  Future<void> deleteRegion(String id) async {
    await _api.request(
      'DELETE',
      '/api/admin/regions/${Uri.encodeComponent(id)}',
    );
  }

  @override
  Future<void> deleteStore(String id) async {
    await _api.request(
      'DELETE',
      '/api/admin/stores/${Uri.encodeComponent(id)}',
    );
  }

  @override
  Future<OrganizationData> load() async {
    final data = await _api.request('GET', '/api/organization');
    return OrganizationData(
      regions: (data['regions'] as List)
          .map((e) => SalesRegion.fromJson(e as Map<String, dynamic>))
          .toList(),
      stores: (data['stores'] as List)
          .map((e) => SalesStore.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  @override
  Future<void> createRegion(String code, String name) async {
    await _api.request(
      'POST',
      '/api/admin/regions',
      body: {'code': code, 'name': name},
    );
  }

  @override
  Future<void> createStore(
    String code,
    String name,
    String address,
    String? regionId, {
    required double latitude,
    required double longitude,
    required int attendanceRadiusMeters,
  }) async {
    await _api.request(
      'POST',
      '/api/admin/stores',
      body: {
        'code': code,
        'name': name,
        'address': address,
        'region_id': regionId,
        'latitude': latitude,
        'longitude': longitude,
        'attendance_radius_meters': attendanceRadiusMeters,
      },
    );
  }

  @override
  Future<void> assignStore(String storeId, String? regionId) async {
    await _api.request(
      'PATCH',
      '/api/admin/stores/${Uri.encodeComponent(storeId)}/region',
      body: {'region_id': regionId},
    );
  }
}
