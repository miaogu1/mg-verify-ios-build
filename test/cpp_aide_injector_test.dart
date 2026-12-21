import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// AIDE / JNI（cpp_aide）注入：用户主入口要替换进 jni/src/main.cpp，
/// 且不再产生 user_code 之类的多余目录/文件；用户代码若来自 zip 也能正确提取。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('cpp_aide_verify');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  const marker = 'AIDE-USER-MARKER-8848';

  test('cpp_aide：用户代码替换 jni/src/main.cpp，且无多余 user_code 目录', () async {
    const userCode = '''
#include <iostream>
int main()
{
    std::cout << "$marker\\n";
    return 0;
}
''';
    final r = DockingResult(
      injectionType: 'cpp_aide',
      appId: 1504,
      appKey: '3457425664809737',
      appName: '测试',
      version: '1.0.0',
      noticeId: 11,
      shopId: 12,
      userCode: userCode,
    );

    final path = await TemplateInjector.generate(r, 'cpp_aide', logger: (_) {});
    expect(File(path).existsSync(), isTrue, reason: '生成文件应存在: $path');

    final bytes = File(path).readAsBytesSync();
    final archive = ZipDecoder().decodeBytes(bytes);
    final entries = archive.where((f) => f.isFile).map((f) => f.name).toList();
    // ignore: avoid_print
    print('>>> AIDE 生成包内文件列表:');
    for (final n in entries) {
      // ignore: avoid_print
      print('    - $n');
    }

    // 断言 1：不允许出现 user_code 目录/多余入口文件
    expect(entries.any((n) => n.contains('user_code')), isFalse,
        reason: '不应出现多余的 user_code 目录');
    expect(entries.where((n) => n.endsWith('src/main.cpp')).length, 1,
        reason: '主入口应只有 jni/src/main.cpp 这一个');

    // 断言 2：用户代码替换进了 jni/src/main.cpp
    final mainFile =
        archive.firstWhere((f) => f.isFile && f.name.endsWith('jni/src/main.cpp'));
    final mainSrc = String.fromCharCodes(mainFile.content as List<int>);
    expect(mainSrc.contains(marker), isTrue,
        reason: '用户代码应替换进 jni/src/main.cpp');
    expect(mainSrc.contains('network_verify()'), isTrue,
        reason: '用户 main 里应接入 network_verify() 网络验证');

    // 断言 3：头文件参数被填入
    final hdr = archive.firstWhere(
        (f) => f.isFile && f.name.endsWith('network_program.h'));
    final hdrSrc = String.fromCharCodes(hdr.content as List<int>);
    expect(hdrSrc.contains('std::string app_id = "1504";'), isTrue,
        reason: 'network_program.h 应填入 appId');
  });

  test('cpp_aide：用户传 zip 包也能提取其中含 int main 的 .cpp 作为主入口', () async {
    const userCpp = '''
#include <cstdio>
int main()
{
    printf("$marker-from-zip\\n");
    return 0;
}
''';
    // 造一个用户源码 zip：真正名就叫 user_src_123456.zip（还原用户反馈场景）
    final zipBytes = ZipEncoder().encode(Archive()
      ..addFile(ArchiveFile('user_src_123456.cpp', userCpp.length,
          userCpp.codeUnits)));
    final userZip = File(
        '${Directory.systemTemp.createTempSync('zip_case').path}/user_src_123456.zip');
    userZip.writeAsBytesSync(zipBytes!);

    final r = DockingResult(
      injectionType: 'cpp_aide',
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

    final path = await TemplateInjector.generate(r, 'cpp_aide', logger: (_) {});
    final bytes = File(path).readAsBytesSync();
    final archive = ZipDecoder().decodeBytes(bytes);

    // 从 zip 提取的用户代码进入 jni/src/main.cpp，且不含原 zip 名
    final names = archive.where((f) => f.isFile).map((f) => f.name).toList();
    expect(names.any((n) => n.contains('user_src_123456.zip')), isFalse,
        reason: '不应出现 user_src_*.zip 之类杂文件');

    final mainFile = archive.firstWhere(
        (f) => f.isFile && f.name.endsWith('jni/src/main.cpp'));
    final mainSrc = String.fromCharCodes(mainFile.content as List<int>);
    expect(mainSrc.contains('$marker-from-zip'), isTrue,
        reason: 'zip 内的用户代码应被提取并写入主入口');
    expect(mainSrc.contains('network_verify()'), isTrue,
        reason: '主入口应接入网络验证调用');
  });
}