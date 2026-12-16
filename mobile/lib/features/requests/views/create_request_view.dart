import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../app/app_routes.dart';
import '../../../core/access/user_session.dart';
import '../models/employee_request.dart';
import '../repositories/requests_repository.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/pastel_icon.dart';

/// Receives the request types already loaded through the home repository.
class CreateRequestView extends StatelessWidget {
  const CreateRequestView({super.key});

  @override
  Widget build(BuildContext context) => Obx(() {
    final items = Get.find<RequestsRepository>().availableTypes;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        leading: IconButton(
          tooltip: 'Quay lại',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Tạo đơn từ',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Đơn của tôi',
            onPressed: () => Get.toNamed(AppRoutes.myRequests),
            icon: const Icon(Icons.inventory_2_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSpacing.maxContentWidth,
            ),
            child: ListView(
              key: const Key('request-types-list'),
              padding: const EdgeInsets.all(AppSpacing.xl),
              children: [
                Text(
                  'Bạn muốn tạo loại đơn nào?',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.sm),
                const Text(
                  'Chọn loại đơn phù hợp với nhu cầu của bạn.',
                  style: TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: AppSpacing.xl),
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                    child: Text(
                      'Chưa có loại đơn nào.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: _RequestTypeCard(
                      item: item,
                      onTap: () => Get.toNamed(
                        AppRoutes.requestForm,
                        arguments: item.kind,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  Get.find<SessionService>().allowUserSwitch
                      ? 'Gửi đơn demo để Quản lý khu vực hoặc Giám đốc duyệt. Dữ liệu chỉ lưu trong phiên chạy.'
                      : 'Nhân viên gửi đơn để quản lý khu vực xem xét. Theo dõi kết quả tại Đơn của tôi.',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  });
}

class _RequestTypeCard extends StatelessWidget {
  const _RequestTypeCard({required this.item, required this.onTap});

  final RequestType item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
      side: const BorderSide(color: AppColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          children: [
            const PastelIcon(
              icon: Icons.description_outlined,
              color: AppColors.primary,
              background: AppColors.blueSoft,
            ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    item.description,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.muted,
              size: 20,
            ),
          ],
        ),
      ),
    ),
  );
}
