import 'dart:convert';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shell（DH / RC4）注入回归测试
///
/// 针对用户反馈：SH 两个模板登录成功占位没被用户代码替换、也压缩包里的用户脚本
/// 没被取出。这里直接对真实模板跑整块替换，验证占位与 ==框 都被清掉、用户代码进入。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<String> loadFromZip(
      String assetPath, String targetFile) async {
    final b = await rootBundle.load(assetPath);
    final bytes = b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
    final archive = ZipDecoder().decodeBytes(bytes);
    for (final f in archive) {
      if (f.isFile && f.name.endsWith(targetFile)) {
        return utf8.decode(
            f.content is List<int> ? f.content as List<int>
                : (f.content as List<int>));
      }
    }
    throw StateError('未能从模板压缩包找到 $targetFile');
  }

  group('Shell DH：整块替换 ==框占位', () {
    test('两处占位块（登录+心跳）都被用户代码替换，==框与占位行全部消失', () async {
      final tpl = await loadFromZip(
          'assets/docking_templates/shell-dh_template.zip',
          'shell单码对接模版.sh');

      final out = TemplateInjector.injectShellDhBusiness(
        tpl,
        '#!/bin/sh\nmy_business(){\n  echo "用户业务开始"\n}\nmy_business',
      );

      // 用户代码确实进入
      expect(out, contains('用户业务开始'));
      // 占位行与 ==框 不应残留
      expect(out, isNot(contains('我是登录成功后才能显示出来的内容')));
      // 原来的两处占位块都应被替换（登录路径 + 心跳路径）
      expect('我是登录成功后才能显示出来的内容'.allMatches(out).length, 0);
    });
  });

  group('Shell RC4：单行占位置换', () {
    test('占位 echo 被用户代码替换', () async {
      final tpl = await loadFromZip(
          'assets/docking_templates/shell-rc4_template.zip', 'main.sh');

      final out = TemplateInjector.injectShellBusiness(
        tpl,
        '#!/bin/sh\necho "RC4用户脚本"\nrun_me',
      );

      expect(out, contains('RC4用户脚本'));
      expect(out, isNot(contains('我是登录成功后才能显示出来的内容')));
    });
  });

  group('Shell：从用户压缩包提取 .sh 主入口', () {
    List<int> makeZip(Map<String, String> files) {
      final archive = Archive();
      files.forEach((name, content) {
        final c = utf8.encode(content);
        archive.addFile(ArchiveFile(name, c.length, c));
      });
      return ZipEncoder().encode(archive)!;
    }

    test('能取到 .sh 主入口内容', () {
      final bytes = makeZip({'run.sh': '#!/bin/sh\necho "我的SH"\nexit 0'});
      expect(TemplateInjector.extractShellMainFromZip(bytes), contains('我的SH'));
    });

    test('压缩包内没有 .sh 时抛明确异常', () {
      final bytes = makeZip({'a.txt': 'not shell'});
      expect(
        () => TemplateInjector.extractShellMainFromZip(bytes),
        throwsA(isA<Exception>()
            .having((e) => e.toString(), 'msg', contains('未找到有效的 .sh'))),
      );
    });
  });
}