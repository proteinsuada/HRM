import '../../../core/network/hrm_api_client.dart';

abstract class AttendanceManagementRepository {
  Future<Map<String, dynamic>> load();
  Future<void> saveOffice(Map<String, dynamic> body, {String? id});
  Future<void> deleteOffice(String id, int revision);
  Future<void> saveWeekly(String uid, Map<String, dynamic> body);
  Future<void> saveDay(String uid, Map<String, dynamic> body);
}

class ApiAttendanceManagementRepository
    implements AttendanceManagementRepository {
  ApiAttendanceManagementRepository({HrmApiClient? api})
    : _api = api ?? HrmApiClient();
  final HrmApiClient _api;
  static const _base = '/api/attendance/management';
  void close() => _api.close();
  @override
  Future<Map<String, dynamic>> load() => _api.request('GET', _base);
  @override
  Future<void> saveOffice(Map<String, dynamic> body, {String? id}) async {
    await _api.request(
      id == null ? 'POST' : 'PATCH',
      id == null
          ? '$_base/offices'
          : '$_base/offices/${Uri.encodeComponent(id)}',
      body: body,
    );
  }

  @override
  Future<void> deleteOffice(String id, int revision) async {
    await _api.request(
      'DELETE',
      '$_base/offices/${Uri.encodeComponent(id)}?revision=$revision',
    );
  }

  @override
  Future<void> saveWeekly(String uid, Map<String, dynamic> body) async {
    await _api.request(
      'POST',
      '$_base/managers/${Uri.encodeComponent(uid)}/schedule',
      body: body,
    );
  }

  @override
  Future<void> saveDay(String uid, Map<String, dynamic> body) async {
    await _api.request(
      'POST',
      '$_base/managers/${Uri.encodeComponent(uid)}/day',
      body: body,
    );
  }
}
