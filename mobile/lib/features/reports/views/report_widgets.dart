import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../app/app_routes.dart';
import '../../../core/network/hrm_api_client.dart';
import '../repositories/reports_repository.dart';

String reportDate(dynamic value) {
  final date = DateTime.tryParse(
    '$value',
  )?.toUtc().add(const Duration(hours: 7));
  String two(int n) => '$n'.padLeft(2, '0');
  return date == null
      ? ''
      : '${two(date.day)}/${two(date.month)}/${date.year} ${two(date.hour)}:${two(date.minute)}';
}

String reportDay(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
String reportShortDay(DateTime value) =>
    '${value.day}/${value.month}/${value.year}';
String reportStatus(String value) => switch (value) {
  'pending' => 'Chưa gửi',
  'submitted' => 'Đã gửi',
  'needs_revision' => 'Cần bổ sung',
  'accepted' => 'Đã xác nhận',
  'late' => 'Gửi trễ',
  'overdue' => 'Quá hạn chưa hoàn tất',
  _ => 'Tất cả',
};
String reportProgress(ReportJson value) =>
    '${value['submitted'] ?? 0}/${value['total'] ?? 0} đã gửi • ${value['accepted'] ?? 0} đã xác nhận • ${value['needs_revision'] ?? 0} cần bổ sung';

class ReportBackButton extends StatelessWidget {
  const ReportBackButton({super.key, this.fallbackRoute = AppRoutes.reports});
  final String fallbackRoute;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const Key('report-back'),
    tooltip: 'Quay lại',
    icon: const Icon(Icons.arrow_back),
    onPressed: () {
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop();
      } else {
        Get.offNamed<void>(fallbackRoute);
      }
    },
  );
}

class ReportBody extends StatelessWidget {
  const ReportBody({
    super.key,
    required this.children,
    this.loading = false,
    this.error,
    this.onRetry,
  });
  final List<Widget> children;
  final bool loading;
  final String? error;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 860),
      child: ListView(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (loading) const LinearProgressIndicator(),
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  if (onRetry != null)
                    TextButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Thử lại'),
                    ),
                ],
              ),
            ),
          ...children.map(
            (child) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: child,
            ),
          ),
        ],
      ),
    ),
  );
}

class ReportPrivateImage extends StatefulWidget {
  const ReportPrivateImage({
    super.key,
    required this.id,
    required this.repository,
  });
  final String id;
  final ReportsRepository repository;
  @override
  State<ReportPrivateImage> createState() => _ReportPrivateImageState();
}

class _ReportPrivateImageState extends State<ReportPrivateImage> {
  late Future<Uint8List> _future;
  @override
  void initState() {
    super.initState();
    _future = widget.repository.image(widget.id);
  }

  @override
  void didUpdateWidget(covariant ReportPrivateImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id ||
        oldWidget.repository != widget.repository) {
      _future = widget.repository.image(widget.id);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 140,
    height: 120,
    child: FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return TextButton(
            onPressed: () =>
                setState(() => _future = widget.repository.image(widget.id)),
            child: const Text('Tải lại ảnh'),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return Semantics(
          label: 'Ảnh báo cáo, nhấn để phóng to',
          button: true,
          child: InkWell(
            onTap: () => showDialog<void>(
              context: context,
              builder: (context) => Dialog.fullscreen(
                child: Scaffold(
                  appBar: AppBar(
                    title: const Text('Ảnh báo cáo'),
                    leading: CloseButton(
                      key: const Key('close-report-photo'),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  body: Center(
                    child: InteractiveViewer(
                      minScale: 0.5,
                      maxScale: 5,
                      child: Image.memory(snapshot.data!),
                    ),
                  ),
                ),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(
                snapshot.data!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const Center(child: Text('Ảnh chưa sẵn sàng')),
              ),
            ),
          ),
        );
      },
    ),
  );
}

mixin ReportRequestState<T extends StatefulWidget> on State<T> {
  bool loading = false;
  String? error;
  Future<bool> perform(Future<void> Function() action) async {
    if (loading) return false;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      await action();
      return true;
    } on ApiFailure catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Chưa thể hoàn tất. Vui lòng thử lại.');
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
    return false;
  }
}
