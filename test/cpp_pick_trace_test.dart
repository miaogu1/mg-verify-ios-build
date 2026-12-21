import 'dart:io';
import 'dart:convert';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter_test/flutter_test.dart';

/// 诊断测试：对源码内固化的「C++ 完整工程 fixture」跑 C++ 主入口智能挑选，
/// 打印每个候选文件与最终选择，证明 tests/ 目录必然被跳过、src/main.cpp 被选中。
/// fixture 固化在 test/fixtures/cpp_test_project.zip，不依赖任何上传文件。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('诊断：真实模板主入口挑选（应选中 src/main.cpp，跳过 tests/）', () {
    final zip =
        File('test/fixtures/cpp_test_project.zip');
    final archive = ZipDecoder().decodeBytes(zip.readAsBytesSync());

    // 复制 template_injector 内部两步：读文件 + 剥外层目录
    final files = _readZip(archive);
    final unwrapped = TemplateInjector.unwrapUserProjectForTest(files);

    // 打印解包后的完整文件集与顺序（验证 tests 是否会被轮到）
    print('\n>>> 解包后文件（按 zip 内部顺序）:');
    unwrapped.forEach((name, _) => print('    - $name'));

    // 直接断言：主入口必须落在 src/main.cpp
    final picked = TemplateInjector.pickCppMainFileForTest(unwrapped);
    // ignore: avoid_print
    print('\n>>> 智能挑选结果: $picked');
    expect(picked, 'src/main.cpp',
        reason: '完整工程的主入口必须是 src/main.cpp，而不是 tests/ 里的测试程序');
    expect(picked!.toLowerCase().contains('/tests/'), isFalse,
        reason: '绝不能选中 tests/ 目录下的文件作为主入口');
  });
}

Map<String, List<int>> _readZip(Archive a) {
  final out = <String, List<int>>{};
  for (final f in a) {
    if (!f.isFile) continue;
    if (f.name.isEmpty) continue;
    out[f.name] = f.content as List<int>;
  }
  return out;
}