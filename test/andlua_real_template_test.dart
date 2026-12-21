import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 用替换后的新 andlua 模板（含「喵咕云验证/」外层目录）真实跑一次 AndLua 注入，
/// 验证：外层目录被拍平、配置写进 main.lua、ok() 块正确内联用户代码、res 保留。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('andlua_real');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  test('andlua：新模板 喵咕云验证 注入，config 与用户代码进入 main.lua', () async {
    const userCode = '''
gg.alert("MY-ANDLUA-USER-123")
print("hello from user")
''';
    final r = DockingResult(
      injectionType: 'andlua',
      appId: 1504,
      appKey: '3457425664809737',
      appName: '测试',
      version: '1.0.0',
      noticeId: 11,
      shopId: 12,
      userCode: userCode,
    );

    final path = await TemplateInjector.generate(r, 'andlua', logger: (_) {});
    final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
    final names = archive.where((f) => f.isFile).map((f) => f.name).toList();
    // ignore: avoid_print
    print('>>> AndLua 新模板输出文件:');
    for (final n in names) {
      // ignore: avoid_print
      print('    - $n');
    }

    // 断言：不残留 喵咕云验证/ 外层目录，已拍平
    expect(names.any((n) => n.startsWith('喵咕云验证/')), isFalse,
        reason: '新模板外层目录 喵咕云验证/ 应被拍平到根');
    expect(names.contains('main.lua'), isTrue, reason: '应包含 main.lua');
    expect(names.any((n) => n.startsWith('res/')), isTrue,
        reason: 'res 资源应保留');

    final mainFile =
        archive.firstWhere((f) => f.isFile && f.name == 'main.lua');
    final mainSrc = String.fromCharCodes(mainFile.content as List<int>);
    // 配置已写入
    expect(mainSrc.contains('dh.APPID ="1504"'), isTrue,
        reason: 'appId 应写入 main.lua');
    expect(mainSrc.contains('dh.APP_KEY = "3457425664809737"'), isTrue,
        reason: 'appKey 应写入 main.lua');
    expect(mainSrc.contains('local shopId ="12"'), isTrue,
        reason: 'shopId 应写入 main.lua');
    // 用户代码已内联进 ok() 块，且不残留模板示例锚点
    expect(mainSrc.contains('MY-ANDLUA-USER-123'), isTrue,
        reason: '用户代码应内联进 ok() 块');
    expect(mainSrc.contains('-- 这里替换你的源码'), isFalse,
        reason: '模板示例代码锚点应被用户代码替换');
  });
}