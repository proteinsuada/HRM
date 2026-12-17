import 'package:flutter/material.dart';
import '../branding/app_brand.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 44, this.radius = 14});

  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Biểu tượng ${AppBrand.name}',
    image: true,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.asset(
        AppBrand.logoAsset,
        width: size,
        height: size,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
      ),
    ),
  );
}
