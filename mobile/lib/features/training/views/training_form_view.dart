import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/network/hrm_api_client.dart';
import '../repositories/training_repository.dart';

class TrainingFormView extends StatefulWidget {
  const TrainingFormView({super.key, required this.repository});
  final TrainingRepository repository;
  @override
  State<TrainingFormView> createState() => _TrainingFormViewState();
}

class _TrainingFormViewState extends State<TrainingFormView> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController(),
      _description = TextEditingController();
  final _location = TextEditingController(), _trainer = TextEditingController();
  final _requestId = trainingRequestId();
  DateTime? _scheduled;
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    for (final c in [_title, _description, _location, _trainer]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickTime() async {
    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    final date = await showDatePicker(
      context: context,
      initialDate: _scheduled?.toUtc().add(const Duration(hours: 7)) ?? now,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 9, minute: 0),
    );
    if (time == null || !mounted) return;
    setState(
      () => _scheduled = DateTime.utc(
        date.year,
        date.month,
        date.day,
        time.hour - 7,
        time.minute,
      ),
    );
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await widget.repository.create({
        'request_id': _requestId,
        'title': _title.text.trim(),
        'description': _description.text.trim(),
        'location': _location.text.trim(),
        'trainer': _trainer.text.trim(),
        'scheduled_at': _scheduled?.toUtc().toIso8601String(),
      });
      if (mounted) Get.back(result: id);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Thêm khóa đào tạo')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Khóa học áp dụng cho toàn bộ nhân viên. Khi đăng khóa học, hệ thống gửi thông báo cho nhân viên và quản lý.',
                ),
                const SizedBox(height: 20),
                TextFormField(
                  key: const Key('training-title'),
                  controller: _title,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Tên khóa đào tạo *',
                  ),
                  maxLength: 160,
                  validator: (v) => (v?.trim().length ?? 0) < 3
                      ? 'Nhập tên khóa học từ 3 ký tự.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('training-description'),
                  controller: _description,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Nội dung đào tạo *',
                    alignLabelWithHint: true,
                  ),
                  minLines: 4,
                  maxLines: 10,
                  maxLength: 8000,
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Nhập nội dung đào tạo.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _trainer,
                  enabled: !_saving,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Người đào tạo'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _location,
                  enabled: !_saving,
                  maxLength: 240,
                  decoration: const InputDecoration(
                    labelText: 'Địa điểm / đường dẫn học trực tuyến',
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Thời gian đào tạo (giờ Việt Nam, GMT+7)'),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: _saving ? null : _pickTime,
                      icon: const Icon(Icons.event_outlined),
                      label: Text(trainingDate(_scheduled)),
                    ),
                    if (_scheduled != null)
                      IconButton(
                        tooltip: 'Bỏ thời gian',
                        onPressed: _saving
                            ? null
                            : () => setState(() => _scheduled = null),
                        icon: const Icon(Icons.clear),
                      ),
                  ],
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  key: const Key('publish-training'),
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.publish_outlined),
                  label: Text(_saving ? 'Đang đăng…' : 'Đăng khóa đào tạo'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
