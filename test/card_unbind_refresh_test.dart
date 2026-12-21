import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cookieweb_app/core/storage/storage.dart';
import 'package:cookieweb_app/core/network/api_client.dart';
import 'package:cookieweb_app/pages/cardConfig/card_list_page.dart';
import 'web_login_avatar_test.dart' show Adapter, jsonResponse;
void main() {
 testWidgets('unbind in details refreshes device in parent list on return', (tester) async {
  tester.view.physicalSize = const Size(600,1200); tester.view.devicePixelRatio=1;
  addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({}); await Storage.init();
  bool unbound=false; int reads=0;
  Map<String,dynamic> card()=>{'id':1,'card':'TEST-CARD','mac':unbound?'':'BOUND-DEVICE','type':0,'isDisable':0};
  ApiClient.instance.testingTransport.httpClientAdapter=Adapter((o){
   if(o.path.endsWith('/single/unbind')){unbound=true;return jsonResponse({});}
   if(o.path.contains('/single/info')) return jsonResponse({'card':card()});
   reads++; return jsonResponse({'data':[card()],'total':1});
  });
  await tester.pumpWidget(MaterialApp(onGenerateRoute: (_) => MaterialPageRoute(settings: const RouteSettings(arguments:{'app':{'id':1,'name':'刷新验收','type':0}}),builder:(_)=>const CardListPage())));
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.keyboard_arrow_down).last);await tester.pumpAndSettle();
  expect(find.text('BOUND-DEVICE'), findsOneWidget);
  await tester.ensureVisible(find.text('编辑详情'));await tester.pumpAndSettle();await tester.tap(find.text('编辑详情'));await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('解绑'));await tester.pumpAndSettle();await tester.tap(find.text('解绑'));await tester.pumpAndSettle();
  await tester.tap(find.text('确定解绑'));await tester.pumpAndSettle();
  expect(unbound,true);
  await tester.tap(find.byIcon(Icons.arrow_back).first);await tester.pumpAndSettle();
  expect(find.text('BOUND-DEVICE'),findsNothing);
  expect(find.text('未绑定'),findsOneWidget);
  expect(reads,greaterThanOrEqualTo(2));
  expect(tester.takeException(),isNull);
 });
}

