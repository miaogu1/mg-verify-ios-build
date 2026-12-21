import 'package:flutter/material.dart';

import 'glass.dart';

/// 液态玻璃信息卡片容器（磨砂质感，替代原白色卡片）
class InfoCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;

  const InfoCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 18,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: padding,
      radius: radius,
      child: child,
    );
  }
}
