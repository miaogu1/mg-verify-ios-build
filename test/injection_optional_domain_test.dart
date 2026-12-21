import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 端到端「每个模板类型各真实生成一次」：走 TemplateInjector.generate，
/// 确认 10 个模板类型（apk 需原生环境，跳过）都能成功生成、配置被注入、
/// 用户代码/入口被接入。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('all_types');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  const sampleDhKey =
      '308202293082011b06092a864886f70d0103013082010c0282010100ffffffffffffffffffffffff'
      'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff';

  /// 读取生成产物全文：zip 则拼合全部条目文本，单文件则直读文本。
  void verifySource(String source) {
    expect(source, isNot(contains('yz.blyfw.cn')));
    expect(source, isNot(contains('ops.new-cdn.com')));
    expect(source, contains('fixture.example.test:18443'));
    expect(
        RegExp(r'(?:shopId|noticeId|SHOP_ID|NOTICE_ID)\s*[:=]\s*[,;]')
            .hasMatch(source),
        false);
  }

  String allText(String outPath) {
    expect(File(outPath).existsSync(), isTrue, reason: '产物应存在: $outPath');
    final raw = File(outPath).readAsBytesSync();
    // 单文件（lua / h5）直接当文本
    if (!outPath.toLowerCase().endsWith('.zip')) {
      final source = utf8.decode(raw);
      verifySource(source);
      return source;
    }
    final archive = ZipDecoder().decodeBytes(raw);
    final sb = StringBuffer();
    for (final f in archive.where((f) => f.isFile)) {
      try {
        sb.writeln('===== ${f.name} =====');
        sb.writeln(utf8.decode(f.content as List<int>));
      } catch (_) {
        // 二进制（jar/so/字体等）跳过逐字检查，不影响。
      }
    }
    verifySource(sb.toString());
    return sb.toString();
  }

  DockingResult base({String type = ''}) => DockingResult(
        injectionType: type,
        appId: 1504,
        appKey: '3457425664809737',
        appName: '测试',
        version: '1.2.3',
        noticeId: 0,
        shopId: 0,
        serverUrl: 'https://fixture.example.test:18443',
        heartTime: 15,
        heartCount: 3,
      );

  test('Java AndroidStudio(DH)：完整工程注入', () async {
    final r = base(type: 'java')
      ..userCodePath = 'test/fixtures/user_new_project.zip'
      ..userCodeIsZip = true
      ..encryptKey = sampleDhKey;
    final text =
        allText(await TemplateInjector.generate(r, 'java', logger: (_) {}));
    expect(text, contains('APPID = 1504'), reason: 'java 应注入 appId');
    expect(text, contains('Start(this)'), reason: 'java 应在 onCreate 注入验证启动');
    expect(text, contains('load/tencent/lib/DhNetworkUtils.java'),
        reason: 'java 应并入 DH 网络工具');
  });

  test('Java AIDE(DH)：完整工程注入', () async {
    final r = base(type: 'java_aide')
      ..userCodePath = 'test/fixtures/user_new_project.zip'
      ..userCodeIsZip = true
      ..appKey = '5002335207903410'
      ..encryptKey = sampleDhKey;
    final text = allText(
        await TemplateInjector.generate(r, 'java_aide', logger: (_) {}));
    expect(text, contains('APPID = 1504'), reason: 'java_aide 应注入 appId');
    // java_aide 走 DH：DH 公钥写入 SERVER_PUBLIC_KEY_HEX，模板 IS_DH/双模式开关保留，
    // 且不得把 DH 公钥错填进 RC4 的 ENCRYPT_KEY 位（避免"两套密钥"观感）。
    expect(text, contains('SERVER_PUBLIC_KEY_HEX'),
        reason: 'java_aide 应写入 DH 公钥位置');
    expect(text, contains('IS_DH = true'), reason: 'java_aide 保持模板 DH 模式开关');
    expect(text, isNot(contains('ENCRYPT_KEY = "308202')),
        reason: '不可把 DH 公钥错填进 RC4 的 ENCRYPT_KEY');
  });

  test('Lua(RSA 单码)：单脚本注入', () async {
    final r = base(type: 'lua')
      ..encryptKey =
          '-----BEGIN PUBLIC KEY-----\nMIIBUserKey\n-----END PUBLIC KEY-----'
      ..userCode = 'gg.clearResults()\nTOAST("LUA_USER_BIZ")\nlocal a = 1 + 1';
    final text =
        allText(await TemplateInjector.generate(r, 'lua', logger: (_) {}));
    expect(text, contains('local appId = 1504'), reason: 'lua 应注入 appId');
    expect(text, contains('LUA_USER_BIZ'), reason: 'lua 用户代码应注入');
    expect(text, isNot(contains('-- 这里放置你的脚本代码')), reason: 'lua 占位注释不应残留');
  });

  test('Python(DH)：单脚本生成 miaoguyz.py', () async {
    final r = base(type: 'python')
      ..userCode = 'import time\ndef run():\n    print("PY_USER_BIZ")\nrun()';
    final text =
        allText(await TemplateInjector.generate(r, 'python', logger: (_) {}));
    expect(text, contains('APP_ID = 1504'), reason: 'python 应注入 appId');
    expect(text, contains('PY_USER_BIZ'), reason: 'python 用户代码应写入');
    expect(text, contains('miaoguyz.py'), reason: 'python 应生成 miaoguyz.py');
  });

  test('Shell DH：单脚本注入', () async {
    final r = base(type: 'shell_dh')
      ..encryptKey = sampleDhKey
      ..userCode = '#!/bin/sh\nmy_biz(){\n  echo "SDH_USER_BIZ"\n}\nmy_biz';
    final text =
        allText(await TemplateInjector.generate(r, 'shell_dh', logger: (_) {}));
    expect(text, contains('appId="1504"'), reason: 'shell_dh 应注入 appId');
    expect(text, contains('SDH_USER_BIZ'), reason: 'shell_dh 用户代码应注入');
    expect(text, isNot(contains('我是登录成功后才能显示出来的内容')),
        reason: 'shell_dh 占位行不应残留');
  });

  test('Shell RC4：单脚本注入', () async {
    final r = base(type: 'shell_rc4')
      ..encryptKey = '7Jyt77fKwSyjxY63WGTpbHDwEMCWeQR6'
      ..userCode = '#!/bin/sh\necho "SRC4_USER_BIZ"\nrun_me';
    final text = allText(
        await TemplateInjector.generate(r, 'shell_rc4', logger: (_) {}));
    expect(text, contains('appId="1504"'), reason: 'shell_rc4 应注入 appId');
    expect(text, contains('SRC4_USER_BIZ'), reason: 'shell_rc4 用户代码应注入');
    expect(text, isNot(contains('我是登录成功后才能显示出来的内容')),
        reason: 'shell_rc4 占位行不应残留');
  });

  test('C++ 电脑端(DH)：单文件注入', () async {
    final r = base(type: 'cpp_dh')
      ..encryptKey = sampleDhKey
      ..userCode =
          '#include <cstdio>\nint main()\n{\n    printf("CPPDH_USER_BIZ\\n");\n    return 0;\n}';
    final text =
        allText(await TemplateInjector.generate(r, 'cpp_dh', logger: (_) {}));
    expect(text, contains('app_id = "1504"'), reason: 'cpp_dh 应注入 appId');
    expect(text, contains('CPPDH_USER_BIZ'), reason: 'cpp_dh 用户代码应注入');
    expect(text, contains('network_verify()'), reason: 'cpp_dh 应接入验证');
  });

  test('C++ AIDE/JNI(DH)：单文件注入', () async {
    final r = base(type: 'cpp_aide')
      ..encryptKey = sampleDhKey
      ..userCode =
          '#include <cstdio>\nint main()\n{\n    printf("CPPADE_USER_BIZ\\n");\n    return 0;\n}';
    final text =
        allText(await TemplateInjector.generate(r, 'cpp_aide', logger: (_) {}));
    expect(text, contains('std::string app_id = "1504"'),
        reason: 'cpp_aide network_program.h 应注入 appId');
    expect(text, contains('CPPADE_USER_BIZ'), reason: 'cpp_aide 用户代码应注入');
    expect(text, contains('network_verify()'), reason: 'cpp_aide 应接入验证');
  });

  test('AndLua(DH)：单脚本注入', () async {
    final r = base(type: 'andlua')
      ..encryptKey = sampleDhKey
      ..userCode = 'gg.clearResults()\nprint("ANDLUA_USER_BIZ")';
    final text =
        allText(await TemplateInjector.generate(r, 'andlua', logger: (_) {}));
    expect(text, contains('dh.APPID ="1504"'), reason: 'andlua 应注入 appId');
    expect(text, contains('ANDLUA_USER_BIZ'), reason: 'andlua 用户代码应注入 ok 块');
  });

  test('H5(DH)：单 html 注入并跳转', () async {
    const redirect = 'https://example.com/biz-page';
    final r = base(type: 'h5')
      ..encryptKey = sampleDhKey
      ..h5RedirectUrl = redirect;
    final text =
        allText(await TemplateInjector.generate(r, 'h5', logger: (_) {}));
    expect(text, contains('appId: 1504'), reason: 'h5 应注入 appId');
    expect(text, contains('window.location.href'), reason: 'h5 应跳转业务链接');
    expect(text, contains(redirect), reason: 'h5 应写入跳转 URL');
  });
}
