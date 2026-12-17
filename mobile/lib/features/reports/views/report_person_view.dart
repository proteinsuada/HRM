import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/widgets/app_card.dart';
import '../repositories/reports_repository.dart';
import 'report_widgets.dart';
import 'report_submit_view.dart';

class ReportPersonView extends StatefulWidget {
  const ReportPersonView({
    super.key,
    required this.reportId,
    required this.employeeUid,
    this.repository,
  });
  final String reportId, employeeUid;
  final ReportsRepository? repository;
  @override
  State<ReportPersonView> createState() => _ReportPersonViewState();
}

class _ReportPersonViewState extends State<ReportPersonView>
    with ReportRequestState<ReportPersonView> {
  late final ReportsRepository _repo;
  ReportJson? _data;
  ReportJson? _pendingReview;
  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? ApiReportsRepository();
    _load();
  }

  @override
  void dispose() {
    if (widget.repository == null) (_repo as ApiReportsRepository).close();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    await perform(() async {
      final data = await _repo.person(
        widget.reportId,
        widget.employeeUid,
        offset: more ? reportRows(_data?['submissions']).length : 0,
      );
      if (mounted) {
        setState(
          () => _data = {
            ...data,
            'submissions': [
              if (more) ...reportRows(_data?['submissions']),
              ...reportRows(data['submissions']),
            ],
          },
        );
      }
    });
  }

  Future<void> _edit() async {
    var data = _data!;
    final submissionId = data['target']['last_submission_id'] as String?;
    if (submissionId != null) {
      final ready = await perform(() async {
        final draft = await _repo.edit(widget.reportId, submissionId);
        data = {...data, 'draft': draft};
      });
      if (!ready || !mounted) return;
    }
    await Get.to(
      () => ReportSubmitView(
        reportId: widget.reportId,
        employeeUid: widget.employeeUid,
        initialData: data,
        repository: _repo,
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _review(String action) async {
    final submission = reportRows(_data!['submissions']).first;
    final note = TextEditingController();
    final form = GlobalKey<FormState>();
    final label = action == 'accept'
        ? 'Xác nhận báo cáo'
        : action == 'revise'
        ? 'Yêu cầu bổ sung'
        : 'Gửi nhận xét';
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(label),
        content: Form(
          key: form,
          child: SingleChildScrollView(
            child: TextFormField(
              key: const Key('report-review-note'),
              controller: note,
              minLines: 3,
              maxLines: 6,
              maxLength: 2000,
              decoration: InputDecoration(
                labelText: action == 'accept'
                    ? 'Ghi chú (không bắt buộc)'
                    : 'Nội dung phản hồi',
              ),
              validator: (v) =>
                  action != 'accept' && (v?.trim().length ?? 0) < 5
                  ? 'Nhập ít nhất 5 ký tự để nhân viên biết cần làm gì'
                  : null,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, note.text.trim());
              }
            },
            child: Text(label),
          ),
        ],
      ),
    );
    // The dialog's closing animation can still reference its controller.
    Future<void>.delayed(const Duration(seconds: 1), note.dispose);
    if (text == null || !mounted) return;
    final body = <String, dynamic>{
      'review_key': reportKey(),
      'submission_id': submission['id'],
      'action': action,
      'note': text,
    };
    _pendingReview = body;
    await _sendReview();
  }

  Future<void> _sendReview() async {
    final ok = await perform(
      () => _repo.review(widget.reportId, widget.employeeUid, _pendingReview!),
    );
    if (ok && mounted) {
      setState(() => _pendingReview = null);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final task = _data == null
        ? null
        : ReportJson.from(_data!['report'] as Map);
    final target = _data == null
        ? null
        : ReportJson.from(_data!['target'] as Map);
    final submissions = reportRows(_data?['submissions']);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Báo cáo nhân viên'),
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
          onRetry: _pendingReview == null ? _load : _sendReview,
          children: [
            if (_pendingReview != null)
              OutlinedButton.icon(
                key: const Key('retry-report-review'),
                onPressed: loading ? null : _sendReview,
                icon: const Icon(Icons.refresh),
                label: const Text('Thử gửi lại phản hồi'),
              ),
            if (task != null && target != null)
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${task['title']}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${target['employee_name']} • ${target['store_name']}',
                    ),
                    Text('Hạn nộp: ${reportDate(task['due_at'])}'),
                    Text(reportStatus('${target['status']}')),
                    const SizedBox(height: 12),
                    Text('${task['instructions']}'),
                  ],
                ),
              ),
            if (_data?['can_submit'] == true &&
                target?['last_submission_id'] == null)
              FilledButton.icon(
                key: const Key('edit-report'),
                onPressed: loading ? null : _edit,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('Soạn báo cáo'),
              ),
            if (_data?['can_review'] == true && submissions.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const Key('accept-report'),
                    onPressed: loading || _pendingReview != null
                        ? null
                        : () => _review('accept'),
                    icon: const Icon(Icons.check),
                    label: const Text('Xác nhận'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('revise-report'),
                    onPressed: loading || _pendingReview != null
                        ? null
                        : () => _review('revise'),
                    icon: const Icon(Icons.edit_note),
                    label: const Text('Yêu cầu bổ sung'),
                  ),
                  TextButton.icon(
                    onPressed: loading || _pendingReview != null
                        ? null
                        : () => _review('comment'),
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: const Text('Nhận xét'),
                  ),
                ],
              ),
            if (_data != null && submissions.isEmpty)
              const Text('Nhân viên chưa gửi báo cáo.'),
            for (var i = 0; i < submissions.length; i++)
              if (i == 0)
                _submission(submissions[i])
              else
                AppCard(
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(
                      'Lần gửi ${submissions[i]['version']} • ${reportDate(submissions[i]['submitted_at'])}',
                    ),
                    children: [_submission(submissions[i], card: false)],
                  ),
                ),
            if (_data?['has_more'] == true)
              OutlinedButton(
                onPressed: loading ? null : () => _load(more: true),
                child: const Text('Xem lịch sử cũ hơn'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _submission(ReportJson item, {bool card = true}) {
    final canEdit =
        _data?['can_submit'] == true &&
        item['id'] == _data?['target']['last_submission_id'];
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                'Lần gửi ${item['version']} • ${reportStatus('${item['status']}')}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (canEdit)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: IconButton.filledTonal(
                  key: const Key('edit-report'),
                  tooltip: 'Sửa báo cáo',
                  onPressed: loading ? null : _edit,
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  style: IconButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.primary,
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: 0.08),
                    minimumSize: const Size(40, 40),
                    padding: const EdgeInsets.all(8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
          ],
        ),
        Text(reportDate(item['submitted_at'])),
        Text('Điểm bán khi gửi: ${item['store_name']}'),
        if (DateTime.parse(
          '${item['submitted_at']}',
        ).isAfter(DateTime.parse('${_data!['report']['due_at']}')))
          Text(
            'Gửi trễ hạn',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 12),
        if ('${item['content']}'.isNotEmpty) Text('${item['content']}'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final image in reportRows(item['images']))
              ReportPrivateImage(
                key: ValueKey(image['id']),
                id: image['id'] as String,
                repository: _repo,
              ),
          ],
        ),
        for (final review in reportRows(item['reviews']))
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${review['actor_name']} • ${reportDate(review['created_at'])}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                Text(
                  review['action'] == 'accept'
                      ? 'Đã xác nhận báo cáo'
                      : review['action'] == 'revise'
                      ? 'Yêu cầu bổ sung'
                      : 'Nhận xét',
                ),
                if ('${review['note']}'.isNotEmpty) Text('${review['note']}'),
              ],
            ),
          ),
      ],
    );
    return card ? AppCard(child: content) : content;
  }
}
