import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/network/hrm_api_client.dart';
import '../repositories/reports_repository.dart';
import 'report_widgets.dart';

class ReportSubmitView extends StatefulWidget {
  const ReportSubmitView({
    super.key,
    required this.reportId,
    required this.employeeUid,
    required this.initialData,
    required this.repository,
    this.picker,
  });
  final String reportId, employeeUid;
  final ReportJson initialData;
  final ReportsRepository repository;
  final ReportPhotoPicker? picker;
  @override
  State<ReportSubmitView> createState() => _ReportSubmitViewState();
}

class _ReportSubmitViewState extends State<ReportSubmitView>
    with ReportRequestState<ReportSubmitView> {
  late ReportJson _draft;
  late final TextEditingController _content;
  late final ReportPhotoPicker _picker;
  final List<ReportLocalImage> _queue = [];
  String? _progress;
  bool _dirty = false, _leaving = false;
  ReportJson? _sentBody;
  @override
  void initState() {
    super.initState();
    _picker = widget.picker ?? ReportPhotoPicker();
    _draft = ReportJson.from(widget.initialData['draft'] as Map);
    _content = TextEditingController(text: '${_draft['content'] ?? ''}');
  }

  @override
  void dispose() {
    _content.dispose();
    super.dispose();
  }

  ReportJson get _task => ReportJson.from(widget.initialData['report'] as Map);
  List<ReportJson> get _images => reportRows(_draft['images']);
  void _apply(ReportJson draft) {
    if (!mounted) return;
    final keys = reportRows(
      draft['images'],
    ).map((i) => i['upload_key']).toSet();
    setState(() {
      _draft = draft;
      _queue.removeWhere((i) => keys.contains(i.key));
    });
  }

  Future<void> _refresh() async {
    final data = await widget.repository.person(
      widget.reportId,
      widget.employeeUid,
    );
    if (!mounted) return;
    if (data['can_submit'] != true ||
        data['target']['last_submission_id'] != _draft['base_submission_id']) {
      _leaving = true;
      Get.back(result: true);
      return;
    }
    _apply(ReportJson.from(data['draft'] as Map));
  }

  Future<void> _uploadQueue() async {
    final total = _queue.length;
    var completed = 0;
    while (_queue.isNotEmpty && mounted) {
      final next = _queue.first;
      setState(() => _progress = 'Đang tải ảnh ${++completed}/$total…');
      try {
        _apply(
          await widget.repository.upload(widget.reportId, next.key, next.bytes),
        );
      } on ApiFailure {
        // The response may be lost after the server saved the image. Reconcile
        // by upload key before allowing another upload; never duplicate it.
        try {
          await _refresh();
        } catch (_) {
          /* Keep the pending queue for retry. */
        }
        if (_queue.any((p) => p.key == next.key)) rethrow;
      }
    }
    if (mounted) setState(() => _progress = null);
  }

  Future<void> _pick(bool camera) async {
    await perform(() async {
      final remaining =
          (_task['max_images'] as int) - _images.length - _queue.length;
      final photos = await _picker.pick(camera: camera, remaining: remaining);
      if (!mounted) return;
      setState(() {
        _queue.addAll(photos.take(remaining));
        _dirty = _dirty || photos.isNotEmpty;
      });
      await _uploadQueue();
    });
    if (mounted) setState(() => _progress = null);
  }

  Future<bool> _save() async {
    final ok = await perform(() async {
      await _uploadQueue();
      _apply(
        await widget.repository.save(
          widget.reportId,
          _content.text,
          _draft['revision'] as int,
        ),
      );
      if (mounted) setState(() => _dirty = false);
    });
    if (mounted) setState(() => _progress = null);
    return ok;
  }

  Future<void> _remove(ReportJson image) async {
    await perform(() async {
      _apply(
        await widget.repository.remove(widget.reportId, image['id'] as String),
      );
      if (mounted) setState(() => _dirty = true);
    });
  }

  Future<void> _reloadDraft() async {
    await perform(() async {
      await _refresh();
      if (mounted) setState(() => _sentBody = null);
    });
  }

  Future<void> _send() async {
    if (_queue.isNotEmpty) {
      setState(() => error = 'Tải xong các ảnh đang chờ trước khi gửi.');
      return;
    }
    if (_images.length < (_task['min_images'] as int)) {
      setState(() => error = 'Cần ít nhất ${_task['min_images']} ảnh.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Gửi báo cáo?'),
        content: Text(
          'Gửi ${_images.length} ảnh và nội dung hiện tại. Bạn vẫn có thể sửa sau khi nộp. Mỗi lần gửi sẽ giữ một bản trong lịch sử và chuyển về trạng thái Đã gửi để quản lý xem lại.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Gửi'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _sentBody ??= {
      'request_key': reportKey(),
      'content': _content.text,
      'expected_revision': _draft['revision'],
    };
    final sent = await perform(() async {
      try {
        await widget.repository.submit(widget.reportId, _sentBody!);
      } on ApiFailure {
        final current = await widget.repository.person(
          widget.reportId,
          widget.employeeUid,
        );
        final recorded = reportRows(
          current['submissions'],
        ).any((s) => s['request_key'] == _sentBody!['request_key']);
        if (!recorded) rethrow;
      }
    });
    if (sent && mounted) {
      setState(() => _leaving = true);
      Get.back(result: true);
    }
  }

  Future<void> _leave() async {
    if (loading || _leaving) return;
    if (_dirty || _queue.isNotEmpty || _sentBody != null) {
      final result = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Lưu bản nháp?'),
          content: const Text(
            'Ảnh đã tải lên sẽ được giữ trên máy chủ. Ảnh đang chờ tải chỉ còn trên màn hình này.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'cancel'),
              child: const Text('Ở lại'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'leave'),
              child: const Text('Thoát'),
            ),
            if (_sentBody == null)
              FilledButton(
                onPressed: () => Navigator.pop(context, 'save'),
                child: const Text('Lưu và thoát'),
              ),
          ],
        ),
      );
      if (result == null || result == 'cancel' || !mounted) return;
      if (result == 'save' && !await _save()) return;
    }
    if (mounted) {
      setState(() => _leaving = true);
      Get.back();
    }
  }

  @override
  Widget build(BuildContext context) {
    final full = _images.length + _queue.length >= (_task['max_images'] as int);
    return PopScope(
      canPop: _leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _draft['base_submission_id'] == null
                ? 'Gửi báo cáo'
                : 'Sửa báo cáo',
          ),
          leading: IconButton(
            onPressed: loading ? null : _leave,
            tooltip: 'Quay lại',
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        body: ReportBody(
          loading: loading,
          error: error,
          onRetry: _reloadDraft,
          children: [
            Text(
              '${_task['title']}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text('${_task['instructions']}'),
            Text(
              'Hạn nộp: ${reportDate(_task['due_at'])} • ${_task['min_images']}–${_task['max_images']} ảnh',
            ),
            TextField(
              key: const Key('report-content'),
              controller: _content,
              enabled: !loading && _sentBody == null,
              maxLength: 8000,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'Nội dung / ghi chú',
              ),
              onChanged: (_) => setState(() => _dirty = true),
            ),
            Text(
              '${_images.length} ảnh đã tải • ${_queue.length} ảnh đang chờ',
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final image in _images)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ReportPrivateImage(
                        id: image['id'] as String,
                        repository: widget.repository,
                      ),
                      TextButton.icon(
                        onPressed: loading || _sentBody != null
                            ? null
                            : () => _remove(image),
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Xóa ảnh'),
                      ),
                    ],
                  ),
                for (final image in _queue)
                  SizedBox(
                    width: 140,
                    child: Column(
                      children: [
                        Image.memory(
                          image.bytes,
                          width: 140,
                          height: 120,
                          fit: BoxFit.cover,
                        ),
                        const Text('Chờ tải lên'),
                        TextButton(
                          onPressed: loading || _sentBody != null
                              ? null
                              : () => setState(() => _queue.remove(image)),
                          child: const Text('Bỏ ảnh'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('report-camera'),
                  onPressed: loading || full || _sentBody != null
                      ? null
                      : () => _pick(true),
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text('Chụp ảnh'),
                ),
                OutlinedButton.icon(
                  key: const Key('report-gallery'),
                  onPressed: loading || full || _sentBody != null
                      ? null
                      : () => _pick(false),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Chọn từ thư viện'),
                ),
                if (_queue.isNotEmpty)
                  FilledButton.tonalIcon(
                    key: const Key('retry-report-images'),
                    onPressed: loading
                        ? null
                        : () async {
                            await perform(_uploadQueue);
                            if (mounted) setState(() => _progress = null);
                          },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Tải lại ảnh đang chờ'),
                  ),
              ],
            ),
            if (_progress != null) Text(_progress!),
            const Text(
              'Ảnh JPG, PNG hoặc WebP; tối đa 5 MB/ảnh. Bạn có thể lưu bản nháp để gửi sau.',
            ),
            if (_sentBody != null && error != null)
              const Text(
                'Chưa nhận được xác nhận gửi. Thử lại sẽ dùng cùng lần gửi để tránh trùng báo cáo.',
              ),
            OutlinedButton.icon(
              key: const Key('save-report-draft'),
              onPressed: loading || _sentBody != null
                  ? null
                  : () async {
                      if (await _save() && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Đã lưu bản nháp')),
                        );
                      }
                    },
              icon: const Icon(Icons.save_outlined),
              label: const Text('Lưu bản nháp'),
            ),
            FilledButton.icon(
              key: const Key('send-report'),
              onPressed: loading || _queue.isNotEmpty ? null : _send,
              icon: const Icon(Icons.send),
              label: Text(_sentBody == null ? 'Gửi báo cáo' : 'Thử gửi lại'),
            ),
          ],
        ),
      ),
    );
  }
}
