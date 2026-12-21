import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cookieweb_app/core/storage/storage.dart';
import 'package:cookieweb_app/core/network/api_client.dart';
import 'package:cookieweb_app/pages/member/vip_user_page.dart';
import 'package:cookieweb_app/providers/theme_provider.dart';

class MemberAdapter implements HttpClientAdapter {
  final writes = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(RequestOptions req, Stream<Uint8List>? stream,
      Future<void>? cancel) async {
    if (req.method == 'POST') writes.add(req);
    return ResponseBody.fromString(
        jsonEncode({
          'code': 1,
          'data': req.method == 'GET'
              ? [
                  {'id': 12, 'username': 'fixture-user'}
                ]
              : null
        }),
        200,
        headers: {
          'content-type': ['application/json']
        });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final toolbar in [false, true]) {
    for (final adding in [true, false]) {
      testWidgets(
          '${toolbar ? 'toolbar' : 'row'} ${adding ? 'add' : 'subtract'} only selected user',
          (tester) async {
        SharedPreferences.setMockInitialValues({});
        await Storage.init();
        final adapter = MemberAdapter();
        ApiClient.instance.testingTransport.httpClientAdapter = adapter;
        await tester.pumpWidget(ChangeNotifierProvider.value(
            value: ThemeProvider.instance,
            child: MaterialApp(
              onGenerateRoute: (_) => MaterialPageRoute(
                  settings: const RouteSettings(arguments: {'appId': 7}),
                  builder: (_) => const VipUserPage()),
            )));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester
            .tap(toolbar ? find.text('加时/减时').first : find.text('加时/减时').last);
        await tester.pumpAndSettle();
        if (toolbar) {
          await tester.tap(find.text('fixture-user').last);
          await tester.pumpAndSettle();
        }
        await tester.enterText(find.byType(TextField), '60');
        await tester.tap(find.widgetWithText(TextButton, adding ? '加时' : '减时'));
        await tester.pumpAndSettle();
        expect(adapter.writes.length, 1);
        final body = adapter.writes.single.data as Map;
        expect(body['doType'], adding ? 0 : 1);
        expect(body['doCondition'], 2);
        expect(body['ids'], [12]);
        expect(body['appId'], '7');
        expect(tester.takeException(), isNull);
      });
    }
  }
}
