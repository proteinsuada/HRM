import 'package:flutter/material.dart';
import '../../../core/network/hrm_api_client.dart';
import '../repositories/attendance_management_repository.dart';

String managerHour(dynamic minute) {
  final n = minute as int? ?? 480;
  return '${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
}

String managerDate(DateTime day) =>
    '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

class ManagerScheduleFormView extends StatefulWidget {
  const ManagerScheduleFormView({
    super.key,
    required this.repository,
    required this.manager,
    required this.today,
    this.individualDay = false,
  });
  final AttendanceManagementRepository repository;
  final Map<String, dynamic> manager;
  final DateTime today;
  final bool individualDay;
  @override
  State<ManagerScheduleFormView> createState() =>
      _ManagerScheduleFormViewState();
}

class _ManagerScheduleFormViewState extends State<ManagerScheduleFormView> {
  final _form = GlobalKey<FormState>();
  final _start = TextEditingController(),
      _end = TextEditingController(),
      _label = TextEditingController();
  final _weekdays = <int>{};
  late DateTime _date;
  bool _dayOff = false, _busy = false;
  int _revision = 0;
  String? _error;
  @override
  void initState() {
    super.initState();
    final schedule = widget.manager['schedule'] as Map<String, dynamic>?;
    _date = widget.individualDay
        ? widget.today
        : DateTime.tryParse(schedule?['effective_from'] as String? ?? '') ??
              widget.today;
    if (_date.isBefore(widget.today)) _date = widget.today;
    _weekdays.addAll(
      (schedule?['weekdays'] as List? ?? [1, 2, 3, 4, 5]).cast<int>(),
    );
    _start.text = managerHour(schedule?['start_minutes'] ?? 480);
    _end.text = managerHour(schedule?['end_minutes'] ?? 1020);
    _label.text = schedule?['label'] as String? ?? 'Lịch quản lý';
    if (widget.individualDay) _loadDay();
  }

  void _loadDay() {
    final row = (widget.manager['day_shifts'] as List? ?? [])
        .cast<Map<String, dynamic>>()
        .where((d) => d['work_date'] == managerDate(_date))
        .firstOrNull;
    _dayOff = row?['is_day_off'] as bool? ?? false;
    _revision = row?['revision'] as int? ?? 0;
    _start.text = managerHour(row?['start_minutes'] ?? 480);
    _end.text = managerHour(row?['end_minutes'] ?? 1020);
    _label.text = row?['label'] as String? ?? 'Ca riêng của quản lý';
  }

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    _label.dispose();
    super.dispose();
  }

  int? _minutes(String text) {
    if (!RegExp(r'^(?:[01]?\d|2[0-3]):[0-5]\d$').hasMatch(text.trim())) {
      return null;
    }
    final p = text.trim().split(':').map(int.parse).toList();
    return p[0] * 60 + p[1];
  }

  Future<void> _chooseDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: widget.today,
      lastDate: DateTime(widget.today.year + 3, 12, 31),
    );
    if (picked != null && mounted) {
      setState(() {
        _date = picked;
        if (widget.individualDay) _loadDay();
      });
    }
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    if (!widget.individualDay && _weekdays.isEmpty) {
      setState(() => _error = 'Chọn ít nhất một ngày làm việc trong tuần.');
      return;
    }
    if (!_dayOff && _minutes(_start.text) == _minutes(_end.text)) {
      setState(() => _error = 'Giờ bắt đầu và kết thúc phải khác nhau.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.individualDay) {
        await widget.repository.saveDay(widget.manager['uid'] as String, {
          'work_date': managerDate(_date),
          'is_day_off': _dayOff,
          'start_minutes': _dayOff ? null : _minutes(_start.text),
          'end_minutes': _dayOff ? null : _minutes(_end.text),
          'label': _label.text.trim(),
          'expected_revision': _revision,
        });
      } else {
        await widget.repository.saveWeekly(widget.manager['uid'] as String, {
          'effective_from': managerDate(_date),
          'weekdays': _weekdays.toList()..sort(),
          'start_minutes': _minutes(_start.text),
          'end_minutes': _minutes(_end.text),
          'label': _label.text.trim(),
          'expected_id': widget.manager['schedule']?['id'],
        });
      }
      if (mounted) Navigator.pop(context, true);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          widget.individualDay ? 'Ca riêng / ngày nghỉ' : 'Lịch tuần quản lý',
        ),
        automaticallyImplyLeading: !_busy,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    widget.manager['name'] as String,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(widget.manager['region_name'] as String? ?? ''),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _chooseDate,
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text(
                      '${widget.individualDay ? 'Ngày áp dụng' : 'Hiệu lực từ'}: ${managerDate(_date)}',
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (widget.individualDay)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Ngày nghỉ'),
                      value: _dayOff,
                      onChanged: _busy
                          ? null
                          : (v) => setState(() => _dayOff = v),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var day = 1; day <= 7; day++)
                          FilterChip(
                            key: ValueKey('manager-weekday-$day'),
                            label: Text(
                              day == 7 ? 'Chủ nhật' : 'Thứ ${day + 1}',
                            ),
                            selected: _weekdays.contains(day),
                            onSelected: _busy
                                ? null
                                : (selected) => setState(() {
                                    if (selected) {
                                      _weekdays.add(day);
                                    } else {
                                      _weekdays.remove(day);
                                    }
                                  }),
                          ),
                      ],
                    ),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: const Key('manager-shift-label'),
                    controller: _label,
                    enabled: !_busy,
                    maxLength: 80,
                    decoration: const InputDecoration(
                      labelText: 'Tên lịch / ghi chú ca',
                    ),
                    validator: (v) =>
                        (v?.trim().length ?? 0) < 2 ? 'Nhập tên lịch.' : null,
                  ),
                  if (!widget.individualDay || !_dayOff) ...[
                    TextFormField(
                      key: const Key('manager-shift-start'),
                      controller: _start,
                      enabled: !_busy,
                      keyboardType: TextInputType.datetime,
                      decoration: const InputDecoration(
                        labelText: 'Giờ bắt đầu',
                        hintText: '08:00',
                      ),
                      validator: (v) => _minutes(v ?? '') == null
                          ? 'Nhập giờ HH:mm hợp lệ.'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const Key('manager-shift-end'),
                      controller: _end,
                      enabled: !_busy,
                      keyboardType: TextInputType.datetime,
                      decoration: const InputDecoration(
                        labelText: 'Giờ kết thúc',
                        hintText: '17:00',
                      ),
                      validator: (v) => _minutes(v ?? '') == null
                          ? 'Nhập giờ HH:mm hợp lệ.'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Nếu giờ kết thúc sớm hơn giờ bắt đầu, ca kết thúc vào ngày hôm sau.',
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Text(
                    'Lịch do giám đốc lưu được coi là đã duyệt. Lịch đã chấm công giữ nguyên; điều chỉnh giờ thực tế qua đơn bổ sung công.',
                  ),
                  if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 20),
                  FilledButton(
                    key: const Key('manager-schedule-save'),
                    onPressed: _busy ? null : _save,
                    child: Text(_busy ? 'Đang lưu…' : 'Lưu lịch làm việc'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
