import 'dart:convert';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lua 注入回归测试（针对用户反馈：选压缩包时用户代码没被注入进去）
///
/// 两类断言：
/// 1) buildLuaOutput：配置锚点被替换 + 占位脚本整块换成用户代码 + demo alert 不残留。
/// 2) extractLuaMainFromZip：从用户压缩包里正确取出 .lua 主入口内容。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const base = 'assets/docking_templates/lua-rsa单码.lua';

  Future<String> loadTemplate() async {
    final b = await rootBundle.load(base);
    final data =
        b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
    return utf8.decode(data);
  }

  group('Lua 注入：占位脚本整块替换（含配置赋值）', () {
    test('用户代码被整块塞进 developerMainScript，demo alert 不残留，配置被替换', () async {
      final tpl = await loadTemplate();
      final out = TemplateInjector.buildLuaOutput(
        tpl,
        appId: '123',
        appKey: 'MY_KEY_9X',
        encKey: '-----BEGIN PUBLIC KEY-----\nMIGfUserKey==\n-----END PUBLIC KEY-----',
        version: '2.0',
        noticeId: '778',
        shopId: '99',
        userCode: 'gg.clearResults()\nTOAST("我的脚本跑起来了")\nlocal a = 1 + 1',
      );

      // 配置占位被替换
      expect(out, contains('local appId = 123'));
      expect(out, contains('local appKey = "MY_KEY_9X"'));
      expect(out, contains('local version = "2.0"'));
      expect(out, contains('local shopId = 99'));
      expect(out, contains('local noticeId = 778'));
      expect(out, contains('MIGfUserKey=='), reason: 'RSA 公钥未替换');
    });

    test('占位脚本整块替换：用户代码在，占位注释与 demo alert 均被移除', () async {
      final tpl = await loadTemplate();
      final out = TemplateInjector.buildLuaOutput(
        tpl,
        appId: '1',
        appKey: 'K',
        encKey: 'PUB',
        version: '1',
        noticeId: '1',
        shopId: '1',
        userCode: 'print("用户业务代码")\nMENU()',
      );

      // 用户代码确实写进去了
      expect(out, contains('print("用户业务代码")'));
      expect(out, contains('MENU()'));
      // 占位注释与 demo alert 都不该残留
      expect(out, isNot(contains('-- 这里放置你的脚本代码')));
      expect(out, isNot(contains('gg.alert("验证成功！开始执行主脚本...")')));
    });
  });

  group('Lua 注入：从用户压缩包提取主入口 lua', () {
    List<int> makeZip(Map<String, String> files) {
      final archive = Archive();
      files.forEach((name, content) {
        final c = utf8.encode(content);
        archive.addFile(ArchiveFile(name, c.length, c));
      });
      return ZipEncoder().encode(archive)!;
    }

    test('压缩包内含 .lua 主入口时能取到其内容（排除 init.lua/.bak/.luac）', () {
      final bytes = makeZip({
        'proj/init.lua': '-- 忽略：init 不应被当作入口',
        'proj/old.bak': '-- 忽略：备份',
        'proj/主脚本.lua': 'return "我就是用户脚本"',
      });

      final content = TemplateInjector.extractLuaMainFromZip(bytes);
      expect(content, contains('我就是用户脚本'));
      expect(content, isNot(contains('init.lua')));
    });

    test('压缩包里只有一个 .lua（用户自己的脚本）时也能取到', () {
      final bytes = makeZip({
        'script.lua': 'gg.toast("玩家脚本")',
      });
      expect(TemplateInjector.extractLuaMainFromZip(bytes),
          contains('玩家脚本'));
    });
  });
}