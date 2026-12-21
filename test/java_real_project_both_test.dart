import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 用「真实用户新建工程」压缩包，对 java（DH/AndroidStudio）与 java_aide（RC4）
/// 两条管线各完整跑一遍注入，断言产物工程结构正确可用。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('java_real');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  // 用户上传的真实新建工程
  const fixture = 'test/fixtures/user_new_project.zip';
  const sampleDhKey =
      '308202293082011b06092a864886f70d0103013082010c0282010100ffffffffffffffffc90fdaa22168c234c4c6628b80dc1cd129024e088a67cc74020bbea63b139b22514a08798e3404ddef9519b3cd3a431b302b0a6df25f14374fe1356d6d51c245e485b576625e7ec6f44c42e9a637ed6b0bff5cb6f406b7edee386bfb5a899fa5ae9f24117c4b1fe649286651ece45b3dc2007cb8a163bf0598da48361c55d39a69163fa8fd24cf5f83655d23dca3ad961c62f356208552bb9ed529077096966d670c354e4abc9804f1746c08ca18217c32905e462e36ce3be39e772c180e86039b2783a2ec07a28fb5c55df06f4c52c9de2bcbf6955817183995497cea956ae515d2261898fa051015728e5a8aacaa68ffffffffffffffff020102020200e003820106000282010100b6010a9078d1d968169239d6c0d9d6fcef9545b721666961f595f519da27f296d19fb418094c732a9b3abaf4fe353f9621a8b7d79250dd6e90ea15b0c92ed950f1abd90aecccf6b10aaff2eeff9aa00fae4c6ae8067dc7167bbac6d81c4bfb8cbdee3dfff546ed821ec57be706e288f4f4a7d9ff8150e2aa4a3dcf8a56aa3f648cbb82d1939d58f01538fe74884908133e1b0b3df37720bf73f5e6dcef7a2feaea4f0d65954686f7b6f33c912e38a6c07120f33d400a8f4c0d42af1e2afc1ab4a544cd7a87e9fe7f8a0615631b5776981a3b7d34ae099a723a44cfc9f77be0307056b00e2be23f4486ae84a30f7d9d0e6d00f3798f2f323f47875f8f2922a769';

  String readContent(Archive a, String needle, List<String> names) {
    final f = a.firstWhere((e) => e.isFile && e.name.contains(needle),
        orElse: () => throw '未找到含 "$needle" 的文件\n已有: $names');
    return String.fromCharCodes(f.content as List<int>);
  }

  Future<Archive> runBoth({
    required String type,
    required String appKey,
    required String encKey,
    required String expectedSdkNetUtil,
  }) async {
    final r = DockingResult(
      injectionType: type,
      appId: 1504,
      appKey: appKey,
      appName: '测试',
      version: '1.0.0',
      noticeId: 11,
      shopId: 12,
      userCode: '',
      userCodePath: fixture,
      userCodeIsZip: true,
    );
    final path = await TemplateInjector.generate(r, type, logger: (_) {});
    expect(File(path).existsSync(), isTrue, reason: '应生成工程 zip: $path');
    final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
    final names = archive.where((f) => f.isFile).map((f) => f.name).toList();

    // 用户新建工程被完整保留（外层 Application/ 已解包）
    expect(names.any((n) => n.endsWith('com/example/application/MainActivity.java')),
        isTrue, reason: '用户 MainActivity 应保留');
    expect(names.any((n) => n.endsWith('src/main/AndroidManifest.xml')), isTrue);
    expect(names.any((n) => n.endsWith('app/build.gradle')), isTrue,
        reason: '用户 build.gradle 应保留');

    // onCreate 入口被注入验证启动
    final mainSrc = readContent(
        archive, 'com/example/application/MainActivity.java', names);
    expect(mainSrc.contains('load.tencent.lib.StaticActivity.Start(this);'), isTrue,
        reason: '$type: 应在用户 onCreate 注入验证启动');

    // SDK 类并入
    expect(names.any((n) => n.contains('load/tencent/lib/StaticActivity.java')),
        isTrue);
    expect(names.any((n) => n.contains('load/tencent/lib/KeepAliveService.java')),
        isTrue);
    expect(names.any((n) => n.contains('load/tencent/lib/$expectedSdkNetUtil')),
        isTrue, reason: '$type 应并入 $expectedSdkNetUtil');
    expect(names.any((n) => n.contains('load/tencent/lib/MainActivity.java')),
        isTrue);

    // SDK 主类写入了 appId
    final sdkMain =
        readContent(archive, 'load/tencent/lib/MainActivity.java', names);
    expect(sdkMain.contains('private static final int APPID = 1504;'), isTrue,
        reason: '$type: 并入 SDK MainActivity 应写入 appId');

    // libs jar 与网络配置并入
    expect(names.any((n) => n.endsWith('.jar') && n.contains('/libs/')), isTrue,
        reason: '$type: 应并入 libs jar');
    expect(
        names.any((n) => n.contains('/res/xml/network_security_config.xml')),
        isTrue, reason: '$type: 应并入 network_security_config.xml');

    // Manifest 合并：权限 + 保活服务
    final mani = readContent(archive, 'src/main/AndroidManifest.xml', names);
    expect(mani.contains('android.permission.INTERNET'), isTrue);
    expect(mani.contains('load.tencent.lib.KeepAliveService'), isTrue,
        reason: '$type: manifest 应声明保活服务');

    return archive;
  }

  test('java（DH/AndroidStudio）完整工程注入', () async {
    await runBoth(
      type: 'java',
      appKey: '3457425664809737',
      encKey: sampleDhKey,
      expectedSdkNetUtil: 'DhNetworkUtils.java',
    );
  });

  test('java_aide（RC4）完整工程注入', () async {
    final a = await runBoth(
      type: 'java_aide',
      appKey: '5002335207903410',
      encKey: 'n2DT3iHy7AQcQfCkz6yHQ6QANnH7NsmW',
      expectedSdkNetUtil: 'Rc4NetworkUtils.java',
    );
    final names =
        a.where((f) => f.isFile).map((f) => f.name).toList();
    // AIDE 走 RC4，SDK MainActivity 应写入 ENCRYPT_KEY
    final sdkMain =
        readContent(a, 'load/tencent/lib/MainActivity.java', names);
    expect(sdkMain.contains('ENCRYPT_KEY'), isTrue,
        reason: 'java_aide 应写入 RC4 加密密钥');
  });
}