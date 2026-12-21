import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cookieweb_app/widgets/gradient_button.dart';
import 'package:cookieweb_app/pages/agent_portal/agent_create_card_page.dart';
void main() {
 testWidgets('agent form fits narrow screen and returns original API fields', (tester) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  Map<String, dynamic>? result;
  await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () async {
   result = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => const AgentCreateCardPage(appName: '很长的应用名称测试')));
  }, child: const Text('open'))))));
  await tester.tap(find.text('open')); await tester.pumpAndSettle();
  expect(find.byType(AlertDialog), findsNothing);
  expect(tester.takeException(), isNull);
  await tester.tap(find.byType(DropdownButtonFormField<int>).at(1)); await tester.pumpAndSettle();
  await tester.tap(find.text('纯数字').last); await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).at(1), '3');
  FocusManager.instance.primaryFocus?.unfocus(); await tester.pumpAndSettle();
  await tester.ensureVisible(find.byType(GradientButton)); await tester.pumpAndSettle();
  await tester.tap(find.byType(GradientButton)); await tester.pumpAndSettle();
  expect(result, {'keyType':0, 'keyUnit':1, 'keyComposition':0, 'keyLength':0, 'keyCount':3, 'keyPrefix':'', 'keyMark':'', 'keySuffix':''});
  expect(tester.takeException(), isNull);
 });
}


