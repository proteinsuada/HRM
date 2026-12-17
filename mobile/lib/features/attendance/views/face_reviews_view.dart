import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';

class FaceReviewsView extends StatefulWidget {
  const FaceReviewsView({super.key, this.api});
  final HrmApiClient? api;
  @override
  State<FaceReviewsView> createState() => _FaceReviewsViewState();
}

class _FaceReviewsViewState extends State<FaceReviewsView> {
  late final _api = widget.api ?? HrmApiClient();
  List<Map<String, dynamic>> _faces = [];
  final _images = <String, Future<Uint8List>>{};
  bool _loading = true, _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    if (widget.api == null) _api.close();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.request('GET', '/api/attendance/faces');
      if (mounted) {
        setState(
          () => _faces = (data['faces'] as List).cast<Map<String, dynamic>>(),
        );
      }
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _review(Map<String, dynamic> face) async {
    var verified = false;
    var note = '';
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Xác minh ${face['name']}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Đối chiếu người thật với ảnh và hồ sơ nhân viên trước khi duyệt. Không duyệt chỉ dựa trên tên tài khoản.',
                ),
                CheckboxListTile(
                  value: verified,
                  onChanged: (value) =>
                      setDialogState(() => verified = value ?? false),
                  title: const Text(
                    'Tôi đã đối chiếu trực tiếp đúng nhân viên này',
                  ),
                  contentPadding: EdgeInsets.zero,
                ),
                TextField(
                  onChanged: (value) => note = value,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú / lý do từ chối',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Đóng'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Từ chối'),
            ),
            FilledButton(
              onPressed: verified ? () => Navigator.pop(context, true) : null,
              child: const Text('Duyệt'),
            ),
          ],
        ),
      ),
    );
    final text = note.trim();
    if (approved == null || !mounted) return;
    await _mutate(
      'POST',
      '/api/attendance/faces/${face['id']}/review',
      body: {'approve': approved, 'identity_verified': verified, 'note': text},
    );
  }

  Future<void> _revoke(Map<String, dynamic> face) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Yêu cầu đăng ký lại khuôn mặt?'),
        content: Text(
          '${face['name']} cần đăng ký và được xác minh lại trước khi chấm công.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _mutate('DELETE', '/api/attendance/faces/${face['id']}');
    }
  }

  Future<void> _mutate(String method, String path, {Object? body}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _api.request(method, path, body: body);
      if (mounted) await _load();
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Xác minh khuôn mặt'),
      actions: [
        IconButton(
          tooltip: 'Tải lại',
          onPressed: _busy ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (!_loading && _faces.isEmpty)
            const Text('Chưa có hồ sơ khuôn mặt trong phạm vi của bạn.'),
          for (final face in _faces)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${face['employee_code'] ?? ''} • ${face['name']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text('${face['store_name']} • ${face['region_name']}'),
                    Text(
                      face['status'] == 'pending'
                          ? 'Chờ xác minh'
                          : 'Đã xác minh',
                    ),
                    const SizedBox(height: 12),
                    FutureBuilder<Uint8List>(
                      future: _images.putIfAbsent(
                        face['id'] as String,
                        () => _api.download(
                          '/api/attendance/faces/${face['id']}/portrait',
                        ),
                      ),
                      builder: (context, snapshot) => snapshot.hasData
                          ? Image.memory(
                              snapshot.data!,
                              height: 240,
                              fit: BoxFit.contain,
                            )
                          : snapshot.hasError
                          ? TextButton(
                              onPressed: () {
                                setState(() => _images.remove(face['id']));
                              },
                              child: const Text('Tải lại ảnh xác minh'),
                            )
                          : const SizedBox(
                              height: 120,
                              child: Center(child: CircularProgressIndicator()),
                            ),
                    ),
                    if (face['status'] == 'pending')
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _review(face),
                        icon: const Icon(Icons.verified_user_outlined),
                        label: const Text('Kiểm tra và duyệt'),
                      )
                    else
                      TextButton(
                        onPressed: _busy ? null : () => _revoke(face),
                        child: const Text('Yêu cầu đăng ký lại'),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
