import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cookieweb_app/core/storage/storage.dart';
import 'package:cookieweb_app/core/network/api_client.dart';
import 'package:cookieweb_app/pages/recharge/recharge_page.dart';
import 'web_login_avatar_test.dart' show Adapter, jsonResponse;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Storage.init();
  });
  testWidgets('gift tiers select amount and highest tier without stacking', (tester) async {
    ApiClient.instance.testingTransport.httpClientAdapter = Adapter((o) {
      if (o.path.endsWith('recharge-gift-rules')) return jsonResponse([
        {'id': 1, 'rechargeAmount': 100, 'giftAmount': 10},
        {'id': 2, 'rechargeAmount': 300, 'giftAmount': 50},
      ]);
      return jsonResponse({});
    });
    await tester.pumpWidget(const MaterialApp(home: RechargePage()));
    await tester.pumpAndSettle();
    expect(find.text('预计到账：¥50.00'), findsOneWidget);
    await tester.tap(find.text('充300.00送50.00'));
    await tester.pumpAndSettle();
    expect(find.text('赠送金额：¥50.00'), findsOneWidget);
    expect(find.text('预计到账：¥350.00'), findsOneWidget);
    await tester.tap(find.text('充100.00送10.00'));
    await tester.pumpAndSettle();
    expect(find.text('预计到账：¥110.00'), findsOneWidget);
  });
  testWidgets('gift failure remains visible and can retry', (tester) async {
    var failed = true;
    ApiClient.instance.testingTransport.httpClientAdapter = Adapter((o) {
      if (o.path.endsWith('recharge-gift-rules') && failed) throw StateError('offline');
      return jsonResponse([]);
    });
    await tester.pumpWidget(const MaterialApp(home: RechargePage()));
    await tester.pumpAndSettle();
    expect(find.text('赠送规则读取失败，请重试后充值'), findsOneWidget);
    failed = false;
    await tester.tap(find.text('重新加载'));
    await tester.pumpAndSettle();
    expect(find.text('暂无充值赠送活动'), findsOneWidget);
  });
}
