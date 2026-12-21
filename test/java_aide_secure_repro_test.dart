import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 复现验证：用户新建最小工程 + java_aide(RC4) 注入后，
/// 输出工程必须包含 StaticActivity 依赖的 SecureStorage.java 源码。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('java_repro');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  const fixture = 'test/fixtures/user_new_project.zip';

  test('java_aide 注入应把 SecureStorage.java 一并并入（否则 AIDE 报未知实体）',
      () async {
    final r = DockingResult(
      injectionType: 'java_aide',
      appId: 1504,
      appKey: '5002335207903410',
      appName: '测试',
      version: '1.0.0',
      noticeId: 0,
      shopId: 0,
      userCode: '',
      userCodePath: fixture,
      userCodeIsZip: true,
    );
    final path = await TemplateInjector.generate(r, 'java_aide', logger: (_) {});
    final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
    final names = archive.where((f) => f.isFile).map((f) => f.name).toList();

    // StaticActivity 依赖 SecureStorage，必须并入源码
    expect(
      names.any((n) => n.endsWith('load/tencent/lib/SecureStorage.java')),
      isTrue,
      reason: '输出工程缺少 SecureStorage.java -> AIDE 报"未知实体 SecureStorage"\n已有 SDK 类: '
          '${names.where((n) => n.contains('load/tencent/lib')).join(', ')}',
    );
  });
}