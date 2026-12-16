import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import 'pastel_icon.dart';

class AppStateView extends StatelessWidget {
  const AppStateView({
    super.key,
    required this.title,
    required this.message,
    required this.onRetry,
    this.isError = false,
    this.retryLabel = 'Tải lại dữ liệu demo',
  });
  final String title;
  final String message;
  final VoidCallback onRetry;
  final bool isError;
  final String retryLabel;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PastelIcon(
            icon: isError ? Icons.cloud_off_rounded : Icons.inbox_outlined,
            color: AppColors.primary,
            background: AppColors.blueSoft,
            size: 72,
          ),
          const SizedBox(height: 24),
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(retryLabel),
          ),
        ],
      ),
    ),
  );
}
