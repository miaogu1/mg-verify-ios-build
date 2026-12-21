import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 心跳自动配置验证：一键对接注入时，模板心跳应被后台安全配置的
/// heartTime(秒) 覆盖；毫秒类模板自动 ×1000；未命中写法则保持模板原样。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('hb_verify');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  DockingResult baseGame({int heart = 15, int heartCount = 5, int heartExtentTime = 5}) =>
      DockingResult(
        injectionType: 'x',
        appId: 1508,
        appKey: 'test-key',
        version: '1.0.0',
        noticeId: 11,
        shopId: 12,
        heartTime: heart,
        heartCount: heartCount,
        heartExtentTime: heartExtentTime,
      );

  String readZip(String path, bool Function(String) pick) {
    final bytes = File(path).readAsBytesSync();
    final archive = ZipDecoder().decodeBytes(bytes);
    final f = archive.firstWhere((f) => f.isFile && pick(f.name));
    return String.fromCharCodes(f.content as List<int>);
  }

  test('lua 心跳毫秒类 ×1000（10s → 10000ms）', () async {
    final path =
        await TemplateInjector.generate(baseGame(heart: 10), 'lua');
    final text = File(path).readAsStringSync();
    expect(text.contains('local HEART_INTERVAL = 10000'), isTrue,
        reason: 'Lua 心跳应为后台 10 秒 ×1000');
    expect(text.contains('local HEART_RETRY_LIMIT = 5'), isTrue,
        reason: 'Lua 心跳失败次数上限应注入为 5');
  });

  test('h5 心跳毫秒类 ×1000（20s → 20000ms）', () async {
    final r = baseGame(heart: 20);
    r.h5RedirectUrl = 'https://example.com/biz';
    final path = await TemplateInjector.generate(r, 'h5');
    final text = File(path).readAsStringSync();
    expect(text.contains('heartTime: 20000'), isTrue,
        reason: 'H5 心跳应为后台 20 秒 ×1000');
    expect(text.contains('heartErrorCount: 5'), isTrue,
        reason: 'H5 心跳失败次数上限应注入为 5');
  });

  test('h5 登录成功后不留「授权验证成功」界面，直接跳转业务链接', () async {
    final r = baseGame(heart: 30);
    r.h5RedirectUrl = 'https://example.com/biz';
    final path = await TemplateInjector.generate(r, 'h5');
    final text = File(path).readAsStringSync();
    expect(text.contains('授权验证成功'), isFalse,
        reason: '不应残留「授权验证成功」停留界面');
    expect(text.contains('showModal("授权验证成功"'), isFalse,
        reason: '不应残留授权成功弹窗');
    expect(text.contains('window.location.href = "https://example.com/biz"'),
        isTrue,
        reason: '登录成功后应直接 `window.location.href` 跳转到业务链接');
    // 授权成功块内不应再通过 window.open 新窗口打开，改为原地 location.href 跳转。
    // （模板自带的「发现新版本」更新弹窗会用到 window.open，属正常，不做全局否定）
    expect(text.contains('授权通过 · 心跳运行中'), isTrue,
        reason: '心跳状态文案应保留');
    // 仍应保留真正的方法定义（showModal 为通用弹窗工具，只去掉授权成功那一次调用）
    expect(text.contains('showModal('), isTrue,
        reason: '通用弹窗方法应保留供其它提示使用');
  });

  test('andlua 心跳毫秒类 ×1000（30s → 30000ms）', () async {
    final path = await TemplateInjector.generate(baseGame(heart: 30), 'andlua');
    final text = readZip(path, (n) => n.endsWith('main.lua'));
    expect(text.contains('local heartTime = 30000'), isTrue,
        reason: 'AndLua 心跳应为后台 30 秒 ×1000');
    expect(text.contains('local heartErrorCount = 5'), isTrue,
        reason: 'AndLua 心跳失败次数上限应注入为 5');
  });

  test('andlua 压缩包(.zip/.alp)：用户主程序内联进验证 main.lua，其余文件全保留', () async {
    // 用户完整 AndLua 工程：根 main.lua（入口）+ game 子目录业务脚本 + init.lua
    final userZip = Archive()
      ..addFile(ArchiveFile('main.lua', 'gameStart()'.codeUnits.length,
          'gameStart()'.codeUnits))
      ..addFile(ArchiveFile('game/hen.lua', 'hen=true'.codeUnits.length,
          'hen=true'.codeUnits))
      ..addFile(ArchiveFile('game/gm.lua', 'gm=1'.codeUnits.length,
          'gm=1'.codeUnits))
      ..addFile(ArchiveFile('init.lua', 'appname="MyApp"'.codeUnits.length,
          'appname="MyApp"'.codeUnits));
    final zipped = ZipEncoder().encode(userZip)!;
    final tmpPath =
        '${Directory.systemTemp.path}/andlua_user_${DateTime.now().millisecondsSinceEpoch}.alp';
    File(tmpPath).writeAsBytesSync(zipped, flush: true); // 用 .alp 后缀验证

    final r = baseGame(heart: 30)
      ..userCode = '' // 压缩包场景：userCode 为空
      ..userCodePath = tmpPath
      ..userCodeIsZip = true;

    final outPath = await TemplateInjector.generate(r, 'andlua');
    final bytes = File(outPath).readAsBytesSync();
    final archive = ZipDecoder().decodeBytes(bytes);

    String read(String name) {
      final f = archive.firstWhere((f) => f.isFile && f.name == name);
      return String.fromCharCodes(f.content as List<int>);
    }

    // 1) 根入口 main.lua 是验证程序，用户主程序直接内联进 ok() 登录成功块
    final mainLua = read('main.lua');
    expect(mainLua.contains('local heartTime = 30000'), isTrue,
        reason: '验证程序心跳应为后台 30 秒 ×1000');
    expect(mainLua.contains('gameStart()'), isTrue,
        reason: '用户主程序代码应内联进 ok() 登录成功块');
    expect(mainLua.contains('-- 你的代码写在下方即可'), isFalse,
        reason: '模板示例占位注释不应残留');
    expect(mainLua.contains('-- 这里替换你的源码'), isFalse,
        reason: '模板源码占位注释不应残留');
    expect(mainLua.contains('activity.setContentView(testView)'), isFalse,
        reason: '不应再切换到“我在测试”示例界面');
    expect(mainLua.contains('dh.APPID ="1508"'), isTrue,
        reason: '应用编号应写入验证程序');
    // 不新造 user_main.lua 文件，不引入 dofile 勾子
    expect(archive.any((f) => f.isFile && f.name == 'user_main.lua'), isFalse,
        reason: '不应生成多余的 user_main.lua 文件');

    // 2) 用户完整工程其余文件被保留
    expect(read('game/hen.lua').contains('hen=true'), isTrue,
        reason: '用户子目录业务文件应原样保留');
    expect(read('game/gm.lua').contains('gm=1'), isTrue,
        reason: '用户子目录业务文件应原样保留');
    expect(read('init.lua').contains('appname="MyApp"'), isTrue,
        reason: '用户自己的 init.lua（应用身份）应被保留');
    expect(archive.any((f) => f.isFile && f.name == 'dh.lua'), isTrue,
        reason: '验证工程应包含 dh.lua');
  });

  test('andlua 无根 main（仅子目录脚本）：子目录入口内联，业务文件全保留', () async {
    final userZip = Archive()
      ..addFile(ArchiveFile('game/hen.lua', 'hen=true'.codeUnits.length,
          'hen=true'.codeUnits))
      ..addFile(ArchiveFile('game/gm.lua', 'gm=1'.codeUnits.length,
          'gm=1'.codeUnits));
    final zipped = ZipEncoder().encode(userZip)!;
    final tmpPath =
        '${Directory.systemTemp.path}/andlua_sub_${DateTime.now().millisecondsSinceEpoch}.zip';
    File(tmpPath).writeAsBytesSync(zipped, flush: true);

    final r = baseGame(heart: 30)
      ..userCode = ''
      ..userCodePath = tmpPath
      ..userCodeIsZip = true;

    final outPath = await TemplateInjector.generate(r, 'andlua');
    final archive =
        ZipDecoder().decodeBytes(File(outPath).readAsBytesSync());
    // debug: 输出包内容
    // ignore: avoid_print
    print('DEBUG archive: ${archive.where((f) => f.isFile).map((f) => f.name).toList()}');
    String read(String name) {
      final f = archive.firstWhere((f) => f.isFile && f.name == name);
      return String.fromCharCodes(f.content as List<int>);
    }

    expect(read('main.lua').contains('hen=true'), isTrue,
        reason: '子目录入口 .lua 内容应内联进 ok() 登录成功块');
    expect(read('main.lua').contains('-- 你的代码写在下方即可'), isFalse,
        reason: '示例占位注释不应残留');
    expect(read('game/hen.lua').contains('hen=true'), isTrue,
        reason: '子目录入口原文件应保留');
    expect(read('game/gm.lua').contains('gm=1'), isTrue,
        reason: '子目录业务文件应保留');
    expect(archive.any((f) => f.isFile && f.name == 'user_main.lua'), isFalse,
        reason: '不应生成多余的 user_main.lua 文件');
  });

  test('java(aide) 心跳毫秒类 ×1000（30s → 30000ms）', () async {
    final path =
        await TemplateInjector.generate(baseGame(heart: 30), 'java_aide');
    final text = readZip(path, (n) => n.endsWith('MainActivity.java'));
    expect(text.contains('public static int heartTime = 30000;'), isTrue,
        reason: 'Java 心跳应为后台 30 秒 ×1000');
    expect(text.contains('public static int heartErrorCount = 5;'), isTrue,
        reason: 'Java 心跳失败次数上限应注入为 5');
  });

  test('自定义心跳失败次数/延时恢复：后台配置值注入各模板失败次数锚点', () async {
    final r = baseGame(heart: 40, heartCount: 8, heartExtentTime: 6);

    // Lua 单文件
    final luaText = File(
            await TemplateInjector.generate(r, 'lua'))
        .readAsStringSync();
    expect(luaText.contains('local HEART_RETRY_LIMIT = 8'), isTrue,
        reason: 'Lua 失败次数应为后台配置 8');

    // AndLua
    final andLua = readZip(
        await TemplateInjector.generate(baseGame(heart: 40, heartCount: 8, heartExtentTime: 6),
            'andlua'),
        (n) => n.endsWith('main.lua'));
    expect(andLua.contains('local heartErrorCount = 8'), isTrue,
        reason: 'AndLua 失败次数应为后台配置 8');

    // DockingResult 序列化应携带三项心跳配置
    final snap = baseGame(heart: 40, heartCount: 8, heartExtentTime: 6)
        .toSnapshot();
    final restored = DockingResult.fromSnapshot(snap);
    expect(restored.heartTime, 40);
    expect(restored.heartCount, 8);
    expect(restored.heartExtentTime, 6);
  });
}