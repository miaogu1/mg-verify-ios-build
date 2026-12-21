import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 验证「电脑端/Android Studio（DH）」Java 管线同样修复：
/// 完整工程注入后必须并入 StaticActivity 依赖的 SecureStorage.java，
/// 用户加的控件保留，且 cookieweb-sdk.jar 一并拷入。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('java_dh');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  const fixture = 'test/fixtures/user_new_project_with_buttons.zip';

  String readContent(Archive a, String needle) {
    final f = a.firstWhere((e) => e.isFile && e.name.contains(needle),
        orElse: () => throw '未找到含 "$needle" 的文件');
    return String.fromCharCodes(f.content as List<int>);
  }

  test('java(电脑端/DH)：带按钮新建工程 -> SecureStorage 并入 + 控件保留 + sdk jar 拷入',
      () async {
    final r = DockingResult(
      injectionType: 'java',
      appId: 1504,
      appKey: '3457425664809737',
      appName: '测试',
      version: '1.0.0',
      noticeId: 11,
      shopId: 12,
      userCode: '',
      userCodePath: fixture,
      userCodeIsZip: true,
    );

    final path = await TemplateInjector.generate(r, 'java', logger: (_) {});
    expect(File(path).existsSync(), isTrue, reason: '应生成电脑端工程 zip: $path');

    final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
    final names = archive.where((f) => f.isFile).map((f) => f.name).toList();

    // 1) SDK 类并入（含 SecureStorage）。
    final sdkFiles = names.where((n) => n.contains('load/tencent/lib')).toList();
    for (final req in [
      'StaticActivity.java',
      'SecureStorage.java',
      'DhNetworkUtils.java',
      'KeepAliveService.java',
      'MainActivity.java',
    ]) {
      expect(sdkFiles.any((n) => n.endsWith('load/tencent/lib/$req')), isTrue,
          reason: '电脑端缺 SDK 类 $req。已有: ${sdkFiles.join(', ')}');
    }
    final ss = readContent(archive, 'load/tencent/lib/SecureStorage.java');
    expect(ss.contains('class SecureStorage'), isTrue);

    // 2) 用户控件保留
    expect(readContent(archive, 'activity_main.xml').contains('@+id/btn_test'),
        isTrue, reason: '用户加的按钮必须保留');

    // 3) 电脑端的 cookieweb-sdk.jar 拷入
    expect(names.any((n) => n.endsWith('cookieweb-sdk.jar')), isTrue,
        reason: '应拷入电脑端 cookieweb-sdk.jar');

    // 4) onCreate 注入验证启动（DH 走 com.cookieweb.NetworkUtils，入口仍是 StaticActivity）
    expect(
      readContent(archive, 'com/example/application/MainActivity.java')
          .contains('load.tencent.lib.StaticActivity.Start(this);'),
      isTrue,
      reason: '电脑端也应在 onCreate 注入验证启动',
    );
  });
}