import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../services/file_downloader.dart';

/// 无障碍权限引导弹窗
/// 一键对接在操作对端应用时应先申请无障碍（辅助功能）权限。
/// 用法：
///   final granted = await AccessibilityDialog.ensure(context);
///   返回 true 表示已授权（或用户点「继续」），false 表示取消。
class AccessibilityDialog {
  AccessibilityDialog._();

  /// 检测并（按需）引导开启无障碍权限。
  /// [context] Navigator 上下文。
  /// 返回 true：无障碍已开启或用户点了「继续」。
  /// 返回 false：无障碍未开启且用户取消授权，不再继续一键对接。
  static Future<bool> ensure(BuildContext context) async {
    // 1. 已开启 → 直接放行
    final enabled = await FileDownloader.isAccessibilityEnabled();
    if (enabled) return true;

    final navigator = Navigator.of(context, rootNavigator: true);
    // 2. 未开启 → 弹引导弹窗
    var granted = false;
    await showDialog<bool>(
      context: navigator.context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return _AccessibilityDialogBody(
          onGo: () async {
            await FileDownloader.openAccessibilitySettings();
            // 跳转系统设置页，等用户返回后再检测一次
            // 由于 showDialog 是异步，这里直接关闭弹窗，由外层在返回后复检
            Navigator.of(dialogContext).pop(true);
          },
          onSkip: () {
            Navigator.of(dialogContext).pop(false);
          },
        );
      },
    ).then((v) => granted = v ?? false);

    // 3. 用户点「去开启」→ 从系统设置返回后复检
    if (granted) {
      final re = await FileDownloader.isAccessibilityEnabled();
      return re;
    }
    return false;
  }
}

class _AccessibilityDialogBody extends StatelessWidget {
  const _AccessibilityDialogBody({
    required this.onGo,
    required this.onSkip,
  });

  final Future<void> Function() onGo;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Icon(Icons.perm_device_information,
              color: AppColors.primary, size: 22),
          const SizedBox(width: 8),
          const Text('开启无障碍权限',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        ],
      ),
      content: const Text(
        '一键对接需要「无障碍（辅助功能）」权限，用于自动拉起并操作对端应用的登录验证流程，无需手动输入账号。\n\n'
        '请到系统设置 → 无障碍 → 已下载的服务 中开启「喵咕网络验证辅助对接」。',
        style: TextStyle(fontSize: 14, height: 1.6, color: AppColors.textSub),
      ),
      actions: [
        TextButton(
          onPressed: onSkip,
          child: const Text('暂不开启', style: TextStyle(color: AppColors.textSub)),
        ),
        FilledButton(
          onPressed: onGo,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
          ),
          child: const Text('去开启'),
        ),
      ],
    );
  }
}