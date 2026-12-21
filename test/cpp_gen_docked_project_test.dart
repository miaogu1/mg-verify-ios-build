import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 把 cpp_dh / cpp_aide 两个 C++ 对接的「对接完成工程 zip」导出到
/// /workspace/cpp_docked/ 供测试。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('cpp_docked');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  // 代表性形象 NDK 用户工程
  Archive buildSampleProject() {
    const mainCpp = '''#include <cstdio>
int main() {
    printf("hello from user project\\n");
    return 0;
}
''';
    const appMk = 'APP_STL := c++_static\nAPP_PLATFORM := android-19\n';
    const andMk = '''
LOCAL_PATH := \$(call my-dir)
include \$(CLEAR_VARS)
LOCAL_MODULE := sample
LOCAL_CPPFLAGS := -w -std=c++17
LOCAL_SRC_FILES := src/main.cpp
include \$(BUILD_SHARED_LIBRARY)
''';
    return Archive()
      ..addFile(ArchiveFile(
          'App/jni/Application.mk', appMk.length, appMk.codeUnits))
      ..addFile(
          ArchiveFile('App/jni/Android.mk', andMk.length, andMk.codeUnits))
      ..addFile(ArchiveFile('App/jni/src/main.cpp', mainCpp.length,
          mainCpp.codeUnits))
      ..addFile(ArchiveFile('App/jni/src/user_logic.cpp', 62,
          '''#include <cstdio>
void user_logic() {
    printf("user business\\n");
}
'''.codeUnits));
  }

  test('导出 cpp_dh / cpp_aide 对接工程 zip 到 /workspace/cpp_docked', () async {
    final zipFile = File(
            '${Directory.systemTemp.createTempSync('cpp_in').path}/sample_app.zip')
        ..writeAsBytesSync(ZipEncoder().encode(buildSampleProject())!);

    final outDir = Directory('/workspace/cpp_docked');
    if (outDir.existsSync()) outDir.deleteSync(recursive: true);
    outDir.createSync(recursive: true);

    const labels = {
      'cpp_dh': 'cpp_dh_docked.zip',
      'cpp_aide': 'cpp_aide_docked.zip',
    };
    for (final e in labels.entries) {
      final type = e.key;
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
      final bytes = File(path).readAsBytesSync();
      final dest = '${outDir.path}/${e.value}';
      File(dest).writeAsBytesSync(bytes);
      // ignore: avoid_print
      print('[导出] $dest (${bytes.length} bytes)  [$type]');

      final archive = ZipDecoder().decodeBytes(bytes);
      final files = archive.where((f) => f.isFile).map((f) => f.name).toList()
        ..sort();
      // ignore: avoid_print
      print('>>> [$type] 文件列表:');
      files.forEach((n) => print('   - $n'));
    }
  });
}