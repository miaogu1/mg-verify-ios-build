import 'package:flutter/material.dart';

/// 状态栏占位组件（对应 uni-app 的 status-bar 组件）
class StatusBar extends StatelessWidget {
  const StatusBar({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).padding.top,
    );
  }
}
