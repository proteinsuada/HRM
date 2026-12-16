import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/access/access_service.dart';
import '../../../core/demo/demo_store.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_state_view.dart';
import '../controllers/requests_controller.dart';
import '../models/employee_request.dart';
import '../repositories/requests_repository.dart';
import 'request_detail_sheet.dart';

class RequestDetailView extends StatefulWidget {
  const RequestDetailView({
    super.key,
    required this.requestId,
    this.repository,
  });
  final String requestId;
  final RequestsRepository? repository;
  @override
  State<RequestDetailView> createState() => _RequestDetailViewState();
}

class _RequestDetailViewState extends State<RequestDetailView> {
  late final RequestsController _controller;
  EmployeeRequest? _request;
  String? _error;
  bool _loading = false;
  @override
  void initState() {
    super.initState();
    final access = Get.find<AccessService>();
    _controller = RequestsController(
      widget.repository ?? Get.find<RequestsRepository>(),
      access,
      Get.find<DemoStore>(),
      approvals: access.can(AppPermission.approveRequests),
    );
    _load();
  }

  @override
  void dispose() {
    _controller.onClose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading || _controller.busy.value) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final request = await _controller.repository.detail(widget.requestId);
      if (!mounted) return;
      _controller.requests.assignAll([request]);
      setState(() => _request = request);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiFailure
              ? e.message
              : e is AccessDenied
              ? e.message
              : e is FormatException
              ? e.message
              : 'Chưa thể tải chi tiết đơn. Vui lòng thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Chi tiết đơn'),
      actions: [
        Obx(
          () => IconButton(
            tooltip: 'Tải lại',
            onPressed: _controller.busy.value || _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? SingleChildScrollView(
                  child: AppStateView(
                    title: 'Chưa thể mở đơn',
                    message: _error!,
                    isError: true,
                    retryLabel: 'Thử lại',
                    onRetry: _load,
                  ),
                )
              : _request == null
              ? const SizedBox.shrink()
              : RequestDetailSheet(controller: _controller, request: _request!),
        ),
      ),
    ),
  );
}
