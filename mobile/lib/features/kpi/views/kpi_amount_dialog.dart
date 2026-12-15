import 'package:flutter/material.dart';
import '../../../core/network/hrm_api_client.dart';
import '../repositories/kpi_repository.dart';

class KpiAmountDialog extends StatefulWidget {
  const KpiAmountDialog({
    super.key,
    required this.title,
    required this.initial,
    required this.minimum,
    required this.maximum,
    required this.onSave,
  });
  final String title;
  final int initial, minimum, maximum;
  final Future<void> Function(int) onSave;
  @override
  State<KpiAmountDialog> createState() => _KpiAmountDialogState();
}

class _KpiAmountDialogState extends State<KpiAmountDialog> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: widget.initial.toString());
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(parseKpiAmount(_amount.text)!);
      if (mounted) Navigator.pop(context, true);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa lưu được KPI. Vui lòng thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Từ ${kpiMoney(widget.minimum)} đến ${kpiMoney(widget.maximum)}.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('kpi-amount'),
                controller: _amount,
                enabled: !_busy,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(),
                decoration: const InputDecoration(
                  labelText: 'Số tiền KPI (VND)',
                  helperText: 'Ví dụ: 100000000 hoặc 100.000.000',
                ),
                validator: (value) {
                  final amount = parseKpiAmount(value ?? '');
                  if (amount == null) return 'Nhập số tiền nguyên, không âm.';
                  if (amount < widget.minimum) {
                    return 'Thấp hơn phần đã phân bổ: ${kpiMoney(widget.minimum)}.';
                  }
                  if (amount > widget.maximum) {
                    return 'Vượt mức có thể giao: ${kpiMoney(widget.maximum)}.';
                  }
                  return null;
                },
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          key: const Key('kpi-save'),
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Đang lưu…' : 'Lưu KPI'),
        ),
      ],
    ),
  );
}
