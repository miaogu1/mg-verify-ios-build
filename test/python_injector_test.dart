import 'dart:convert';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter_test/flutter_test.dart';

/// Python 注入回归测试（针对用户反馈：选压缩包时 miaoguyz.py 没被生成）
///
/// 核心：从用户压缩包里正确选出主入口 .py 内容，作为 miaoguyz.py 落盘。
void main() {
  List<int> makeZip(Map<String, String> files) {
    final archive = Archive();
    files.forEach((name, content) {
      final c = utf8.encode(content);
      archive.addFile(ArchiveFile(name, c.length, c));
    });
    return ZipEncoder().encode(archive)!;
  }

  group('Python 注入：从用户压缩包提取主入口 .py', () {
    test('优先选取含 __main__ 的入口脚本', () {
      final bytes = makeZip({
        'pkg/__init__.py': '# init',
        'pkg/utils.py': 'def helper():\n    return 1\n',
        'pkg/run.py': 'if __name__ == "__main__":\n    helper()\n',
      });

      final content = TemplateInjector.extractPythonMainFromZip(bytes);
      expect(content, contains('__main__'));
      expect(content, isNot(contains('def helper')));
    });

    test('无 __main__ 时取第一个非 __init__ 的 .py', () {
      final bytes = makeZip({
        'myscript.py': 'gg.toast("用户Python脚本")\nprint("hello")',
      });
      expect(
          TemplateInjector.extractPythonMainFromZip(bytes),
          contains('用户Python脚本'));
    });

    test('压缩包内没有 .py 时抛明确异常', () {
      final bytes = makeZip({
        'readme.txt': 'no python',
      });
      expect(
        () => TemplateInjector.extractPythonMainFromZip(bytes),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg',
            contains('未找到有效的 .py 主入口'))));
    });
  });
}