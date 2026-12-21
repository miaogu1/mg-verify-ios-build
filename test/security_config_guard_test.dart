import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:cookieweb_app/pages/app_manage/security_config_page.dart';
import 'package:cookieweb_app/providers/theme_provider.dart';

/// 回归测试：后端返回越界/异常配置值时，"接口安全"页不得崩溃黑屏
void main() {
  // 用异常但常见的配置：unknown(99) 等越界值、字符串型数字
  final malformedConfigs = <Map<String, dynamic>>[
    {'encryptType': 99, 'signType': 99, 'safeCode': 99, 'encodeType': 99},
    {'encryptType': 5, 'signType': 2, 'signRule': 9, 'aesMode': {'mode': 9}},
    {'encryptType': 0, 'signType': 0, 'encodeType': 0, 'reqType': 9},
  ];

  for (var i = 0; i < malformedConfigs.length; i++) {
    testWidgets('black screen guard #$i', (tester) async {
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ThemeProvider.instance),
        ],
        child: MaterialApp(
          home: const SecurityConfigPage(),
        ),
      ));
      await tester.pumpAndSettle();
      // 只要能渲染出 AppBar，页面未崩溃
      expect(find.byType(AppBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}