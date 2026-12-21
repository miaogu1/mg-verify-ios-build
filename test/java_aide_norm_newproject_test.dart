import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 回归「换个正常新建工程」：用户 launcher 主页在默认包(com.example)，
/// 与 SDK 主类 load.tencent.lib.MainActivity 不同包。
/// 历史坑：只把网络初始化放在被搬入但从不启动的 SDK 主类里 → 用户主页早期调用
/// StaticActivity 登录时 NetworkUtils.networkConfig 为 null → "没网"。
/// 修复后，用户主页 onCreate 必须注入包无关的 StaticActivity.initNetwork(...)，早于 Start。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('java_aide_norm');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  const fixture = 'test/fixtures/java_aide_norm_newproject.zip';

  test('默认包 launcher：主页=不同包，仍注入 initNetwork 前置网络初始化', () async {
    final r = DockingResult(
      injectionType: 'java_aide',
      appId: 1569,
      appKey: '2110448508477620',
      encryptKey: '3082TEST_DH_HEX_PUBKey_0123456789abcdef',
      appName: '对接测试',
      version: '1.0.0',
      noticeId: 1160,
      shopId: 1161,
      userCode: '',
      userCodePath: fixture,
      userCodeIsZip: true,
    );
    final path = await TemplateInjector.generate(r, 'java_aide', logger: (_) {});
    final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
    final names = archive.where((f) => f.isFile).map((f) => f.name).toList();

    // 用户主页仍然只有 1 个（com/example/MainActivity.java）
    final userMainPath = 'src/main/java/com/example/MainActivity.java';
    expect(names.contains(userMainPath), isTrue,
        reason: '用户主页应保留在原路径: $names');
    // SDK 主类被搬到 load/tencent/lib（非 launcher，仅承载静态配置）
    expect(names.contains('src/main/java/load/tencent/lib/MainActivity.java'),
        isTrue, reason: '缺 SDK 的 load/tencent/lib/MainActivity.java');

    final userF = archive.files
        .firstWhere((x) => x.isFile && x.name == userMainPath);
    final src = String.fromCharCodes(userF.content as List<int>);

    // 用户主页(lib 以外的包)：注入的是全限定调用，无需 import
    final iInit = src.indexOf('load.tencent.lib.StaticActivity.initNetwork');
    final iStart = src.indexOf('load.tencent.lib.StaticActivity.Start');
    expect(iInit >= 0, isTrue, reason: '默认包主页未注入 initNetwork');
    expect(iStart > iInit, isTrue,
        reason: 'initNetwork 必须早于 StaticActivity.Start');
    expect(src.contains('initNetwork(1569, "2110448508477620", "3082TEST_DH_HEX_PUBKey_0123456789abcdef")'),
        isTrue, reason: 'initNetwork 实参(appId/appKey/encKey)未写入');

    // SDK StaticActivity 已携带完整 initNetwork
    final sta = archive.files.firstWhere((x) => x.isFile &&
        x.name.endsWith('load/tencent/lib/StaticActivity.java'));
    final staSrc = String.fromCharCodes(sta.content as List<int>);
    expect(staSrc.contains('public static void initNetwork('), isTrue,
        reason: 'StaticActivity 缺 initNetwork');
    expect(staSrc.contains('NetworkUtils.networkConfig = networkConfig;'), isTrue,
        reason: 'initNetwork 未赋值 networkConfig（登录空指针）');

    // Manifest：网络权限已补
    final mf = archive.files
        .firstWhere((x) => x.isFile && x.name.endsWith('AndroidManifest.xml'));
    final mfSrc = String.fromCharCodes(mf.content as List<int>);
    expect(mfSrc.contains('android.permission.INTERNET'), isTrue,
        reason: 'MANIFEST 缺 INTERNET 权限');
    expect(mfSrc.contains('android.permission.ACCESS_NETWORK_STATE'), isTrue,
        reason: 'MANIFEST 缺 ACCESS_NETWORK_STATE');
  });
}