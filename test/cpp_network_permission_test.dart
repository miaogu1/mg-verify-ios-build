import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// cpp_dh / cpp_aide 完整工程对接：若用户工程的 AndroidManifest.xml 缺网络权限，
/// 注入器应自动补上 INTERNET + ACCESS_NETWORK_STATE（否则打包出来没网）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('cpp_netperm');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  // 一个"完整工程"用户的 App：Manifest 里只有提示权限、没有 INTERNET
  const manifestNoNet = '''<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="com.user.cppapp">
    <uses-permission android:name="android.permission.WAKE_LOCK"/>
    <application android:label="cpapp">
        <activity android:name=".MainActivity" android:exported="true"/>
    </application>
</manifest>
''';
  const mainCpp = '''#include <cstdio>
int main() {
    printf("hi\\n");
    return 0;
}
''';
  const andMk = '''
LOCAL_PATH := \$(call my-dir)
include \$(CLEAR_VARS)
LOCAL_MODULE := sample
LOCAL_SRC_FILES := src/main.cpp
include \$(BUILD_SHARED_LIBRARY)
''';

  Archive buildProject() => Archive()
    ..addFile(ArchiveFile('app/src/main/AndroidManifest.xml',
        manifestNoNet.length, manifestNoNet.codeUnits))
    ..addFile(ArchiveFile('jni/Android.mk', andMk.length, andMk.codeUnits))
    ..addFile(ArchiveFile('jni/src/main.cpp', mainCpp.length, mainCpp.codeUnits));

  Future<Archive> dock(String type) async {
    final zipFile = File(
            '${Directory.systemTemp.createTempSync('cpp_in').path}/proj.zip')
        ..writeAsBytesSync(ZipEncoder().encode(buildProject())!);
    final r = DockingResult(
      injectionType: type,
      appId: 1504,
      appKey: '3457425664809737',
      appName: '测试',
      version: '1.0.0',
      noticeId: 11,
      shopId: 12,
      encryptKey: '',
      userCode: '',
      userCodePath: zipFile.path,
      userCodeIsZip: true,
    );
    final path = await TemplateInjector.generate(r, type, logger: (_) {});
    return ZipDecoder().decodeBytes(File(path).readAsBytesSync());
  }

  test('cpp_dh 完整工程：缺网络的 Manifest 应自动补上 INTERNET', () async {
    final a = await dock('cpp_dh');
    final f = a.firstWhere(
        (f) => f.isFile && f.name.endsWith('AndroidManifest.xml'));
    final s = String.fromCharCodes(f.content as List<int>);
    expect(s.contains('android.permission.INTERNET'), isTrue,
        reason: 'cpp_dh 对接后必须补 INTERNET，否则没网');
    expect(s.contains('android.permission.ACCESS_NETWORK_STATE'), isTrue,
        reason: 'cpp_dh 对接后必须补 ACCESS_NETWORK_STATE');
    expect(s.contains('android.permission.WAKE_LOCK'), isTrue,
        reason: '用户原有权限应保留');
  });

  test('cpp_aide 完整工程：缺网络的 Manifest 应自动补上 INTERNET', () async {
    final a = await dock('cpp_aide');
    final f = a.firstWhere(
        (f) => f.isFile && f.name.endsWith('AndroidManifest.xml'));
    final s = String.fromCharCodes(f.content as List<int>);
    expect(s.contains('android.permission.INTERNET'), isTrue,
        reason: 'cpp_aide 对接后必须补 INTERNET，否则没网');
    expect(s.contains('android.permission.ACCESS_NETWORK_STATE'), isTrue,
        reason: 'cpp_aide 对接后必须补 ACCESS_NETWORK_STATE');
  });
}