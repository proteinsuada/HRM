import '../../../core/network/hrm_api_client.dart';

typedef PayrollJson = Map<String, dynamic>;
List<PayrollJson> payrollRows(dynamic value) => (value as List? ?? [])
    .map((v) => Map<String, dynamic>.from(v as Map))
    .toList();
int payrollNumber(dynamic value) => (value as num?)?.toInt() ?? 0;
String payrollRate(int bps) => (bps / 100).toStringAsFixed(2);
int? parsePayrollRate(String text) {
  final v = text.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,3}(?:\.\d{1,2})?$').hasMatch(v)) return null;
  final parts = v.split('.');
  final bps =
      int.parse(parts[0]) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0')));
  return bps <= 10000 ? bps : null;
}

class PayrollStatement {
  const PayrollStatement(this.data);
  final PayrollJson data;
  String text(String key) => data[key] as String? ?? '';
  int amount(String key) => payrollNumber(data[key]);
  String get uid => text('employee_uid');
  bool get isManager => text('target_role') == 'regionalManager';
  bool get hasPersonalPenalty =>
      isManager || text('deduction_mode') == 'manual';
  int get personalPenalty =>
      amount(isManager ? 'manager_penalty' : 'employee_penalty');
  String get locationName =>
      text('store_name').isNotEmpty ? text('store_name') : text('region_name');
  bool get closed => text('status') == 'closed';
  bool get canClose => data['can_close'] == true;
  bool get canReopen => data['can_reopen'] == true;
  List<String> get errors => (data['errors'] as List? ?? []).cast<String>();
  List<PayrollJson> get commissions => payrollRows(data['commission_lines']);
  List<PayrollJson> get training => payrollRows(data['training_lines']);
}

class PayrollPage {
  const PayrollPage(this.role, this.statements);
  final String role;
  final List<PayrollStatement> statements;
}

class PayrollRepository {
  PayrollRepository({HrmApiClient? api}) : _api = api ?? HrmApiClient();
  final HrmApiClient _api;
  void close() => _api.close();
  Future<PayrollPage> load(String month) async {
    final v = await _api.request('GET', '/api/payroll?month=$month');
    return PayrollPage(
      v['role'] as String,
      payrollRows(v['statements']).map(PayrollStatement.new).toList(),
    );
  }

  Future<(String, PayrollStatement)> detail(String uid, String month) async {
    final v = await _api.request(
      'GET',
      '/api/payroll/employees/${Uri.encodeComponent(uid)}?month=$month',
    );
    return (
      v['role'] as String,
      PayrollStatement(v['statement'] as PayrollJson),
    );
  }

  Future<PayrollJson> settings(String month) =>
      _api.request('GET', '/api/payroll/settings?month=$month');
  Future<PayrollJson> managerSettings(String month) =>
      _api.request('GET', '/api/payroll/manager-settings?month=$month');
  Future<void> saveManagerSettings(PayrollJson body) async {
    await _api.request('POST', '/api/payroll/manager-settings', body: body);
  }

  Future<void> saveSettings(PayrollJson body) async {
    await _api.request('POST', '/api/payroll/settings', body: body);
  }

  Future<void> saveProfile(String uid, String startedOn, int version) async {
    await _api.request(
      'PATCH',
      '/api/payroll/profiles/${Uri.encodeComponent(uid)}',
      body: {'started_on': startedOn, 'expected_version': version},
    );
  }

  Future<void> closeSalary(String uid, String month, String fingerprint) async {
    await _api.request(
      'POST',
      '/api/payroll/employees/${Uri.encodeComponent(uid)}/close',
      body: {'month': month, 'fingerprint': fingerprint},
    );
  }

  Future<void> reopen(
    String uid,
    String month,
    String statementId,
    String reason,
  ) async {
    await _api.request(
      'POST',
      '/api/payroll/employees/${Uri.encodeComponent(uid)}/reopen',
      body: {'month': month, 'statement_id': statementId, 'reason': reason},
    );
  }
}
