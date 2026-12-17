import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../app/app_routes.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../training/repositories/training_repository.dart';
import '../controllers/notification_service.dart';
import '../repositories/notification_repository.dart';

class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key});
  @override
  Widget build(BuildContext context) {
    final service = Get.isRegistered<NotificationService>()
        ? Get.find<NotificationService>()
        : null;
    Widget bell(int unread) => IconButton(
      tooltip: 'Thông báo',
      onPressed: () async {
        await Get.toNamed(AppRoutes.notifications);
        await service?.refresh();
      },
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: const Icon(Icons.notifications_none_rounded),
      ),
    );
    return service == null ? bell(0) : Obx(() => bell(service.unread.value));
  }
}

class NotificationsView extends StatefulWidget {
  const NotificationsView({super.key, this.repository});
  final NotificationRepository? repository;
  @override
  State<NotificationsView> createState() => _NotificationsViewState();
}

class _NotificationsViewState extends State<NotificationsView> {
  late final NotificationRepository _repo;
  NotificationInbox? _data;
  String? _error;
  bool _loading = false, _reading = false;
  NotificationService? get _service => Get.isRegistered<NotificationService>()
      ? Get.find<NotificationService>()
      : null;
  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? NotificationRepository();
    _load();
  }

  @override
  void dispose() {
    if (widget.repository == null) _repo.close();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final next = await _repo.load(offset: more ? _data!.items.length : 0);
      if (mounted) {
        setState(
          () => _data = NotificationInbox(
            [if (more) ..._data!.items, ...next.items],
            next.unread,
            hasMore: next.hasMore,
          ),
        );
      }
      _service?.unread.value = next.unread;
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _readAll() async {
    setState(() => _reading = true);
    try {
      await _repo.readAll();
      await _load();
    } on ApiFailure catch (e) {
      if (mounted) _message(e.message);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _open(HrmNotification n) async {
    if (_reading) return;
    final destination = n.destination;
    if (destination == null) return;
    setState(() => _reading = true);
    try {
      await _repo.markRead(n.id);
      await _service?.refresh();
    } on ApiFailure catch (e) {
      if (mounted) _message(e.message);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
    if (!mounted) return;
    await Get.toNamed(destination);
    if (mounted) await _load();
  }

  Future<void> _enable() async {
    try {
      await _service?.enablePush();
      if (mounted) _message('Đã bật thông báo đẩy trên thiết bị này.');
    } on ApiFailure catch (e) {
      if (mounted) _message(e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Thông báo'),
      actions: [
        IconButton(
          tooltip: 'Đánh dấu tất cả đã đọc',
          onPressed: _reading || (_data?.unread ?? 0) == 0 ? null : _readAll,
          icon: const Icon(Icons.done_all),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              if (_service != null && _service!.supported)
                AppCard(
                  child: Obx(
                    () => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Thông báo trên thiết bị',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Nhận thông báo đẩy khi có khóa đào tạo mới. Đơn từ và báo cáo chỉ thông báo tại chuông trong ứng dụng.',
                        ),
                        const SizedBox(height: 12),
                        if (_service!.pushEnabled.value)
                          const Wrap(
                            spacing: 8,
                            children: [
                              Icon(
                                Icons.check_circle_outline,
                                color: Colors.green,
                              ),
                              Text('Đã bật trên thiết bị này'),
                            ],
                          )
                        else
                          FilledButton.icon(
                            onPressed: _service!.enabling.value
                                ? null
                                : _enable,
                            icon: const Icon(
                              Icons.notifications_active_outlined,
                            ),
                            label: Text(
                              _service!.enabling.value
                                  ? 'Đang bật…'
                                  : 'Bật thông báo đẩy',
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              if (_data == null && _loading)
                const Center(child: CircularProgressIndicator()),
              if (_error != null)
                AppStateView(
                  title: 'Chưa thể tải thông báo',
                  retryLabel: 'Thử lại',
                  message: _error!,
                  isError: true,
                  onRetry: _load,
                ),
              if (_data != null && _data!.items.isEmpty)
                const AppCard(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Column(
                      children: [
                        Icon(Icons.notifications_none_rounded, size: 40),
                        SizedBox(height: 12),
                        Text('Chưa có thông báo'),
                      ],
                    ),
                  ),
                ),
              for (final n in _data?.items ?? <HrmNotification>[])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppCard(
                    child: InkWell(
                      key: ValueKey('notification-${n.id}'),
                      onTap: () => _open(n),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            n.isRead
                                ? n.kind == 'requestApproval'
                                      ? Icons.description_outlined
                                      : Icons.school_outlined
                                : Icons.mark_email_unread_outlined,
                            color: n.isRead
                                ? null
                                : Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  n.title,
                                  style: TextStyle(
                                    fontWeight: n.isRead
                                        ? FontWeight.w500
                                        : FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(n.body),
                                const SizedBox(height: 6),
                                Text(
                                  trainingDate(n.createdAt),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          if (!n.isRead)
                            const Padding(
                              padding: EdgeInsets.only(left: 8, top: 6),
                              child: Badge(smallSize: 8),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_data?.hasMore ?? false)
                OutlinedButton(
                  onPressed: _loading ? null : () => _load(more: true),
                  child: const Text('Xem thêm thông báo'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
