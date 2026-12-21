import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cookieweb_app/core/storage/storage.dart';
import 'package:cookieweb_app/core/network/api.dart';
import 'package:cookieweb_app/core/network/api_client.dart';
import 'package:cookieweb_app/pages/login/register_page.dart';
import 'web_login_avatar_test.dart' show Adapter, jsonResponse;
const customerImage = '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';
void main() {

 testWidgets('failed registration refreshes consumed captcha', (tester) async {
  var captchaCount=0;
  var submitted=false;
  ApiClient.instance.testingTransport.httpClientAdapter=Adapter((o){
   if(o.path.contains('login-mode')) return jsonResponse({'registerOpen':1,'emailVaild':false});
   if(o.path.contains('captcha')) return jsonResponse({'auth':'captcha-${++captchaCount}','img':customerImage});
   submitted=true;
   throw StateError('isolated registration failure');
  });
  await tester.pumpWidget(const MaterialApp(home:RegisterPage()));
  await tester.pumpAndSettle();
  for(final field in {'请输入昵称':'QA','请输入账号':'qa-user','请输入密码':'test-pass','请确认密码':'test-pass','请输入图形验证码':'123456'}.entries) {
   final input=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.hintText==field.key);
   await tester.ensureVisible(input);
   await tester.enterText(input,field.value);
  }
  await tester.ensureVisible(find.text('我已阅读并同意'));
  await tester.tap(find.text('我已阅读并同意'));
  await tester.pump();
  await tester.ensureVisible(find.text('注册'));
  await tester.tap(find.text('注册'));
  await tester.pumpAndSettle();
  expect(submitted,isTrue);
  expect(captchaCount,2);
  final input=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.hintText=='请输入图形验证码');
  expect((tester.widget(input) as TextField).controller!.text,isEmpty);
 });

 setUp(() async {SharedPreferences.setMockInitialValues({}); await Storage.init();});
 test('email request includes captcha identity and encodes recipient', () async {
  ApiClient.instance.testingTransport.httpClientAdapter = Adapter((o) {
   expect(o.queryParameters['auth'], 'captcha-id');
   expect(o.queryParameters['mark'], 'test+tag@example.test');
   return jsonResponse({});
  });
  await Api.sendEmailCode('123456', 'test+tag@example.test', auth:'captcha-id');
 });
 test('single card config uses isolated endpoint and numeric card ID', () async {
  ApiClient.instance.testingTransport.httpClientAdapter = Adapter((o) {
   expect(o.path.endsWith('/single/info/save'), isTrue);
   expect(o.method, 'POST');
   expect((o.data as Map)['cardId'], 42);
   return jsonResponse({});
  });
  await Api.saveSingleCardConfig({'cardId':42,'bindMac':1});
 });
 testWidgets('captcha refresh clears stale input and obtains a new identity', (tester) async {
  var count=0;
  ApiClient.instance.testingTransport.httpClientAdapter=Adapter((o){
   if(o.path.contains('login-mode')) return jsonResponse({'registerOpen':1,'emailVaild':false});
   count++; return jsonResponse({'auth':'captcha-$count','img':customerImage});
  });
  await tester.pumpWidget(const MaterialApp(home:RegisterPage()));
  await tester.pumpAndSettle();
  final input=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.hintText=='请输入图形验证码');
  await tester.ensureVisible(input); await tester.enterText(input,'111111');
  final before=count;
  await tester.ensureVisible(find.byType(Image)); await tester.tap(find.byType(Image));
  await tester.pumpAndSettle();
  expect((tester.widget(input) as TextField).controller!.text,isEmpty);
  expect(count,greaterThan(before));
 });
 for(final agent in [false,true]) {
  testWidgets('email disabled role=$agent hides email inputs', (tester) async {
   ApiClient.instance.testingTransport.httpClientAdapter = Adapter((o) {
    if(o.path.contains('login-mode')) return jsonResponse({'emailVaild':false,'registerOpen':1,'registerValid':'pic'});
    return jsonResponse({'img':customerImage,'auth':'captcha-id'});
   });
   await tester.pumpWidget(MaterialApp(home:RegisterPage(initialIsAgent:agent)));
   await tester.pumpAndSettle();
   expect(find.text('请输入邮箱'), findsNothing);
   expect(find.text('请输入邮箱验证码'), findsNothing);
   expect(find.text('获取验证码'), findsNothing);
   expect(tester.takeException(),isNull);
  });
 }
}
