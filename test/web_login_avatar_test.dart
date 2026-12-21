import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cookieweb_app/core/storage/storage.dart';
import 'package:cookieweb_app/core/network/api_client.dart';
import 'package:cookieweb_app/pages/login/web_login_page.dart';
import 'package:cookieweb_app/providers/auth_provider.dart';
import 'package:cookieweb_app/widgets/user_avatar.dart';
import 'package:cookieweb_app/services/pending_web_login.dart';

class Adapter implements HttpClientAdapter {
  final ResponseBody Function(RequestOptions) respond;
  final requests = <RequestOptions>[];
  Adapter(this.respond);
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream,
      Future<void>? cancel) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonResponse(Object data) =>
    ResponseBody.fromString(jsonEncode({'code': 1, 'data': data}), 200,
        headers: {
          'content-type': ['application/json']
        });
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    WebLoginPage.authorizationViewBuilder = (_) => const Text('隔离授权页面');
    SharedPreferences.setMockInitialValues({});
    await Storage.init();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/url_launcher'),
            (_) async => true);
  });
  tearDown(() {
    WebLoginPage.authorizationViewBuilder = null;
    WebLoginPage.browserLauncher = null;
    UserAvatar.transportFactory = null;
  });
  for (final isAgent in [false, true]) {
    for (final type in [1, 2]) {
      testWidgets(
          'web login claims once and preserves role $isAgent provider $type',
          (tester) async {
        var ready = false;
        Object? result;
        final adapter = Adapter((o) {
          if (o.path.endsWith('/app-login'))
            return jsonResponse({
              'taskId': 'id',
              'claimSecret': 'secret',
              'expiresIn': 300,
              'url': 'https://example.com/authorize'
            });
          if (o.path.endsWith('/status'))
            return jsonResponse({'status': ready ? 'ready' : 'pending'});
          if (o.path.endsWith('/claim'))
            return jsonResponse(
                {'accessToken': 'fixture', 'tokenType': 'Bearer'});
          return jsonResponse({});
        });
        ApiClient.instance.testingTransport.httpClientAdapter = adapter;
        await tester.pumpWidget(MaterialApp(
            home: Builder(
                builder: (context) => TextButton(
                    onPressed: () async {
                      result = await Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) =>
                                  WebLoginPage(isAgent: isAgent, type: type)));
                    },
                    child: const Text('start')))));
        await tester.tap(find.text('start'));
        await tester.pumpAndSettle();
        expect(find.text('隔离授权页面'), findsOneWidget);
        expect(adapter.requests.first.data, {
          'role': isAgent ? 'agent' : 'dev',
          'provider': type == 1 ? 'qq' : 'wx'
        });
        ready = true;
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(result, {'success': true, 'token': 'Bearer fixture'});
        final claim =
            adapter.requests.where((r) => r.path.endsWith('/claim')).single;
        expect(claim.method, 'POST');
        expect(claim.queryParameters, isEmpty);
        expect(claim.data['claimSecret'], 'secret');
        expect(claim.data['role'], isAgent ? 'agent' : 'dev');
        expect(
            adapter.requests.where((r) => r.path.endsWith('/cancel')), isEmpty);
      });
    }
  }
  testWidgets(
      'external browser failure retries same task and resume never relaunches',
      (tester) async {
    WebLoginPage.authorizationViewBuilder = null;
    var launches = 0;
    var ready = false;
    WebLoginPage.browserLauncher = (uri) async {
      expect(uri.toString(), 'https://example.com/authorize');
      launches++;
      return launches > 1;
    };
    final adapter = Adapter((o) {
      if (o.path.endsWith('/app-login'))
        return jsonResponse({
          'taskId': 'id',
          'claimSecret': 'secret',
          'expiresIn': 300,
          'url': 'https://example.com/authorize'
        });
      if (o.path.endsWith('/claim'))
        return jsonResponse({'accessToken': 'fixture'});
      return jsonResponse({'status': ready ? 'ready' : 'pending'});
    });
    ApiClient.instance.testingTransport.httpClientAdapter = adapter;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        const WebLoginPage(isAgent: true, type: 1))),
                child: const Text('start')))));
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
    expect(find.text('浏览器打开失败，请重试'), findsOneWidget);
    await tester.tap(find.text('重新打开浏览器'));
    await tester.pumpAndSettle();
    expect(launches, 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    ready = true;
    await tester.pump(const Duration(seconds: 3));
    expect(adapter.requests.where((r) => r.path.endsWith('/claim')), isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(launches, 2);
    expect(
        adapter.requests.where((r) => r.path.endsWith('/app-login')).length, 1);
    expect(adapter.requests.where((r) => r.path.endsWith('/claim')).length, 1);
  });

  testWidgets(
      'restored task stays in app without creating or launching authorization',
      (tester) async {
    WebLoginPage.authorizationViewBuilder = null;
    var launches = 0;
    WebLoginPage.browserLauncher = (_) async {
      launches++;
      return true;
    };
    await PendingWebLogin.save({
      'taskId': 'saved',
      'claimSecret': 'secret',
      'url': 'https://example.com/authorize'
    }, true, 2, DateTime.now().add(const Duration(minutes: 5)));
    final adapter = Adapter((o) => jsonResponse({'status': 'pending'}));
    ApiClient.instance.testingTransport.httpClientAdapter = adapter;
    await tester.pumpWidget(
        const MaterialApp(home: WebLoginPage(isAgent: true, type: 2)));
    await tester.pumpAndSettle();
    expect(launches, 0);
    expect(adapter.requests.single.path, endsWith('/status'));
    expect(adapter.requests.single.data['taskId'], 'saved');
    expect(adapter.requests.single.data['role'], 'agent');
    await tester.pumpWidget(const SizedBox());
    expect(PendingWebLogin.read(), isNotNull);
  });

  testWidgets('back cancels pending task without claiming', (tester) async {
    final adapter = Adapter((o) => jsonResponse(o.path.endsWith('/app-login')
        ? {
            'taskId': 'id',
            'claimSecret': 'secret',
            'expiresIn': 300,
            'url': 'https://example.com/authorize'
          }
        : {'status': 'pending'}));
    ApiClient.instance.testingTransport.httpClientAdapter = adapter;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        const WebLoginPage(isAgent: false, type: 1))),
                child: const Text('start authorization')))));
    await tester.tap(find.text('start authorization'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(adapter.requests.where((r) => r.path.endsWith('/cancel')).length, 1);
    expect(adapter.requests.where((r) => r.path.endsWith('/claim')), isEmpty);
  });
  testWidgets('unbound tasks offer return instead of endless waiting',
      (tester) async {
    final adapter = Adapter((o) => jsonResponse(o.path.endsWith('/app-login')
        ? {
            'taskId': 'id',
            'claimSecret': 'secret',
            'expiresIn': 300,
            'url': 'https://example.com/authorize'
          }
        : {'status': 'needs_binding', 'message': '请先绑定账户'}));
    ApiClient.instance.testingTransport.httpClientAdapter = adapter;
    await tester.pumpWidget(
        const MaterialApp(home: WebLoginPage(isAgent: false, type: 2)));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('请先绑定账户'), findsOneWidget);
    expect(find.text('返回登录页'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
  });
  testWidgets('private avatar carries authentication and reloads after upload',
      (tester) async {
    final bytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aX1cAAAAASUVORK5CYII=');
    final adapter = Adapter((o) => ResponseBody.fromBytes(bytes, 200, headers: {
          'content-type': ['image/png']
        }));
    UserAvatar.transportFactory = () => Dio()..httpClientAdapter = adapter;
    final auth = AuthProvider();
    await auth.setToken('fixture', isAgent: false);
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: auth, child: const MaterialApp(home: UserAvatar())));
    await tester.pumpAndSettle();
    expect(
        adapter.requests.single.headers['DEV-Authorization'], 'Bearer fixture');
    expect(
        adapter.requests.single.path, endsWith('/api/developer/center/avatar'));
    expect(adapter.requests.single.followRedirects, isFalse);
    auth.refreshAvatar();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(adapter.requests.length, 2);
    await tester.pumpWidget(const SizedBox());
    auth.dispose();
  });
}
