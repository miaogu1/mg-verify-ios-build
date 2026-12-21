import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 用用户真实「对接前后」工程复现并回归验证：
/// 用户功能主页(功能一/功能二)与 SDK 配置主类同名同包(load.tencent.lib.MainActivity)。
/// 对接后必须保留用户功能按钮 + 合并 SDK 配置，且不能出现二次嵌套的
/// load/tencent/lib/load/tencent/lib 错误路径。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('java_aide_ns');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  const fixture = 'test/fixtures/java_aide_user_project.zip';

  test('java_aide 用户功能主页：保留功能按钮 + 并入 SDK 配置 + 无路径嵌套', () async {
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

    // 1) 不得出现二次嵌套路径
    final nested = names
        .where((n) => n.contains('load/tencent/lib/load/tencent/lib'));
    expect(nested, isEmpty,
        reason: '存在二次嵌套路径(历史bug): ${nested.join(', ')}');

    // 2) SDK 类必须平铺到 load/tencent/lib/ 下且无重复 MainActivity 冲突
    final mains =
        names.where((n) => n.endsWith('MainActivity.java')).toList();
    expect(mains.length, 1,
        reason: '应有且仅有 1 个 MainActivity（用户功能主页），实际: $mains');

    // 3) 读取用户功能主页（唯一的 MainActivity），验证功能按钮 + SDK 配置并存
    final mainF = archive.files.firstWhere(
        (x) => x.isFile && x.name.endsWith('MainActivity.java'));
    final src = String.fromCharCodes(mainF.content as List<int>);

    // 功能一 / 功能二 按钮保留
    expect(src.contains('btn_func1'), isTrue, reason: '功能一按钮丢失');
    expect(src.contains('btn_func2'), isTrue, reason: '功能二按钮丢失');
    expect(src.contains('btn_test'), isTrue, reason: '测试按钮丢失');

    // 验证启动调用保留
    expect(src.contains('StaticActivity.Start'), isTrue,
        reason: '验证启动调用丢失');

    // SDK 配置已并进用户主页
    expect(src.contains('APP_KEY = "2110448508477620"'), isTrue,
        reason: 'APP_KEY 未写入');
    expect(src.contains('APPID = 1569'), isTrue, reason: 'APPID 未写入');
    expect(src.contains('public static int noticeId = 1160;'), isTrue,
        reason: '公告变量 noticeId 未写入');
    expect(src.contains('public static int shopId = 1161;'), isTrue,
        reason: '店铺变量 shopId 未写入');
    expect(src.contains('IS_DH = true'), isTrue, reason: 'IS_DH 未写入');
    expect(src.contains('getAppKey()'), isTrue, reason: 'getAppKey 未写入');
    expect(src.contains('BASE_URL_LIST'), isTrue, reason: 'BASE_URL_LIST 未写入');
    expect(src.contains('ALLOWED_DOMAINS'), isTrue,
        reason: 'ALLOWED_DOMAINS 未写入');
    expect(src.contains('SERVER_PUBLIC_KEY_HEX = "3082TEST_DH_HEX_PUBKey_0123456789abcdef"'),
        isTrue, reason: 'DH 公钥(SERVER_PUBLIC_KEY_HEX)未写入');
    // 激活注入：用户主页必须调验证启动
    expect(src.contains('load.tencent.lib.StaticActivity.Start'), isTrue,
        reason: '验证启动调用缺失');

    // --- 4) network_security_config 必须落在合法 res 目录（src/main/res/xml/），
    //        绝不能落到 src/main/java/（否则 Android 找不到 @xml 资源 → 对接后少东西）---
    final netXml = names.where((n) => n.contains('network_security_config'));
    for (final n in netXml) {
      expect(n, startsWith('src/main/res/xml/network_security_config.xml'),
          reason: 'network_security_config.xml 落库路径非法: $n');
    }
    expect(netXml.isNotEmpty, isTrue,
        reason: '缺少 @xml/network_security_config 资源文件');

    // --- 5) 网络初始化（登录"没网"回归）：用户主页 onCreate 必须注入包无关的
    //         StaticActivity.initNetwork(...)，且早于 StaticActivity.Start；
    //         网络配置主体(NetworkConfig 全参 + DHCP preInit)在 SDK 的 StaticActivity 里。---
    final iInit = src.indexOf('StaticActivity.initNetwork');
    final iStart = src.indexOf('StaticActivity.Start');
    expect(iInit >= 0, isTrue, reason: '用户主页未注入 initNetwork 调用');
    expect(iStart > iInit, isTrue,
        reason: 'initNetwork 必须早于 StaticActivity.Start');

    // 读取并入的 SDK StaticActivity，验证 initNetwork 完整实现 + com.cookieweb import
    final sta = archive.files.firstWhere(
        (x) => x.isFile &&
            x.name.endsWith('load/tencent/lib/StaticActivity.java'));
    final staSrc = String.fromCharCodes(sta.content as List<int>);
    expect(staSrc.contains('public static void initNetwork(int appId, String appKey, String encryptKeyHex)'),
        isTrue, reason: 'StaticActivity 缺少 initNetwork 方法');
    expect(staSrc.contains('NetworkUtils.networkConfig = networkConfig;'), isTrue,
        reason: 'initNetwork 未给 networkConfig 赋值（登录会空指针）');
    expect(staSrc.contains('CookieEnum.ENCODE_TYPE_BASE64'), isTrue,
        reason: '加密编码未用 BASE64（后台按 Base64 解，错配会网络异常）');
    expect(staSrc.contains('import com.cookieweb.NetworkConfig;'), isTrue,
        reason: 'StaticActivity 缺 NetworkConfig import');
    expect(staSrc.contains('import com.cookieweb.NetworkUtils;'), isTrue,
        reason: 'StaticActivity 缺 NetworkUtils import');
    expect(staSrc.contains('import com.cookieweb.enums.CookieEnum;'), isTrue,
        reason: 'StaticActivity 缺 CookieEnum import');
  });
}