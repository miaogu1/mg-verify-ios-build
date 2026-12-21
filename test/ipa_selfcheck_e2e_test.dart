import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'macho_selfcheck_test.dart' show buildSyntheticMain;

/// 把防剥离打开后走一次完整的 IPA 注入：
/// - 只注入主验证库 HuantyAuth.dylib，不再注入守护库（自检已写进主程序）
/// - 主程序 LC_MAIN 被改到自检代码入口
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('IPA 注入 + 防剥离开关：主程序自检写入，不再额外注入守护库', () async {
    final tmp = Directory.systemTemp.createTempSync('ipa_e2e');
    addTearDown(() => tmp.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('cookieweb_save'),
            (call) async {
      if (call.method == 'getPublicDir') return tmp.path;
      return null;
    });

    final plist = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Test</string>
<key>CFBundleIdentifier</key><string>com.test.app</string>
</dict></plist>''';
    final ar = Archive();
    void add(String n, List<int> b) => ar.addFile(ArchiveFile(n, b.length, b));
    ar.addFile(ArchiveFile('Payload/Test.app/', 0, <int>[])..isFile = false);
    add('Payload/Test.app/Info.plist', utf8.encode(plist));
    add('Payload/Test.app/Test', buildSyntheticMain());
    final ipaPath = '${tmp.path}/src.ipa';
    File(ipaPath).writeAsBytesSync(ZipEncoder().encode(ar)!);

    final r = DockingResult(
      injectionType: 'ipa_sign',
      appId: 1569,
      appKey: '1234567890123456',
      appName: 'Test',
      version: '1.0.0',
      noticeId: 1,
      shopId: 2,
      heartTime: 30,
      heartCount: 5,
      encryptKey: '308202293082011b06092a864886f70d0103013082010c',
      apkPath: ipaPath,
      antiTamper: true,
      serverUrl: 'https://ops.new-cdn.com',
    );
    final logs = <String>[];
    final outPath = await TemplateInjector.generate(r, 'ipa_sign', logger: logs.add);
    expect(logs.any((l) => l.contains('已写入主程序自检')), isTrue);

    final outZip = ZipDecoder().decodeBytes(File(outPath).readAsBytesSync());
    final names = outZip.files.map((f) => f.name).toList();
    expect(names.any((n) => n.endsWith('Frameworks/HuantyAuth.dylib')), isTrue);
    expect(names.any((n) => n.contains('libSystemConfigurationExt')), isFalse,
        reason: '自检方案下不应再注入第二个守护库');

    final exe = Uint8List.fromList(
        outZip.files.firstWhere((f) => f.name.endsWith('/Test')).content as List<int>);
    final bd = ByteData.sublistView(exe);
    final ncmds = bd.getUint32(16, Endian.little);
    int off = 32;
    int? entry;
    for (int i = 0; i < ncmds; i++) {
      final cmd = bd.getUint32(off, Endian.little);
      final cs = bd.getUint32(off + 4, Endian.little);
      if (cmd == 0x80000028) entry = bd.getUint64(off + 8, Endian.little);
      off += cs;
    }
    expect(entry, 0x2000, reason: 'LC_MAIN 应改为自检代码入口');
  });
}
