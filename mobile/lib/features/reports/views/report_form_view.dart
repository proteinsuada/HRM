import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/network/hrm_api_client.dart';
import '../repositories/reports_repository.dart';
import 'report_widgets.dart';

class ReportFormView extends StatefulWidget {
  const ReportFormView({super.key, required this.repository});
  final ReportsRepository repository;
  @override
  State<ReportFormView> createState() => _ReportFormViewState();
}

class _ReportFormViewState extends State<ReportFormView>
    with ReportRequestState<ReportFormView> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController(),
      _instructions = TextEditingController();
  final _key = reportKey();
  ReportJson? _directory;
  DateTime? _due;
  int _min = 1, _max = 5;
  String _audience = 'all';
  final Set<String> _selected = {};
  ReportJson? _sentBody;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _instructions.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await perform(() async {
      final data = await widget.repository.recipients();
      if (mounted) setState(() => _directory = data);
    });
  }

  Future<void> _pickDeadline() async {
    final vn = DateTime.now().toUtc().add(const Duration(hours: 7));
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(vn.year, vn.month, vn.day),
      lastDate: DateTime(2100),
      initialDate: _due?.toUtc().add(const Duration(hours: 7)) ?? vn,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 18, minute: 0),
    );
    if (time != null && mounted) {
      setState(
        () => _due = DateTime.utc(
          date.year,
          date.month,
          date.day,
          time.hour - 7,
          time.minute,
        ),
      );
    }
  }

  int get _count => reportRows(_directory?['employees'])
      .where(
        (p) =>
            _audience == 'all' ||
            _selected.contains(
              p[_audience == 'stores' ? 'store_id' : 'region_id'],
            ),
      )
      .length;
  Future<void> _publish() async {
    if (_sentBody != null) {
      await _sendStored();
      return;
    }
    if (!_form.currentState!.validate()) return;
    if (_due == null || !_due!.isAfter(DateTime.now()) || _count == 0) {
      setState(
        () => error = 'Chọn hạn nộp trong tương lai và phạm vi có nhân viên.',
      );
      return;
    }
    final body = <String, dynamic>{
      'request_key': _key,
      'title': _title.text.trim(),
      'instructions': _instructions.text.trim(),
      'due_at': _due!.toIso8601String(),
      'min_images': _min,
      'max_images': _max,
      'audience': _audience,
      'audience_ids': _selected.toList()..sort(),
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Giao yêu cầu báo cáo?'),
        content: Text(
          'Giao cho $_count nhân viên đang hoạt động. Nhân viên sẽ nhận thông báo trong ứng dụng. Nội dung và danh sách được giao được lưu khi phát hành.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Giao báo cáo'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // A retry after a lost response must use exactly the same request body/key.
    _sentBody ??= body;
    await _sendStored();
  }

  Future<void> _sendStored() async {
    String? id;
    final ok = await perform(() async {
      try {
        id = await widget.repository.create(_sentBody!);
      } on ApiFailure catch (e) {
        if ([403, 404, 422].contains(e.statusCode)) _sentBody = null;
        rethrow;
      }
    });
    if (ok && mounted) Get.back(result: id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Tạo yêu cầu báo cáo')),
    body: Form(
      key: _form,
      child: ReportBody(
        loading: loading,
        error: error,
        onRetry: _directory == null ? _load : null,
        children: [
          TextFormField(
            controller: _title,
            enabled: !loading && _sentBody == null,
            maxLength: 160,
            decoration: const InputDecoration(
              labelText: 'Tên báo cáo',
              hintText: 'Báo cáo hình ảnh quầy kệ',
            ),
            validator: (v) =>
                (v?.trim().length ?? 0) < 3 ? 'Nhập ít nhất 3 ký tự' : null,
          ),
          TextFormField(
            controller: _instructions,
            enabled: !loading && _sentBody == null,
            maxLength: 8000,
            minLines: 4,
            maxLines: 8,
            decoration: const InputDecoration(
              labelText: 'Nội dung cần báo cáo',
              hintText: 'Chụp toàn cảnh quầy, trưng bày sản phẩm và bảng giá…',
            ),
            validator: (v) => v == null || v.trim().isEmpty
                ? 'Nhập hướng dẫn cho nhân viên'
                : null,
          ),
          OutlinedButton.icon(
            onPressed: loading || _sentBody != null ? null : _pickDeadline,
            icon: const Icon(Icons.event),
            label: Text(
              _due == null
                  ? 'Chọn hạn nộp (giờ Việt Nam)'
                  : 'Hạn nộp: ${reportDate(_due!.toIso8601String())}',
            ),
          ),
          DropdownButtonFormField<int>(
            initialValue: _min,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Số ảnh tối thiểu'),
            items: [
              for (var n = 1; n <= 5; n++)
                DropdownMenuItem(value: n, child: Text('$n ảnh')),
            ],
            onChanged: loading || _sentBody != null
                ? null
                : (v) => setState(() {
                    _min = v!;
                    if (_max < _min) _max = _min;
                  }),
          ),
          DropdownButtonFormField<int>(
            key: ValueKey('max-$_max'),
            initialValue: _max,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Số ảnh tối đa'),
            items: [
              for (var n = _min; n <= 5; n++)
                DropdownMenuItem(value: n, child: Text('$n ảnh')),
            ],
            onChanged: loading || _sentBody != null
                ? null
                : (v) => setState(() => _max = v!),
          ),
          DropdownButtonFormField<String>(
            initialValue: _audience,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Giao cho nhân viên'),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('Toàn bộ nhân viên')),
              DropdownMenuItem(value: 'regions', child: Text('Theo khu vực')),
              DropdownMenuItem(value: 'stores', child: Text('Theo điểm bán')),
            ],
            onChanged: loading || _sentBody != null
                ? null
                : (v) => setState(() {
                    _audience = v!;
                    _selected.clear();
                  }),
          ),
          if (_audience != 'all')
            for (final row in reportRows(_directory?[_audience]))
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _selected.contains(row['id']),
                title: Text('${row['name']}'),
                subtitle: row['region_name'] == null
                    ? null
                    : Text('${row['region_name']}'),
                onChanged: loading || _sentBody != null
                    ? null
                    : (v) => setState(() {
                        v == true
                            ? _selected.add(row['id'] as String)
                            : _selected.remove(row['id']);
                      }),
              ),
          if (_directory != null)
            Text('Sẽ giao cho $_count nhân viên. Tối đa 5 MB mỗi ảnh.'),
          if (_sentBody != null && error != null)
            const Text(
              'Lần gửi trước chưa nhận được phản hồi. Thử lại sẽ dùng cùng yêu cầu để tránh tạo trùng; hoặc quay lại danh sách để kiểm tra.',
            ),
          FilledButton.icon(
            key: const Key('publish-report'),
            onPressed: loading || _directory == null ? null : _publish,
            icon: const Icon(Icons.send),
            label: Text(
              _sentBody == null ? 'Giao báo cáo' : 'Thử gửi lại yêu cầu',
            ),
          ),
        ],
      ),
    ),
  );
}
