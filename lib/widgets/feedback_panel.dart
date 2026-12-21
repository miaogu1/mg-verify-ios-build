import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../services/qq_launcher.dart';
import '../services/remote_update_service.dart';

/// 反馈入口面板：展示「联系QQ」与「加入反馈群」两个按钮，走 QQ 官方协议跳转。
class FeedbackPanel extends StatelessWidget {
  final RemoteUpdateConfig config;

  const FeedbackPanel({super.key, required this.config});

  @override
  Widget build(BuildContext context) {
    final hasQQ = config.feedbackQQ.isNotEmpty;
    final hasGroup = config.feedbackGroup.isNotEmpty;
    if (!hasQQ && !hasGroup) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '遇到问题？联系我们',
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textLight,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            if (hasQQ) ...[
              Expanded(
                child: _Btn(
                  icon: Icons.chat_bubble_outline,
                  label: '联系QQ',
                  sub: config.feedbackQQ,
                  color: AppColors.info,
                  onTap: () => QqLauncher.openChat(config.feedbackQQ),
                ),
              ),
              if (hasGroup) const SizedBox(width: 12),
            ],
            if (hasGroup)
              Expanded(
                child: _Btn(
                  icon: Icons.group_outlined,
                  label: '加入反馈群',
                  sub: config.feedbackGroup,
                  color: AppColors.accentGreen,
                  onTap: () => QqLauncher.openGroup(config.feedbackGroup),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// 单个反馈按钮
class _Btn extends StatelessWidget {
  final IconData icon;
  final String label;
  final String sub;
  final Color color;
  final VoidCallback onTap;

  const _Btn({
    required this.icon,
    required this.label,
    required this.sub,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.35)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 6),
            Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textMain,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              child: Text(
                sub,
                style: TextStyle(
                  fontSize: 12,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}