import 'package:flutter/material.dart';

class PastelIcon extends StatelessWidget {
  const PastelIcon({
    super.key,
    required this.icon,
    required this.color,
    required this.background,
    this.size = 48,
  });
  final IconData icon;
  final Color color;
  final Color background;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Icon(icon, color: color, size: size * .48),
  );
}
