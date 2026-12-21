import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 真实生成验证（mock 掉保存插件 getPublicDir，把生成的 zip 落盘并解压检查）：
/// 目标：确认 cpp_dh 对接后，用户自己的代码【真的被注入】进了工程包，
///       而不只是在"锚点缺失"这一步通过了。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Mock 保存目录：让 generate 真正把 zip 写到临时目录
  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('cpp_verify');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  /// 用户自己的代码（应被原样注入到工程里）
  const userCode = '''
#include <stdio.h>
#include "network_program.h"

int main()
{
    printf("MY-CUSTOM-USER-MARKER\\n");
    return 0;
}
''';

  test('cpp_dh 完整生成：用户代码真的注入进工程包', () async {
    final r = DockingResult(
      injectionType: 'cpp_dh',
      appId: 1504,
      appKey: '3457425664809737',
      appName: '测试',
      version: '1.0.0',
      noticeId: 11,
      shopId: 12,
      heartTime: 15, // 后台安全配置心跳 15 秒，应覆盖模板默认 30
      userCode: userCode,
    );

    final path = await TemplateInjector.generate(r, 'cpp_dh', logger: (_) {});
    expect(File(path).existsSync(), isTrue, reason: '生成文件应存在: $path');

    // 解压生成的 zip
    final bytes = File(path).readAsBytesSync();
    final archive = ZipDecoder().decodeBytes(bytes);
    final entries = archive.where((f) => f.isFile).map((f) => f.name).toList();
    // ignore: avoid_print
    print('>>> 生成包内文件列表:');
    for (final n in entries) {
      // ignore: avoid_print
      print('    - $n');
    }

    // 找到用户的 main 文件（名字来自 userCodePath 或默认 main.cpp）
    final userMain = archive.firstWhere((f) => f.isFile && f.name.endsWith('.cpp') && f.name.contains('main'),
        orElse: () => throw '未找到用户 main 文件');
    final userSrc = String.fromCharCodes(userMain.content as List<int>);
    // ignore: avoid_print
    print('>>> 用户 main 文件 [${userMain.name}] 内容是否含用户代码点: '
        'MY-CUSTOM-USER-MARKER=${userSrc.contains('MY-CUSTOM-USER-MARKER')}');

    // 断言 1：用户代码标志存在（用户代码被真注入）
    expect(userSrc.contains('MY-CUSTOM-USER-MARKER'), isTrue,
        reason: '用户代码应被注入进工程包');
    // 断言 2：用户的 main 还保留了 (原样，不应被改名破坏)
    expect(userSrc.contains('int main'), isTrue,
        reason: '用户自己的 main 应保留');

    // 模板的 network_program.cpp：演示 main 应已改为 network_verify
    final sdk = archive.firstWhere(
        (f) => f.isFile && f.name.endsWith('network_program.cpp'));
    final sdkSrc = String.fromCharCodes(sdk.content as List<int>);
    expect(sdkSrc.contains('network_verify()'), isTrue,
        reason: '模板演示 main 应已改名 network_verify');

    // 心跳自动配置：后台 15 秒应覆盖模板默认 30 秒
    expect(sdkSrc.contains('inline int heart_during = 15;'), isTrue,
        reason: '心跳间隔 should be 自动配置为后台值 15 秒');
  });

  test('cpp_dh：用户传完整压缩包时，主入口之外的其它源码也要一并保留进工程', () async {
    // 与 AndLua 行为一致：不能只抽主入口、丢掉用户其它源码。
    const mainCpp = '''
#include <cstdio>
#include "math_util.h"
int main()
{
    printf("%d\\n", add(2, 3));
    return 0;
}
''';
    const helperH = '''
#ifndef MATH_UTIL_H
#define MATH_UTIL_H
inline int add(int a, int b) { return a + b; }
#endif
''';
    final zipBytes = ZipEncoder().encode(Archive()
      ..addFile(ArchiveFile(
          'demo/src/main.cpp', mainCpp.length, mainCpp.codeUnits))
      ..addFile(
          ArchiveFile('demo/src/math_util.h', helperH.length, helperH.codeUnits)));
    final userZip = File(
        '${Directory.systemTemp.createTempSync('cpp_zip_all').path}/full_project.zip');
    userZip.writeAsBytesSync(zipBytes!);

    final r = DockingResult(
      injectionType: 'cpp_dh',
      appId: 1504,
      appKey: '3457425664809737',
      appName: '测试',
      version: '1.0.0',
      noticeId: 11,
      shopId: 12,
      userCode: '',
      userCodePath: userZip.path,
      userCodeIsZip: true,
    );

    final path = await TemplateInjector.generate(r, 'cpp_dh', logger: (_) {});
    final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());

    // 主入口：main content 被注入并作为 main.cpp
    final mainFile = archive.firstWhere(
        (f) => f.isFile && (f.name.endsWith('/main.cpp') || f.name == 'main.cpp'),
        orElse: () => throw '未找到注入后的 main.cpp');
    final mainSrc = String.fromCharCodes(mainFile.content as List<int>);
    expect(mainSrc.contains('int main'), isTrue);
    expect(mainSrc.contains('network_verify()'), isTrue);
    expect(mainSrc.contains('#include "math_util.h"'), isTrue,
        reason: '用户主入口对工具头文件的引用应被保留');

    // 断言：用户的工具头文件也被一并保留进输出工程（不再只抽主入口）
    final hasHelper = archive.any(
        (f) => f.isFile && f.name.endsWith('math_util.h'));
    expect(hasHelper, isTrue,
        reason: '用户压缩包里的其它源码文件（math_util.h）应被保留进输出工程');
    final helper = archive.firstWhere(
        (f) => f.isFile && f.name.endsWith('math_util.h'));
    final helperSrc = String.fromCharCodes(helper.content as List<int>);
    expect(helperSrc.contains('inline int add(int a, int b)'), isTrue,
        reason: '保留的工具头文件内容应完整');
  });
}