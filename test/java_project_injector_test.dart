import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Java 完整工程注入验证：用户传一个完整 Android 项目压缩包（含外层目录），
/// 应保留其全部文件，并把 DH 验证 SDK 并进工程、在 MainActivity.onCreate 挂上
/// 验证启动调用（与 AndLua/CPP 行为一致），而非只抽单文件。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('java_verify');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  const mainActivity = '''
package com.example.application;

import android.app.Activity;
import android.os.Bundle;

public class MainActivity extends Activity {

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_main);

    }

}
''';

  const manifest = '''
<?xml version='1.0' encoding='utf-8'?>
<manifest
    xmlns:android="http://schemas.android.com/apk/res/android"
    package="com.example.application">

    <application
        android:icon="@drawable/ic_launcher"
        android:label="@string/app_name"
        android:theme="@style/AppTheme"
        android:resizeableActivity="true">

        <activity
            android:name=".MainActivity"
            android:label="@string/app_name"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>

                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>

    </application>

</manifest>
''';

  // 完整工程，外层再包一层目录（模拟"压缩包里面还有一个文件夹"）
  Archive buildProjectZip() => Archive()
    ..addFile(ArchiveFile(
        'Application/app/build.gradle',
        'apply plugin: \'com.android.application\'\n\ndependencies {\n    implementation fileTree(dir: "libs", include: ["*.jar"])\n}\n'.length,
        'apply plugin: \'com.android.application\'\n\ndependencies {\n    implementation fileTree(dir: "libs", include: ["*.jar"])\n}\n'.codeUnits))
    ..addFile(ArchiveFile('Application/app/src/main/AndroidManifest.xml',
        manifest.length, manifest.codeUnits))
    ..addFile(
        ArchiveFile(
            'Application/app/src/main/java/com/example/application/MainActivity.java',
            mainActivity.length,
            mainActivity.codeUnits));

  test('java：完整项目压缩包 -> 保留全工程 + SDK并入 + onCreate 注入验证启动', () async {
    final zipFile = File(
        '${Directory.systemTemp.createTempSync('java_zip').path}/full_app.zip')
      ..writeAsBytesSync(ZipEncoder().encode(buildProjectZip())!);

    final r = DockingResult(
      injectionType: 'java',
      appId: 1504,
      appKey: '3457425664809737',
      appName: '测试',
      version: '1.0.0',
      noticeId: 11,
      shopId: 12,
      userCode: '',
      userCodePath: zipFile.path,
      userCodeIsZip: true,
    );

    final path = await TemplateInjector.generate(r, 'java', logger: (_) {});
    expect(File(path).existsSync(), isTrue, reason: '应生成完整工程 zip: $path');

    final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
    final names = archive.where((f) => f.isFile).map((f) => f.name).toList();
    String read(String suffix) {
      final f = archive.firstWhere(
        (e) => e.isFile && e.name.endsWith(suffix),
        orElse: () => throw '未找到 $suffix\n已有: $names',
      );
      return String.fromCharCodes(f.content as List<int>);
    }

    // 1) 用户主页 onCreate 被注入网络初始化 + 验证启动调用
    final mainSrc = read('com/example/application/MainActivity.java');
    final iInit = mainSrc.indexOf('load.tencent.lib.StaticActivity.initNetwork');
    final iStart = mainSrc.indexOf('load.tencent.lib.StaticActivity.Start(this);');
    expect(mainSrc.contains('load.tencent.lib.StaticActivity.Start(this);'), isTrue,
        reason: '应在 onCreate 注入验证启动调用');
    expect(iInit >= 0, isTrue, reason: 'androidstudio 主页也应注入 initNetwork（登录没网回归）');
    expect(iStart > iInit, isTrue,
        reason: 'initNetwork 必须早于 StaticActivity.Start');

    // 2) SDK 四个类并入用户工程，且 load/tencent/lib/MainActivity 参数已配置
    expect(names.any((n) => n.contains('load/tencent/lib/StaticActivity.java')), isTrue);
    expect(names.any((n) => n.contains('load/tencent/lib/DhNetworkUtils.java')), isTrue);
    expect(names.any((n) => n.contains('load/tencent/lib/KeepAliveService.java')), isTrue);
    final sdkMain = read('load/tencent/lib/MainActivity.java');
    expect(sdkMain.contains('private static final int APPID = 1504;'), isTrue,
        reason: '并入的 SDK MainActivity 应写入 appId');
    expect(sdkMain.contains('noticeId = 11;'), isTrue);

    // 3) libs jar 与网络配置并入
    expect(names.any((n) => n.endsWith('cookieweb-sdk.jar')), isTrue,
        reason: '应并入 cookieweb-sdk.jar');
    expect(names.any((n) => n.endsWith('/res/xml/network_security_config.xml')), isTrue);

    // 3.5) androidstudio 专用：并进的 StaticActivity.initNetwork 必须只依赖公共符号，
    //      不得引用 androidstudio 缺失的 Rc4NetworkUtils / MainActivity.IS_DH
    //      （否则该工程编译失败）。只走纯 DH，依赖公共 MainActivity.BASE_URL_LIST。
    final staSrc = read('load/tencent/lib/StaticActivity.java');
    expect(staSrc.contains('public static void initNetwork('), isTrue,
        reason: 'androidstudio 的 StaticActivity 也应带 initNetwork');
    expect(staSrc.contains('Rc4NetworkUtils'), isFalse,
        reason: 'initNetwork 不得引用 androidstudio 缺失的 Rc4NetworkUtils');
    expect(staSrc.contains('MainActivity.IS_DH'), isFalse,
        reason: 'initNetwork 不得引用 androidstudio 缺失的 MainActivity.IS_DH');
    expect(staSrc.contains('DhNetworkUtils.setServerPublicKey(encryptKeyHex)'), isTrue,
        reason: 'initNetwork 应走 DH 注入服务端公钥');
    expect(staSrc.contains('DhNetworkUtils.preInit()'), isTrue,
        reason: 'initNetwork 应预启动 DH');

    // 4) Manifest 合并：权限 + networkSecurityConfig + KeepAliveService
    final mani = read('src/main/AndroidManifest.xml');
    expect(mani.contains('android.permission.INTERNET'), isTrue);
    expect(mani.contains('networkSecurityConfig'), isTrue,
        reason: 'manifest 应加 networkSecurityConfig');
    expect(mani.contains('load.tencent.lib.KeepAliveService'), isTrue,
        reason: 'manifest 应声明心跳保活服务');

    // 5) 用户原始工程文件全保留
    expect(names.any((n) => n.endsWith('app/build.gradle')), isTrue,
        reason: '用户 build.gradle 应保留');
  });
}