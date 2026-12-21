import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cookieweb_app/core/storage/storage.dart';
import 'package:cookieweb_app/core/network/api.dart';
import 'package:cookieweb_app/core/network/api_client.dart';

class RecordingAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool timeout = false;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream,
      Future<void>? cancel) async {
    requests.add(options);
    if (timeout)
      throw DioException(
          requestOptions: options, type: DioExceptionType.receiveTimeout);
    return ResponseBody.fromString(jsonEncode({'code': 1, 'data': []}), 200,
        headers: {
          Headers.contentTypeHeader: ['application/json']
        });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecordingAdapter adapter;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Storage.init();
    adapter = RecordingAdapter();
    ApiClient.instance.testingTransport.httpClientAdapter = adapter;
  });
  test('developer login uses JSON POST without password in URL', () async {
    await Api.login({'username': 'fixture', 'password': 'test-only'});
    final req = adapter.requests.single;
    expect(req.method, 'POST');
    expect(req.uri.path, '/api/developer/center/login');
    expect(req.queryParameters, isEmpty);
    expect(req.data['password'], 'test-only');
  });
  test('single import has one developer prefix', () async {
    // Exercise the declaration through its public request contract below.
    await Api.importCards({'appId': 1});
    expect(adapter.requests.single.uri.path,
        '/api/developer/single/import/custom');
  });
  test('selected user logout never calls bulk logout', () async {
    await Api.vipUserLogout({'appId': 7, 'userId': 12});
    expect(adapter.requests.single.method, 'DELETE');
    expect(adapter.requests.single.uri.path, '/api/developer/user/logout/7/12');
  });
  test('level deletion uses DELETE and app ownership parameter', () async {
    await Api.deleteVipUserLevel('3', '7');
    expect(adapter.requests.single.method, 'DELETE');
    expect(adapter.requests.single.queryParameters['appId'], '7');
  });
  test('time update preserves explicit selected scope and add direction',
      () async {
    await Api.vipUserAddTime({
      'appId': 7,
      'ids': [12],
      'doCondition': 2,
      'doType': 0,
      'doTime': 60
    });
    expect(adapter.requests.single.data, {
      'appId': 7,
      'ids': [12],
      'doCondition': 2,
      'doType': 0,
      'doTime': 60
    });
  });
  test('receive timeout never replays write or legacy GET mutation', () async {
    adapter.timeout = true;
    await expectLater(
        Api.vipUserAddTime({'appId': 7}), throwsA(isA<ApiException>()));
    expect(adapter.requests.length, 1);
    adapter.requests.clear();
    await expectLater(
        Api.applyWithdrawal({'money': 1}), throwsA(isA<ApiException>()));
    expect(adapter.requests.length, 1);
  });
  test('shop settings and prices address selected app', () async {
    await Api.getShopGoods({'appId': 7});
    await Api.getShopGoodsPrice({'appId': 7});
    expect(adapter.requests.map((r) => r.uri.path),
        ['/api/developer/shop/goods/7', '/api/developer/shop/goods-price/7']);
  });
  test('repository audit targets actual POST route', () async {
    await Api.approveRepositoryAudit(9);
    expect(adapter.requests.single.method, 'POST');
    expect(adapter.requests.single.uri.path,
        '/api/developer/repository/audit-logs/9/approve');
  });
}
