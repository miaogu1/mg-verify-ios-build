import 'dart:convert';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 模板注入回归测试
///
/// 目的：防止“参数填不进去”的静默失败。
/// 原理：直接把本地内置模板（zip/纯文本）读出来，断言模板注入器要 replace variants
/// 替换的每一个占位符串都真实存在于目标文件内容中。只要有一个占位符在模板里改动过，
/// 该测试就会红灯，提醒同步修改 injector 常量。
///
/// 覆盖范围即【当前启用的 10 个对接模板】：
/// java / java_aide / lua / python / shell_dh / shell_rc4 / cpp_dh / cpp_aide /
/// andlua / h5。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const base = 'assets/docking_templates';

  // 每个 zip 目标文件里必须存在的占位符（与 template_injector.dart 完全一致）
  void checkPlaceholders(String name, String path, List<String> targets,
      List<String> placeholders) {
    test('$name：占位符齐全', () async {
      final bytes = await rootBundle.load('$base/$path');
      final data =
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);

      if (path.endsWith('.zip')) {
        final archive = ZipDecoder().decodeBytes(data);
        final targetsFound = archive
            .map((f) => f.name)
            .where((n) => targets.any(n.endsWith))
            .toList();
        expect(targetsFound, isNotEmpty,
            reason: '模板中未找到目标文件 $targets（路径可能已变）');

        for (final f in archive) {
          if (!targets.any(f.name.endsWith)) continue;
          final text = utf8.decode(f.content as List<int>);
          for (final ph in placeholders) {
            expect(text.contains(ph), isTrue,
                reason: '目标文件 ${f.name} 缺少占位符: $ph');
          }
        }
      } else {
        final text = utf8.decode(data);
        for (final ph in placeholders) {
          expect(text.contains(ph), isTrue,
              reason: '目标文件 $path 缺少占位符: $ph');
        }
      }
    });
  }

  group('模板占位符一致性（10 个启用模板）', () {
    checkPlaceholders(
      'Java AndroidStudio(DH)',
      'java-DH-aes-androidstudio.zip',
      ['MainActivity.java'],
      [
        'private static final int APPID = 536;',
        'private static final String APP_KEY = "3195n99z701prcg2";',
        'SERVER_PUBLIC_KEY_HEX = "',
        'public static String version = "1.0.0";',
        'public static int noticeId = 1064;',
        'public static int shopId = 1057;',
      ],
    );

    checkPlaceholders(
      'Java AIDE(RC4)',
      'java-aide_template.zip',
      ['MainActivity.java'],
      [
        'private static final int APPID = 1480;',
        'private static final String APP_KEY = "5002335207903410";',
        'private static final String ENCRYPT_KEY = "n2DT3iHy7AQcQfCkz6yHQ6QANnH7NsmW";',
        'public static String version = "1.0.0";',
      ],
    );

    checkPlaceholders(
      'Lua(RSA 单码)',
      'lua-rsa单码.lua',
      ['lua-rsa单码.lua'],
      [
        'local appId = 6',
        'local appKey = "NSUDK6OVCCDYCB85"',
        'local version = "1.0"',
        'local shopId = 9',
        'local noticeId = 551',
        'local rsaPublicKey = [[',
        '-- 这里放置你的脚本代码',
        'gg.alert("验证成功！开始执行主脚本...")',
      ],
    );

    checkPlaceholders(
      'Python(DH)',
      'python-dh_template.zip',
      ['main.py'],
      [
        'APP_ID = 536',
        'APP_KEY = "3195n99z701prcg2"',
        'SERVER_PUBLIC_KEY_HEX = (',
        'VERSION = "1.0.0"',
        'NOTICE_ID = 1064',
        'SHOP_ID = 1057',
      ],
    );

    checkPlaceholders(
      'Shell DH',
      'shell-dh_template.zip',
      ['shell单码对接模版.sh'],
      [
        'appId="536"',
        'appKey="3195n99z701prcg2"',
        'serverKey="',
        'version="1.0.0"',
        'noticeId="1064"',
        'shopId="1057"',
        'echo "我是登录成功后才能显示出来的内容"',
      ],
    );

    checkPlaceholders(
      'Shell RC4',
      'shell-rc4_template.zip',
      ['main.sh'],
      [
        'appId="65"',
        'appKey="opbas0ye3pxhocej7bi60kk7emp5xxbr"',
        'encryptKey="7Jyt77fKwSyjxY63WGTpbHDwEMCWeQR6"',
        'noticeId="10"',
        'version="1.0.0"',
        'shopId="11"',
        'echo "我是登录成功后才能显示出来的内容"',
      ],
    );

    checkPlaceholders(
      'C++ 电脑端(DH)',
      'cpp-DH-电脑端_template.zip',
      ['network_program.cpp'],
      [
        'inline std::string app_id = "536";',
        'inline std::string app_secret = "3195n99z701prcg2";',
        'server_public_key_hex =',
        'inline std::string app_version = "1.0.0";',
        'inline std::string notice_id = "1064";',
        'inline std::string shop_id = "1057";',
      ],
    );

    checkPlaceholders(
      'C++ AIDE/JNI(DH)',
      'cpp-dh-aide-aes_template.zip',
      ['network_program.h'],
      [
        'std::string app_id = "这里填应用编号 应用管理-应用中心";',
        'std::string app_secret = "这里填应用密钥 应用管理-应用中心";',
        'const char *server_public_key = R"(这里填服务端DH公钥 接口管理-接口安全)";',
        'std::string app_version = "这里填版本号 应用管理-版本管理";',
        'std::string notice_id = "这里填变量编号 应用管理-变量管理";',
        'std::string shop_id = "这里填购卡地址变量编号 应用管理-变量管理";',
      ],
    );

    checkPlaceholders(
      'AndLua(DH)',
      'andlua-dh-aes_template.zip',
      ['main.lua'],
      [
        'dh.APPID ="你后台应用编号"',
        'dh.APP_KEY = "你后台应用密钥"',
        'dh.SERVER_PUBLIC_KEY_HEX = "填写你后台DH加密密钥"',
        'local version = "你后台版本号"',
        'local noticeId ="你后台变量编号"',
        'local shopId ="填写你后台作为店铺的变量编号"',
        '-- 你的代码写在下方即可',
      ],
    );

    checkPlaceholders(
      'H5(DH)',
      'h5-dh-aes_template.zip',
      ['h5-Dh-aes单码.html'],
      [
        'appId: 536',
        'appKey: "3195n99z701prcg2"',
        'serverPublicKeyHex: "',
        'noticeId: 1064',
        'shopId: 1057',
        'version: "1.0.0"',
        '// todo:登录成功后的代码在这里（跳转页面、加载业务数据等）',
      ],
    );
  });
}