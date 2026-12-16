import '../../../core/network/hrm_api_client.dart';

String kpiMoney(int value) =>
    '${value.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.')} đ';
int? parseKpiAmount(String value) {
  final text = value.trim();
  if (!RegExp(r'^(?:\d+|\d{1,3}(?:[., ]\d{3})+)$').hasMatch(text)) return null;
  return int.tryParse(text.replaceAll(RegExp(r'[., ]'), ''));
}

class KpiRecipient {
  const KpiRecipient({
    required this.uid,
    required this.name,
    required this.regionName,
    required this.storeName,
    required this.amount,
    required this.allocated,
    required this.available,
    this.revenue = 0,
    this.confirmedRevenue = 0,
  });
  factory KpiRecipient.fromJson(Map<String, dynamic> value) => KpiRecipient(
    uid: value['uid'] as String,
    name: value['name'] as String,
    regionName: value['region_name'] as String? ?? '',
    storeName: value['store_name'] as String? ?? '',
    amount: (value['amount'] as num).toInt(),
    allocated: (value['allocated'] as num).toInt(),
    available: value['available'] as bool,
    revenue: (value['revenue'] as num?)?.toInt() ?? 0,
    confirmedRevenue: (value['confirmed_revenue'] as num?)?.toInt() ?? 0,
  );
  final String uid, name, regionName, storeName;
  final int amount, allocated;
  final bool available;
  final int revenue, confirmedRevenue;
  double? get completionPercent => amount > 0 ? revenue * 100 / amount : null;
}

class KpiSource {
  const KpiSource({
    required this.name,
    required this.storeName,
    required this.regionName,
    required this.amount,
  });
  factory KpiSource.fromJson(Map<String, dynamic> value) => KpiSource(
    name: value['name'] as String,
    storeName: value['store_name'] as String,
    regionName: value['region_name'] as String,
    amount: (value['amount'] as num).toInt(),
  );
  final String name, storeName, regionName;
  final int amount;
}

class MonthlyKpi {
  const MonthlyKpi({
    required this.month,
    required this.role,
    required this.exists,
    required this.total,
    required this.allocated,
    required this.remaining,
    this.recipients = const [],
    this.sources = const [],
    this.revenue = 0,
    this.confirmedRevenue = 0,
  });
  factory MonthlyKpi.fromJson(Map<String, dynamic> value) => MonthlyKpi(
    month: value['month'] as String,
    role: value['role'] as String,
    exists: value['exists'] as bool,
    total: (value['total'] as num).toInt(),
    allocated: (value['allocated'] as num).toInt(),
    remaining: (value['remaining'] as num).toInt(),
    recipients: (value['recipients'] as List)
        .map((r) => KpiRecipient.fromJson(r as Map<String, dynamic>))
        .toList(),
    sources: (value['sources'] as List)
        .map((r) => KpiSource.fromJson(r as Map<String, dynamic>))
        .toList(),
    revenue: (value['revenue'] as num?)?.toInt() ?? 0,
    confirmedRevenue: (value['confirmed_revenue'] as num?)?.toInt() ?? 0,
  );
  final String month, role;
  final bool exists;
  final int total, allocated, remaining;
  final List<KpiRecipient> recipients;
  final List<KpiSource> sources;
  final int revenue, confirmedRevenue;
  double? get completionPercent => total > 0 ? revenue * 100 / total : null;
}

abstract class KpiRepository {
  Future<MonthlyKpi> load(String month);
  Future<void> setTotal(String month, int amount);
  Future<void> allocate(
    String month,
    String uid,
    int amount, {
    required bool toManager,
  });
}

class ApiKpiRepository implements KpiRepository {
  ApiKpiRepository({HrmApiClient? api}) : _api = api ?? HrmApiClient();
  final HrmApiClient _api;
  void close() => _api.close();
  @override
  Future<MonthlyKpi> load(String month) async => MonthlyKpi.fromJson(
    await _api.request(
      'GET',
      '/api/kpi?month=${Uri.encodeQueryComponent(month)}',
    ),
  );
  @override
  Future<void> setTotal(String month, int amount) async {
    await _api.request(
      'PATCH',
      '/api/kpi/plan',
      body: {'month': month, 'amount': amount},
    );
  }

  @override
  Future<void> allocate(
    String month,
    String uid,
    int amount, {
    required bool toManager,
  }) async {
    await _api.request(
      'PATCH',
      '/api/kpi/${toManager ? 'managers' : 'employees'}/${Uri.encodeComponent(uid)}',
      body: {'month': month, 'amount': amount},
    );
  }
}
