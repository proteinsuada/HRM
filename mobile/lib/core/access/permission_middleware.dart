import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'access_service.dart';

class PermissionMiddleware extends GetMiddleware {
  PermissionMiddleware(this.permission);
  final AppPermission permission;
  @override
  RouteSettings? redirect(String? route) =>
      Get.find<AccessService>().can(permission)
      ? null
      : const RouteSettings(name: '/access-denied');
}

class AccessDeniedView extends StatelessWidget {
  const AccessDeniedView({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Quyền truy cập')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline_rounded, size: 56),
            const SizedBox(height: 16),
            const Text(
              'Bạn không có quyền truy cập chức năng này.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Get.offAllNamed('/'),
              child: const Text('Về trang chủ'),
            ),
          ],
        ),
      ),
    ),
  );
}
