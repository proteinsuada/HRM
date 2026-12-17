import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../app/app_routes.dart';
import '../../../core/widgets/app_card.dart';
import '../repositories/reports_repository.dart';
import 'report_widgets.dart';
import 'report_form_view.dart';
import 'report_detail_view.dart';

class ReportsView extends StatefulWidget {
  const ReportsView({super.key, this.repository});
  final ReportsRepository? repository;
  @override
  State<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends State<ReportsView>
    with ReportRequestState<ReportsView> {
  late final ReportsRepository _repo;
  final _query = TextEditingController();
  ReportJson? _data;
  DateTimeRange? _dates;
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
      final data = await _repo.list(
        query: _query.text.trim(),
        from: _dates == null ? null : reportDay(_dates!.start),
        to: _dates == null ? null : reportDay(_dates!.end),
        offset: more ? reportRows(_data?['reports']).length : 0,
      );
      if (mounted) {
        setState(
          () => _data = {
            ...data,
            'reports': [
              if (more) ...reportRows(_data?['reports']),
              ...reportRows(data['reports']),
            ],
          },
        );
      }
    });
  }

  Future<void> _open(String id) async {
    await Get.to(() => ReportDetailView(reportId: id, repository: _repo));
    if (mounted) await _load();
  }

  Future<void> _create() async {
    final id = await Get.to<String>(() => ReportFormView(repository: _repo));
    if (mounted && id != null) await _open(id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Báo cáo'),
      leading: const ReportBackButton(fallbackRoute: AppRoutes.home),
      actions: [
        if (_data?['role'] == 'director')
          IconButton(
            key: const Key('create-report'),
            tooltip: 'Tạo yêu cầu báo cáo',
            onPressed: loading ? null : _create,
            icon: const Icon(Icons.add),
          ),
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
          if (_data?['role'] == 'director')
            FilledButton.icon(
              onPressed: loading ? null : _create,
              icon: const Icon(Icons.assignment_add),
              label: const Text('Tạo yêu cầu báo cáo'),
            ),
          TextField(
            controller: _query,
            maxLength: 160,
            decoration: InputDecoration(
              labelText: 'Tìm yêu cầu báo cáo',
              counterText: '',
              suffixIcon: IconButton(
                onPressed: loading ? null : _load,
                icon: const Icon(Icons.search),
              ),
            ),
            onSubmitted: (_) => _load(),
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.date_range),
                label: Text(
                  _dates == null
                      ? 'Lọc theo hạn nộp'
                      : '${reportShortDay(_dates!.start)} – ${reportShortDay(_dates!.end)}',
                ),
                onPressed: loading
                    ? null
                    : () async {
                        final dates = await showDateRangePicker(
                          context: context,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                          initialDateRange: _dates,
                        );
                        if (dates != null && mounted) {
                          setState(() => _dates = dates);
                          await _load();
                        }
                      },
              ),
              if (_dates != null)
                TextButton(
                  onPressed: loading
                      ? null
                      : () {
                          setState(() => _dates = null);
                          _load();
                        },
                  child: const Text('Bỏ lọc ngày'),
                ),
            ],
          ),
          if (_data != null && reportRows(_data!['reports']).isEmpty)
            const AppCard(
              child: Text('Chưa có yêu cầu báo cáo trong phạm vi đã chọn.'),
            ),
          for (final report in reportRows(_data?['reports']))
            AppCard(
              child: InkWell(
                onTap: () => _open(report['id'] as String),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      report['title'] as String,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text('Hạn nộp: ${reportDate(report['due_at'])}'),
                    Text(
                      reportProgress(ReportJson.from(report['stats'] as Map)),
                    ),
                    const SizedBox(height: 8),
                    const Text('Xem yêu cầu và báo cáo  ›'),
                  ],
                ),
              ),
            ),
          if (_data?['has_more'] == true)
            OutlinedButton(
              onPressed: loading ? null : () => _load(more: true),
              child: const Text('Xem thêm'),
            ),
        ],
      ),
    ),
  );
}
