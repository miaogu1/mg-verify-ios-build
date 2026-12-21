import 'package:flutter/material.dart';
import '../tool/agent_qa.dart' show Fixture;
import 'package:cookieweb_app/pages/agent_portal/agent_single_page.dart';
import 'package:cookieweb_app/pages/agent_portal/agent_message_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cookieweb_app/core/storage/storage.dart';
import 'package:cookieweb_app/core/constants.dart';
import 'package:cookieweb_app/services/notification_service.dart';
import 'package:cookieweb_app/services/remote_update_service.dart';
import 'package:cookieweb_app/providers/auth_provider.dart';
import 'package:cookieweb_app/core/network/api_client.dart';
import 'web_login_avatar_test.dart' show Adapter,jsonResponse;
void main() {
 testWidgets('long card shows real field names and copies full value', (tester) async {
  tester.view.physicalSize = const Size(390, 844); tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});await Storage.init();
  ApiClient.instance.testingTransport.httpClientAdapter=Fixture();
  String? copied;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,(call) async {if(call.method=='Clipboard.setData') copied=(call.arguments as Map)['text'];return null;});
  await tester.pumpWidget(const MaterialApp(home:AgentSinglePage()));await tester.pumpAndSettle();
  expect(find.text('创建者ID'),findsNothing);
  await tester.ensureVisible(find.byKey(const ValueKey('card-details-1')));await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('card-details-1')));await tester.pumpAndSettle();
  expect(find.text('创建者ID'),findsOneWidget);
  expect(find.text('42'),findsOneWidget);
  expect(find.text('2026-11-15 10:00:00'),findsOneWidget);
  await tester.ensureVisible(find.text('复制卡密'));await tester.tap(find.text('复制卡密'));await tester.pumpAndSettle();
  expect(copied,'98924419031621571327164622139243');
  expect(tester.takeException(),isNull);
 });
 testWidgets('agent inbox does not expose sender', (tester) async {
  SharedPreferences.setMockInitialValues({});await Storage.init();
  ApiClient.instance.testingTransport.httpClientAdapter=Fixture();
  await tester.pumpWidget(const MaterialApp(home:AgentMessagePage()));await tester.pumpAndSettle();
  expect(find.text('验收站内信'),findsOneWidget);
  await tester.tap(find.text('验收站内信'));await tester.pumpAndSettle();
  expect(find.text('正文内容'),findsOneWidget);
  expect(find.textContaining('发送人'),findsNothing);
  expect(find.textContaining('不应显示的发信人'),findsNothing);
 });

 TestWidgetsFlutterBinding.ensureInitialized();
 setUp(() async {SharedPreferences.setMockInitialValues({});await Storage.init();});
 test('agent never requests developer activity even with leftover developer token',() async {
  await Storage.setString(AppConstants.tokenKey,'dev');
  await Storage.setString(AppConstants.agentTokenKey,'agent');
  await Storage.setString(Storage.kLoginIsAgent,'1');
  expect(NotificationService.canCheckActivities,false);
  await Storage.setString(Storage.kLoginIsAgent,'0');
  expect(NotificationService.canCheckActivities,true);
 });
 test('installed version is read from native package, not hardcoded',() async {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('cookieweb_save'),(call) async {expect(call.method,'getAppVersion');return '2.3.7';});
  await RemoteUpdateService.loadInstalledVersion();
  expect(RemoteUpdateService.localVersion,'2.3.7');
 });
 test('agent login restores after restart and uses agent header',() async {
  await Storage.setString(Storage.kLoginIsAgent,'1');
  await Storage.setString(AppConstants.agentTokenKey,'Bearer qa');
  ApiClient.instance.testingTransport.httpClientAdapter=Adapter((o){
   expect(o.headers['AGENT-Authorization'],'Bearer qa');
   expect(o.path.contains('/agent/'),true);
   return jsonResponse({'id':1,'username':'qa'});
  });
  final auth=AuthProvider(); await auth.init();
  expect(auth.isAuthenticated,true);expect(auth.token,'Bearer qa');auth.dispose();
 });
}

