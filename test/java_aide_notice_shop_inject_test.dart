import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 复现验证：java_aide 对接时，公告变量(noticeId)与店铺地址变量(shopId)
/// 必须被替换成后台下发的真实编号，不能停留在模板默认值(4/9)。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('java_ns');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  /// 读取输出工程 zip 内的 MainActivity.java 源码。
  String readMainActivity(Archive a) {
    final f = a.files.firstWhere((x) =>
        x.isFile && x.name.endsWith('load/tencent/lib/MainActivity.java'));
    return String.fromCharCodes(f.content as List<int>);
  }

  test('java_aide 模板注入：noticeId/shopId 应被替换为后台真实编号', () async {
    const fixture = 'test/fixtures/user_new_project.zip';
    final r = DockingResult(
      injectionType: 'java_aide',
      appId: 1504,
      appKey: '5002335207903410',
      appName: '测试',
      version: '1.0.0',
      noticeId: 888,
      shopId: 666,
      userCode: '',
      userCodePath: fixture,
      userCodeIsZip: true,
    );
    final path = await TemplateInjector.generate(r, 'java_aide', logger: (_) {});
    final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
    final src = readMainActivity(archive);

    expect(src.contains('public static int noticeId = 888;'), isTrue,
        reason: '公告变量未替换，仍停留在模板默认值。当前片段:\n'
            '${src.contains("noticeId") ? src.split("\n").where((l) => l.contains("noticeId")).join("\n") : "无 noticeId"}');
    expect(src.contains('public static int shopId = 666;'), isTrue,
        reason: '店铺地址变量未替换。当前片段:\n'
            '${src.split("\n").where((l) => l.contains("shopId")).join("\n")}');
    expect(src.contains('noticeId = 4;'), isFalse,
        reason: '仍含模板默认公告值 4');
    expect(src.contains('shopId = 9;'), isFalse,
        reason: '仍含模板默认店铺值 9');
  });
}