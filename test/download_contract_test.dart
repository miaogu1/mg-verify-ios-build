import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cookieweb_app/core/storage/storage.dart';
import 'package:cookieweb_app/core/constants.dart';
import 'package:cookieweb_app/services/file_downloader.dart';

class DownloadAdapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  bool failure = false;
  bool jsonAttachment = false;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream,
      Future<void>? cancel) async {
    calls.add(options);
    if (jsonAttachment) return ResponseBody.fromString('{"customer":"file"}',200,
      headers: {'content-type':['application/json'], 'content-disposition':['attachment; filename="data.json"']});
    if (calls.length == 1)
      return ResponseBody.fromString(
          jsonEncode(failure
              ? {'code': -1, 'msg': '文件不存在'}
              : {
                  'code': 1,
                  'data': 'https://storage.example.test/file.zip?signature=test'
                }),
          200,
          headers: {
            'content-type': ['application/json']
          });
    return ResponseBody.fromBytes([80, 75, 3, 4, 1, 2, 3], 200,
        headers: {
          'content-type': ['application/zip'],
          'content-length': ['7']
        });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late DownloadAdapter adapter;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('download-contract-');
    SharedPreferences.setMockInitialValues(
        {AppConstants.tokenKey: 'fixture-token'});
    await Storage.init();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('cookieweb_save'), (_) async => dir.path);
    adapter = DownloadAdapter();
    FileDownloader.testingTransport = Dio()..httpClientAdapter = adapter;
  });
  tearDown(() async {
    FileDownloader.testingTransport = null;
    await dir.delete(recursive: true);
  });
  test(
      'cloud URL envelope becomes bytes without forwarding platform credential',
      () async {
    final path =
        await FileDownloader.downloadFile('/center/7', 'test', 'file.zip');
    expect(await File(path).readAsBytes(), [80, 75, 3, 4, 1, 2, 3]);
    expect(adapter.calls.first.headers['DEV-Authorization'],
        'Bearer fixture-token');
    expect(adapter.calls.last.headers.containsKey('DEV-Authorization'), false);
  });
  test('HTTP 200 business failure never replaces existing file', () async {
    adapter.failure = true;
    final previous = File('${dir.path}/file.zip');
    await previous.writeAsString('previous');
    await expectLater(
        FileDownloader.downloadFile('/center/7', 'test', 'file.zip'),
        throwsException);
    expect(await previous.readAsString(), 'previous');
    expect(dir.listSync().length, 1);
  });
  test('JSON attachment is a file, not a signed URL envelope', () async {
    adapter.jsonAttachment = true;
    final path = await FileDownloader.downloadFile('/center/7','test','data.json');
    expect(await File(path).readAsString(), '{"customer":"file"}');
    expect(adapter.calls.length,1);
  });
  test('filename traversal rejected' , () async {
    await expectLater(
        FileDownloader.downloadFile('/center/7', 'test', '../file.zip'),
        throwsArgumentError);
    expect(adapter.calls, isEmpty);
  });
}
