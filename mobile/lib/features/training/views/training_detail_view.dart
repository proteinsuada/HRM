import 'package:flutter/material.dart';

import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../repositories/training_repository.dart';
import '../../sales/views/sales_dialog.dart';

class TrainingDetailView extends StatefulWidget {
  const TrainingDetailView({
    super.key,
    required this.courseId,
    this.repository,
  });
  final String courseId;
  final TrainingRepository? repository;
  @override
  State<TrainingDetailView> createState() => _TrainingDetailViewState();
}

class _TrainingDetailViewState extends State<TrainingDetailView> {
  late final TrainingRepository _repo;
  final _search = TextEditingController();
  TrainingDetail? _data;
  String? _error, _savingUid;
  bool _loading = false;
  String _region = '', _store = '', _status = 'all';
  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? ApiTrainingRepository();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    if (widget.repository == null) (_repo as ApiTrainingRepository).close();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final next = await _repo.detail(widget.courseId);
      if (mounted) {
        setState(() {
          _data = next;
          if (!next.attendees.any((p) => p.regionId == _region)) _region = '';
          if (!next.attendees.any((p) => p.storeId == _store)) _store = '';
        });
      }
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirm(TrainingAttendee person) async {
    if (_savingUid != null || _loading) return;
    if (person.attended) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Bỏ xác nhận tham gia?'),
          content: Text(
            'Chuyển ${person.name} về trạng thái chưa xác nhận tham gia khóa học này.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Giữ xác nhận'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Bỏ xác nhận'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
    }
    setState(() => _savingUid = person.uid);
    try {
      await _repo.confirm(widget.courseId, person.uid, !person.attended);
      if (mounted) await _load();
    } on ApiFailure catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _savingUid = null);
    }
  }

  Future<void> _finish() async {
    if (_loading || _savingUid != null) return;
    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    final date = await showDatePicker(
      context: context,
      helpText: 'Ngày kết thúc khóa học',
      initialDate: now,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: now.hour, minute: now.minute),
    );
    if (time == null || !mounted) return;
    final ended = DateTime.utc(
      date.year,
      date.month,
      date.day,
      time.hour - 7,
      time.minute,
    );
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SalesActionDialog(
        title: 'Kết thúc khóa đào tạo',
        message:
            'Kết thúc lúc ${trainingDate(ended)}.\nQuản lý vẫn có thể cập nhật xác nhận tham gia sau khi khóa học kết thúc.',
        actionLabel: 'Ghi nhận kết thúc',
        onConfirm: (_) => _repo.finish(widget.courseId, ended),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Chi tiết đào tạo'),
      actions: [
        IconButton(
          tooltip: 'Tải lại',
          onPressed: _loading || _savingUid != null ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: _data == null
            ? _error == null
                  ? const Center(child: CircularProgressIndicator())
                  : AppStateView(
                      title: 'Chưa thể tải khóa học',
                      retryLabel: 'Thử lại',
                      message: _error!,
                      isError: true,
                      onRetry: _load,
                    )
            : RefreshIndicator(
                onRefresh: () async {
                  if (_savingUid == null) await _load();
                },
                child: _content(context, _data!),
              ),
      ),
    ),
  );

  Widget _content(BuildContext context, TrainingDetail data) {
    final course = data.course;
    final employee = data.role == 'employee';
    final attended = data.attendees.where((p) => p.attended).length;
    final regions = {for (final p in data.attendees) p.regionId: p.regionName};
    final stores = {
      for (final p in data.attendees.where(
        (p) => _region.isEmpty || p.regionId == _region,
      ))
        p.storeId: p.storeName,
    };
    final term = _search.text.trim().toLowerCase();
    final visible = data.attendees
        .where(
          (p) =>
              (_region.isEmpty || p.regionId == _region) &&
              (_store.isEmpty || p.storeId == _store) &&
              (_status == 'all' || (_status == 'yes') == p.attended) &&
              (term.isEmpty ||
                  '${p.name} ${p.storeName} ${p.regionName}'
                      .toLowerCase()
                      .contains(term)),
        )
        .toList();
    return ListView(
      key: const Key('training-detail-scroll'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        if (_error != null)
          AppCard(
            child: Column(
              children: [
                Text(_error!),
                TextButton(onPressed: _load, child: const Text('Thử lại')),
              ],
            ),
          ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.school_outlined, size: 36),
              const SizedBox(height: 12),
              Text(
                course.title,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              Text(trainingDate(course.scheduledAt)),
              if (course.scheduledAt != null)
                const Text('Giờ Việt Nam (GMT+7)'),
              if (course.endsAt != null)
                Text('Kết thúc: ${trainingDate(course.endsAt)}')
              else if (data.role == 'director')
                TextButton.icon(
                  key: const Key('finish-training'),
                  onPressed: _loading || _savingUid != null ? null : _finish,
                  icon: const Icon(Icons.event_available_outlined),
                  label: const Text('Ghi nhận kết thúc khóa học'),
                ),
              if (course.location.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SelectableText('Địa điểm: ${course.location}'),
                ),
              if (course.trainer.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Người đào tạo: ${course.trainer}'),
                ),
              const Divider(height: 28),
              SelectableText(course.description),
              if (course.createdByName.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    'Đăng bởi ${course.createdByName}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                employee ? 'Trạng thái của bạn' : 'Tình hình tham gia',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              if (employee) ...[
                Text(
                  data.attendees.any((p) => p.attended)
                      ? 'Đã tham gia'
                      : 'Chưa xác nhận tham gia',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Quản lý khu vực xác nhận sau khi bạn tham gia khóa học.',
                ),
              ] else ...[
                Wrap(
                  spacing: 20,
                  runSpacing: 8,
                  children: [
                    Text('Tổng: ${data.attendees.length}'),
                    Text('Đã tham gia: $attended'),
                    Text('Chưa xác nhận: ${data.attendees.length - attended}'),
                  ],
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: data.attendees.isEmpty
                      ? 0
                      : attended / data.attendees.length,
                  minHeight: 7,
                  borderRadius: BorderRadius.circular(10),
                ),
                if (data.role == 'regionalManager')
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      'Đánh dấu ô bên phải nhân viên để xác nhận đã tham gia.',
                    ),
                  ),
              ],
            ],
          ),
        ),
        if (!employee) ...[
          const SizedBox(height: 16),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Tìm nhân viên / điểm bán',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 12),
          if (data.role == 'director') ...[
            DropdownButtonFormField<String>(
              key: ValueKey('region-$_region'),
              initialValue: _region,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Khu vực'),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Tất cả khu vực'),
                ),
                for (final e in regions.entries)
                  DropdownMenuItem(
                    value: e.key,
                    child: Text(e.value, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() {
                _region = v ?? '';
                _store = '';
              }),
            ),
            const SizedBox(height: 12),
          ],
          DropdownButtonFormField<String>(
            key: ValueKey('store-$_store-$_region'),
            initialValue: _store,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Điểm bán'),
            items: [
              const DropdownMenuItem(value: '', child: Text('Tất cả điểm bán')),
              for (final e in stores.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(e.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _store = v ?? ''),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _status,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Trạng thái'),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('Tất cả trạng thái')),
              DropdownMenuItem(value: 'yes', child: Text('Đã tham gia')),
              DropdownMenuItem(value: 'no', child: Text('Chưa xác nhận')),
            ],
            onChanged: (v) => setState(() => _status = v ?? 'all'),
          ),
          const SizedBox(height: 20),
          Text(
            '${visible.length} nhân viên',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
        if (visible.isEmpty && !employee)
          const AppCard(child: Text('Không có nhân viên phù hợp.')),
        for (var i = 0; i < visible.length; i++) ...[
          if (!employee &&
              (i == 0 ||
                  visible[i].regionId != visible[i - 1].regionId ||
                  visible[i].storeId != visible[i - 1].storeId))
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
              child: Text(
                '${visible[i].regionName} • ${visible[i].storeName}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          _attendee(context, data.role, visible[i]),
        ],
      ],
    );
  }

  Widget _attendee(
    BuildContext context,
    String role,
    TrainingAttendee p,
  ) => AppCard(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (role != 'employee')
                Text(p.name, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              Text(
                p.attended ? 'Đã tham gia' : 'Chưa xác nhận',
                style: TextStyle(
                  color: p.attended
                      ? Colors.green.shade700
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (!p.available)
                const Text(
                  'Hồ sơ lưu trữ • Không còn trong danh sách nhân viên hiện tại',
                ),
              if (p.confirmedAt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${p.attended ? 'Xác nhận' : 'Cập nhật'} bởi ${p.confirmedByName ?? ''}\n${trainingDate(p.confirmedAt)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
        if (role == 'regionalManager' && p.available)
          _savingUid == p.uid
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : Tooltip(
                  message: p.attended
                      ? 'Bỏ xác nhận ${p.name}'
                      : 'Xác nhận ${p.name} đã tham gia',
                  child: Checkbox(
                    key: ValueKey('confirm-${p.uid}'),
                    value: p.attended,
                    semanticLabel: 'Xác nhận tham gia cho ${p.name}',
                    onChanged: _savingUid != null || _loading
                        ? null
                        : (_) => _confirm(p),
                  ),
                ),
      ],
    ),
  );
}
