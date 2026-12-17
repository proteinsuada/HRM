import '../../../core/network/hrm_api_client.dart';

abstract class AttendanceRepository {
  Future<Map<String, dynamic>> load();
  Future<Map<String, dynamic>> challenge(String purpose);
  Future<Map<String, dynamic>> complete(Map<String, dynamic> body);
}

class ApiAttendanceRepository implements AttendanceRepository {
  ApiAttendanceRepository({HrmApiClient? api}) : _api = api ?? HrmApiClient();
  final HrmApiClient _api;
  void close() => _api.close();
  @override
  Future<Map<String, dynamic>> load() => _api.request('GET', '/api/attendance');
  @override
  Future<Map<String, dynamic>> challenge(String purpose) => _api.request(
    'POST',
    '/api/attendance/challenges',
    body: {'purpose': purpose},
  );
  @override
  Future<Map<String, dynamic>> complete(Map<String, dynamic> body) =>
      _api.request('POST', '/api/attendance/complete', body: body);
}
