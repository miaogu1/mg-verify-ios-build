import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 持久化生成：用真实用户工程，把 java / java_aide 两条管线生成的工程 zip
/// 分别解压到 /workspace/YLML/gen_java 与 /workspace/YLML/gen_java_aide，供 gradle 编译。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async => call.method == 'getPublicDir'
          ? '/workspace/YLML/gen_tmp'
          : null,
    );
  });

  const sampleDhKey =
      '308202293082011b06092a864886f70d0103013082010c0282010100ffffffffffffffffc90fdaa22168c234c4c6628b80dc1cd129024e088a67cc74020bbea63b139b22514a08798e3404ddef9519b3cd3a431b302b0a6df25f14374fe1356d6d51c245e485b576625e7ec6f44c42e9a637ed6b0bff5cb6f406b7edee386bfb5a899fa5ae9f24117c4b1fe649286651ece45b3dc2007cb8a163bf0598da48361c55d39a69163fa8fd24cf5f83655d23dca3ad961c62f356208552bb9ed529077096966d670c354e4abc9804f1746c08ca18217c32905e462e36ce3be39e772c180e86039b2783a2ec07a28fb5c55df06f4c52c9de2bcbf6955817183995497cea956ae515d2261898fa051015728e5a8aacaa68ffffffffffffffff020102020200e003820106000282010100b6010a9078d1d968169239d6c0d9d6fcef9545b721666961f595f519da27f296d19fb418094c732a9b3abaf4fe353f9621a8b7d79250dd6e90ea15b0c92ed950f1abd90aecccf6b10aaff2eeff9aa00fae4c6ae8067dc7167bbac6d81c4bfb8cbdee3dfff546ed821ec57be706e288f4f4a7d9ff8150e2aa4a3dcf8a56aa3f648cbb82d1939d58f01538fe74884908133e1b0b3df37720bf73f5e6dcef7a2feaea4f0d65954686f7b6f33c912e38a6c07120f33d400a8f4c0d42af1e2afc1ab4a544cd7a87e9fe7f8a0615631b5776981a3b7d34ae099a723a44cfc9f77be0307056b00e2be23f4486ae84a30f7d9d0e6d00f3798f2f323f47875f8f2922a769';

  void extract(String zipPath, String outDir) {
    final dir = Directory(outDir);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final archive = ZipDecoder().decodeBytes(File(zipPath).readAsBytesSync());
    for (final f in archive) {
      if (!f.isFile) continue;
      final target = File('$outDir/${f.name}');
      target.parent.createSync(recursive: true);
      target.writeAsBytesSync(f.content as List<int>);
    }
  }

  Future<String> gen(String type, String appKey, String encKey) async {
    final r = DockingResult(
      injectionType: type,
      appId: 1504,
      appKey: appKey,
      appName: '测试',
      version: '1.0.0',
      noticeId: 11,
      shopId: 12,
      userCode: '',
      userCodePath: 'test/fixtures/user_new_project.zip',
      userCodeIsZip: true,
    );
    return TemplateInjector.generate(r, type, logger: (_) {});
  }

  test('持久化生成 java 产物并解压', () async {
    final p = await gen('java', '3457425664809737', sampleDhKey);
    expect(File(p).existsSync(), isTrue);
    extract(p, '/workspace/YLML/gen_java');
  });

  test('持久化生成 java_aide 产物并解压', () async {
    final p =
        await gen('java_aide', '5002335207903410', 'n2DT3iHy7AQcQfCkz6yHQ6QANnH7NsmW');
    expect(File(p).existsSync(), isTrue);
    extract(p, '/workspace/YLML/gen_java_aide');
  });
}