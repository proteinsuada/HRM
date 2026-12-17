import 'package:http/http.dart' as http;
import '../../../core/network/hrm_api_client.dart';

typedef EmployeeFailure = ApiFailure;

class EmployeeAccount {
  const EmployeeAccount({
    required this.uid,
    required this.username,
    required this.name,
    this.employeeCode = '',
    required this.regionId,
    required this.regionName,
    required this.location,
    this.role = 'employee',
    this.storeId = '',
    required this.enabled,
  });
  factory EmployeeAccount.fromJson(Map<String, dynamic> json) =>
      EmployeeAccount(
        uid: json['uid'] as String,
        username: json['username'] as String,
        employeeCode: json['employee_code'] as String? ?? '',
        name: json['name'] as String,
        regionId: json['region_id'] as String,
        regionName: json['region_name'] as String,
        location: json['location'] as String,
        enabled: json['enabled'] as bool,
        role: json['role'] as String? ?? 'employee',
        storeId: json['store_id'] as String? ?? '',
      );
  final String uid,
      username,
      name,
      regionId,
      regionName,
      location,
      employeeCode;
  final bool enabled;
  final String role, storeId;
}

class EmployeePage {
  const EmployeePage(this.employees, this.nextPageToken);
  final List<EmployeeAccount> employees;
  final String? nextPageToken;
}

class NewEmployee {
  const NewEmployee({
    required this.username,
    required this.name,
    required this.password,
    required this.regionId,
    this.location = '',
    this.role = 'employee',
    this.storeId,
  });
  final String username, name, password, regionId, location, role;
  final String? storeId;
  Map<String, dynamic> toJson() => {
    'username': username,
    'name': name,
    'password': password,
    'region_id': regionId,
    'role': role,
    'store_id': storeId,
  };
}

abstract class EmployeeRepository {
  Future<EmployeePage> list({String? pageToken});
  Future<EmployeeAccount> create(NewEmployee employee);
  Future<EmployeeAccount> setEnabled(String uid, bool enabled);
  Future<EmployeeAccount> update(String uid, NewEmployee employee);
  Future<void> delete(String uid);
}

class ApiEmployeeRepository implements EmployeeRepository {
  ApiEmployeeRepository({
    http.Client? client,
    String? baseUrl,
    Future<String?> Function()? tokenProvider,
  }) : _api = HrmApiClient(
         client: client,
         baseUrl: baseUrl,
         tokenProvider: tokenProvider,
       );
  final HrmApiClient _api;
  void close() => _api.close();
  @override
  Future<EmployeeAccount> update(String uid, NewEmployee employee) async {
    final body = employee.toJson()..remove('password');
    return EmployeeAccount.fromJson(
      await _api.request(
        'PATCH',
        '/api/admin/employees/${Uri.encodeComponent(uid)}',
        body: body,
      ),
    );
  }

  @override
  Future<void> delete(String uid) async {
    await _api.request(
      'DELETE',
      '/api/admin/employees/${Uri.encodeComponent(uid)}',
    );
  }

  @override
  Future<EmployeePage> list({String? pageToken}) async {
    final data = await _api.request(
      'GET',
      '/api/employees',
      pageToken: pageToken,
    );
    return EmployeePage(
      (data['employees'] as List)
          .map((e) => EmployeeAccount.fromJson(e as Map<String, dynamic>))
          .toList(),
      data['next_page_token'] as String?,
    );
  }

  @override
  Future<EmployeeAccount> create(NewEmployee employee) async =>
      EmployeeAccount.fromJson(
        await _api.request(
          'POST',
          '/api/admin/employees',
          body: employee.toJson(),
        ),
      );
  @override
  Future<EmployeeAccount> setEnabled(String uid, bool enabled) async =>
      EmployeeAccount.fromJson(
        await _api.request(
          'PATCH',
          '/api/admin/employees/${Uri.encodeComponent(uid)}/status',
          body: {'enabled': enabled},
        ),
      );
}
