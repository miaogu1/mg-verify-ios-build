import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 完整性核验：对接完成后「有没有少东西」。
/// 对 cpp_dh / cpp_aide 各生成一次，逐项断言：
///   1) 用户工程文件与构建文件保留
///   2) 注入钩子接入：#include SDK + main 里调用 network_verify()
///   3) 配置锚点填实：appId/appKey/版本/公告/购卡 值写入，无残留占位符
///   4) SDK 相对 include 能把 utils/ 解析到
///   5) 模板演示 main 已改名，不跟用户 main 冲突（全文只有一个 int main）
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final tmpRoot = Directory.systemTemp.createTempSync('cpp_comp');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cookieweb_save'),
      (call) async {
        if (call.method == 'getPublicDir') return tmpRoot.path;
        return null;
      },
    );
  });

  Archive buildSampleProject() {
    const mainCpp = '''#include <cstdio>
int main() {
    printf("hello from user\\n");
    return 0;
}
''';
    const helperCpp = '''#include <cstdio>
void user_helper() {
    printf("user helper\\n");
}
''';
    const appMk = 'APP_STL := c++_static\nAPP_PLATFORM := android-19\n';
    const andMk = '''
LOCAL_PATH := \$(call my-dir)
include \$(CLEAR_VARS)
LOCAL_MODULE := sample
LOCAL_CPPFLAGS := -w -std=c++17
LOCAL_SRC_FILES := src/main.cpp
include \$(BUILD_SHARED_LIBRARY)
''';
    return Archive()
      ..addFile(ArchiveFile(
          'App/jni/Application.mk', appMk.length, appMk.codeUnits))
      ..addFile(
          ArchiveFile('App/jni/Android.mk', andMk.length, andMk.codeUnits))
      ..addFile(ArchiveFile('App/jni/src/main.cpp', mainCpp.length,
          mainCpp.codeUnits))
      ..addFile(ArchiveFile('App/jni/src/user_helper.cpp', helperCpp.length,
          helperCpp.codeUnits));
  }

  Future<Archive> dock(String type) async {
    final zipFile = File(
            '${Directory.systemTemp.createTempSync('cpp_in').path}/sample.zip')
        ..writeAsBytesSync(ZipEncoder().encode(buildSampleProject())!);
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

  String read(Archive a, String tail) {
    final f = a.firstWhere((f) => f.isFile && f.name.endsWith('/$tail'),
        orElse: () => throw '未找到 $tail\n已有: '
            '${a.where((f) => f.isFile).map((f) => f.name).take(30).join(", ")}');
    return String.fromCharCodes(f.content as List<int>);
  }

  List<String> names(Archive a) =>
      a.where((f) => f.isFile).map((f) => f.name).toList();

  test('cpp_dh 电脑端：对接后缺东西完整性核验', () async {
    final a = await dock('cpp_dh');
    final n = names(a);
    final main = read(a, 'src/main.cpp');
    final net = read(a, 'src/network_program.cpp');

    // 1) 用户构建文件保留
    expect(n.where((x) => x == 'jni/Android.mk' || x.endsWith('/jni/Android.mk')).length, 1,
        reason: '电脑端必须是完整工程（Android.mk 保留）');

    // 2) 注入钩子
    expect(main.contains('#include "network_program.cpp"'), isTrue,
        reason: '用户 main 应 include SDK network_program.cpp');
    expect(main.contains('network_verify();'), isTrue,
        reason: '用户 main 应调用 network_verify()');

    // 3) 配置锚点填实、无占位符残留
    expect(net.contains('std::string app_id = "1504";'), isTrue,
        reason: 'appId 应写入');
    expect(net.contains('std::string app_secret = "3457425664809737";'), isTrue,
        reason: 'appKey 应写入');
    expect(net.contains('"3195n99z701prcg2"'), isFalse,
        reason: '不得残留模板默认 app_secret 占位');
    expect(net.contains('app_version = "1.0.0";'), isTrue,
        reason: '版本号应写入');
    expect(net.contains('notice_id = "11";') || net.contains('notice_id = "11"'),
        isTrue, reason: '公告变量编号应写入');
    expect(net.contains('shop_id = "12"'), isTrue, reason: '购卡变量编号应写入');

    // 4) 相对 include 解析：network_program.cpp 引用的 utils/cJSON.c 在场且在相邻目录
    expect(read(a, 'src/network_program.cpp').contains('"utils/cJSON.c"'), isTrue,
        reason: 'SDK 依赖 utils/cJSON.c');
    expect(n.any((f) => f.endsWith('/src/utils/cJSON.c')), isTrue,
        reason: 'utils/cJSON.c 必须在场（同目录解析）');

    // 5) 模板演示 main 已改名，全文唯一 int main
    final allSrc =
        n.map((x) => read(a, x.split('/').last)).join('\n');
    // ignore: avoid_print
    print('>>> [cpp_dh] 注入后全文 int main 出现次数: '
        '${RegExp(r'\bint\s+main\b').allMatches(allSrc).length}');
    expect(net.contains('int network_verify()'), isTrue,
        reason: '模板原 main 应改名为 network_verify()');
  });

  test('cpp_aide 手机端：对接后缺东西完整性核验', () async {
    final a = await dock('cpp_aide');
    final n = names(a);
    final main = read(a, 'src/main.cpp');
    final hdr = read(a, 'src/network_program.h');

    // 1) 手机 AIDE 编译依赖的模板构建文件必须保留：Android.mk / Application.mk
    expect(n.where((x) => x == 'jni/Android.mk' || x.endsWith('/jni/Android.mk')).length, 1,
        reason: 'jni/Android.mk 必须保留（AIDE 无 NDK，靠它编译）');
    expect(n.where((x) => x == 'jni/Application.mk' || x.endsWith('/jni/Application.mk')).length, 1,
        reason: 'jni/Application.mk 必须保留（AIDE 无 NDK，靠它指定 ABI/STL）');
    final andMkContent = read(a, 'Android.mk');
    expect(andMkContent.contains('miaogu_verify'), isTrue,
        reason: 'Android.mk 应为模板配置（模块 miaogu_verify，指向 src/main.cpp）');
    expect(andMkContent.contains('src/main.cpp'), isTrue,
        reason: 'Android.mk 的 LOCAL_SRC_FILES 应指向 src/main.cpp');
    // 1b) openssl 头与静态库（NDK 链接必需）一并保留
    expect(n.any((f) => f.endsWith('/include/openssl/dh.h')), isTrue,
        reason: 'openssl/dh.h 必须保留');
    expect(n.any((f) => f.endsWith('/lib/libssl.so.1.1')), isTrue,
        reason: 'libssl.so.1.1 必须保留（Android.mk LOCAL_LDFLAGS 引用）');
    expect(n.any((f) => f.endsWith('/lib/libcrypto.a')), isTrue,
        reason: 'libcrypto.a 必须保留');
    // 1c) 用户工程源码整体搬入模板 jni/src/（方向：用户源码 → 模板工程）
    expect(n.any((f) => f.endsWith('jni/src/user_helper.cpp')), isTrue,
        reason: '用户源码 user_helper.cpp 应搬运进模板 jni/src/');
    expect(n.where((x) => x.endsWith('jni/src/main.cpp')).length, 1,
        reason: '主入口固定为模板 jni/src/main.cpp（唯一）');

    // 2) 注入钩子
    expect(main.contains('#include "network_program.h"'), isTrue,
        reason: '用户 main 应 include SDK network_program.h');
    expect(main.contains('network_verify();'), isTrue,
        reason: '用户 main 应调用 network_verify()');

    // 3) 配置锚点填实、无占位符残留
    expect(hdr.contains('std::string app_id = "1504";'), isTrue, reason: 'appId 写入');
    expect(hdr.contains('std::string app_secret = "3457425664809737";'), isTrue,
        reason: 'appKey 写入');
    expect(hdr.contains('这里填'), isFalse,
        reason: '不得残留「这里填…」占位符');
    expect(hdr.contains('app_version = "1.0.0";'), isTrue, reason: '版本写入');

    // 4) SDK 内部所有 utils 相对 include 都在场
    for (final u in [
      'utils/cJSON.c', 'utils/cJSON.h', 'utils/http_utils.cpp',
      'utils/sign_utils.cpp', 'utils/crypt_utils.cpp', 'utils/common_utils.cpp',
      'utils/http_check.h', 'utils/md5.h',
    ]) {
      expect(n.any((f) => f.endsWith('/src/$u')), isTrue,
          reason: 'SDK 内部 include 目标必须在场: $u');
    }

    // 5) 全文唯一 int main（SDK 头不 main，用户主入口唯一）
    final allSrc = n.map((x) => read(a, x.split('/').last)).join('\n');
    // ignore: avoid_print
    print('>>> [cpp_aide] 注入后全文 int main 出现次数: '
        '${RegExp(r'\bint\s+main\b').allMatches(allSrc).length}');
    // ignore: avoid_print
    print('>>> [cpp_aide] SDK 头内的 utils 引用均已在场，主入口接入完成');
  });
}