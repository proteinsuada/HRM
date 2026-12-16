import 'dart:math';

import '../../../core/network/hrm_api_client.dart';

String trainingDate(DateTime? value) {
  if (value == null) return 'Chưa ấn định thời gian';
  final vn = value.toUtc().add(const Duration(hours: 7));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(vn.day)}/${two(vn.month)}/${vn.year} • ${two(vn.hour)}:${two(vn.minute)}';
}

String trainingRequestId() => List.generate(
  24,
  (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();

class TrainingCourse {
  const TrainingCourse({
    required this.id,
    required this.title,
    required this.description,
    this.scheduledAt,
    this.endsAt,
    this.location = '',
    this.trainer = '',
    this.createdByName = '',
    this.total = 0,
    this.attended = 0,
    this.myAttended = false,
  });
  factory TrainingCourse.fromJson(Map<String, dynamic> v) => TrainingCourse(
    id: v['id'] as String,
    title: v['title'] as String,
    description: v['description'] as String,
    scheduledAt: DateTime.tryParse(v['scheduled_at'] as String? ?? ''),
    endsAt: DateTime.tryParse(v['ends_at'] as String? ?? ''),
    location: v['location'] as String? ?? '',
    trainer: v['trainer'] as String? ?? '',
    createdByName: v['created_by_name'] as String? ?? '',
    total: (v['stats']?['total'] as num?)?.toInt() ?? 0,
    attended: (v['stats']?['attended'] as num?)?.toInt() ?? 0,
    myAttended: v['my_attended'] as bool? ?? false,
  );
  final String id, title, description, location, trainer, createdByName;
  final DateTime? scheduledAt, endsAt;
  final int total, attended;
  final bool myAttended;
}

class TrainingAttendee {
  const TrainingAttendee({
    required this.uid,
    required this.name,
    required this.regionId,
    required this.regionName,
    required this.storeId,
    required this.storeName,
    required this.attended,
    this.available = true,
    this.confirmedByName,
    this.confirmedAt,
  });
  factory TrainingAttendee.fromJson(Map<String, dynamic> v) => TrainingAttendee(
    uid: v['employee_uid'] as String,
    name: v['employee_name'] as String,
    regionId: v['region_id'] as String,
    regionName: v['region_name'] as String,
    storeId: v['store_id'] as String,
    storeName: v['store_name'] as String,
    attended: v['attended'] as bool,
    available: v['available'] as bool? ?? true,
    confirmedByName: v['confirmed_by_name'] as String?,
    confirmedAt: DateTime.tryParse(v['confirmed_at'] as String? ?? ''),
  );
  final String uid, name, regionId, regionName, storeId, storeName;
  final bool attended, available;
  final String? confirmedByName;
  final DateTime? confirmedAt;
}

class TrainingCatalog {
  const TrainingCatalog(this.role, this.courses, {this.hasMore = false});
  final String role;
  final List<TrainingCourse> courses;
  final bool hasMore;
}

class TrainingDetail {
  const TrainingDetail(this.role, this.course, this.attendees);
  final String role;
  final TrainingCourse course;
  final List<TrainingAttendee> attendees;
}

abstract class TrainingRepository {
  Future<TrainingCatalog> load({int offset = 0});
  Future<TrainingDetail> detail(String id);
  Future<String> create(Map<String, dynamic> body);
  Future<void> confirm(String id, String uid, bool attended);
  Future<void> finish(String id, DateTime endsAt);
}

class ApiTrainingRepository implements TrainingRepository {
  ApiTrainingRepository({HrmApiClient? api}) : _api = api ?? HrmApiClient();
  final HrmApiClient _api;
  void close() => _api.close();
  @override
  Future<TrainingCatalog> load({int offset = 0}) async {
    final v = await _api.request('GET', '/api/training?offset=$offset');
    return TrainingCatalog(
      v['role'] as String,
      (v['courses'] as List)
          .map((c) => TrainingCourse.fromJson(c as Map<String, dynamic>))
          .toList(),
      hasMore: v['has_more'] as bool,
    );
  }

  @override
  Future<TrainingDetail> detail(String id) async {
    final v = await _api.request(
      'GET',
      '/api/training/${Uri.encodeComponent(id)}',
    );
    return TrainingDetail(
      v['role'] as String,
      TrainingCourse.fromJson(v['course'] as Map<String, dynamic>),
      (v['attendees'] as List)
          .map((p) => TrainingAttendee.fromJson(p as Map<String, dynamic>))
          .toList(),
    );
  }

  @override
  Future<String> create(Map<String, dynamic> body) async =>
      (await _api.request('POST', '/api/training', body: body))['id'] as String;

  @override
  Future<void> confirm(String id, String uid, bool attended) async {
    await _api.request(
      'PATCH',
      '/api/training/${Uri.encodeComponent(id)}/attendance/${Uri.encodeComponent(uid)}',
      body: {'attended': attended},
    );
  }

  @override
  Future<void> finish(String id, DateTime endsAt) async {
    await _api.request(
      'POST',
      '/api/training/${Uri.encodeComponent(id)}/finish',
      body: {'ends_at': endsAt.toUtc().toIso8601String()},
    );
  }
}
