import 'package:flutter/material.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../repositories/attendance_management_repository.dart';
import 'manager_schedule_form_view.dart';
import 'office_form_view.dart';

class AttendanceManagementView extends StatefulWidget {
  const AttendanceManagementView({super.key, this.repository});
  final AttendanceManagementRepository? repository;
  @override
  State<AttendanceManagementView> createState() =>
      _AttendanceManagementViewState();
}

class _AttendanceManagementViewState extends State<AttendanceManagementView> {
  late final _repository =
      widget.repository ?? ApiAttendanceManagementRepository();
  Map<String, dynamic>? _data;
  String? _error;
  bool _loading = true, _busy = false;
  List<Map<String, dynamic>> get _managers =>
      (_data?['managers'] as List? ?? []).cast<Map<String, dynamic>>();
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    if (widget.repository == null &&
        _repository is ApiAttendanceManagementRepository) {
      _repository.close();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repository.load();
      if (mounted) setState(() => _data = data);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _office([Map<String, dynamic>? office]) async {
    if (_data == null || _busy) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => OfficeFormView(
          repository: _repository,
          managers: _managers,
          office: office,
        ),
      ),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _schedule(
    Map<String, dynamic> manager, {
    bool day = false,
  }) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ManagerScheduleFormView(
          repository: _repository,
          manager: manager,
          today: DateTime.parse(_data!['today'] as String),
          individualDay: day,
        ),
      ),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _delete(Map<String, dynamic> office) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa văn phòng?'),
        content: Text(
          'Xóa ${office['name']} và quyền chấm công tại đây? Lịch sử chấm công đã ghi vẫn được giữ.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await _repository.deleteOffice(
        office['id'] as String,
        office['revision'] as int,
      );
      if (mounted) await _load();
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Chấm công quản lý'),
        actions: [
          IconButton(
            tooltip: 'Tải lại',
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Văn phòng'),
            Tab(text: 'Lịch quản lý'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Expanded(
            child: TabBarView(
              children: [
                RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      FilledButton.icon(
                        key: const Key('attendance-office-add'),
                        onPressed: _data == null || _busy
                            ? null
                            : () => _office(),
                        icon: const Icon(Icons.add_business_outlined),
                        label: const Text('Tạo văn phòng'),
                      ),
                      const SizedBox(height: 12),
                      if (_data != null && (_data!['offices'] as List).isEmpty)
                        const Text(
                          'Chưa có văn phòng. Các điểm bán trong khu vực vẫn tự thuộc phạm vi chấm công của quản lý.',
                        ),
                      for (final raw in (_data?['offices'] as List? ?? []))
                        Builder(
                          builder: (context) {
                            final office = raw as Map<String, dynamic>;
                            final ids = (office['manager_ids'] as List)
                                .cast<String>();
                            final names = _managers
                                .where((m) => ids.contains(m['uid']))
                                .map((m) => m['name'])
                                .join(', ');
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: AppCard(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${office['code']} • ${office['name']}',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.titleMedium,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Sửa văn phòng',
                                          onPressed: _busy
                                              ? null
                                              : () => _office(office),
                                          icon: const Icon(Icons.edit_outlined),
                                        ),
                                        IconButton(
                                          tooltip: 'Xóa văn phòng',
                                          onPressed: _busy
                                              ? null
                                              : () => _delete(office),
                                          icon: const Icon(
                                            Icons.delete_outline,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(office['address'] as String),
                                    Text(
                                      'Bán kính: ${office['attendance_radius_meters']} m • ${office['enabled'] == true ? 'Đang bật' : 'Đã tắt'}',
                                    ),
                                    Text(
                                      'Quản lý được phép: ${names.isEmpty ? 'Chưa cấp quyền' : names}',
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
                RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      const Text(
                        'Quản lý dùng lịch tuần do giám đốc cấu hình; có thể đổi ca hoặc đặt ngày nghỉ riêng. Chưa cấu hình thì chưa được chấm công.',
                      ),
                      const SizedBox(height: 12),
                      if (_data != null && _managers.isEmpty)
                        const Text('Chưa có tài khoản quản lý khu vực.'),
                      for (final manager in _managers)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  '${manager['employee_code']} • ${manager['name']}',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                Text(manager['region_name'] as String? ?? ''),
                                if (manager['schedule'] == null)
                                  const Text('Chưa có lịch tuần')
                                else ...[
                                  Text(
                                    '${manager['schedule']['label']} • Từ ${manager['schedule']['effective_from']}',
                                  ),
                                  Text(
                                    '${managerHour(manager['schedule']['start_minutes'])} – ${managerHour(manager['schedule']['end_minutes'])}',
                                  ),
                                  Text(
                                    'Ngày làm: ${(manager['schedule']['weekdays'] as List).map((d) => d == 7 ? 'CN' : 'T${(d as int) + 1}').join(', ')}',
                                  ),
                                ],
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    TextButton.icon(
                                      onPressed: _busy
                                          ? null
                                          : () => _schedule(manager),
                                      icon: const Icon(
                                        Icons.edit_calendar_outlined,
                                      ),
                                      label: const Text('Thiết lập lịch tuần'),
                                    ),
                                    TextButton.icon(
                                      onPressed: _busy
                                          ? null
                                          : () => _schedule(manager, day: true),
                                      icon: const Icon(Icons.event_outlined),
                                      label: const Text('Ca riêng / ngày nghỉ'),
                                    ),
                                  ],
                                ),
                                for (final day
                                    in (manager['day_shifts'] as List? ?? [])
                                        .take(8))
                                  Text(
                                    '${day['work_date']}: ${day['is_day_off'] == true ? 'Nghỉ' : '${managerHour(day['start_minutes'])} – ${managerHour(day['end_minutes'])}'}',
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
