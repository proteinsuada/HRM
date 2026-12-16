import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../repositories/training_repository.dart';
import 'training_detail_view.dart';
import 'training_form_view.dart';

class TrainingView extends StatefulWidget {
  const TrainingView({super.key, this.repository});
  final TrainingRepository? repository;
  @override
  State<TrainingView> createState() => _TrainingViewState();
}

class _TrainingViewState extends State<TrainingView> {
  late final TrainingRepository _repo;
  TrainingCatalog? _data;
  String? _error;
  bool _loading = false;
  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? ApiTrainingRepository();
    _load();
  }

  @override
  void dispose() {
    if (widget.repository == null) (_repo as ApiTrainingRepository).close();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final next = await _repo.load(offset: more ? _data!.courses.length : 0);
      if (!mounted) return;
      setState(
        () => _data = TrainingCatalog(next.role, [
          if (more) ..._data!.courses,
          ...next.courses,
        ], hasMore: next.hasMore),
      );
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(TrainingCourse c) async {
    await Get.to(() => TrainingDetailView(courseId: c.id, repository: _repo));
    if (mounted) await _load();
  }

  Future<void> _create() async {
    final id = await Get.to<String>(() => TrainingFormView(repository: _repo));
    if (!mounted || id == null) return;
    await Get.to(() => TrainingDetailView(courseId: id, repository: _repo));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Đào tạo'),
      actions: [
        if (_data?.role == 'director')
          IconButton(
            key: const Key('add-training'),
            tooltip: 'Thêm khóa đào tạo',
            onPressed: _create,
            icon: const Icon(Icons.add_rounded),
          ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: _data == null && _loading
            ? const Center(child: CircularProgressIndicator())
            : _data == null && _error != null
            ? AppStateView(
                title: 'Chưa thể tải đào tạo',
                retryLabel: 'Thử lại',
                message: _error!,
                isError: true,
                onRetry: _load,
              )
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(switch (_data?.role) {
                      'director' =>
                        'Tạo khóa học cho toàn công ty và theo dõi tình hình tham gia.',
                      'regionalManager' =>
                        'Mở khóa học để xác nhận tham gia cho từng nhân viên trong khu vực của bạn.',
                      _ =>
                        'Xem khóa học và trạng thái tham gia do quản lý xác nhận.',
                    }),
                    const SizedBox(height: 16),
                    if (_error != null)
                      AppCard(
                        child: Column(
                          children: [
                            Text(_error!),
                            TextButton(
                              onPressed: () => _load(),
                              child: const Text('Tải lại'),
                            ),
                          ],
                        ),
                      ),
                    if (_data?.courses.isEmpty ?? true)
                      AppCard(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Column(
                            children: [
                              const Icon(Icons.school_outlined, size: 42),
                              const SizedBox(height: 12),
                              const Text('Chưa có khóa đào tạo'),
                              if (_data?.role == 'director')
                                TextButton.icon(
                                  onPressed: _create,
                                  icon: const Icon(Icons.add),
                                  label: const Text('Tạo khóa đầu tiên'),
                                ),
                            ],
                          ),
                        ),
                      ),
                    for (final c in _data?.courses ?? <TrainingCourse>[])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: AppCard(
                          child: InkWell(
                            key: ValueKey('course-${c.id}'),
                            onTap: () => _open(c),
                            borderRadius: BorderRadius.circular(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.school_outlined),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        c.title,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleMedium,
                                      ),
                                    ),
                                    const Icon(Icons.chevron_right),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Text(trainingDate(c.scheduledAt)),
                                if (c.location.isNotEmpty) Text(c.location),
                                const SizedBox(height: 10),
                                Text(
                                  c.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _data?.role == 'employee'
                                      ? c.myAttended
                                            ? 'Đã tham gia'
                                            : 'Chưa xác nhận tham gia'
                                      : '${c.attended}/${c.total} nhân viên đã tham gia',
                                  style: TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (_data?.role != 'employee' && c.total > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: LinearProgressIndicator(
                                      value: c.attended / c.total,
                                      minHeight: 5,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_data?.hasMore ?? false)
                      OutlinedButton(
                        onPressed: _loading ? null : () => _load(more: true),
                        child: Text(
                          _loading ? 'Đang tải…' : 'Xem thêm khóa học',
                        ),
                      ),
                  ],
                ),
              ),
      ),
    ),
  );
}
