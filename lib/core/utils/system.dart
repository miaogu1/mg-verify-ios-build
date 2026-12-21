import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 系统相关工具（对应 utils/system.js）
class System {
  /// 获取状态栏高度
  static Future<double> getStatusBarHeight() async {
    if (kIsWeb) return 0;
    try {
      final view = WidgetsBinding.instance.platformDispatcher.views.first;
      final padding = MediaQueryData.fromView(view).padding;
      return padding.top;
    } catch (_) {
      return 0;
    }
  }

  /// 判断是否 iOS
  static bool isIOS() {
    if (kIsWeb) return false;
    return Platform.isIOS;
  }

  /// 判断是否 Android
  static bool isAndroid() {
    if (kIsWeb) return false;
    return Platform.isAndroid;
  }

  /// 复制到剪贴板
  static Future<void> copyToClipboard(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
  }
}
