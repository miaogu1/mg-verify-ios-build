import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 【审计】公司反馈 C++ 两层对接「对接完少东西」。
/// 用代表性形象项目各跑一遍 cpp_dh / cpp_aide，再把模板里本应提供的 SDK
/// 文件清单与输出产物对比，列出【漏进输出工程】的文件。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('cpp_missing');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  // ---- 代表性形象项目：一个典型的 NDK 用户 App ----
  Archive buildSampleProject() {
    const mainCpp = '''#include <cstdio>
int main() {
    printf("hello\\n");
    return 0;
}
''';
    const appMk = 'APP_STL := c++_static\nAPP_PLATFORM := android-19\n';
    const andMk = '''
LOCAL_PATH := \$(call my-dir)
include \$(CLEAR_VARS)
LOCAL_MODULE := sample
LOCAL_SRC_FILES := src/main.cpp
include \$(BUILD_SHARED_LIBRARY)
''';
    return Archive()
      ..addFile(ArchiveFile(
          'App/jni/Application.mk', appMk.length, appMk.codeUnits))
      ..addFile(ArchiveFile('App/jni/Android.mk', andMk.length, andMk.codeUnits))
      ..addFile(ArchiveFile('App/jni/src/main.cpp', mainCpp.length,
          mainCpp.codeUnits));
  }

  // 读取模板完整文件清单
  Map<String, List<String>> templateFiles() {
    const tpls = {
      'cpp_dh': 'cpp-DH-电脑端_template.zip',
      'cpp_aide': 'cpp-dh-aide-aes_template.zip',
    };
    final out = <String, List<String>>{};
    for (final e in tpls.entries) {
      final z = ZipDecoder()
          .decodeBytes(_loadAssetBytes(e.value));
      out[e.key] = z.where((f) => f.isFile).map((f) => f.name).toList();
    }
    return out;
  }

  test('cpp_dh / cpp_aide 对接后，对比模板 SDK 清单找出缺失', () async {
    final zip = ZipEncoder().encode(buildSampleProject())!;
    final zipFile = File(
            '${Directory.systemTemp.createTempSync('cpp_sample').path}/sample.zip')
        ..writeAsBytesSync(zip);
    final tpl = templateFiles();

    for (final type in ['cpp_dh', 'cpp_aide']) {
      final r = DockingResult(
        injectionType: type,
        appId: 1504,
        appKey: '3457425664809737',
        appName: '测试',
        version: '1.0.0',
        noticeId: 11,
        shopId: 12,
        encryptKey: '',
        userCode: '',
        userCodePath: zipFile.path,
        userCodeIsZip: true,
      );
      final path = await TemplateInjector.generate(r, type, logger: (_) {});
      final out = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
      final outFiles = out.where((f) => f.isFile).map((f) => f.name).toSet();

      // 模板 SDK 里用户不拥有的文件 = 理应由注入带进去的文件。
      // 用「文件尾名」比对：模板内 rel 尾部（如 jni/src/utils/cJSON.c）在输出里
      // 是否存在同名尾部（输出会加不同目录前缀）。
      final sdk = tpl[type]!;
      final sdkTails = sdk.map((n) {
        final idx = n.indexOf('/jni/');
        return idx >= 0 ? n.substring(idx + 1) : n;
      }).toList();
      bool present(String tail) =>
          outFiles.any((o) => o.endsWith('/$tail') || o == tail);
      final included = sdkTails.where(present).toList();
      final missing = sdkTails.where((t) => !present(t)).toList();
      // ignore: avoid_print
      print('\n######## $type ########');
      // ignore: avoid_print
      print('【已带进输出的 SDK 文件(${included.length}/${sdkTails.length})】');
      included.forEach((n) => print('   + $n'));
      // ignore: avoid_print
      print('【模板里有、但输出工程缺失(${missing.length}个)】');
      missing.forEach((n) => print('   - $n'));
    }
  });
}

List<int> _loadAssetBytes(String rel) {
  final f = File('assets/docking_templates/$rel');
  if (!f.existsSync()) throw '模板不存在: $rel';
  return f.readAsBytesSync();
}
