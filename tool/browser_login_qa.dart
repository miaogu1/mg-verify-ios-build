import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:cookieweb_app/core/storage/storage.dart';
import 'package:cookieweb_app/core/network/api_client.dart';
import 'package:cookieweb_app/pages/login/web_login_page.dart';
import 'package:cookieweb_app/services/pending_web_login.dart';

// Isolated emulator fixture; never part of the production main.dart entry.
bool authorized = false;

class Fixture implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
      RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    final data = o.path.endsWith('/app-login')
        ? {
            'taskId': 'qa-task',
            'claimSecret': 'qa-local-only',
            'expiresIn': 300,
            'url': 'http://127.0.0.1:18765/authorize'
          }
        : o.path.endsWith('/claim')
            ? {'accessToken': 'qa-token', 'tokenType': 'Bearer'}
            : {'status': authorized ? 'ready' : 'pending'};
    return ResponseBody.fromString(jsonEncode({'code': 1, 'data': data}), 200,
        headers: {
          'content-type': ['application/json']
        });
  }

  @override
  void close({bool force = false}) {}
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Storage.init();
  await PendingWebLogin.clear();
  ApiClient.instance.testingTransport.httpClientAdapter = Fixture();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 18765);
  server.listen((r) async {
    if (r.uri.path == '/complete') authorized = true;
    r.response.headers.contentType = ContentType.html;
    r.response.write(
        '<meta name="viewport" content="width=device-width,initial-scale=1"><h1>隔离浏览器授权验收</h1>' +
            (authorized
                ? '<a href="yzwendan://qqlogin">返回 APP</a>'
                : '<a href="/complete">模拟授权完成</a>'));
    await r.response.close();
  });
  runApp(MaterialApp(
      home: Builder(
          builder: (context) => Scaffold(
              appBar: AppBar(title: const Text('浏览器回跳隔离验收')),
              body: Center(
                  child: ElevatedButton(
                      child: const Text('开始授权'),
                      onPressed: () async {
                        authorized = false;
                        final result = await Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const WebLoginPage(
                                    isAgent: false, type: 1)));
                        if (context.mounted &&
                            result is Map &&
                            result['success'] == true) {
                          showDialog(
                              context: context,
                              builder: (_) => const AlertDialog(
                                  title: Text('登录成功'),
                                  content: Text('已领取同一个授权任务')));
                        }
                      }))))));
}
