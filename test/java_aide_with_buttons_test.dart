import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 复现用户真实场景：用户新建工程里「随便添加几个按钮/控件」后，
/// 走 java_aide（RC4/完整工程注入）生成工程。断言：
///  1) 用户自己加的控件（activity_main.xml 里的 Button/EditText/TextView）被完整保留；
///  2) 用户 MainActivity 的 findViewById/点击逻辑被保留，且已被挂上验证启动；
///  3) 所有 SDK 类（含 SecureStorage，StaticActivity 依赖它）都并入源码，
///     AIDE 不再报「未知实体 SecureStorage」；
///  4) 所需 jar（hutool 等）与网络配置一并并入。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('java_btn');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  /// 带多个控件的用户新建工程（模拟 AIDE 里手动拖了几个按钮）
  const fixture = 'test/fixtures/user_new_project_with_buttons.zip';

  String readContent(Archive a, String needle) {
    final f = a.firstWhere((e) => e.isFile && e.name.contains(needle),
        orElse: () => throw '未找到含 "$needle" 的文件');
    return String.fromCharCodes(f.content as List<int>);
  }

  test('java_aide：带按钮的新建工程 -> 控件保留 + SDK全套并入 + SecureStorage 不报未知实体',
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
    expect(File(path).existsSync(), isTrue, reason: '应生成工程 zip: $path');

    final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
    final names = archive.where((f) => f.isFile).map((f) => f.name).toList();

    // --- 1) 用户的控件布局被完整保留 ---
    final layout = readContent(archive, 'activity_main.xml');
    expect(layout.contains('@+id/btn_test'), isTrue,
        reason: '用户加的按钮 btn_test 必须保留');
    expect(layout.contains('@+id/btn_submit'), isTrue);
    expect(layout.contains('@+id/input_name'), isTrue);
    expect(layout.contains('@+id/label_result'), isTrue);

    // --- 2) 用户 MainActivity 的原逻辑被保留，且被注入验证启动 ---
    final mainSrc = readContent(archive, 'com/example/application/MainActivity.java');
    expect(mainSrc.contains('btnTest.setOnClickListener'), isTrue,
        reason: '用户写的按钮点击逻辑必须保留');
    expect(mainSrc.contains('btnSubmit.setOnClickListener'), isTrue);
    expect(mainSrc.contains('load.tencent.lib.StaticActivity.Start(this);'), isTrue,
        reason: '应在用户 onCreate 注入验证启动');

    // --- 3) SDK 全套并入源码（SecureStorage 是 StaticActivity 的硬依赖）---
    final sdkFiles = names.where((n) => n.contains('load/tencent/lib')).toList();
    for (final require in [
      'StaticActivity.java',
      'SecureStorage.java',
      'DhNetworkUtils.java',
      'KeepAliveService.java',
      'MainActivity.java',
    ]) {
      expect(sdkFiles.any((n) => n.endsWith('load/tencent/lib/$require')), isTrue,
          reason: '缺少 SDK 类 $require。已有: ${sdkFiles.join(', ')}');
    }

    // SecureStorage 内容确实是完整源码而非占位
    final ss = readContent(archive, 'load/tencent/lib/SecureStorage.java');
    expect(ss.contains('class SecureStorage'), isTrue);
    expect(ss.contains('getPersistentDeviceId'), isTrue);

    // --- 4) 依赖 jar 与网络配置并入 ---
    expect(names.any((n) => n.endsWith('.jar')), isTrue, reason: '应并入 SDK jar');
    // 必须看真实的 src/main 清单（fixture 里还有一份旧的 build/bin/injected 副本）
    final mergedManifest =
        readContent(archive, 'src/main/AndroidManifest.xml');
    expect(mergedManifest.contains('networkSecurityConfig'), isTrue,
        reason: 'src/main 清单应带 networkSecurityConfig');
    expect(names.any((n) =>
        n.endsWith('src/main/res/xml/network_security_config.xml')), isTrue,
        reason: '应并入 network_security_config.xml');

    // 备注：以上 SDK 类 + jar + 配置齐全后，AIDE 的静态解析对
    // StaticActivity 里所有 SecureStorage.* 引用都能解析到类，不再报未知实体。
  });
}