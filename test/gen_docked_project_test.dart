import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 把「对接完成」的工程 zip 实打实导出到 /workspace/java_aide_docked/，
/// 供用户在 AIDE 里直接打开核对。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('java_docked');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  test('导出对接完成的 java_aide 工程 zip 到工作区', () async {
    const fixtures = <String, String>{
      '基础新建工程(空)': 'test/fixtures/user_new_project.zip',
      '新建工程(加了按钮)': 'test/fixtures/user_new_project_with_buttons.zip',
    };
    final outDir = Directory('/workspace/java_aide_docked');
    if (outDir.existsSync()) outDir.deleteSync(recursive: true);
    outDir.createSync(recursive: true);

    for (final e in fixtures.entries) {
      final r = DockingResult(
        injectionType: 'java_aide',
        appId: 1504,
        appKey: '5002335207903410',
        appName: '测试',
        version: '1.0.0',
        noticeId: 0,
        shopId: 0,
        userCode: '',
        userCodePath: e.value,
        userCodeIsZip: true,
      );
      final path = await TemplateInjector.generate(r, 'java_aide', logger: (_) {});
      final bytes = File(path).readAsBytesSync();

      final name = e.key.contains('按钮') ? 'docked_with_buttons.zip' : 'docked_blank.zip';
      final dest = '${outDir.path}/$name';
      File(dest).writeAsBytesSync(bytes);
      print('[导出] $dest (${bytes.length} bytes)  label=${e.key}');

      final archive = ZipDecoder().decodeBytes(bytes);
      final names = archive.where((f) => f.isFile).map((f) => f.name).toList();
      final sdk = names.where((n) => n.contains('load/tencent/lib')).toList()
        ..sort();
      final jars = names.where((n) => n.endsWith('.jar')).toList()..sort();
      print('  SDK 类(${sdk.length}):');
      sdk.forEach((n) => print('    $n'));
      print('  接入 jar(${jars.length}):');
      jars.forEach((n) => print('    $n'));
      final userJava = names.where((n) =>
          n.contains('/src/main/java/') &&
          !n.contains('load/tencent') &&
          n.endsWith('.java')).toList();
      print('  用户 Java(${userJava.length}): ${userJava.join(', ')}');
      print('  控件布局(view 数量): '
          '${readContent(archive, 'activity_main.xml').split('@+id/').length - 1}');
    }
  });
}

String readContent(Archive a, String needle) {
  final f = a.firstWhere((e) => e.isFile && e.name.contains(needle),
      orElse: () => throw '未找到 $needle');
  return String.fromCharCodes(f.content as List<int>);
}