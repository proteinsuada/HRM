import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/pastel_icon.dart';
import '../../models/home_data.dart';
import 'feature_style.dart';

class FeatureGrid extends StatelessWidget {
  const FeatureGrid({super.key, required this.items, required this.onSelected});
  final List<FeatureItem> items;
  final ValueChanged<FeatureItem> onSelected;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.all(8),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final labelStyle = Theme.of(context).textTheme.bodyMedium!.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          height: 1.5,
          color: AppColors.ink,
        );
        var labelHeight = 0.0;
        for (final item in items) {
          final painter = TextPainter(
            text: TextSpan(text: item.title, style: labelStyle),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(maxWidth: constraints.maxWidth / 3 - 8);
          labelHeight = math.max(labelHeight, painter.height);
          painter.dispose();
        }
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisExtent: math.max(116, 84 + labelHeight),
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            final style = styleFor(item.feature);
            return Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onSelected(item),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 12,
                  ),
                  child: Column(
                    children: [
                      PastelIcon(
                        icon: style.icon,
                        color: style.color,
                        background: style.background,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        item.title,
                        textAlign: TextAlign.center,
                        style: labelStyle,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    ),
  );
}
