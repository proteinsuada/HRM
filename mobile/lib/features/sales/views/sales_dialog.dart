import 'package:flutter/material.dart';
import '../../../core/network/hrm_api_client.dart';

class SalesActionDialog extends StatefulWidget {
  const SalesActionDialog({
    super.key,
    required this.title,
    required this.message,
    required this.onConfirm,
    this.requireReason = false,
    this.actionLabel = 'Xác nhận',
  });
  final String title, message, actionLabel;
  final bool requireReason;
  final Future<void> Function(String reason) onConfirm;
  @override
  State<SalesActionDialog> createState() => _SalesActionDialogState();
}

class _SalesActionDialogState extends State<SalesActionDialog> {
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (widget.requireReason && _reason.text.trim().length < 5) {
      setState(() => _error = 'Nhập lý do từ 5 ký tự.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onConfirm(_reason.text.trim());
      if (mounted) Navigator.pop(context, true);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.message),
            if (widget.requireReason) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _reason,
                enabled: !_saving,
                maxLines: 3,
                maxLength: 500,
                decoration: const InputDecoration(labelText: 'Lý do'),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Đóng'),
        ),
        FilledButton(
          key: const Key('confirm-sales-action'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Đang lưu…' : widget.actionLabel),
        ),
      ],
    ),
  );
}
