import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/widgets/app_card.dart';
import '../repositories/reports_repository.dart';
import 'report_widgets.dart';
import 'report_person_view.dart';

class ReportDetailView extends StatefulWidget {
  const ReportDetailView({super.key, required this.reportId, this.repository});
  final String reportId;
  final ReportsRepository? repository;
  @override
  State<ReportDetailView> createState() => _ReportDetailViewState();
}

class _ReportDetailViewState extends State<ReportDetailView>
    with ReportRequestState<ReportDetailView> {
  late final ReportsRepository _repo;
  final _query = TextEditingController();
  String _status = 'all', _store = '';
  ReportJson? _data;
  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? ApiReportsRepository();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    if (widget.repository == null) (_repo as ApiReportsRepository).close();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    await perform(() async {
      final data = await _repo.detail(
        widget.reportId,
        query: _query.text.trim(),
        store: _store,
        status: _status,
        offset: more ? reportRows(_data?['targets']).length : 0,
      );
      if (mounted) {
        setState(
          () => _data = {
            ...data,
            'targets': [
              if (more) ...reportRows(_data?['targets']),
              ...reportRows(data['targets']),
            ],
          },
        );
      }
    });
  }

  Future<void> _open(String uid) async {
    await Get.to(
      () => ReportPersonView(
        reportId: widget.reportId,
        employeeUid: uid,
        repository: _repo,
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final task = _data == null
        ? null
        : ReportJson.from(_data!['report'] as Map);
    final employee = _data?['role'] == 'employee';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Yêu cầu báo cáo'),
        leading: const ReportBackButton(),
        actions: [
          IconButton(
            tooltip: 'Tải lại',
            onPressed: loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ReportBody(
          loading: loading,
          error: error,
          onRetry: _load,
          children: [
            if (task != null)
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${task['title']}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    Text('${task['instructions']}'),
                    const SizedBox(height: 12),
                    Text('Hạn nộp: ${reportDate(task['due_at'])}'),
                    Text(
                      'Yêu cầu ${task['min_images']}–${task['max_images']} ảnh • tối đa 5 MB/ảnh',
                    ),
                    Text('Người giao: ${task['created_by_name']}'),
                    const SizedBox(height: 12),
                    Text(
                      reportProgress(ReportJson.from(_data!['stats'] as Map)),
                    ),
                    if (DateTime.parse(
                      '${task['due_at']}',
                    ).isBefore(DateTime.now()))
                      const Text(
                        'Đã hết hạn nộp. Nhân viên vẫn có thể gửi; hệ thống ghi nhận gửi trễ.',
                      ),
                  ],
                ),
              ),
            if (_data != null && !employee) ...[
              TextField(
                controller: _query,
                maxLength: 160,
                decoration: InputDecoration(
                  labelText: 'Tìm nhân viên hoặc điểm bán',
                  counterText: '',
                  suffixIcon: IconButton(
                    onPressed: loading ? null : _load,
                    icon: const Icon(Icons.search),
                  ),
                ),
                onSubmitted: (_) => _load(),
              ),
              DropdownButtonFormField<String>(
                key: ValueKey(_store),
                initialValue:
                    reportRows(_data!['stores']).any((s) => s['id'] == _store)
                    ? _store
                    : '',
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Điểm bán hiện tại',
                ),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Tất cả điểm bán'),
                  ),
                  for (final store in reportRows(_data!['stores']))
                    DropdownMenuItem(
                      value: store['id'] as String,
                      child: Text(
                        '${store['name']}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: loading
                    ? null
                    : (v) {
                        setState(() => _store = v!);
                        _load();
                      },
              ),
              DropdownButtonFormField<String>(
                initialValue: _status,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Trạng thái báo cáo',
                ),
                items: [
                  for (final status in [
                    'all',
                    'pending',
                    'submitted',
                    'needs_revision',
                    'accepted',
                    'late',
                    'overdue',
                  ])
                    DropdownMenuItem(
                      value: status,
                      child: Text(
                        reportStatus(status),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: loading
                    ? null
                    : (v) {
                        setState(() => _status = v!);
                        _load();
                      },
              ),
            ],
            if (_data != null)
              Text(
                employee ? 'Báo cáo của tôi' : 'Nhân viên được giao',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            for (final target in reportRows(_data?['targets']))
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${target['employee_name']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text('${target['current_store_name']}'),
                    Text(reportStatus('${target['status']}')),
                    if (target['submitted_at'] != null)
                      Text('Gửi lúc: ${reportDate(target['submitted_at'])}'),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: () => _open(target['employee_uid'] as String),
                      icon: const Icon(Icons.assignment_outlined),
                      label: Text(
                        employee
                            ? (target['status'] == 'pending'
                                  ? 'Gửi báo cáo'
                                  : 'Xem / bổ sung báo cáo')
                            : 'Xem báo cáo',
                      ),
                    ),
                  ],
                ),
              ),
            if (_data != null && reportRows(_data!['targets']).isEmpty)
              const Text('Chưa có nhân viên phù hợp với bộ lọc.'),
            if (_data?['has_more'] == true)
              OutlinedButton(
                onPressed: loading ? null : () => _load(more: true),
                child: const Text('Xem thêm nhân viên'),
              ),
          ],
        ),
      ),
    );
  }
}
