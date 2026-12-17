import '../../../core/network/hrm_api_client.dart';
import '../../../app/app_routes.dart';

String? notificationDestination(
  String kind, {
  String courseId = '',
  String requestId = '',
  String reportId = '',
  String reportEmployeeUid = '',
}) {
  if (reportId.isNotEmpty) {
    final base = '${AppRoutes.reports}/${Uri.encodeComponent(reportId)}';
    if (kind == 'reportAssigned') return base;
    if ((kind == 'reportSubmitted' || kind == 'reportFeedback') &&
        reportEmployeeUid.isNotEmpty) {
      return '$base/people/${Uri.encodeComponent(reportEmployeeUid)}';
    }
  }
  if (kind == 'requestApproval' && requestId.isNotEmpty) {
    return '${AppRoutes.requestDetail}/${Uri.encodeComponent(requestId)}';
  }
  if (kind == 'training' && courseId.isNotEmpty) {
    return '${AppRoutes.training}/${Uri.encodeComponent(courseId)}';
  }
  return null;
}

class HrmNotification {
  const HrmNotification({
    required this.id,
    this.courseId = '',
    this.requestId = '',
    this.reportId = '',
    this.reportEmployeeUid = '',
    this.kind = 'training',
    required this.title,
    required this.body,
    required this.createdAt,
    required this.isRead,
  });
  factory HrmNotification.fromJson(Map<String, dynamic> v) => HrmNotification(
    id: v['id'] as String,
    courseId: v['course_id'] as String? ?? '',
    requestId: v['request_id'] as String? ?? '',
    reportId: v['report_id'] as String? ?? '',
    reportEmployeeUid: v['report_employee_uid'] as String? ?? '',
    kind: v['kind'] as String? ?? 'training',
    title: v['title'] as String,
    body: v['body'] as String,
    createdAt: DateTime.parse(v['created_at'] as String),
    isRead: v['read_at'] != null,
  );
  final String id,
      courseId,
      requestId,
      reportId,
      reportEmployeeUid,
      kind,
      title,
      body;
  String? get destination => notificationDestination(
    kind,
    courseId: courseId,
    requestId: requestId,
    reportId: reportId,
    reportEmployeeUid: reportEmployeeUid,
  );
  final DateTime createdAt;
  final bool isRead;
}

class NotificationInbox {
  const NotificationInbox(this.items, this.unread, {this.hasMore = false});
  final List<HrmNotification> items;
  final int unread;
  final bool hasMore;
}

class NotificationRepository {
  NotificationRepository({HrmApiClient? api}) : _api = api ?? HrmApiClient();
  final HrmApiClient _api;
  void close() => _api.close();
  Future<NotificationInbox> load({int offset = 0}) async {
    final v = await _api.request('GET', '/api/notifications?offset=$offset');
    return NotificationInbox(
      (v['notifications'] as List)
          .map((n) => HrmNotification.fromJson(n as Map<String, dynamic>))
          .toList(),
      (v['unread'] as num).toInt(),
      hasMore: v['has_more'] as bool,
    );
  }

  Future<void> markRead(String id) async {
    await _api.request(
      'PATCH',
      '/api/notifications/${Uri.encodeComponent(id)}/read',
    );
  }

  Future<void> readAll() async {
    await _api.request('PATCH', '/api/notifications/read-all');
  }

  Future<String> webKey() async =>
      (await _api.request('GET', '/api/notifications/config'))['web_vapid_key']
          as String;
  Future<void> register(String token, String platform) async {
    await _api.request(
      'POST',
      '/api/notifications/devices',
      body: {'token': token, 'platform': platform},
    );
  }

  Future<void> unregister(String token) async {
    await _api.request(
      'DELETE',
      '/api/notifications/devices',
      body: {'token': token},
    );
  }
}
