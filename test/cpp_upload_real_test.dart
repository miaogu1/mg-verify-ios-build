import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 用源码内固化的「C++ 完整工程 fixture」（test/fixtures/cpp_test_project.zip）
/// 跑 cpp_dh / cpp_aide 注入，检查 main 是否仍保留在原路径、验证是否接上、
/// SDK 是否放对目录。fixture 固化在源码里，不依赖任何上传文件。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final uploadZip = 'test/fixtures/cpp_test_project.zip';

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('cpp_real');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  DockingResult mkResult(String type) => DockingResult(
        injectionType: type,
        appId: 1504,
        appKey: '3457425664809737',
        appName: '测试',
        version: '1.0.0',
        noticeId: 11,
        shopId: 12,
        encryptKey: '',
        userCode: '',
        userCodePath: uploadZip,
        userCodeIsZip: true,
      );

  for (final type in ['cpp_dh', 'cpp_aide']) {
    test('$type 真实完整工程压缩包注入', () async {
      final r = mkResult(type);
      final path = await TemplateInjector.generate(r, type, logger: (m) {});
      // ignore: avoid_print
      print('\n>>> [$type] 输出: $path');
      final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
      final files = archive
          .where((f) => f.isFile)
          .map((f) => f.name)
          .toList()
        ..sort();
      // ignore: avoid_print
      print('>>> [$type] 文件列表:');
      for (final n in files) {
        // ignore: avoid_print
        print('   - $n');
      }

      final mainFile = archive.firstWhere(
        (f) => f.isFile && f.name.toLowerCase().endsWith('main.cpp'),
        orElse: () => throw '未找到 main.cpp',
      );
      final src = String.fromCharCodes(mainFile.content as List<int>);
      final mainDir = mainFile.name.contains('/')
          ? mainFile.name.substring(0, mainFile.name.lastIndexOf('/') + 1)
          : '';
      // ignore: avoid_print
      print('>>> [$type] 主入口保留在: ${mainFile.name}');
      for (final line in src.split('\n')) {
        if (line.contains('network_program') || line.contains('network_verify')) {
          // ignore: avoid_print
          print('   | $line');
        }
      }

      // 断言：main 仍在其原位置（不是被抽到根）
      expect(mainFile.name, contains('src/'),
          reason: 'main 应保留在 src/ 二级目录');
      // 断言：SDK 文件与 main 同目录
      final hasSdk = archive.any(
          (f) => f.isFile && f.name.startsWith(mainDir) && f.name.contains('network_program'));
      expect(hasSdk, isTrue, reason: 'SDK 验证文件应放在 main 同一目录');
      // 断言：main 已接上 include 与调用
      expect(src.contains('network_verify()'), isTrue, reason: 'main 应含 network_verify 调用');
    });
  }
}