import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cookieweb_app/core/network/api_client.dart';

void main() {
  testWidgets('showToast 能正常显示提示', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Scaffold(body: Center(child: Text('test'))),
      ),
    );

    // 调用 showToast，不应抛异常
    showToast('测试提示');

    await tester.pump();

    // 验证 Overlay 中出现了提示文本
    expect(find.text('测试提示'), findsOneWidget);

    // 等待 2.5 秒后提示应消失
    await tester.pump(const Duration(milliseconds: 2500));
    expect(find.text('测试提示'), findsNothing);
  });
}
