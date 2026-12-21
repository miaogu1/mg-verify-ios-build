import 'package:flutter/material.dart';

import '../core/constants.dart';
import 'glass.dart';

/// 菜单项组件（对应 uni-app 的 menu-item 组件，液态玻璃质感）
class MenuItem extends StatelessWidget {
  final String title;
  final String? desc;
  final IconData icon;
  final VoidCallback? onTap;

  const MenuItem({
    super.key,
    required this.title,
    this.desc,
    required this.icon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      radius: 14,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppColors.primary, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (desc != null && desc!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    desc!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textLight,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.border),
        ],
      ),
    );
  }
}
