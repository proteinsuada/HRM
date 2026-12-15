import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_card.dart';
import '../../models/home_data.dart';

class TaskList extends StatelessWidget {
  const TaskList({super.key, required this.items, required this.onSelected});
  final List<WorkItem> items;
  final ValueChanged<WorkItem> onSelected;
  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: items.isEmpty
        ? const Padding(
            padding: EdgeInsets.all(20),
            child: Text('Bạn chưa có công việc nào hôm nay.'),
          )
        : Column(
            children: [
              for (var index = 0; index < items.length; index++) ...[
                if (index > 0)
                  const Divider(height: 1, indent: 54, endIndent: 16),
                ListTile(
                  onTap: () => onSelected(items[index]),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  minLeadingWidth: 24,
                  leading: Icon(
                    items[index].done
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 22,
                    color: items[index].done
                        ? AppColors.green
                        : AppColors.muted,
                  ),
                  title: Text(
                    items[index].title,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      items[index].subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ],
          ),
  );
}
