import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException, MethodChannel, rootBundle;

import '../../services/file_downloader.dart';
import 'docking_service.dart';

/// 用户 C++ 源码解析结果：主入口 + 需保留进输出工程的其余用户文件。
class _CppUserProject {
  const _CppUserProject(
    this.mainName, // 主入口文件在工程内的相对路径；单文件场景为 ''
    this.mainCode,
    this.extraFiles,
    this.isZip, // 是否来自完整工程压缩包
  );
  final String mainName;
  final String mainCode;
  final Map<String, List<int>> extraFiles;
  final bool isZip;
}

/// 一键对接模板注入器
///
/// 核心逻辑：使用【本地内置】、已带完整对接逻辑的模板，
/// 把一键对接拿到的参数（appId / appKey / encryptKey(DH公钥或对称密钥) /
/// version / noticeId / shopId）填入模板对应锚点，生成「可直接对接」的文件：
///   - 单文件类型（lua / h5）：输出单文件；
///   - 项目压缩包类型（java / java_aide / python / cpp_dh / cpp_aide /
///     andlua / shell_dh / shell_rc4）：解包模板项目 → 替换配置锚点 →
///     注入业务代码（若有）→ 重新打包输出完整项目 zip。
///
/// 每种类型的占位锚点均读取自真实模板源码，逐项核对后固化在此，
/// 保证替换能命中、重打包后参数正确，从而实现“能对接上”。
class TemplateInjector {
  static const String assetBase = 'assets/docking_templates';

  /// 生成对接文件，返回保存后的完整路径。
  /// [type] 注入类型：java / java_aide / lua / python / shell_dh / shell_rc4 /
  /// cpp_dh / cpp_aide / andlua / h5
  static bool _generating = false;
  static String _serverOrigin = '';

  static Future<String> generate(
    DockingResult result,
    String type, {
    void Function(String message)? logger,
  }) async {
    if (_generating) throw StateError('已有生成任务正在进行');
    _generating = true;
    try {
      final server = Uri.parse(result.serverUrl);
      if (!['http', 'https'].contains(server.scheme) ||
          server.host.isEmpty ||
          server.userInfo.isNotEmpty) {
        throw ArgumentError('服务地址无效');
      }
      _serverOrigin = server.origin;
      void log(String m) => logger?.call(m);

      final appId = result.appId.toString();
      final appKey = result.appKey;
      final encKey = result.encryptKey;
      final version = result.version.isEmpty ? '1.0.0' : result.version;
      final shopId = result.shopId > 0 ? result.shopId.toString() : '0';
      final noticeId = result.noticeId > 0 ? result.noticeId.toString() : '0';

      // 把本次对接参数写入实例占位静态字段，供各 _gen 方法读取。
      _appIdParam = appId;
      _appKeyParam = appKey;
      _encryptKeyParam = encKey;
      _versionParam = version;
      _noticeIdParam = noticeId;
      _shopIdParam = shopId;
      _userCodeParam = result.userCode;
      _heartTimeSec = result.heartTime > 0 ? result.heartTime : 30;
      _hbErrCount = result.heartCount > 0 ? result.heartCount : 5;
      _hbExtentSec = result.heartExtentTime > 0 ? result.heartExtentTime : 5;
      log('心跳间隔: 按后台安全配置自动配置为 ${_hbSec} 秒');
      log('心跳失败次数上限: ${_hbErrCount} 次，心跳延时恢复: ${_hbExtentSec} 秒');

      log('正在使用本地内置模板生成对接文件...');

      switch (type) {
        case 'java':
          return await _genJava(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'java_aide':
          return await _genJavaAide(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'lua':
          return await _genLua(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'python':
          return await _genPython(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'shell_dh':
          return await _genShellDh(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'shell_rc4':
          return await _genShellRc4(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'cpp_dh':
          return await _genCppDh(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'cpp_aide':
          return await _genCppAide(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'andlua':
          return await _genAndLua(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'h5':
          return await _genH5(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'ios_dylib':
          return await _genIosDylib(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'ios_ipa':
          return await _genIosIpa(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'ipa_sign':
          // 签名入口已废弃：统一走纯 Dart 注入，产出未签名 IPA。
          return await _genIosIpa(
              result, appId, appKey, encKey, version, noticeId, shopId,
              logger: logger);
        case 'apk':
          return await _genApk(result, logger: logger);
        default:
          throw Exception('暂不支持该注入类型的模板生成：$type');
      }
    } finally {
      _generating = false;
    }
  }

  // ==================== 锚点替换工具 ====================

  /// 精确替换；锚点缺失时抛出，便于尽早发现模板与代码不一致。
  static String _rep(String content, String search, String replace) {
    if (!content.contains(search)) {
      throw Exception('模板锚点缺失，请检查模板文件：$search');
    }
    return content.replaceAll(search, replace);
  }

  /// 正则替换（用于多行 DH/RSA 公钥等）；未命中时抛出。
  static String _repRe(RegExp re, String content, String replace) {
    if (!re.hasMatch(content)) {
      throw Exception('模板锚点缺失(正则)，请检查模板文件');
    }
    return content.replaceAll(re, replace);
  }

  /// 可选替换：锚点在则替换，否则忽略（用于业务代码注入，用户可能未提供）。
  static String _repOpt(String content, String search, String replace) {
    return content.contains(search)
        ? content.replaceAll(search, replace)
        : content;
  }

  /// 当前心跳间隔（秒）与毫秒换算。毫秒类模板用 [_hbMillis]。
  static int get _hbSec => _heartTimeSec > 0 ? _heartTimeSec : 30;
  static int get _hbMillis => _hbSec * 1000;

  /// 心跳连续失败次数上限（默认 5 次，对应后台 heartCount）。
  static int get _hbErrCountVal => _hbErrCount > 0 ? _hbErrCount : 5;

  /// 可选心跳替换：命中则按后台配置覆写模板心跳值，未命中保持原样（该模板无该写法时不抛错）。
  static String _repHb(String c, String pattern, String replacement) {
    final re = RegExp(pattern);
    return re.hasMatch(c) ? c.replaceAll(re, replacement) : c;
  }

  // ==================== Java AndroidStudio（DH） ====================

  static Future<String> _genJava(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) async {
    // 用户传了压缩包且识别为完整 Android 工程时，走「整项目注入」：
    // 保留用户全部文件 + 把 SDK 并入 + 在主页 onCreate 挂上验证启动。
    if (result.userCodeIsZip && result.userCodePath.trim().isNotEmpty) {
      if (await _javaZipIsProject(result)) {
        return _genJavaProject(
            result, appId, appKey, encKey, version, noticeId, shopId,
            logger: logger);
      }
      logger?.call('压缩包内未识别出完整 Android 工程，按模板工程生成');
    }
    return _transformZip(
      'java-DH-aes-androidstudio.zip',
      'java',
      appId,
      (name, content) {
        if (!_matches(name, ['MainActivity.java'])) return content;
        return utf8.encode(_configureJavaDhMain(utf8.decode(content), appId,
            appKey, encKey, version, noticeId, shopId));
      },
      logger: logger,
    );
  }

  /// 判断用户压缩包是否为一个完整的 Android 工程（含 AndroidManifest.xml 或 build.gradle）。
  static Future<bool> _javaZipIsProject(DockingResult result) async {
    if (!result.userCodeIsZip || result.userCodePath.trim().isEmpty)
      return false;
    final bytes = await File(result.userCodePath).readAsBytes();
    final files = _readZipFiles(ZipDecoder().decodeBytes(bytes));
    return files.keys.any((n) =>
        n.endsWith('AndroidManifest.xml') || n.endsWith('/build.gradle'));
  }

  /// 完整 Android 工程注入：保留用户全部工程文件，把验证 SDK（load/tencent/lib
  /// 四个类 + libs/*.jar + network_security_config.xml + Manifest 权限/服务声明）并进
  /// 工程，并在用户主页 MainActivity.onCreate 注入验证启动调用。与 AndLua/CPP 一致，
  /// 不丢任何用户代码。
  ///
  /// [tplAsset] 指定读取的 SDK 模板压缩包；[configure] 为「把验证参数写进
  /// Main 类」的替换函数。java（DH）与 java_aide（RC4）共用此管线。
  static Future<String> _genJavaProject(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
    String tplAsset = 'java-DH-aes-androidstudio.zip',
    String Function(String code)? configure,
    Set<String>? sdkClasses,
  }) async {
    final userBytes = await File(result.userCodePath).readAsBytes();
    final userFiles =
        _unwrapUserProject(_readZipFiles(ZipDecoder().decodeBytes(userBytes)));

    // 1) 定位 MainActivity 与 java 源码根
    String? mainFile;
    for (final n in userFiles.keys) {
      if (n.endsWith('MainActivity.java')) {
        mainFile = n;
        break;
      }
    }
    if (mainFile == null) {
      for (final n in userFiles.keys) {
        final low = n.toLowerCase();
        if (!low.endsWith('.java')) continue;
        final c = utf8.decode(userFiles[n] ?? const []);
        if (c.contains('void onCreate') && c.contains('setContentView')) {
          mainFile = n;
          break;
        }
      }
    }
    if (mainFile == null) {
      throw Exception('未在项目中找到含 onCreate 的 MainActivity，无法注入验证');
    }
    logger?.call('锁定用户主页：$mainFile');

    // 定位 java 源根：sdkRoot 必须是「<模块>/src/main/java/」（或纯 java 目录根）。
    // SDK 类统一平铺到 sdkRoot/load/tencent/lib/ 下。
    // 用户 MainActivity 若位于 src/main/java/load/tencent/lib/MainActivity.java，
    // 绝不能用其父目录(load/tencent/lib/)当 sdkRoot，否则 SDK 类会被嵌套成
    // src/main/java/load/tencent/lib/load/tencent/lib/xxx.java（多套一层包路径），
    // 包路径错位、SDK 类不可加载 → 功能页空白（历史对接 bug）。
    //
    // 定位：从 MainActivity 路径反向找到既名 java 的那一层，sdkRoot 取到该层。
    //   - app/src/main/java/load/tencent/lib/MainActivity.java → sdkRoot=app/src/main/java/
    //   - src/main/java/load/tencent/lib/MainActivity.java      → sdkRoot=src/main/java/
    // moduleRoot 用于 res/libs 拼接；_unwrapUserProject 已抹平模块顶层，统一置空
    // （libs 落工程根 libs/，res 落 src/main/res/，随 MainActivity 的 src/main 层级走）。
    final parts = mainFile.split('/');
    int javaAt = -1;
    for (int i = parts.length - 2; i >= 0; i--) {
      if (parts[i] == 'java') {
        javaAt = i;
        break;
      }
    }
    String sdkRoot;
    String moduleRoot;
    if (javaAt <= 0) {
      // 无法定位 java 层：退化用 MainActivity 父目录（与旧行为一致，保守兼容）
      moduleRoot = '';
      sdkRoot = mainFile.substring(0, mainFile.lastIndexOf('/') + 1);
    } else {
      // sdkRoot = 模块根到 java 层（含）
      sdkRoot = parts.take(javaAt + 1).join('/') + '/';
      // moduleRoot = java 层之前的路径，即「工程模块 -> src -> main」。用于 res/libs 拼接。
      // 例：app/v2/src/main/java/... -> parts[0..javaAt] 去掉末尾 java = app/v2/src/main
      //   但规范工程是 app/src/main/java 或 src/main/java（AIDE 顶层 src）。
      //   sdkRoot 形如 "app/src/main/java/" 或 "src/main/java/"，moduleRoot = 前面 + src/main/
      final pfx = parts.take(javaAt - 1).join('/'); // java 层前两级(src/main)
      final lastSrc = pfx.endsWith('src/main')
          ? pfx.substring(0, pfx.length - 'src/main'.length)
          : (parts.take(javaAt - 2).length >= 0
              ? parts.take(javaAt - 2).join('/')
              : '');
      moduleRoot = (lastSrc.isEmpty || lastSrc == '.') ? '' : lastSrc + '/';
    }

    // 2) 在用户 MainActivity.onCreate 挂上验证启动调用（含 onResume 续走悬浮窗授权）。
    //    无论模板 SDK 是否自带 onOverlayResume，我们都保证并入最终工程的
    //    StaticActivity.java 一定带有该方法（见步骤 3 的 _ensureOverlayResume），
    //    因此 onResume 回调总是注入且总会编译通过，不再依赖模板内置方法。
    final tpl = ZipDecoder().decodeBytes(await _loadAsset(tplAsset));
    userFiles[mainFile] = utf8.encode(_javaInjectVerify(
        utf8.decode(userFiles[mainFile]!), int.parse(appId), appKey, encKey,
        injectOverlayResume: true));

    // 3) 从模板工程搬运 SDK：load/tencent/lib 的 SDK 类、libs/*.jar、network_security_config.xml
    //    注意：SecureStorage 必须以源码形式并入——StaticActivity/DhNetworkUtils/MainActivity
    //    均以「完整工程注入」方式进入用户工程并直接引用 SecureStorage 的读写方法，
    //    java 对接工程包 jar 只含 com.cookieweb.Network{Config,Utils} 与 hutool，不含
    //    load/tencent/lib 的类。若漏传 SecureStorage，用户新建工程里这些引用将全部
    //    变成「未知实体 SecureStorage」，在 AIDE 编辑器直接报错（历史线上 bug）。
    final sdkClassSet = {
      ...(sdkClasses ??
          const <String>{
            'DhNetworkUtils.java',
            'StaticActivity.java',
            'KeepAliveService.java',
            'MainActivity.java',
          }),
      'SecureStorage.java',
    };
    var jarCount = 0;
    for (final f in tpl) {
      final name = f.name;
      final base = name.substring(name.lastIndexOf('/') + 1);
      if (name.contains('/load/tencent/lib/') && sdkClassSet.contains(base)) {
        var c = _contentOf(f);
        if (base == 'StaticActivity.java') {
          // 保证 SDK 一定携带 onOverlayResume（模板缺失时补安全空实现），
          // 使注入进用户 MainActivity 的 onResume 引用总能编译通过。
          // 同时补上 initNetwork：网络初始化统一在此完成，用户主页只注入一行
          // StaticActivity.initNetwork(...)，无论用户在 load.tencent.lib 还是
          // 默认包都有效，避免「网络初始化落在未启动的 SDK 主类里 → 登录没网」。
          c = utf8.encode(
              _ensureSDKNetworkInit(_ensureOverlayResume(utf8.decode(c))));
        } else if (base == 'MainActivity.java') {
          final sdkMainDst = sdkRoot + 'load/tencent/lib/MainActivity.java';
          if (sdkMainDst == mainFile) {
            // ★ 用户主页与 SDK 配置主类同名同包（AIDE 场景两者都是
            //   load.tencent.lib.MainActivity）。直接把配置主类覆盖到用户主页，
            //   会导致用户功能页（功能一/功能二）被无布局的 SDK 主类顶掉 → 页面空白。
            //   正确做法：不搬运 SDK 主类，把 SDK 配置字段合并进用户主页，
            //   既保留用户功能，又让 StaticActivity 能读到 APPID/APP_KEY/noticeId 等。
            userFiles[mainFile] = utf8.encode(_mergeJavaAideConfig(
                utf8.decode(userFiles[mainFile]!),
                appId,
                appKey,
                encKey,
                version,
                noticeId,
                shopId));
            logger?.call('用户主页与 SDK 主类同名：SDK 配置已合并进用户主页（保留功能按钮）');
            continue;
          }
          c = utf8.encode((configure ??
              (code) => _configureJavaDhMain(
                  code, appId, appKey, encKey, version, noticeId, shopId))(
            utf8.decode(c),
          ));
        }
        userFiles[sdkRoot + 'load/tencent/lib/$base'] = c;
        logger?.call('并入 SDK 类：load/tencent/lib/$base');
      } else if (name.contains('/libs/') && base.endsWith('.jar')) {
        jarCount++;
        userFiles[moduleRoot + 'libs/$base'] = _contentOf(f);
      } else if (base == 'network_security_config.xml') {
        userFiles[moduleRoot + 'src/main/res/xml/network_security_config.xml'] =
            _contentOf(f);
      }
    }

    // 4) 合并 AndroidManifest：权限 + networkSecurityConfig + KeepAliveService
    final manifestPath = moduleRoot.isEmpty
        ? _findFirst(userFiles, 'AndroidManifest.xml')
        : moduleRoot + 'src/main/AndroidManifest.xml';
    if (manifestPath != null && userFiles.containsKey(manifestPath)) {
      final merged = _javaMergeManifest(utf8.decode(userFiles[manifestPath]!));
      userFiles[manifestPath] = utf8.encode(merged);
      // 若合并后引用了 @xml/network_security_config，但工程（如 AIDE/RC4 模板）没有该 xml，
      // 则补写一份默认明文配置，避免构建或运行时资源缺失。
      // 注意：res 一律落 <工程根>/src/main/res/xml/（moduleRoot 为空=AIDE 抹平工程时，
      // 是工程根的 src/main/res/xml/；绝对不能用 sdkRoot，否则会写成 src/main/java/...，
      // 该路径不是合法 res 目录，Android 找不到 @xml/network_security_config → 资源缺失）。
      if (merged.contains('networkSecurityConfig')) {
        final resXmlDir = moduleRoot.isEmpty
            ? 'src/main/res/xml/'
            : moduleRoot + 'src/main/res/xml/';
        final xmlPath = resXmlDir + 'network_security_config.xml';
        if (!userFiles.containsKey(xmlPath)) {
          userFiles[xmlPath] = utf8.encode(_defaultNetworkConfig);
        }
      }
    }

    logger?.call(
        '注入完成：保留用户 ${userFiles.length} 个工程文件，SDK 类与 $jarCount 个 jar 已并入');

    // 5) 重打包输出完整工程 zip
    final out = Archive();
    userFiles.forEach((n, b) => out.addFile(ArchiveFile(n, b.length, b)));
    final zipped = ZipEncoder().encode(out);
    if (zipped == null) throw Exception('Java 工程打包失败');
    return _writeBytes(zipped, 'java_project', appId);
  }

  /// 保证 SDK 的 StaticActivity 一定带有 `onOverlayResume`：
  /// 模板未实现悬浮窗续走（如 RC4/AIDE）时补一个安全空实现，防止注入进
  /// 用户 MainActivity 的 onResume 引用 `StaticActivity.onOverlayResume(...)`
  /// 在编译期报「找不到符号」。已自带该方法则原样返回。
  static String _ensureOverlayResume(String code) {
    if (code.contains('onOverlayResume')) return code;
    final last = code.lastIndexOf('}');
    if (last == -1) return code;
    final block = '\n\n    /**\n'
        '     * 悬浮窗授权返回回调（模板 SDK 未实现时为空实现，保证可编译）。\n'
        '     */\n'
        '    public static void onOverlayResume(final Context context) {\n'
        '        // 模板未实现悬浮窗续走逻辑，空实现保证注入的 onResume 可编译\n'
        '    }\n';
    return code.substring(0, last) + block + code.substring(last);
  }

  /// 保证 SDK 的 StaticActivity 一定携带 `initNetwork(appId, appKey, encryptKeyHex)`：
  /// 网络层初始化（创建 NetworkConfig 并注入 NetworkUtils.networkConfig、注入平台地址、
  /// 预启动 DH）。用户主页 onCreate 只需注入一行全限定调用，地址/密钥都在 load.tencent.lib
  /// 包内通过公共静态字段与传入参数读取，因此在任意包名的用户主页下都能生效。
  ///
  /// 必须早于 StaticActivity.Start；缺失会让 NetworkUtils.networkConfig 为 null，
  /// StaticActivity/DhNetworkUtils 登录、公告的首次网络请求直接空指针 → 表现成"没网"。
  /// 若模板已自带同名方法则原样返回。
  static String _ensureSDKNetworkInit(String code) {
    if (code.contains('initNetwork(')) return code;
    // 补 com.cookieweb 相关 import（NetworkConfig / NetworkUtils / CookieEnum）
    const needImports = [
      'import com.cookieweb.NetworkConfig;',
      'import com.cookieweb.NetworkUtils;',
      'import com.cookieweb.enums.CookieEnum;',
    ];
    final missing = needImports.where((i) => !code.contains(i)).toList();
    if (missing.isNotEmpty) {
      final pkg = RegExp(r'^package\s+[^;]+;\s*').firstMatch(code);
      if (pkg != null) {
        code = code.substring(0, pkg.end) +
            '\n' +
            missing.join('\n') +
            code.substring(pkg.end);
      }
    }
    final last = code.lastIndexOf('}');
    if (last == -1) return code;
    // 注意：该实现必须同时兼容两套 SDK 模板——AIDE(java-aide，有 Rc4NetworkUtils/IS_DH)
    // 与 AndroidStudio(java-DH-aes-androidstudio，无 Rc4NetworkUtils/IS_DH，APPID等皆 private)。
    // 因此 initNetwork 只走纯 DH 路径、只引用公共的 MainActivity.BASE_URL_LIST 与方法入参，
    // 不引用 Rc4NetworkUtils / MainActivity.IS_DH / 私有字段，否则另一套会编译失败。
    final method = '\n\n    /**\n'
        '     * 网络层初始化（网络验证发起前必须调用，早于 {@link #Start(Context)}）。\n'
        '     * 纯 DH 路径；兼容 AIDE 与 AndroidStudio 两套 SDK 模板。\n'
        '     * @param appId 应用编号\n'
        '     * @param appKey 应用密钥\n'
        '     * @param encryptKeyHex 加密密钥：DH 模式下为服务端DH公钥(X.509 DER hex)\n'
        '     */\n'
        '    public static void initNetwork(int appId, String appKey, String encryptKeyHex) {\n'
        '        NetworkConfig networkConfig = new NetworkConfig();\n'
        '        NetworkUtils.networkConfig = networkConfig;\n'
        '        networkConfig.setAppId(appId);\n'
        '        networkConfig.setEncryptKey(encryptKeyHex);\n'
        '        networkConfig.setAppKey(appKey);\n'
        '        networkConfig.setEncryptType(CookieEnum.ENCRYPT_TYPE_AES_BCE);\n'
        '        networkConfig.setIv("");\n'
        '        networkConfig.setReqType(CookieEnum.REQ_TYPE_ALL);\n'
        '        networkConfig.setResType(CookieEnum.RES_TYPE_ALL);\n'
        '        networkConfig.setSafeCode(CookieEnum.SAFE_CODE_OPEN);\n'
        '        networkConfig.setEncodeType(CookieEnum.ENCODE_TYPE_BASE64);\n'
        '        networkConfig.setSignType(CookieEnum.SIGN_TYPE_SHA256);\n'
        '        networkConfig.setSignRule(CookieEnum.SIGN_RULE_FUNC_2);\n'
        '        networkConfig.setTimestamp(0);\n'
        '        DhNetworkUtils.setServerPublicKey(encryptKeyHex);\n'
        '        DhNetworkUtils.setBaseUrls(MainActivity.BASE_URL_LIST);\n'
        '        DhNetworkUtils.preInit();\n'
        '    }\n';
    return code.substring(0, last) + method + code.substring(last);
  }

  /// 在用户 Native MainActivity.onCreate 注入网络初始化 + 验证启动调用；并补/塞 onResume 续走。
  ///
  /// 网络初始化被下沉到包无关的 StaticActivity.initNetwork(appId,appKey,encKey)：
  /// 无论用户主页在 load.tencent.lib 还是其它包（默认包等），都只需注入这一行全限定调用，
  /// StaticActivity(load.tencent.lib) 内部据此创建 NetworkConfig、注入平台地址并预启动 DH。
  /// 若只注 StaticActivity.Start 而不做网络初始化，NetworkUtils.networkConfig 为 null，
  /// 登录/公告会表现为"没网络"（历史线上 bug，尤其换包名的正常新建工程首页）。
  static String _javaInjectVerify(
      String code, int appId, String appKey, String encKey,
      {bool injectOverlayResume = true}) {
    var c = code;
    final verifyBlock = '\n\n'
        '        // ===== 喵咕网络验证 网络初始化 + 启动（勿删）=====\n'
        '        load.tencent.lib.StaticActivity.initNetwork($appId, "$appKey", "$encKey");\n'
        '        load.tencent.lib.StaticActivity.Start(this);';
    // 在首个 setContentView(...); 之后挂网络初始化 + 验证启动
    final m1 = RegExp(r'setContentView\s*\([^;]*\);').firstMatch(c);
    if (m1 != null) {
      final i = m1.end;
      c = c.substring(0, i) + verifyBlock + c.substring(i);
    } else {
      // 没 setContentView：插在 super.onCreate(...); 之后
      final m2 = RegExp(r'super\.onCreate\s*\([^;]*\);').firstMatch(c);
      if (m2 != null) {
        final i = m2.end;
        c = c.substring(0, i) + verifyBlock + c.substring(i);
      } else {
        final m3 = RegExp(r'protected\s+void\s+onCreate\s*\([^)]*\)\s*\{')
            .firstMatch(c);
        if (m3 != null) {
          final i = m3.end;
          c = c.substring(0, i) +
              '\n        // ===== 喵咕网络验证 网络初始化 + 启动（勿删）=====\n'
                  '        load.tencent.lib.StaticActivity.initNetwork($appId, "$appKey", "$encKey");\n'
                  '        load.tencent.lib.StaticActivity.Start(this);' +
              c.substring(i);
        }
      }
    }

    // onResume 续走悬浮窗授权返回流程（不去覆盖已存在的 onResume）
    // RC4/AIDE 的 StaticActivity 没有 onOverlayResume，注入会编译失败，故 SDK 不支持时跳过。
    if (!injectOverlayResume) return c;
    if (c.contains('onOverlayResume')) return c;
    final rm = RegExp(r'void\s+onResume\s*\([^)]*\)\s*\{').firstMatch(c);
    if (rm == null) {
      final last = c.lastIndexOf('}');
      if (last != -1) {
        final block = '\n    @Override\n    protected void onResume() {\n'
            '        super.onResume();\n'
            '        load.tencent.lib.StaticActivity.onOverlayResume(this);\n'
            '    }\n';
        c = c.substring(0, last) + block + c.substring(last);
      }
    } else {
      final i = rm.end;
      c = c.substring(0, i) +
          '\n        load.tencent.lib.StaticActivity.onOverlayResume(this);' +
          c.substring(i);
    }
    return c;
  }

  /// 合并 SDK 所需 Manifest 声明：权限 + networkSecurityConfig + KeepAliveService。
  static String _javaMergeManifest(String manifest) {
    var c = manifest;
    const perms = <String>[
      'android.permission.INTERNET',
      'android.permission.ACCESS_NETWORK_STATE',
      'android.permission.FOREGROUND_SERVICE',
      'android.permission.FOREGROUND_SERVICE_DATA_SYNC',
      'android.permission.WAKE_LOCK',
      'android.permission.POST_NOTIFICATIONS',
      'android.permission.SYSTEM_ALERT_WINDOW',
      // SecureStorage 直接读写 /sdcard/.system_cache（外部存储根目录）：
      //   - API 30+ 必须 MANAGE_EXTERNAL_STORAGE（所有文件管理），否则该权限在
      //     系统设置里是灰的、不可授予，卡密/设备ID/公告已读 等存储功能全失效；
      //   - API 28- 需要 WRITE_EXTERNAL_STORAGE（30+ 上该权限对公共路径已无作用）。
      'android.permission.MANAGE_EXTERNAL_STORAGE',
      'android.permission.WRITE_EXTERNAL_STORAGE',
    ];
    for (final p in perms) {
      if (c.contains('android:name="$p"')) continue;
      c = c.replaceFirst('</manifest>',
          '    <uses-permission android:name="$p"/>\n</manifest>');
    }
    if (!c.contains('networkSecurityConfig')) {
      c = c.replaceFirstMapped(RegExp(r'<application\b[^>]*>'), (m) {
        var tag = m.group(0)!;
        tag = tag.replaceFirst(RegExp(r'\s*>$'),
            ' android:networkSecurityConfig="@xml/network_security_config">');
        return tag;
      });
    }
    if (!c.contains('load.tencent.lib.KeepAliveService')) {
      c = c.replaceFirst(
          '</application>',
          '        <service android:name="load.tencent.lib.KeepAliveService" '
              'android:enabled="true" android:exported="false" '
              'android:foregroundServiceType="dataSync"/>\n    </application>');
    }
    return c;
  }

  /// 确保用户工程 Manifest 声明网络所需权限。
  /// C++（cpp_dh / cpp_aide）对接只搬 NDK 源码，不动用户 App 的 Manifest；
  /// 若用户工程的 AndroidManifest.xml 里没写 INTERNET / ACCESS_NETWORK_STATE，
  /// 打包出来的 APK 便无网络（历史线上 bug）。这里把网络权限幂等地补进去。
  static String _mergeNetworkPerms(String manifest) {
    if (!manifest.contains('<manifest')) return manifest;
    var c = manifest;
    const perms = <String>[
      'android.permission.INTERNET',
      'android.permission.ACCESS_NETWORK_STATE',
    ];
    for (final p in perms) {
      if (c.contains('android:name="$p"')) continue;
      c = c.replaceFirst('</manifest>',
          '    <uses-permission android:name="$p"/>\n</manifest>');
    }
    return c;
  }

  /// 对输出工程的 Manifest 批量合并网络权限（找不到文件则忽略）。
  static void _mergeManifestsNetworkPerms(Map<String, List<int>> os) {
    for (final n in os.keys.toList()) {
      if (!n.endsWith('AndroidManifest.xml')) continue;
      final s = String.fromCharCodes(os[n]!);
      if (!s.contains('<manifest')) continue;
      os[n] = utf8.encode(_mergeNetworkPerms(s));
    }
  }

  /// 默认明文网络配置：当工程缺少 network_security_config.xml 时补写，供 SDK 走 http 校验。
  static const String _defaultNetworkConfig =
      '<?xml version="1.0" encoding="utf-8"?>\n'
      '<network-security-config>\n'
      '    <base-config cleartextTrafficPermitted="true">\n'
      '        <trust-anchors>\n'
      '            <certificates src="system"/>\n'
      '            <certificates src="user"/>\n'
      '        </trust-anchors>\n'
      '    </base-config>\n'
      '</network-security-config>\n';

  /// 配置模板 DH 主类（load.tencent.lib.MainActivity）的对接参数。
  static String _configureJavaDhMain(String c, String appId, String appKey,
      String encKey, String version, String noticeId, String shopId) {
    c = _rep(c, 'private static final int APPID = 536;',
        'private static final int APPID = $appId;');
    c = _rep(c, 'private static final String APP_KEY = "3195n99z701prcg2";',
        'private static final String APP_KEY = "$appKey";');
    c = _repRe(RegExp(r'SERVER_PUBLIC_KEY_HEX = "([^"]*)"'), c,
        'SERVER_PUBLIC_KEY_HEX = "$encKey"');
    c = _rep(c, 'public static String version = "1.0.0";',
        'public static String version = "$version";');
    c = _rep(c, 'public static int noticeId = 1064;',
        'public static int noticeId = $noticeId;');
    c = _rep(c, 'public static int shopId = 1057;',
        'public static int shopId = $shopId;');
    c = _repHb(c, r'public static int heartTime = \d+;',
        'public static int heartTime = $_hbMillis;');
    c = _repHb(c, r'public static int heartErrorCount = \d+;',
        'public static int heartErrorCount = $_hbErrCountVal;');
    return c;
  }

  /// 用户主页与 SDK 配置主类同名同包（都是 load.tencent.lib.MainActivity）时，
  /// 不搬运 SDK 主类（避免其无布局类顶掉用户的功能页），而是把 SDK 需要的静态
  /// 配置字段与方法块合并进用户主页类体末尾，供同包 StaticActivity 运行时读取
  /// {APPID,APP_KEY,ENCRYPT_KEY,IS_DH,SERVER_PUBLIC_KEY_HEX,BASE_URL_LIST,
  /// ALLOWED_DOMAINS,noticeId,shopId,heartTime,heartErrorCount,version,getAppKey()}。
  ///
  /// 网络初始化不在此做——它由 _javaInjectVerify 统一注入的
  /// StaticActivity.initNetwork(...)（包无关）承担，两种包结构都覆盖，避免
  /// NetworkUtils.networkConfig 为 null → 登录"没网"。
  static String _mergeJavaAideConfig(
      String userMain,
      String appId,
      String appKey,
      String encKey,
      String version,
      String noticeId,
      String shopId) {
    var c = userMain;
    // 幂等：已合并过则不再重复插入
    if (c.contains('APP_KEY = ')) return c;

    // 平台地址清单：与 AIDE 模板 SDK 主类保持一致
    const baseList = '{"https://yz.blyfw.cn", "https://ops.new-cdn.com"}';
    const allowedDomains = '{"yz.blyfw.cn", "ops.new-cdn.com"}';

    final block = '\n'
        '    // ===================== 喵咕网络验证 SDK 配置（勿删）=====================\n'
        '    // 公告变量ID\n'
        '    public static int noticeId = $noticeId;\n'
        '    // 店铺链接地址ID\n'
        '    public static int shopId = $shopId;\n'
        '    // 心跳间隔（毫秒，应小于后台设置，通常 30000）\n'
        '    public static int heartTime = $_hbMillis;\n'
        '    // 心跳失败次数（网络不稳时在 N 次内重试）\n'
        '    public static int heartErrorCount = $_hbErrCountVal;\n'
        '    // 程序当前版本\n'
        '    public static String version = "$version";\n'
        '    // 应用编号\n'
        '    private static final int APPID = $appId;\n'
        '    // 应用密钥\n'
        '    private static final String APP_KEY = "$appKey";\n'
        '    // 加密密钥（RC4 模式使用的加密密钥）\n'
        '    private static final String ENCRYPT_KEY = "$encKey";\n'
        '    // 双SDK切换开关：false=RC4，true=DH（下方需填 DH 专用配置）\n'
        '    public static final boolean IS_DH = true;\n'
        '    // 服务端DH公钥（X.509 DER 十六进制）\n'
        '    public static final String SERVER_PUBLIC_KEY_HEX = "$encKey";\n'
        '    // 平台地址列表（首个成功即用，失败自动切换）\n'
        '    public static final String[] BASE_URL_LIST = $baseList;\n'
        '    // 域名白名单（仅允许访问白名单内域名）\n'
        '    public static final String[] ALLOWED_DOMAINS = $allowedDomains;\n'
        '    private static String[] PERMISSIONS_STORAGE = {\n'
        '            android.Manifest.permission.READ_EXTERNAL_STORAGE,\n'
        '            android.Manifest.permission.WRITE_EXTERNAL_STORAGE};\n'
        '    private static int REQUEST_PERMISSION_CODE = 1;\n'
        '    /** 供 SecureStorage 跨类获取应用密钥 */\n'
        '    public static String getAppKey() {\n'
        '        return APP_KEY;\n'
        '    }\n'
        '}\n';

    final last = c.lastIndexOf('}');
    if (last == -1) return c + block;
    return c.substring(0, last) + block + c.substring(last + 1);
  }

  /// 在文件集合里按后缀找第一个文件名，找不到返回 null。
  static String? _findFirst(Map<String, List<int>> files, String suffix) {
    for (final n in files.keys) {
      if (n.endsWith(suffix)) return n;
    }
    return null;
  }

  // ==================== Java AIDE（RC4） ====================

  static Future<String> _genJavaAide(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) async {
    // 用户传了压缩包且识别为完整 Android 工程时，走「整项目注入」：
    // 保留用户全部文件 + 并入 RC4 验证 SDK + 在主页 onCreate 挂上验证启动。
    if (result.userCodeIsZip && result.userCodePath.trim().isNotEmpty) {
      if (await _javaZipIsProject(result)) {
        return _genJavaProject(
          result,
          appId,
          appKey,
          encKey,
          version,
          noticeId,
          shopId,
          logger: logger,
          tplAsset: 'java-aide_template.zip',
          configure: (code) => _configureJavaAideMain(
              code, appId, appKey, encKey, version, noticeId, shopId),
          sdkClasses: const {
            'DhNetworkUtils.java',
            'Rc4NetworkUtils.java',
            'StaticActivity.java',
            'KeepAliveService.java',
            'MainActivity.java',
          },
        );
      }
      logger?.call('压缩包内未识别出完整 Android 工程，按模板工程生成');
    }
    return _transformZip(
      'java-aide_template.zip',
      'java_aide',
      appId,
      (name, content) {
        if (!_matches(name, ['MainActivity.java'])) return content;
        return utf8.encode(_configureJavaAideMain(utf8.decode(content), appId,
            appKey, encKey, version, noticeId, shopId));
      },
      logger: logger,
    );
  }

  /// 配置 AIDE 主类（load.tencent.lib.MainActivity）的对接参数。
  ///
  /// java_aide 在 DockingTypes 里按 DH（encryptType=7），后台返回的是服务端
  /// DH 公钥。本模板是双模式开关（IS_DH=true 走 DH、false 走 RC4），对接只负责
  /// 把 DH 公钥写入 SERVER_PUBLIC_KEY_HEX；不再往 RC4 的 ENCRYPT_KEY 位填任何值
  /// （避免把 DH 公钥错填进 RC4 位造成"两套密钥"观感）。客户如需切 RC4，自行改
  /// IS_DH=false 并填入 ENCRYPT_KEY，接口不代为改模板开关。
  static String _configureJavaAideMain(String c, String appId, String appKey,
      String encKey, String version, String noticeId, String shopId) {
    c = _rep(c, 'private static final int APPID = 1480;',
        'private static final int APPID = $appId;');
    c = _rep(c, 'private static final String APP_KEY = "5002335207903410";',
        'private static final String APP_KEY = "$appKey";');
    // 服务端 DH 公钥写入 DH 模式专用位置
    c = _repRe(
      RegExp(r'SERVER_PUBLIC_KEY_HEX = "([^"]*)"'),
      c,
      'SERVER_PUBLIC_KEY_HEX = "$encKey"',
    );
    c = _rep(c, 'public static String version = "1.0.0";',
        'public static String version = "$version";');
    // 公告变量ID（模板默认旗标 4）、店铺链接地址ID（模板默认旗标 9）
    c = _rep(c, 'public static int noticeId = 4;',
        'public static int noticeId = $noticeId;');
    c = _rep(c, 'public static int shopId = 9;',
        'public static int shopId = $shopId;');
    c = _repHb(c, r'public static int heartTime = \d+;',
        'public static int heartTime = $_hbMillis;');
    c = _repHb(c, r'public static int heartErrorCount = \d+;',
        'public static int heartErrorCount = $_hbErrCountVal;');
    return c;
  }

  // ==================== Lua（RSA 单码） ====================

  /// Lua 为文本模板，直接整体替换输出单 .lua 文件。
  static Future<String> _genLua(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) async {
    final template = utf8.decode(await _loadAsset('lua-rsa单码.lua'));
    final userCode = await _resolveLuaUserCode(result);
    final out = buildLuaOutput(
      template,
      appId: appId,
      appKey: appKey,
      encKey: encKey,
      version: version,
      noticeId: noticeId,
      shopId: shopId,
      userCode: userCode,
    );
    return _writeFile(
        out.replaceAll('local DOMAINS = decryptDomains()',
            'local DOMAINS = {\"$_serverOrigin\"}'),
        'lua',
        appId,
        ext: 'lua');
  }

  /// 解析用户脚本：单文件取 content；压缩包则解压取包内 .lua 主入口内容。
  static Future<String> _resolveLuaUserCode(DockingResult result) async {
    if (result.userCodeIsZip && result.userCodePath.trim().isNotEmpty) {
      final bytes = await File(result.userCodePath).readAsBytes();
      return extractLuaMainFromZip(bytes);
    }
    return result.userCode.trim();
  }

  /// 纯函数：把配置与用户脚本写入 Lua 网络验证模板。供单测直接验证。
  @visibleForTesting
  static String buildLuaOutput(
    String t, {
    required String appId,
    required String appKey,
    required String encKey,
    required String version,
    required String noticeId,
    required String shopId,
    required String userCode,
  }) {
    var out = _rep(t, 'local appId = 6', 'local appId = $appId');
    out = _rep(
        out, 'local appKey = "NSUDK6OVCCDYCB85"', 'local appKey = "$appKey"');
    out = _rep(out, 'local version = "1.0"', 'local version = "$version"');
    out = _rep(out, 'local shopId = 9', 'local shopId = $shopId');
    out = _rep(out, 'local noticeId = 551', 'local noticeId = $noticeId');
    out = _repRe(RegExp(r'local rsaPublicKey = \[\[[\s\S]*?\]\]'), out,
        'local rsaPublicKey = [[\n$encKey\n]]');
    if (userCode.trim().isNotEmpty) {
      // 整块替换 `developerMainScript()` 里的占位脚本：
      //   -- 这里放置你的脚本代码
      //   gg.alert("验证成功！开始执行主脚本...")
      // 不再残留 demo alert，用户代码直接作为主脚本体。
      const placeholderBlock = '    -- 这里放置你的脚本代码\n'
          '    gg.alert("验证成功！开始执行主脚本...")';
      final indented = userCode
          .trim()
          .split('\n')
          .map((l) => l.trim().isEmpty ? '' : '    $l')
          .join('\n');
      out = out.contains(placeholderBlock)
          ? out.replaceFirst(placeholderBlock, indented)
          : _rep(out, '-- 这里放置你的脚本代码', userCode.trim());
    }
    out = _repHb(out, r'local HEART_INTERVAL = \d+',
        'local HEART_INTERVAL = $_hbMillis');
    out = _repHb(out, r'local HEART_RETRY_LIMIT = \d+',
        'local HEART_RETRY_LIMIT = $_hbErrCountVal');
    return out;
  }

  // ==================== Python（DH） ====================

  static Future<String> _genPython(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) async {
    final userScript = await _resolvePythonUserCode(result, logger);
    final pythonFiles = <String, List<int>>{};
    if (result.userCodeIsZip && result.userCodePath.isNotEmpty) {
      final archive = ZipDecoder().decodeBytes(await File(result.userCodePath).readAsBytes());
      final files = _unwrapUserProject(_readZipFiles(archive));
      for (final entry in files.entries) {
        final name = entry.key;
        if (name.startsWith('/') || name.split('/').contains('..') || name.contains(':')) throw Exception('Python 工程包含非法路径');
        // main.py belongs to the verification launcher. The entry is installed as miaoguyz.py.
        if (name == 'main.py' || name == 'miaoguyz.py') continue;
        pythonFiles['excel_handler/$name'] = entry.value;
      }
    }
    return _transformZip(
      'python-dh_template.zip',
      'python',
      appId,
      (name, content) {
        if (!_matches(name, ['main.py'])) return content;
        var c = utf8.decode(content);
        c = _rep(c, 'APP_ID = 536', 'APP_ID = $appId');
        c = _rep(c, 'APP_KEY = "3195n99z701prcg2"', 'APP_KEY = "$appKey"');
        c = _repRe(RegExp(r'SERVER_PUBLIC_KEY_HEX = \(\n.*?\n\)', dotAll: true),
            c, 'SERVER_PUBLIC_KEY_HEX = (\n    "$encKey"\n)');
        c = _rep(c, 'VERSION = "1.0.0"', 'VERSION = "$version"');
        c = _rep(c, 'NOTICE_ID = 1064', 'NOTICE_ID = $noticeId');
        c = _rep(c, 'SHOP_ID = 1057', 'SHOP_ID = $shopId');
        c = _repHb(c, r'HEART_DURING = \d+', 'HEART_DURING = $_hbSec');
        c = _repHb(c, r'HEART_ERROR_COUNT = \d+',
            'HEART_ERROR_COUNT = $_hbErrCountVal');
        return utf8.encode(c);
      },
      extraBinaryFiles: pythonFiles,
      extraFiles: {
        'excel_handler/miaoguyz.py': _stripShebang(userScript),
      },
      logger: logger,
    );
  }

  /// 解析用户 Python 脚本：单文件取 content；压缩包则解压取主入口 .py 内容。
  /// 取不到时抛明确异常，避免“只出一个文件、不开任何提示”的静默失败。
  static Future<String> _resolvePythonUserCode(
    DockingResult result,
    void Function(String message)? logger,
  ) async {
    String code;
    if (result.userCodeIsZip && result.userCodePath.trim().isNotEmpty) {
      final bytes = await File(result.userCodePath).readAsBytes();
      code = extractPythonMainFromZip(bytes);
      logger?.call('已从压缩包提取用户 Python 脚本，写入 miaoguyz.py');
    } else {
      code = result.userCode.trim();
    }
    if (code.trim().isEmpty) {
      throw Exception(
          '未获取到用户 Python 脚本内容，无法生成 miaoguyz.py，请先选择用户的 .py 文件或包含 .py 的压缩包');
    }
    return code;
  }

  // ==================== Shell DH ====================

  static Future<String> _genShellDh(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) async {
    final userScript = await _resolveShellUserCode(result, logger);
    return _transformZip(
      'shell-dh_template.zip',
      'shell_dh',
      appId,
      (name, content) {
        if (!_matches(name, ['shell单码对接模版.sh'])) return content;
        var c = utf8.decode(content);
        c = _rep(c, 'appId="536"', 'appId="$appId"');
        c = _rep(c, 'appKey="3195n99z701prcg2"', 'appKey="$appKey"');
        c = _repRe(RegExp(r'serverKey="([^"]*)"'), c, 'serverKey="$encKey"');
        c = _rep(c, 'version="1.0.0"', 'version="$version"');
        c = _rep(c, 'noticeId="1064"', 'noticeId="$noticeId"');
        c = _rep(c, 'shopId="1057"', 'shopId="$shopId"');
        c = _repHb(c, r'heartTime=\d+', 'heartTime=$_hbSec');
        c = _repHb(
            c, r'heartErrorCount=\d+', 'heartErrorCount=$_hbErrCountVal');
        c = injectShellDhBusiness(c, userScript);
        return utf8.encode(c);
      },
      logger: logger,
    );
  }

  // ==================== Shell RC4 ====================

  static Future<String> _genShellRc4(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) async {
    final userScript = await _resolveShellUserCode(result, logger);
    return _transformZip(
      'shell-rc4_template.zip',
      'shell_rc4',
      appId,
      (name, content) {
        if (!_matches(name, ['main.sh'])) return content;
        var c = utf8.decode(content);
        c = _rep(c, 'appId="65"', 'appId="$appId"');
        c = _rep(
            c, 'appKey="opbas0ye3pxhocej7bi60kk7emp5xxbr"', 'appKey="$appKey"');
        c = _rep(c, 'encryptKey="7Jyt77fKwSyjxY63WGTpbHDwEMCWeQR6"',
            'encryptKey="$encKey"');
        c = _rep(c, 'noticeId="10"', 'noticeId="$noticeId"');
        c = _rep(c, 'version="1.0.0"', 'version="$version"');
        c = _rep(c, 'shopId="11"', 'shopId="$shopId"');
        c = injectShellBusiness(c, userScript);
        return utf8.encode(c);
      },
      logger: logger,
    );
  }

  /// Shell DH 业务注入：把「==框 + 占位行 + ==框」整块替换为用户脚本。
  /// 登录成功与心跳两条路径各有一处占位块，都替换。
  @visibleForTesting
  static String injectShellDhBusiness(String c, String userCode) {
    final script = _stripShebang(userCode).trim();
    if (script.isEmpty) return c;
    final block = RegExp(
      r'^([ \t]*)echo "=+"\r?\n[ \t]*echo "我是登录成功后才能显示出来的内容"\r?\n[ \t]*echo "=+"[ \t]*$',
      multiLine: true,
    );
    return c.replaceAllMapped(block, (m) {
      final indent = m.group(1)!;
      return script
          .split('\n')
          .map((l) => l.trim().isEmpty ? '' : '$indent$l')
          .join('\n');
    });
  }

  /// Shell RC4 业务注入：登录成功占位行替换为用户脚本（单行占位）。
  @visibleForTesting
  static String injectShellBusiness(String c, String userCode) {
    const marker = 'echo "我是登录成功后才能显示出来的内容"';
    final script = _stripShebang(userCode).trim();
    return script.isEmpty ? c : _rep(c, marker, script);
  }

  /// 解析用户 Shell 脚本：单文件取 content；压缩包取包内 .sh 主入口内容。
  /// 取不到时抛明确异常，避免静默地只出未注入文件。
  static Future<String> _resolveShellUserCode(
    DockingResult result,
    void Function(String message)? logger,
  ) async {
    String code;
    if (result.userCodeIsZip && result.userCodePath.trim().isNotEmpty) {
      final bytes = await File(result.userCodePath).readAsBytes();
      code = extractShellMainFromZip(bytes);
      logger?.call('已从压缩包提取用户 Shell 脚本，注入登录成功占位处');
    } else {
      code = result.userCode.trim();
    }
    if (code.trim().isEmpty) {
      throw Exception(
          '未获取到用户 Shell 脚本内容，无法注入登录成功业务，请先选择用户的 .sh 文件或包含 .sh 的压缩包');
    }
    return code;
  }

  /// 从用户压缩包里取 .sh 主入口文件的内容。优先带 main/业务特征的，否则取第一个 .sh。
  @visibleForTesting
  static String extractShellMainFromZip(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    String? fallback;
    for (final f in archive) {
      if (!f.isFile) continue;
      if (!f.name.toLowerCase().endsWith('.sh')) continue;
      final c = utf8.decode(_contentOf(f));
      fallback ??= c;
      if (c.contains('main') ||
          c.contains('require_network') ||
          c.contains('__main__')) {
        return c;
      }
    }
    if (fallback != null) return fallback;
    throw Exception('压缩包内未找到有效的 .sh 主入口脚本');
  }

  /// 从用户提供的压缩包里取出 .cpp 主入口文件的内容（作为业务代码）。
  /// 优先选择带 `int main` 的入口文件，否则取第一个 .cpp。
  @visibleForTesting
  static String extractCppMainFromZip(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    String? fallback;
    for (final f in archive) {
      if (!f.isFile) continue;
      final name = f.name;
      final low = name.toLowerCase();
      if (!low.endsWith('.cpp') &&
          !low.endsWith('.cc') &&
          !low.endsWith('.cxx')) {
        continue;
      }
      final c = utf8.decode(_contentOf(f));
      fallback ??= c;
      // 尽量选真正的入口文件（含 int main 的通常是主入口）
      if (c.contains('int main')) {
        return c;
      }
    }
    if (fallback != null) return fallback;
    throw Exception('压缩包内未找到有效的 .cpp 主入口文件');
  }

  // ==================== C++ 电脑端（DH） ====================

  /// cpp 类「单文件 + 完整工程压缩包」注入。
  ///
  /// - 用户选【完整工程压缩包】：以其工程为底，所有文件保留原路径，智能定位含
  ///   `int main` 的主入口（可能在 src/ 等二级目录），SDK 验证文件放到主入口
  ///   同目录（连其内部 utils 相对结构一起），并在主入口【原位】追加 include
  ///   与 network_verify() 调用——不再把主入口内容抽到压缩包根。
  /// - 用户选【单个 .cpp】：没有工程结构可依，以模板 SDK 工程为底，生成可运行验证工程。
  static Future<String> _genCppSdkZip(
    String asset,
    String outLabel,
    String appId,
    String includeFile,
    bool skipExampleMain,
    String Function(String content) configureSdk,
    DockingResult result, {
    void Function(String message)? logger,
  }) async {
    final bytes = await _loadAsset(asset);
    final user = await _resolveCppUserProject(result, logger);

    // ---- 分叉 A：完整工程压缩包 → 以用户工程为底、主入口原位注入 ----
    if (user.isZip) {
      final mainInject = _modifyCppContent(user.mainCode, includeFile);
      final outFiles = Map<String, List<int>>.from(user.extraFiles);
      final mainDir = _cppParentDir(user.mainName);
      // SDK 全程带进用户工程：与主入口放同一目录，并保留内部 utils 相对结构
      // （电脑端 network_program.cpp 内 `#include "utils/cJSON.c"` 依赖 utils/ 子目录）。
      _readZipFiles(ZipDecoder().decodeBytes(bytes)).forEach((name, sdkBytes) {
        if (skipExampleMain &&
            (name.endsWith('/main.cpp') || name == 'main.cpp')) {
          return;
        }
        var b = sdkBytes;
        if (name.endsWith(includeFile)) {
          b = utf8.encode(configureSdk(utf8.decode(b)));
        }
        outFiles['$mainDir$name'] = b;
      });
      // 主入口放回原位（位置不变，只是接上了验证）
      outFiles[user.mainName] = utf8.encode(mainInject);
      // 给用户工程的 Manifest 补网络权限（缺 INTERNET 会没网）
      _mergeManifestsNetworkPerms(outFiles);
      final out = Archive();
      final names = outFiles.keys.toList()..sort();
      for (final n in names) {
        final b = outFiles[n]!;
        out.addFile(ArchiveFile(n, b.length, b));
      }
      final zi = ZipEncoder().encode(out);
      if (zi == null) throw Exception('模板打包失败');
      return _writeBytes(zi, outLabel, appId);
    }

    // ---- 分叉 B：单文件 → 模板 SDK 工程为底 ----
    final archive = ZipDecoder().decodeBytes(bytes);
    final out = Archive();
    String sdkDir = '';
    // 记录模板已写入的文件名，用户压缩包里同名的文件以模板为准（SDK 优先）。
    final templateNames = <String>{};
    for (final file in archive) {
      final name = file.name;
      // 跳过模板自带的示例 main.cpp，避免与用户 main 冲突
      if (skipExampleMain &&
          (name.endsWith('/main.cpp') || name == 'main.cpp')) {
        continue;
      }
      var content = _contentOf(file);
      if (name.endsWith(includeFile)) {
        final slash = name.lastIndexOf('/');
        sdkDir = slash >= 0 ? name.substring(0, slash + 1) : '';
        content = utf8.encode(configureSdk(utf8.decode(content)));
      }
      out.addFile(ArchiveFile(name, content.length, content));
      templateNames.add(name);
    }
    final cppBody = utf8.encode(_modifyCppContent(user.mainCode, includeFile));
    out.addFile(ArchiveFile('${sdkDir}main.cpp', cppBody.length, cppBody));
    // 用户压缩包内的其余源码，原样带进输出工程（模板同名文件优先，不覆盖）。
    user.extraFiles.forEach((name, bytes) {
      if (templateNames.contains(name)) return;
      out.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    final zipped = ZipEncoder().encode(out);
    if (zipped == null) {
      throw Exception('模板打包失败');
    }
    return _writeBytes(zipped, outLabel, appId);
  }

  /// 返回主入口文件所在目录前缀（含尾部 '/'），根目录返回 ''。
  static String _cppParentDir(String name) {
    final idx = name.lastIndexOf('/');
    return idx >= 0 ? name.substring(0, idx + 1) : '';
  }

  /// 用户 C++ 源码判定：.cpp/.cc/.cxx/.c/.h/.hpp。
  static bool _isCppSource(String name) {
    final low = name.toLowerCase();
    return low.endsWith('.cpp') ||
        low.endsWith('.cc') ||
        low.endsWith('.cxx') ||
        low.endsWith('.c') ||
        low.endsWith('.h') ||
        low.endsWith('.hpp');
  }

  /// AIDE 构建文件判定：Android.mk / Application.mk 一律以模板自带的为准，
  /// 用户工程里的同名文件不再带进输出（避免覆盖模板已配好的模块）。
  static bool _isCppAndroidMk(String name) {
    final base = name.substring(name.lastIndexOf('/') + 1);
    return base == 'Android.mk' || base == 'Application.mk';
  }

  /// 把用户工程里的源码路径映射到模板 jni/src/ 下：
  ///   - 剥掉 jni 段前缀（jni/src/main.cpp → src/main.cpp，src/main/jni/foo.cpp → foo.cpp）；
  ///   - src/ 前缀去重（src/main.cpp → main.cpp，避免拼成 jni/src/src/main.cpp）；
  ///   - 最终统一为 jni/src/<相对路径>（裸文件直接 jni/src/<文件名>）。
  static String _mapUserCppToTplJniSrc(String name) {
    final clean = name.replaceAll('\\', '/');
    final segs = clean.split('/');
    final idx = segs.indexOf('jni');
    var rest = idx >= 0 ? segs.sublist(idx + 1).join('/') : clean;
    if (rest.startsWith('src/')) rest = rest.substring(4);
    if (rest.isEmpty) return '';
    return 'jni/src/$rest';
  }

  /// 参照原注入器 modifyCppContent：在最后一个 #include 后补 include，
  /// 并在用户 int main 的 { 后追加 network_verify() 调用。
  static String _modifyCppContent(String cpp, String includeFile) {
    if (!cpp.contains('int main')) {
      throw Exception('请确保程序里面有 main 入口');
    }
    final lines = cpp.split('\n');
    int lastInclude = -1;
    for (int i = 0; i < lines.length; i++) {
      if (lines[i].trim().startsWith('#include')) lastInclude = i;
    }
    String content;
    if (lastInclude == -1) {
      content = '#include "$includeFile"\n\n$cpp';
    } else {
      final sb = StringBuffer();
      for (int i = 0; i < lines.length; i++) {
        sb.write(lines[i]);
        if (i < lines.length - 1) sb.write('\n');
        if (i == lastInclude) sb.write('\n#include "$includeFile"\n');
      }
      content = sb.toString();
    }
    final mainIdx = content.indexOf('int main');
    final braceIdx = content.indexOf('{', mainIdx);
    if (braceIdx < 0) {
      throw Exception('请确保程序里面有 main 入口');
    }
    return content.substring(0, braceIdx + 1) +
        '\n    // 网络验证调用包\n    network_verify();' +
        content.substring(braceIdx + 1);
  }

  /// 解析用户 C++ 源码为「主入口 + 其余用户文件」。
  ///
  /// 与 AndLua 保持一致：用户选压缩包时【保留包内全部用户源码】（主入口之外的
  /// .cpp/.cc/.cxx/.h 等原样带进输出工程），主入口挑含 int main 的那个文件；
  /// 选单个 .cpp/.cc 文件则只有主入口、无其余文件。
  static Future<_CppUserProject> _resolveCppUserProject(
    DockingResult result,
    void Function(String message)? logger,
  ) async {
    if (result.userCodeIsZip && result.userCodePath.trim().isNotEmpty) {
      final bytes = await File(result.userCodePath).readAsBytes();
      // 展开外层目录后，主入口 + 其余文件都在项目根之下。
      final userFiles =
          _unwrapUserProject(_readZipFiles(ZipDecoder().decodeBytes(bytes)));
      // 主入口智能挑选（按优先级），关键：跳过 tests/ 等辅助目录，避免把测试程序
      // （常自带 int main）误当主入口，导致 SDK 验证代码被放到错误的辅助目录。
      final picked = _pickCppMainFile(userFiles);
      if (picked == null) {
        throw Exception('压缩包内未找到有效的 C++ 源码主文件（.cpp/.cc/.cxx）');
      }
      // 区分「完整工程」与「裸源码」（如 zip 里只有一个 user_src_xxx.cpp）：
      // 完整工程保留项目结构、主入口原位注入；裸源码则交由模板在其固定主入口
      // （如 jni/src/main.cpp）组装。
      final isProject = _cppLooksLikeProject(userFiles);
      final mainCode = utf8.decode(userFiles.remove(picked)!);
      logger?.call(isProject
          ? '识别为完整 C++ 工程，主入口：$picked，原位注入并保留其余 '
              '${userFiles.length} 个文件'
          : '识别为单文件 C++ 源码，主入口：$picked 交由模板组装');
      return _CppUserProject(picked, mainCode, userFiles, isProject);
    }
    // 单个 .cpp/.cc 脚本
    final code = (result.userCode ?? '').trim();
    if (code.isEmpty) {
      throw Exception('请先选择含 int main 的 .cpp/.cc 文件或完整项目压缩包');
    }
    if (!code.contains('int main')) {
      throw Exception('请确保您的 C++ 代码中含有 int main 入口，才能完成注入');
    }
    logger?.call('已读取用户 C++ 代码作为主入口');
    return _CppUserProject('', code, const {}, false);
  }

  /// 从用户压缩包文件集合中智能挑选 C++ 主入口，返回其工程内相对路径（或 null）。
  ///
  /// 优先级：
  ///   1) 非 test/example/demo 辅助目录 + 文件名以 main 开头（如 src/main.cpp）+ 含 int main；
  ///   2) 非辅助目录 + 含 int main 的主程序；
  ///   3) 非辅助目录的任意源码（文件名含 main 的优先）；
  ///   4) 兜底任意源码。
  /// 关键：跳过 tests/ 等辅助目录，避免把测试程序（常自带 int main）误当主入口。
  @visibleForTesting
  static String? _pickCppMainFile(Map<String, List<int>> files) {
    const auxDirSet = {
      'test',
      'tests',
      'example',
      'examples',
      'demo',
      'samples'
    };
    bool inAuxDir(String name) {
      final segs = name.replaceAll('\\', '/').split('/');
      segs.removeLast(); // 去掉文件名
      return segs.any((s) => auxDirSet.contains(s.toLowerCase()));
    }

    bool isSrcName(String name) {
      final low = name.toLowerCase();
      return low.endsWith('.cpp') ||
          low.endsWith('.cc') ||
          low.endsWith('.cxx') ||
          low.endsWith('.h') ||
          low.endsWith('.hpp');
    }

    String baseName(String name) =>
        name.contains('/') ? name.substring(name.lastIndexOf('/') + 1) : name;

    final cands = files.keys.where(isSrcName).toList();

    String? picked;
    // 1) 强优先：主程序文件 + 含 int main
    final strong = cands.where((n) =>
        !inAuxDir(n) &&
        (baseName(n).toLowerCase().startsWith('main')) &&
        utf8.decode(files[n]!).contains('int main'));
    if (strong.isNotEmpty) picked = strong.first;
    // 2) 非辅助目录 + 含 int main
    if (picked == null) {
      final p2 = cands.where(
          (n) => !inAuxDir(n) && utf8.decode(files[n]!).contains('int main'));
      if (p2.isNotEmpty) picked = p2.first;
    }
    // 3) 非辅助目录任意源码（文件名含 main 的优先）
    if (picked == null) {
      final p3 = cands.where((n) => !inAuxDir(n)).toList()
        ..sort((a, b) =>
            (baseName(b).contains('main') ? 1 : 0) -
            (baseName(a).contains('main') ? 1 : 0));
      if (p3.isNotEmpty) picked = p3.first;
    }
    // 4) 兜底
    picked ??= cands.isNotEmpty ? cands.first : null;
    return picked;
  }

  /// 判断用户压缩包是否像「完整工程」：
  ///  - 存在构建/工程配置文件（Makefile / CMakeLists / Android.mk / *.pro …）；或
  ///  - 带有目录层级（如 src/、include/）；或
  ///  - 存在多个源码文件。
  /// 若只是单个裸源码（如 zip 里只有一个 user_src_xxx.cpp），返回 false，
  /// 此时应交给模板在其固定主入口（如 jni/src/main.cpp）组装。
  static bool _cppLooksLikeProject(Map<String, List<int>> files) {
    if (files.isEmpty) return false;
    // ① 构建/工程配置文件 → 一定是完整工程
    for (final name in files.keys) {
      final base = _cppBaseName(name).toLowerCase();
      if (base == 'makefile' ||
          base == 'cmakelists.txt' ||
          base == 'android.mk' ||
          base == 'android.bp' ||
          base == 'build.gradle' ||
          base == 'meson.build' ||
          base == 'configure' ||
          base.endsWith('.pro') ||
          base.endsWith('.mk') ||
          base.endsWith('.sln') ||
          base.endsWith('.vcxproj')) {
        return true;
      }
    }
    // ② 带目录层级（如 src/、include/）→ 工程
    if (files.keys.any((n) => n.contains('/'))) return true;
    // ③ 多个源码文件 → 工程
    var srcCount = 0;
    for (final name in files.keys) {
      final low = name.toLowerCase();
      if (low.endsWith('.cpp') ||
          low.endsWith('.cc') ||
          low.endsWith('.cxx') ||
          low.endsWith('.h') ||
          low.endsWith('.hpp')) {
        srcCount++;
      }
    }
    return srcCount > 1;
  }

  static String _cppBaseName(String name) {
    final clean = name.replaceAll('\\', '/');
    return clean.contains('/')
        ? clean.substring(clean.lastIndexOf('/') + 1)
        : clean;
  }

  @visibleForTesting
  static String? pickCppMainFileForTest(Map<String, List<int>> files) =>
      _pickCppMainFile(files);

  @visibleForTesting
  static Map<String, List<int>> unwrapUserProjectForTest(
          Map<String, List<int>> files) =>
      _unwrapUserProject(files);

  static Future<String> _genCppDh(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) {
    return _genCppSdkZip(
      'cpp-DH-电脑端_template.zip',
      'cpp_dh',
      appId,
      'network_program.cpp',
      false,
      (c) {
        c = _rep(c, 'inline std::string app_id = "536";',
            'inline std::string app_id = "$appId";');
        c = _rep(c, 'inline std::string app_secret = "3195n99z701prcg2";',
            'inline std::string app_secret = "$appKey";');
        c = _repRe(RegExp(r'server_public_key_hex\s*=\s*(?:"[^"]*"\s*)+;'), c,
            'server_public_key_hex = "$encKey";');
        c = _rep(c, 'inline std::string app_version = "1.0.0";',
            'inline std::string app_version = "$version";');
        c = _rep(c, 'inline std::string notice_id = "1064";',
            'inline std::string notice_id = "$noticeId";');
        c = _rep(c, 'inline std::string shop_id = "1057";',
            'inline std::string shop_id = "$shopId";');
        // 模板演示 main 改名，避免与用户 main 冲突。
        // 用一次正则同时兼容 main() / main () / main(void)，避免原先两步强制替换二次误报。
        c = _repRe(RegExp(r'int\s+main\s*\(\s*(?:void\s*)?\)'), c,
            'int network_verify()');
        c = _repHb(c, r'inline int heart_during = \d+;',
            'inline int heart_during = $_hbSec;');
        c = _repHb(c, r'inline int heart_error_count = \d+;',
            'inline int heart_error_count = $_hbErrCountVal;');
        return c;
      },
      result,
      logger: logger,
    );
  }

  // ==================== C++ AIDE / JNI（DH） ====================

  /// 往 AIDE SDK 头文件 network_program.h 填入对接配置锚点。
  static String _configCppAideHeader(String c, String appId, String appKey,
      String encKey, String version, String noticeId, String shopId) {
    c = _rep(c, 'std::string app_id = "这里填应用编号 应用管理-应用中心";',
        'std::string app_id = "$appId";');
    c = _rep(c, 'std::string app_secret = "这里填应用密钥 应用管理-应用中心";',
        'std::string app_secret = "$appKey";');
    c = _rep(c, 'const char *server_public_key = R"(这里填服务端DH公钥 接口管理-接口安全)";',
        'const char *server_public_key = R"($encKey)";');
    c = _rep(c, 'std::string app_version = "这里填版本号 应用管理-版本管理";',
        'std::string app_version = "$version";');
    c = _rep(c, 'std::string notice_id = "这里填变量编号 应用管理-变量管理";',
        'std::string notice_id = "$noticeId";');
    c = _rep(c, 'std::string shop_id = "这里填购卡地址变量编号 应用管理-变量管理";',
        'std::string shop_id = "$shopId";');
    c = _repHb(c, r'int heart_during = \d+;', 'int heart_during = $_hbSec;');
    c = _repHb(c, r'const static int canError = \d+;',
        'const static int canError = $_hbErrCountVal;');
    return c;
  }

  static Future<String> _genCppAide(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) async {
    final bytes = await _loadAsset('cpp-dh-aide-aes_template.zip');
    final user = await _resolveCppUserProject(result, logger);

    // ---- 分叉 A：完整工程压缩包 → 以模板 AIDE 工程为底、用户源码搬入 ----
    // 手机 AIDE 没有 NDK/CMake，编译完全依赖模板 jni/Android.mk 与
    // jni/Application.mk（外加 openssl 头/静态库），所以必须以模板全套为底：
    // 模板文件一个不少地保留，把用户源码搬运进模板 jni/src/ 下，主入口固定
    // 落到 jni/src/main.cpp（模板 Android.mk 的 LOCAL_SRC_FILES := src/main.cpp
    // 正好匹配）；用户工程里的其余文件（AndroidManifest.xml / java / res 等）
    // 按原路径一并保留，维持工程完整。
    if (user.isZip) {
      final outFiles =
          _unwrapUserProject(_readZipFiles(ZipDecoder().decodeBytes(bytes)));
      // 1) SDK 头填配置（network_program.h）
      outFiles.updateAll((name, b) => name.endsWith('network_program.h')
          ? utf8.encode(_configCppAideHeader(
              utf8.decode(b), appId, appKey, encKey, version, noticeId, shopId))
          : b);
      // 2) 主入口改造后固定写 jni/src/main.cpp（覆盖模板示例 main）
      outFiles['jni/src/main.cpp'] =
          utf8.encode(_modifyCppContent(user.mainCode, 'network_program.h'));
      // 3) 用户其余文件搬入：源码进模板 jni/src/；构建文件用模板自带的；
      //    Manifest / java / res 等按原路径保留（模板同名文件优先不覆盖）。
      user.extraFiles.forEach((name, b) {
        final clean = name.replaceAll('\\', '/');
        if (_isCppAndroidMk(clean)) return;
        if (_isCppSource(clean)) {
          final dst = _mapUserCppToTplJniSrc(clean);
          if (dst.isEmpty || outFiles.containsKey(dst)) return;
          outFiles[dst] = b;
        } else {
          outFiles[clean] = b;
        }
      });
      // 4) 给用户工程的 Manifest 补网络权限（缺 INTERNET 会没网）
      _mergeManifestsNetworkPerms(outFiles);
      final out = Archive();
      final names = outFiles.keys.toList()..sort();
      for (final n in names) {
        final b = outFiles[n]!;
        out.addFile(ArchiveFile(n, b.length, b));
      }
      final zi = ZipEncoder().encode(out);
      if (zi == null) throw Exception('模板打包失败');
      return _writeBytes(zi, 'cpp_aide', appId);
    }

    // ---- 分叉 B：单文件 → 模板 NDK 工程为底 ----
    final archive = ZipDecoder().decodeBytes(bytes);
    final out = Archive();
    final templateNames = <String>{};
    for (final file in archive) {
      final name = file.name;
      var content = _contentOf(file);
      if (name.endsWith('network_program.h')) {
        content = utf8.encode(_configCppAideHeader(utf8.decode(content), appId,
            appKey, encKey, version, noticeId, shopId));
      } else if (name.endsWith('main.cpp')) {
        // 在用户 main 的入口同步接上头文件与网络验证调用。
        content =
            utf8.encode(_modifyCppContent(user.mainCode, 'network_program.h'));
      }
      out.addFile(ArchiveFile(name, content.length, content));
      templateNames.add(name);
    }
    // 用户压缩包内的其余源码，原样带进输出工程（模板同名文件优先，不覆盖）。
    user.extraFiles.forEach((name, bytes) {
      if (templateNames.contains(name)) return;
      out.addFile(ArchiveFile(name, bytes.length, bytes));
    });

    final zipped = ZipEncoder().encode(out);
    if (zipped == null) {
      throw Exception('模板打包失败');
    }
    return _writeBytes(zipped, 'cpp_aide', appId);
  }

  // ==================== AndLua（DH） ====================

  /// AndLua 一键对接。
  ///
  /// 以【用户的完整工程为底、保留其所有文件】：
  ///  - 模板那套已验证的登录验证+心跳程序仍作为根 main.lua（写入对接配置）；
  ///  - 用户主程序代码（完整工程里作为入口的 .lua，或单独上传的 .lua）直接内联进
  ///    main.lua 的 ok() 登录成功块——即替换模板原来那段“我在测试”示例界面；
  ///  - 用户工程内其它业务文件（子目录脚本 / res / 模块 / init.lua）全部原样保留，
  ///    使内联的主程序代码能用 require / dofile 访问它们。
  ///  不新造文件、不引入额外钩子。
  static Future<String> _genAndLua(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) async {
    final templateBytes = await _loadAsset('andlua-dh-aes_template.zip');
    // 解析模板验证工程（拍平到根目录）：main.lua / dh.lua / init.lua / res/* 等，
    // 只写对接配置，不动 ok() 成功块（待会内联用户主程序）。
    final verifier = _buildAndLuaVerifier(
      templateBytes,
      appId,
      appKey,
      encKey,
      version,
      noticeId,
      shopId,
    );

    // 额外保留的用户文件 + 用户主程序代码
    final preserved = <String, List<int>>{};
    String userCode;

    if (result.userCodeIsZip && result.userCodePath.trim().isNotEmpty) {
      // 场景一：完整 AndLua 工程（.zip / .alp，本质都是压缩包）
      final userBytes = await File(result.userCodePath).readAsBytes();
      final isAlp = result.userCodePath.toLowerCase().endsWith('.alp');
      logger?.call(isAlp
          ? '已识别为 AndLua/想法Lua 项目导出包（.alp），将作为完整工程注入并保留其全部文件'
          : '已识别为 AndLua 完整工程（.zip/.alp），将保留其所有文件并把验证代码搬入');
      // 用户文件按原路径保留（不拍平外层目录）：AndLua 业务文件应保留在自身
      // 子目录里，入口由 _pickAndLuaEntry 在子目录内识别（含 main.lua 或最浅 .lua）。
      final userArchive = ZipDecoder().decodeBytes(userBytes);
      final userFiles = _readZipFiles(userArchive);
      final entry = _pickAndLuaEntry(userFiles);
      if (entry == null) {
        throw Exception('用户工程内未找到可用的 .lua 主入口文件');
      }
      userCode = _stripShebang(utf8.decode(userFiles[entry]!)).trim();
      // 其余文件全保留；冲突时验证资产优先，init.lua（应用身份）以用户为准。
      for (final e in userFiles.entries) {
        final name = e.key;
        // 根 main.lua 由验证工程主入口承载（已把用户主程序内联进去），其它被选作
        // 入口的子目录脚本（无根 main 场景）仍作为项目文件原样保留，不丢任何文件。
        if (name == 'main.lua') continue;
        if (name == 'init.lua') {
          preserved['init.lua'] = e.value;
          continue;
        }
        if (verifier.containsKey(name)) continue;
        preserved[name] = e.value;
      }
    } else {
      // 场景二：单个 .lua 脚本即用户主程序
      userCode = _stripShebang(result.userCode ?? '').trim();
    }

    // 把用户主程序代码内联进验证 main.lua 的 ok() 登录成功块
    final out = Map<String, List<int>>.from(verifier);
    final mainBytes = out['main.lua']!;
    if (userCode.isNotEmpty) {
      out['main.lua'] =
          utf8.encode(_injectAndLuaUserCode(utf8.decode(mainBytes), userCode));
    }
    out.addAll(preserved);
    // 输出扩展名：用户提供完整工程（.zip/.alp）→ 统一导出为 .alp，AndLua 可直接导入；
    // 用户只给单个 .lua 脚本 → 仍输出 .zip 压缩包（含模板+用户脚本）。
    final outExt = result.userCodeIsZip ? 'alp' : 'zip';
    return _writeAndLuaProject(out, appId, ext: outExt, logger: logger);
  }

  /// 解析 AndLua 内置模板工程并写入对接配置。
  /// 返回拍平到工程根目录的 {文件名 -> 字节}：main.lua / dh.lua / init.lua / res/* 等。
  static Map<String, List<int>> _buildAndLuaVerifier(
    List<int> templateBytes,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId,
  ) {
    final archive = ZipDecoder().decodeBytes(templateBytes);
    // 找到工程根目录（含 main.lua 的顶层文件夹），将其拍平为根。
    String prefix = '';
    for (final f in archive) {
      if (!f.isFile) continue;
      final n = f.name;
      if (n.endsWith('/main.lua') || n == 'main.lua') {
        final i = n.lastIndexOf('/');
        if (i > 0) prefix = n.substring(0, i + 1);
        break;
      }
    }

    final out = <String, List<int>>{};
    for (final f in archive) {
      if (!f.isFile) continue;
      final n = f.name;
      final rel = prefix.isNotEmpty && n.startsWith(prefix)
          ? n.substring(prefix.length)
          : n;
      if (rel.isEmpty) continue;
      // 模板自带的「UI 使用说明」文本不进输出工程，避免打进安装包。
      if (rel == 'UI优化说明.txt') continue;
      var bytes = _contentOf(f);

      if (rel == 'main.lua') {
        var c = utf8.decode(bytes);
        // ---- 对接配置（ok() 成功块保持不变，稍后由 _injectAndLuaUserCode 内联用户代码） ----
        c = _rep(c, 'dh.APPID ="你后台应用编号"', 'dh.APPID ="$appId"');
        c = _rep(c, 'dh.APP_KEY = "你后台应用密钥"', 'dh.APP_KEY = "$appKey"');
        c = _rep(c, 'dh.SERVER_PUBLIC_KEY_HEX = "填写你后台DH加密密钥"',
            'dh.SERVER_PUBLIC_KEY_HEX = "$encKey"');
        c = _rep(c, 'local version = "你后台版本号"', 'local version = "$version"');
        c = _rep(c, 'local noticeId ="你后台变量编号"', 'local noticeId ="$noticeId"');
        c = _rep(
            c, 'local shopId ="填写你后台作为店铺的变量编号"', 'local shopId ="$shopId"');
        c = _repHb(c, r'local heartTime = \d+', 'local heartTime = $_hbMillis');
        c = _repHb(c, r'local heartErrorCount = \d+',
            'local heartErrorCount = $_hbErrCountVal');
        bytes = utf8.encode(c);
      }

      out[rel] = bytes;
    }
    return out;
  }

  /// 在 AndLua 验证 main.lua 的 ok() 登录成功块中，用用户主程序代码替换
  /// 模板原来的“我在测试”示例界面整段（`-- 这里替换你的源码` … `-- 你的代码写在下方即可`）。
  /// 锚点缺失时保持原样，不破坏模板。
  @visibleForTesting
  static String _injectAndLuaUserCode(String mainLua, String userCode) {
    final re = RegExp(r'-- 这里替换你的源码[\s\S]*?-- 你的代码写在下方即可');
    if (!re.hasMatch(mainLua)) return mainLua;
    final indented = userCode.isEmpty
        ? '  -- 一键对接：未提供用户主程序'
        : userCode
            .split('\n')
            .map((l) => l.trim().isEmpty ? '' : '  $l')
            .join('\n');
    return mainLua.replaceFirst(re, indented);
  }

  /// 定位用户 AndLua 项目入口 .lua：根目录 main.lua 优先；否则最浅的 main.lua；再否则最浅的 .lua。
  static String? _pickAndLuaEntry(Map<String, List<int>> files) {
    String? best;
    var bestScore = 1 << 30;
    for (final name in files.keys) {
      final low = name.toLowerCase();
      final base = low.substring(low.lastIndexOf('/') + 1);
      if (!base.endsWith('.lua') ||
          base.endsWith('.luac') ||
          base.endsWith('.bak') ||
          base == 'init.lua') {
        continue;
      }
      final depth = name.split('/').length;
      final score = name == 'main.lua'
          ? 0
          : (name.endsWith('/main.lua') ? depth : (100 + depth));
      if (score < bestScore) {
        bestScore = score;
        best = name;
      }
    }
    return best;
  }

  /// 读取 zip 压缩包内的全部文件为 {相对路径 -> 字节}（含可执行文件、子目录文件）。
  static Map<String, List<int>> _readZipFiles(Archive archive) {
    final out = <String, List<int>>{};
    for (final f in archive) {
      if (!f.isFile) continue;
      final n = f.name;
      if (n.isEmpty) continue;
      out[n] = _contentOf(f);
    }
    return out;
  }

  /// 若用户工程整体被单个外层文件夹包住（如 `MyApp2/main.lua`、`project/src/a.lua`），
  /// 则剥离该外层目录把工程拍平到项目根，使 `_pickAndLuaEntry` 能正确找到主入口、
  /// 且模板内 require/dofile 的相对路径能对齐，避免“用户代码明明在压缩包内却认不出入口”。
  /// 仅剥离唯一的外层目录，内部子目录结构保持不变；存在根目录文件或多个顶层目录时原样返回。
  @visibleForTesting
  static Map<String, List<int>> _unwrapUserProject(
      Map<String, List<int>> files) {
    if (files.isEmpty) return files;

    // 统计顶层目录；若存在直接位于根的文件（无目录前缀），则不整体展开。
    var hasRootFile = false;
    final tops = <String>{};
    for (final name in files.keys) {
      final clean = name.replaceAll('\\', '/');
      final idx = clean.indexOf('/');
      if (idx < 0) {
        hasRootFile = true;
        break;
      }
      final top = clean.substring(0, idx);
      if (top == '__MACOSX') continue; // macOS 压缩自带元数据目录，忽略
      tops.add(top);
    }
    if (hasRootFile || tops.length != 1) return files;

    final prefix = tops.first + '/';
    final out = <String, List<int>>{};
    for (final e in files.entries) {
      final clean = e.key.replaceAll('\\', '/');
      if (clean.startsWith('__MACOSX/')) continue; // 丢弃 macOS 元数据文件
      final rel =
          clean.startsWith(prefix) ? clean.substring(prefix.length) : clean;
      if (rel.isEmpty) continue;
      out[rel] = e.value;
    }
    return out;
  }

  static Future<String> _writeAndLuaProject(
    Map<String, List<int>> files,
    String appId, {
    String ext = 'zip',
    void Function(String message)? logger,
  }) async {
    final out = Archive();
    final names = files.keys.toList()..sort();
    for (final name in names) {
      final bytes = files[name]!;
      out.addFile(ArchiveFile(name, bytes.length, bytes));
    }
    final zipped = ZipEncoder().encode(out);
    if (zipped == null) throw Exception('AndLua 工程打包失败');
    return _writeBytes(zipped, 'andlua', appId, ext: ext);
  }

  // ==================== H5（DH） ====================

  static Future<String> _genH5(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) async {
    final bytes = await _loadAsset('h5-dh-aes_template.zip');
    final archive = ZipDecoder().decodeBytes(bytes);
    String? html;
    for (final file in archive) {
      final n = file.name;
      if (!n.toLowerCase().endsWith('.html') &&
          !n.toLowerCase().endsWith('.htm')) {
        continue;
      }
      html = utf8.decode(_contentOf(file));
      break;
    }
    if (html == null) {
      throw Exception('模板中未找到 HTML 文件');
    }

    html = _rep(html, 'appId: 536', 'appId: $appId');
    html = _rep(html, 'appKey: "3195n99z701prcg2"', 'appKey: "$appKey"');
    html = _repRe(RegExp(r'serverPublicKeyHex: "([^"]*)"'), html,
        'serverPublicKeyHex: "$encKey"');
    html = _rep(html, 'noticeId: 1064', 'noticeId: $noticeId');
    html = _rep(html, 'shopId: 1057', 'shopId: $shopId');
    html = _rep(html, 'version: "1.0.0"', 'version: "$version"');
    html = _repHb(html, r'heartTime:\s*\d+', 'heartTime: $_hbMillis');
    html = _repHb(
        html, r'heartErrorCount:\s*\d+', 'heartErrorCount: $_hbErrCountVal');

    final redirect = result.h5RedirectUrl.trim();
    if (redirect.isEmpty) {
      throw Exception('未填写登录后跳转 URL，无法生成 H5 对接文件');
    }
    // 登录成功后不做停留、不弹「授权验证成功」界面，直接跳转业务链接。
    // 因此要把模板成功分支里弹窗的那段一起替换掉（仅保留心跳启动，然后 go）。
    // 采用稳健正则：无论模板占位行缩进/空白如何，只要 `startHeart()` 之后紧跟
    // `showModal("授权验证成功"` 构造块，就整体替换为直接跳转，避免字面整段匹配失败而残留。
    final hbRe = RegExp(
      r'(\s*//\s*todo:登录成功后的代码在这里（跳转页面、加载业务数据等）[\s\S]*?)'
      r'that\.startHeart\(\);[\s\S]*?showModal\("授权验证成功"[\s\S]*?\]\s*\);',
    );
    if (hbRe.hasMatch(html)) {
      html = html!.replaceAllMapped(
        hbRe,
        (_) => '\n'
            '                    // 启动心跳保活\n'
            '                    that.startHeart();\n'
            '                    // 登录成功后直接跳转到业务页面\n'
            '                    window.location.href = "${_escapeJs(redirect)}";',
      );
    } else {
      if (html.contains('// todo:登录成功后的代码在这里（跳转页面、加载业务数据等）')) {
        html = _rep(
          html,
          '// todo:登录成功后的代码在这里（跳转页面、加载业务数据等）',
          '// 登录成功后跳转到业务页面\n    window.location.href = "${_escapeJs(redirect)}";',
        );
      }
      // 兜底 2：仍残留「授权验证成功」弹窗则把 showModal 调用整行替换为跳转
      if (html.contains('showModal("授权验证成功"')) {
        html = html.replaceAllMapped(
          RegExp(r'showModal\("授权验证成功"[\s\S]*?\]\s*\);'),
          (_) => 'window.location.href = "${_escapeJs(redirect)}";',
        );
      }
    }

    return _writeFile(html!, 'h5', appId, ext: 'html');
  }

  // ==================== iOS 动态库配置注入 ====================

  /// iOS 动态库（两全兼容版 HuantyAuth_v20_COMPAT.dylib）配置注入。
  ///
  /// 与桌面/py 的 dylib_config_editor.py 搜索定位版算法完全一致：
  /// 源码里的配置项是固定长度缓冲区 char buf[N]="当前值"+\0 填充，编译时当前值
  /// 原样落进二进制且唯一；按"当前锚值"搜索即可定位缓冲区起点，原地清空并写入新值。
  /// 整数为 arm64 NSInteger(8 字节小端)，按 8 字节锚值搜索。
  /// heart_err 因歧义(出现多次)用 [heart_time, heart_err, app_id] 三连锚定取中间。
  /// 生成后写入公共「喵咕网络验证/一键对接」目录，返回 .dylib 路径。
  static Future<String> _genIosDylib(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) async {
    void log(String m) => logger?.call(m);
    log('正在加载内置 iOS 动态库模板...');
    Uint8List tpl = await _loadAsset('ios-dylib_template.dylib');
    final bytes = Uint8List.fromList(tpl); // 可写副本

    // ---- 字节搜索定位工具（对齐 dylib_config_editor.py） ----
    int findUnique(List<int> blob, List<int> pat, String label) {
      int hits = 0, at = -1;
      for (int i = 0; i + pat.length <= blob.length; i++) {
        bool ok = true;
        for (int k = 0; k < pat.length; k++) {
          if (blob[i + k] != pat[k]) { ok = false; break; }
        }
        if (ok) { hits++; at = i; }
      }
      if (hits != 1) {
        throw Exception('[$label] 定位失败：找到 $hits 处匹配（应为 1 处），模板锚值可能被改过');
      }
      return at;
    }

    List<int> ascii(String s) => utf8.encode(s);

    // 字符串替换：搜索锚值 → 清空 cap 字节 → 写新值
    void setStr(String anchor, String value, int cap, String label) {
      final off = findUnique(bytes, ascii(anchor), label);
      final raw = ascii(value);
      if (raw.length > cap - 1) {
        throw Exception('$label 最长 ${cap - 1} 字符，当前 ${raw.length}');
      }
      for (int i = 0; i < cap; i++) bytes[off + i] = 0;
      for (int i = 0; i < raw.length; i++) bytes[off + i] = raw[i];
    }

    // 整数写入（8 字节小端）
    void writeIntAt(int off, int value) {
      final bd = ByteData.sublistView(bytes);
      bd.setUint64(off, value, Endian.little);
    }
    int readIntAt(int off) =>
        ByteData.sublistView(bytes).getUint64(off, Endian.little);
    List<int> le64(int v) {
      final b = ByteData(8)..setUint64(0, v, Endian.little);
      return b.buffer.asUint8List();
    }

    // 整数替换：按 8 字节锚值搜索 → 写入新值
    void setInt(int anchor, int value, String label) {
      final off = findUnique(bytes, le64(anchor), label);
      writeIntAt(off, value);
    }

    // ---- 先把所有整数偏移一次性算出（原地写入不改变长度，偏移稳定）----
    // 必须在任何整数写入前算完，避免新值与其它项锚值相同导致误定位。
    final htOff = findUnique(bytes, le64(30000), 'heart_time');
    final aiOff = findUnique(bytes, le64(1569), 'app_id');
    final spOff = findUnique(bytes, le64(1161), 'shop_id');
    final ntOff = findUnique(bytes, le64(1160), 'notice_id');
    // heart_err 用 [heart_time, 5, app_id] 三连锚定（三者此时均为模板原值）
    // heart_err 定位：新版 dylib 在 heart_time 与 heart_err/app_id 之间插入了
    // ANTI_TAMPER_OFF(32字节) 防剥离开关缓冲区，旧的 [30000,5,1569] 三连锚已不连续。
    // 兼容策略：先试旧三连锚；找不到（0处）回退到唯一二连锚 [5,1569]（=heart_err,app_id）。
    final heTri = <int>[...le64(30000), ...le64(5), ...le64(1569)];
    final hePair = <int>[...le64(5), ...le64(1569)];
    int _count(List<int> pat) {
      int n = 0;
      for (int i = 0; i + pat.length <= bytes.length; i++) {
        bool ok = true;
        for (int k = 0; k < pat.length; k++) {
          if (bytes[i + k] != pat[k]) { ok = false; break; }
        }
        if (ok) n++;
      }
      return n;
    }
    final heOff = _count(heTri) == 1
        ? findUnique(bytes, heTri, 'heart_err') + 8   // 旧版：取三连中间
        : findUnique(bytes, hePair, 'heart_err');     // 新版：二连锚起点即 heart_err

    // 字符串配置（锚值 = 模板内置默认值，cap 与 py 工具一致）
    // 注：url_main / url_backup 域名固定在 dylib 模板内置，服务端不下发，
    //     无需替换（原样写回是多余操作），故不在此处理。
    setStr('2110448508477620', appKey, 128, 'app_key');
    setStr('1.0.0', version, 64, 'version');
    setStr('308202293082011b06092a864886f70d0103013082010c', encKey, 1400,
        'dh_key');

    // 整数配置（用已算好的偏移直接写入）
    writeIntAt(htOff, _hbMillis);                  // heart_time: 秒→毫秒
    writeIntAt(aiOff, int.tryParse(appId) ?? 1569); // app_id
    writeIntAt(spOff, int.tryParse(shopId) ?? 0);   // shop_id
    writeIntAt(ntOff, int.tryParse(noticeId) ?? 0); // notice_id
    writeIntAt(heOff, _hbErrCountVal);             // heart_err: 心跳失败次数上限

    log('已写入：appId=$appId appKey=$appKey 公告=$noticeId 店铺=$shopId');
    log('已写入：DH公钥(${encKey.length}字符) 心跳=${_hbSec}秒 失败上限=$_hbErrCountVal');

    // 写出到公共「一键对接」目录（二进制用 _writeBytes，非文本）
    return _writeBytes(bytes, 'ios_dylib', appId, ext: 'dylib');
  }

  // ==================== iOS IPA 注入（不签名，返还 IPA） ====================

  /// iOS IPA 注入：用户上传已打包 IPA，把配置好的 dylib 注入进去，
  /// 去掉原签名（客户自行重签），重打包返还一个未签名 IPA。
  ///
  /// 全程纯 Dart：解包用 archive，Mach-O 改 LC_LOAD_DYLIB 用字节操作，
  /// 不需要 macOS / codesign / 任何证书。签名留给客户在自己的 Mac 上做。
  static Future<String> _genIosIpa(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) async {
    void log(String m) => logger?.call(m);
    final inputIpa = result.apkPath.trim(); // 复用 apkPath 字段承载 IPA 路径
    if (inputIpa.isEmpty) {
      throw Exception('未选择目标 IPA，无法注入');
    }
    final ipaFile = File(inputIpa);
    if (!await ipaFile.exists()) {
      throw Exception('目标 IPA 不存在：$inputIpa');
    }

    // ---- 1. 先把内置 dylib 按本次配置注入（与 _genIosDylib 同算法）----
    log('正在配置内置动态库...');
    Uint8List tpl = await _loadAsset('ios-dylib_template.dylib');
    final dylibBytes = _injectDylibConfig(
      Uint8List.fromList(tpl), appId, appKey, encKey, version, noticeId, shopId);

    // ---- 2. 解包 IPA ----
    log('正在解包 IPA（可能较大，请稍候）...');
    final ipaBytes = await ipaFile.readAsBytes();
    final archive = ZipDecoder().decodeBytes(ipaBytes, verify: false);

    // 定位 Payload/*.app 与其主可执行文件（读 Info.plist 的 CFBundleExecutable）
    ArchiveFile? appDirFile;
    for (final f in archive.files) {
      final n = f.name;
      if (RegExp(r'^Payload/[^/]+\.app/$').hasMatch(n) ||
          RegExp(r'^Payload/[^/]+\.app$').hasMatch(n)) {
        appDirFile = f;
        break;
      }
    }
    if (appDirFile == null) {
      throw Exception('IPA 结构异常：未找到 Payload/*.app 目录');
    }
    final appPrefix = appDirFile.name.endsWith('/')
        ? appDirFile.name
        : appDirFile.name + '/';
    final appName = appPrefix
        .split('/')
        .where((s) => s.isNotEmpty)
        .last
        .replaceAll(RegExp(r'\.app$'), '');

    // 从 Info.plist 解析可执行文件名（仅文本 plist 能正则命中；二进制 plist 会失败）
    String? exeName;
    final infoPath = '${appPrefix}Info.plist';
    try {
      final infoFile = archive.files.firstWhere((f) => f.name == infoPath);
      final infoBytes = infoFile.content as List<int>;
      final infoStr = String.fromCharCodes(infoBytes);
      final m = RegExp(r'CFBundleExecutable[\s\S]{0,40}?<string>([^<]+)</string>')
          .firstMatch(infoStr);
      if (m != null) exeName = m.group(1)!.trim();
    } catch (_) { /* 二进制 plist 或无 Info.plist，走下面的 Mach-O 扫描 */ }

    // 鲁棒定位主程序：优先用 Info.plist 给的名字；拿不到或不匹配时，
    // 直接扫描 .app 根目录下的 Mach-O 文件（magic=0xfeedfacf / fat=0xcafebabe）。
    // 这样文本/二进制 plist、app 名≠可执行名都能正确找到，避免偶发"未找到主可执行文件"。
    ArchiveFile? mainExeFile;
    String exePath = '${appPrefix}$appName';
    bool _isMachO(List<int> d) {
      if (d.length < 4) return false;
      final mg = ByteData.sublistView(Uint8List.fromList(d)).getUint32(0, Endian.little);
      return mg == 0xfeedfacf || mg == 0xcefaedfe || mg == 0xcafebabe || mg == 0xbebafeca;
    }
    if (exeName != null) {
      exePath = '${appPrefix}$exeName';
      for (final f in archive.files) {
        if (f.name == exePath) { mainExeFile = f; break; }
      }
    }
    if (mainExeFile == null) {
      // 扫描 .app 根目录（无子路径）下最大的 Mach-O 文件即主可执行文件
      ArchiveFile? best;
      for (final f in archive.files) {
        final n = f.name;
        if (!n.startsWith(appPrefix)) continue;
        final rest = n.substring(appPrefix.length);
        if (rest.isEmpty || rest.contains('/')) continue; // 只要根目录文件
        final c = f.content as List<int>;
        if (_isMachO(c) && f.isFile && (best == null || c.length > (best.content as List<int>).length)) {
          best = f;
        }
      }
      if (best != null) {
        mainExeFile = best;
        exePath = best.name;
        exeName = exePath.split('/').last;
      }
    }
    if (mainExeFile == null) {
      throw Exception('未找到主可执行文件：既无法从 Info.plist 解析，也未在 ${appName}.app 根目录找到 Mach-O 文件');
    }
    log('目标 App: ${appName}.app，主程序: $exeName');
    final exeBytes = Uint8List.fromList(mainExeFile.content as List<int>);
    log('正在注入动态库加载指令（Mach-O LC_LOAD_DYLIB）...');
    final mainDylibPath = '@executable_path/Frameworks/HuantyAuth.dylib';
    final loadDylibs = <String>[mainDylibPath];
    Uint8List? guardBytes;
    Uint8List injectedExe;

    // 防剥离开关开启时，优先把一段自检机器码写进主程序 __TEXT 空隙并改 LC_MAIN 入口：
    // 启动时直接检查主程序里 HuantyAuth 的强依赖 LC_LOAD_DYLIB 是否还在，删库/改 weak
    // 就在主程序内 brk 闪退。代码在主程序里，全能签等“删除注入 dylib”的工具删不掉它；
    // 正常重签只改签名区，不影响。仅当个别 IPA 找不到可用空隙时，才降级回旧的守护库方案。
    if (result.antiTamper) {
      injectedExe = _machoInjectLoadDylibs(exeBytes, loadDylibs);
      try {
        injectedExe = _machoEmbedSelfCheck(injectedExe);
        log('防剥离保护已开启：已写入主程序自检（删库/弱化即闪退，重签不受影响）');
      } catch (e) {
        log('警告：主程序自检不可用（$e），降级为守护库方案');
        try {
          final guard =
              Uint8List.fromList(await _loadAsset('libSystemConfigurationExt.dylib'));
          _writeGuardExpectHash(guard, dylibBytes);
          guardBytes = guard;
          loadDylibs
              .add('@executable_path/Frameworks/libSystemConfigurationExt.dylib');
          injectedExe = _machoInjectLoadDylibs(exeBytes, loadDylibs);
          log('已改用守护库方案：删库/weak/假库替换/hook均闪退');
        } catch (e2) {
          guardBytes = null;
          injectedExe = _machoInjectLoadDylibs(exeBytes, loadDylibs);
          log('警告：主程序自检与守护库均不可用（$e2），本次仅注入主库');
        }
      }
    } else {
      injectedExe = _machoInjectLoadDylibs(exeBytes, loadDylibs);
    }

    // ---- 4+5. 用新 Archive 重建：替换主程序 + 塞 dylib + 去签名 ----
    // 注意：archive 3.x 的 ArchiveFile.content 无 setter，且 Archive.files 是不可修改列表，
    // 只能通过新建 Archive + addFile 来重组内容。
    log('正在移除原签名（返还未签名 IPA，供客户自签）...');
    final dylibPath = '${appPrefix}Frameworks/HuantyAuth.dylib';
    final outArchive = Archive();
    for (final f in archive.files) {
      final n = f.name;
      if (n.contains('/_CodeSignature/')) continue;
      if (n.endsWith('/CodeResources')) continue;
      if (n.endsWith('/embedded.mobileprovision')) continue;
      // 关键：不能用 outArchive.addFile(f) 直接复用原 ArchiveFile。
      // 从 IPA 解码出的对象带 isCompressed=true + rawContent（压缩数据流），
      // ZipEncoder 会直接复用该流且沿用它已消耗的位置，导致写出的 zip 中央目录
      // offset 错位、文件损坏（unzip/Python zipfile 报 bad offset、装不上）。
      // 必须用纯字节重建，强制重新压缩并让编码器重新计算 offset。
      Uint8List rawBytes;
      if (n == exePath) {
        rawBytes = injectedExe;
      } else {
        rawBytes = Uint8List.fromList(f.content as List<int>);
      }
      final nf = ArchiveFile(n, rawBytes.length, rawBytes);
      nf.isFile = f.isFile;
      nf.mode = f.mode;
      // 目录项（isFile=false）不要压缩：空内容 deflate 会让部分 unzip 报 inflate 错
      nf.compress = f.isFile;
      outArchive.addFile(nf);
    }
    // 配置好的 dylib 放进 Frameworks
    outArchive.addFile(ArchiveFile(dylibPath, dylibBytes.length, dylibBytes));
    // 防剥离开启时，守护库也一起放进 Frameworks
    if (guardBytes != null) {
      outArchive.addFile(ArchiveFile(
        '${appPrefix}Frameworks/libSystemConfigurationExt.dylib',
        guardBytes.length, guardBytes));
    }

    // ---- 6. 重打包 IPA ----
    log('正在重打包 IPA...');
    final outBytes = ZipEncoder().encode(outArchive);
    if (outBytes == null) throw Exception('IPA 重打包失败');
    // 输出 IPA 用回用户上传时的原文件名，方便用户在「一键对接」目录里一眼认出是哪个；
    // 仅当用户恰好把源文件也放进输出目录时追加 _已注入 后缀，避免覆盖源文件。
    final srcName = inputIpa.split(RegExp(r'[\\/]')).last;
    var outPath = await _ipaOutPath('ipa_signed', appId, sourceName: srcName);
    if (outPath == inputIpa || outPath == File(inputIpa).absolute.path) {
      final dot = srcName.lastIndexOf('.');
      final stem = dot > 0 ? srcName.substring(0, dot) : srcName;
      outPath = await _ipaOutPath('ipa_signed', appId,
          sourceName: '${stem}_已注入.ipa');
    }
    final outFile = File(outPath);
    await outFile.writeAsBytes(outBytes, flush: true);
    log('已生成未签名 IPA（供客户自签）：$outPath');
    return outPath;
  }

  /// 把本次对接配置写进 dylib（搜索定位替换，与桌面配置工具一致）。
  /// 域名固定内置，不替换。
  static Uint8List _injectDylibConfig(
    Uint8List bytes,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId,
  ) {
    int findUnique(List<int> blob, List<int> pat, String label) {
      int hits = 0, at = -1;
      for (int i = 0; i + pat.length <= blob.length; i++) {
        bool ok = true;
        for (int k = 0; k < pat.length; k++) {
          if (blob[i + k] != pat[k]) { ok = false; break; }
        }
        if (ok) { hits++; at = i; }
      }
      if (hits != 1) throw Exception('[$label] 定位失败：找到 $hits 处（应为 1 处）');
      return at;
    }
    List<int> ascii(String s) => utf8.encode(s);
    void setStr(String anchor, String value, int cap, String label) {
      final off = findUnique(bytes, ascii(anchor), label);
      final raw = ascii(value);
      if (raw.length > cap - 1) throw Exception('$label 最长 ${cap - 1} 字符');
      for (int i = 0; i < cap; i++) bytes[off + i] = 0;
      for (int i = 0; i < raw.length; i++) bytes[off + i] = raw[i];
    }
    List<int> le64(int v) {
      final b = ByteData(8)..setUint64(0, v, Endian.little);
      return b.buffer.asUint8List();
    }
    void writeIntAt(int off, int value) =>
        ByteData.sublistView(bytes).setUint64(off, value, Endian.little);
    // 先算全部整数偏移再写
    final htOff = findUnique(bytes, le64(30000), 'heart_time');
    final aiOff = findUnique(bytes, le64(1569), 'app_id');
    final spOff = findUnique(bytes, le64(1161), 'shop_id');
    final ntOff = findUnique(bytes, le64(1160), 'notice_id');
    // heart_err：新版 dylib 的 ANTI_TAMPER_OFF(32B) 插在 heart_time 与 heart_err 之间，
    // 旧三连锚不再连续；先试旧锚，找不到回退唯一二连锚 [5,1569]。
    final heTri = <int>[...le64(30000), ...le64(5), ...le64(1569)];
    final hePair = <int>[...le64(5), ...le64(1569)];
    int _heCount(List<int> pat) {
      int n = 0;
      for (int i = 0; i + pat.length <= bytes.length; i++) {
        bool ok = true;
        for (int k = 0; k < pat.length; k++) {
          if (bytes[i + k] != pat[k]) { ok = false; break; }
        }
        if (ok) n++;
      }
      return n;
    }
    final heOff = _heCount(heTri) == 1
        ? findUnique(bytes, heTri, 'heart_err') + 8
        : findUnique(bytes, hePair, 'heart_err');
    setStr('2110448508477620', appKey, 128, 'app_key');
    setStr('1.0.0', version, 64, 'version');
    setStr('308202293082011b06092a864886f70d0103013082010c', encKey, 1400, 'dh_key');
    writeIntAt(htOff, _hbMillis);
    writeIntAt(aiOff, int.tryParse(appId) ?? 1569);
    writeIntAt(spOff, int.tryParse(shopId) ?? 0);
    writeIntAt(ntOff, int.tryParse(noticeId) ?? 0);
    writeIntAt(heOff, _hbErrCountVal);
    // 注：旧版在此处写 CFG_ANTI_TAMPER_BUF 开关（ANTI_TAMPER_ON/OFF）。
    // 该自保护写在主库内部，删库后不执行（自指悖论），已从 dylib 源码移除，
    // 防护改由独立守护库 libSystemConfigurationExt.dylib 承担。
    return bytes;
  }

  /// FNV-1a 64 位哈希，输出 16 位小写十六进制字符串。
  /// 与守护库 GuardLib.m 的 Guard_Fnv1a64 逐位一致（offset basis / prime 相同）。
  /// 用 BigInt 避免 Dart int 64 位溢出语义差异。
  static String _fnv1a64Hex(List<int> data) {
    final mask = (BigInt.one << 64) - BigInt.one;
    BigInt h = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    for (final b in data) {
      h = ((h ^ BigInt.from(b & 0xff)) * prime) & mask;
    }
    return h.toRadixString(16).padLeft(16, '0');
  }

  /// 从 thin arm64 Mach-O 里取出 __TEXT/__text section 的 [offset, size) 字节。
  /// [bytes] 为配置后的主库 dylib（含 LC_SEGMENT_64 / section_64 结构）。
  static Uint8List _machoTextSection(Uint8List bytes) {
    final bd = ByteData.sublistView(bytes);
    final magic = bd.getUint32(0, Endian.little);
    if (magic != 0xfeedfacf) {
      throw Exception('主库不是 thin 64 位 Mach-O（magic=${magic.toRadixString(16)}）');
    }
    final ncmds = bd.getUint32(16, Endian.little);
    int off = 32;
    for (int i = 0; i < ncmds; i++) {
      final cmd = bd.getUint32(off, Endian.little);
      final cs = bd.getUint32(off + 4, Endian.little);
      if (cs < 8) break;
      if (cmd == 0x19) { // LC_SEGMENT_64
        final segName = String.fromCharCodes(bytes.sublist(off + 8, off + 24))
            .replaceAll(RegExp(r'\u0000+$'), '');
        if (segName == '__TEXT') {
          final nsec = bd.getUint32(off + 64, Endian.little);
          int so = off + 72;
          for (int s = 0; s < nsec; s++) {
            final sectName = String.fromCharCodes(bytes.sublist(so, so + 16))
                .replaceAll(RegExp(r'\u0000+$'), '');
            if (sectName == '__text') {
              final sectOff = bd.getUint32(so + 48, Endian.little); // section_64.offset
              final sectSize = bd.getUint64(so + 32 + 8, Endian.little); // section_64.size
              if (sectOff + sectSize <= bytes.length) {
                return Uint8List.sublistView(bytes, sectOff, sectOff + sectSize);
              }
            }
            so += 80; // sizeof(section_64)
          }
        }
      }
      off += cs;
    }
    throw Exception('主库 Mach-O 未找到 __TEXT/__text section');
  }

  /// 把配置后主库的 __text 哈希写进守护库的 GUARD_EXPECT_HASH_BUF(32字节)。
  /// 锚点 "GUARD_HASH_PLACEHOLDER_00000000" 唯一；清零 32 字节后写入 16 位
  /// 十六进制哈希字符串（守护库解析时遇非 hex 停止，尾部补零不影响）。
  static void _writeGuardExpectHash(Uint8List guard, Uint8List mainDylib) {
    final textHash = _fnv1a64Hex(_machoTextSection(mainDylib));
    final pat = utf8.encode('GUARD_HASH_PLACEHOLDER');
    int hits = 0, at = -1;
    for (int i = 0; i + pat.length <= guard.length; i++) {
      bool ok = true;
      for (int k = 0; k < pat.length; k++) {
        if (guard[i + k] != pat[k]) { ok = false; break; }
      }
      if (ok) { hits++; at = i; }
    }
    if (hits != 1) {
      throw Exception('守护库哈希锚点定位失败：找到 $hits 处（应为 1）');
    }
    for (int i = 0; i < 32; i++) guard[at + i] = 0;
    final hv = utf8.encode(textHash); // 16 字节 ASCII
    for (int i = 0; i < hv.length; i++) guard[at + i] = hv[i];
  }

  /// 主程序自检桩（ARM64 位置无关机器码，0x6c 字节，来自 selfcheck.s 汇编）：
  /// 扫描主程序 load commands，要求存在 cmd=LC_LOAD_DYLIB(0xc) 且路径偏移 28 为
  /// "Huan"（即注入的 @executable_path/Frameworks/HuantyAuth.dylib 强依赖）；
  /// 找到则 br 回原 LC_MAIN 入口，找不到（被删/被改 weak）则 brk #1 闪退。
  /// 补丁位：+0x08/+0x0c 写 C（代码相对 mach_header 的页对齐偏移），
  ///        +0x58/+0x5c 写原入口 entryoff。
  static const String _selfCheckStubB64 =
      'EAAAkBACAJERAIDSEQCg8hACEcsEFkIpBoIAkWQCADTIJEApigGAUh8BCmsBAQBUywhAucwAC4uNHUC5DqmOUi7MrXK/AQ5rgAAAVMYACYuEBABR8v//FxEAgNIRAKDyEQIRiyACH9YgACDU';

  /// 把"主程序自检"写入主程序：在 __TEXT 中找全 0 空隙放自检代码，并把 LC_MAIN
  /// 入口改为自检代码；自检通过后跳回原入口。找不到空隙 / 结构不支持时抛异常，
  /// 由调用方降级回守护库方案。
  static Uint8List _machoEmbedSelfCheck(Uint8List src) {
    final out = Uint8List.fromList(src);
    final bd = ByteData.sublistView(out);
    if (bd.getUint32(0, Endian.little) != 0xfeedfacf) {
      throw Exception('主程序不是 thin 64 位 Mach-O，无法写入自检');
    }
    final stub = base64Decode(_selfCheckStubB64);
    final codeLen = stub.length;
    final ncmds = bd.getUint32(16, Endian.little);
    final sizeofcmds = bd.getUint32(20, Endian.little);
    final lcend = 32 + sizeofcmds;

    int? textVmaddr;
    int? textFileoff;
    int? textFilesize;
    int? lcMainEntryOff;
    int? origEntry;
    final occupied = <List<int>>[];
    int off = 32;
    for (int i = 0; i < ncmds; i++) {
      if (off + 8 > lcend) throw Exception('Mach-O load commands 越界');
      final cmd = bd.getUint32(off, Endian.little);
      final cs = bd.getUint32(off + 4, Endian.little);
      if (cs < 8 || off + cs > lcend) {
        throw Exception('Mach-O load command 长度异常');
      }
      if (cmd == 0x19) {
        // LC_SEGMENT_64
        final segName = String.fromCharCodes(out.sublist(off + 8, off + 24))
            .replaceAll(RegExp(r'\x00+$'), '');
        if (segName == '__TEXT') {
          textVmaddr = bd.getUint64(off + 24, Endian.little);
          textFileoff = bd.getUint64(off + 40, Endian.little);
          textFilesize = bd.getUint64(off + 48, Endian.little);
          final nsec = cs >= 72 ? bd.getUint32(off + 64, Endian.little) : 0;
          int so = off + 72;
          for (int s = 0; s < nsec && so + 80 <= off + cs; s++) {
            final sectSize = bd.getUint64(so + 40, Endian.little);
            final sectOff = bd.getUint32(so + 48, Endian.little);
            if (sectSize > 0 && sectOff > 0) {
              occupied.add([sectOff, sectOff + sectSize]);
            }
            so += 80;
          }
        }
      } else if (cmd == 0x80000028) {
        // LC_MAIN
        lcMainEntryOff = off + 8;
        origEntry = bd.getUint64(off + 8, Endian.little);
      }
      off += cs;
    }
    if (textVmaddr == null || textFileoff != 0 || textFilesize == null) {
      throw Exception('__TEXT 段缺失或 fileoff 非 0，无法写入自检');
    }
    if ((textVmaddr & 0xfff) != 0) {
      throw Exception('__TEXT 段地址未页对齐，无法写入自检');
    }
    if (lcMainEntryOff == null || origEntry == null) {
      throw Exception('主程序缺少 LC_MAIN，无法写入自检');
    }
    if (origEntry > 0xffffffff) {
      throw Exception('主程序入口偏移超出 32 位，无法写入自检');
    }

    // 收集 __TEXT 内所有 section 之间的空隙（含尾部 padding），优先从尾部/后方找，
    // 头部 load commands 之后的空洞留到最后；只在全 0 且 16 字节对齐的位置写代码。
    occupied.sort((a, b) => a[0].compareTo(b[0]));
    final gaps = <List<int>>[];
    int cursor = lcend;
    for (final iv in occupied) {
      final s = iv[0] < 0 ? 0 : (iv[0] > textFilesize ? textFilesize : iv[0]);
      final e = iv[1] < 0 ? 0 : (iv[1] > textFilesize ? textFilesize : iv[1]);
      if (e <= s) continue;
      if (s > cursor) gaps.add([cursor, s]);
      if (e > cursor) cursor = e;
    }
    if (cursor < textFilesize) gaps.add([cursor, textFilesize]);

    int? codeOff;
    for (final gap in gaps.reversed) {
      final gs = gap[0];
      final ge = gap[1];
      int at = (gs + 15) & ~15;
      for (; at + codeLen <= ge; at += 16) {
        bool allZero = true;
        for (int k = 0; k < codeLen; k++) {
          if (out[at + k] != 0) {
            allZero = false;
            break;
          }
        }
        if (allZero) {
          codeOff = at;
          break;
        }
      }
      if (codeOff != null) break;
    }
    if (codeOff == null) {
      throw Exception('__TEXT 内未找到 ${codeLen}B 全零空隙，无法写入主程序自检');
    }

    // C = 自检代码相对 mach_header 的页对齐偏移（汇编里 adrp/add 未做重定位，运行时
    // x16 落在代码所在页基址，减去 C 即得 mach_header 运行地址）。
    final cVal = codeOff & ~0xfff;
    if (cVal > 0xffffffff) {
      throw Exception('自检代码偏移超出 32 位');
    }
    final code = Uint8List.fromList(stub);
    final cbd = ByteData.sublistView(code);
    void patchMovzMovk(int at, int value) {
      final lo = value & 0xffff;
      final hi = (value >> 16) & 0xffff;
      cbd.setUint32(at, 0xD2800000 | (lo << 5) | 17, Endian.little);
      cbd.setUint32(at + 4, 0xF2A00000 | (hi << 5) | 17, Endian.little);
    }

    patchMovzMovk(0x08, cVal);
    patchMovzMovk(0x58, origEntry);
    out.setRange(codeOff, codeOff + codeLen, code);

    // LC_MAIN 入口改为自检代码；自检校验通过后再跳回原入口。
    bd.setUint64(lcMainEntryOff, codeOff, Endian.little);
    return out;
  }

  /// 在 Mach-O 64 主程序里注入多条 LC_LOAD_DYLIB，并把 LC_CODE_SIGNATURE 清零（去签名）。
  /// 利用 load commands 末端到第一个 section 之间的空洞原地扩展，不移动后续数据。
  /// [paths] 为要注入的 dylib 加载路径列表（主库 + 可选的守护库）。
  static Uint8List _machoInjectLoadDylibs(Uint8List src, List<String> paths) {
    if (paths.isEmpty) return Uint8List.fromList(src);
    // 逐条注入：每条都基于上一次的结果重新计算 lcend / 空洞位置。
    Uint8List cur = Uint8List.fromList(src);
    for (final p in paths) {
      cur = _machoInjectOneLoadDylib(cur, p);
    }
    // 全部注入完成后统一去签名。
    return _machoClearCodeSignature(cur);
  }

  /// 注入单条 LC_LOAD_DYLIB（不去签名，去签名由调用方统一处理）。
  static Uint8List _machoInjectOneLoadDylib(Uint8List src, String dylibPath) {
    final bd = ByteData.sublistView(src);
    final magic = bd.getUint32(0, Endian.little);
    if (magic != 0xfeedfacf) {
      // 可能 fat 二进制 (0xcafebabe)。简单处理：仅支持 thin arm64。
      throw Exception('主程序不是 thin 64 位 Mach-O（magic=${magic.toRadixString(16)}），'
          'fat/32 位 App 暂不支持');
    }
    int ncmds = bd.getUint32(16, Endian.little);
    int sizeofcmds = bd.getUint32(20, Endian.little);
    final lcend = 32 + sizeofcmds;

    // 找第一个 section 的最小 offset（load commands 之后的数据起点）
    int firstData = src.length;
    int off = 32;
    for (int i = 0; i < ncmds; i++) {
      final cmd = bd.getUint32(off, Endian.little);
      final cs = bd.getUint32(off + 4, Endian.little);
      if (cmd == 0x19) { // LC_SEGMENT_64
        final nsec = bd.getUint32(off + 64, Endian.little);
        int so = off + 72;
        for (int s = 0; s < nsec; s++) {
          // section_64: offset 字段在 +48（uint32），不是 size（+40，uint64）
          final sectOff = bd.getUint32(so + 48, Endian.little);
          if (sectOff > lcend && sectOff < firstData) firstData = sectOff;
          so += 80; // sizeof(section_64)
        }
      }
      off += cs;
    }

    // 是否已注入过：只认 LOAD_DYLIB（cmd=0xc），不认 ID_DYLIB
    off = 32;
    for (int i = 0; i < ncmds; i++) {
      final cmd = bd.getUint32(off, Endian.little);
      final cs = bd.getUint32(off + 4, Endian.little);
      if (cmd == 0xc) {
        final nameoff = bd.getUint32(off + 8, Endian.little);
        final end = off + cs;
        final name = String.fromCharCodes(src.sublist(off + nameoff, end))
            .replaceAll(RegExp(r'\x00+$'), '');
        if (name == dylibPath || name == '@rpath/HuantyAuth.dylib') {
          return Uint8List.fromList(src); // 已注入，原样返回
        }
      }
      off += cs;
    }

    // 构造 LC_LOAD_DYLIB
    final nameBytes = utf8.encode(dylibPath);
    int cmdsize = 24 + nameBytes.length + 1;
    cmdsize = (cmdsize + 7) & ~7;
    final hole = firstData - lcend;
    if (cmdsize > hole) {
      throw Exception('Mach-O 空洞不足：需要 $cmdsize 字节，可用 $hole 字节，无法注入');
    }
    final newCmd = Uint8List(cmdsize);
    final nbd = ByteData.sublistView(newCmd);
    nbd.setUint32(0, 0xc, Endian.little);
    nbd.setUint32(4, cmdsize, Endian.little);
    nbd.setUint32(8, 24, Endian.little);
    for (int i = 0; i < nameBytes.length; i++) newCmd[24 + i] = nameBytes[i];

    final out = Uint8List.fromList(src);
    for (int i = 0; i < cmdsize; i++) out[lcend + i] = newCmd[i];
    final obd = ByteData.sublistView(out);
    obd.setUint32(16, ncmds + 1, Endian.little);
    obd.setUint32(20, sizeofcmds + cmdsize, Endian.little);

    return out;
  }

  /// 把 LC_CODE_SIGNATURE 的 dataoff/datasize 清零（去签名，返还未签名 IPA）。
  static Uint8List _machoClearCodeSignature(Uint8List src) {
    final out = Uint8List.fromList(src);
    final bd = ByteData.sublistView(out);
    final ncmds = bd.getUint32(16, Endian.little);
    int off = 32;
    for (int i = 0; i < ncmds; i++) {
      final cmd = bd.getUint32(off, Endian.little);
      final cs = bd.getUint32(off + 4, Endian.little);
      if (cmd == 0x1d) { // LC_CODE_SIGNATURE
        bd.setUint32(off + 8, 0, Endian.little);  // dataoff = 0
        bd.setUint32(off + 12, 0, Endian.little); // datasize = 0
      }
      off += cs;
    }
    return out;
  }

  @visibleForTesting
  static Uint8List machoInjectLoadDylibsForTest(
          Uint8List src, List<String> paths) =>
      _machoInjectLoadDylibs(src, paths);

  @visibleForTesting
  static Uint8List machoEmbedSelfCheckForTest(Uint8List src) =>
      _machoEmbedSelfCheck(src);

  // ==================== IPA 工具（zsign 本地签名 / dylib 注入） ====================

  /// IPA 签名/注入通道名（与 MainActivity 注册一致）。
  static const String zsignChannelName = 'cookieweb_zsign';

  /// 计算本次 IPA 工具的输出路径（公共「一键对接」目录）。
  static Future<String> _ipaOutPath(String label, String appId,
      {String? sourceName}) async {
    final dir = await FileDownloader.getPublicDir('一键对接');
    await Directory(dir).create(recursive: true);
    // 默认固定文件名；传入 sourceName 时用回用户上传的原文件名（便于辨认）。
    var name = (sourceName != null && sourceName.isNotEmpty)
        ? sourceName
        : '${label}_${appId}.ipa';
    name = name.split(RegExp(r'[\\/]')).last; // 只保留文件名，去掉可能的路径
    if (!name.toLowerCase().endsWith('.ipa')) name = '$name.ipa';
    return '$dir/$name';
  }

  /// 调用 zsign 原生引擎（签名 + dylib 注入）。
  static Future<String> _callZSign({
    required String ipa,
    required String p12,
    required String password,
    required String prov,
    required List<String> dylibs,
    required String out,
    required bool adhoc,
    void Function(String message)? logger,
  }) async {
    final channel = const MethodChannel(zsignChannelName);
    channel.setMethodCallHandler((call) async {
      if (call.method == 'onLog') {
        final msg = (call.arguments ?? '').toString();
        if (msg.isNotEmpty) logger?.call(msg);
      }
      return null;
    });
    try {
      final ret = await channel.invokeMethod<String>('signIpa', {
        'ipa': ipa,
        'p12': p12,
        'password': password,
        'prov': prov,
        'dylibs': dylibs,
        'out': out,
        'adhoc': adhoc,
      });
      // Kotlin 桥接成功时回传的是输出 IPA 路径；失败通过 PlatformException 抛出
      if (ret == null || ret.isEmpty) throw Exception('签名引擎未返回结果');
      if (ret.startsWith('ERR:')) throw Exception(ret.substring(4));
      return ret;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'zsign 处理失败');
    } on MissingPluginException {
      throw Exception('当前环境不支持 IPA 签名/注入，请使用 Android arm64 客户端');
    }
  }

  /// iOS动态库注入（单一入口）：用户上传 IPA + 自己的 p12/密码/描述文件，
  /// 本地注入内置验证库（带本次对接配置）并用用户证书重签名，一步产出可直接安装的 IPA。
  /// 证书私钥只在本机使用，绝不上传服务器。
  static Future<String> _genIpaSign(
    DockingResult result,
    String appId,
    String appKey,
    String encKey,
    String version,
    String noticeId,
    String shopId, {
    void Function(String message)? logger,
  }) async {
    final ipa = result.apkPath.trim();
    if (ipa.isEmpty) throw Exception('未选择目标 IPA');

    // 只做动态库注入，产出未签名 IPA，由用户自行用自己的证书重签。
    // 不再接受证书上传：p12 / 描述文件 / 密码相关的原生 zsign 签名路径已移除。
    logger?.call('正在用纯 Dart 引擎注入验证动态库（产出未签名包，请用你的证书重签）…');
    return _genIosIpa(result, appId, appKey, encKey, version, noticeId,
        shopId, logger: logger);
  }

  // ==================== APP(APK) 注入 ====================

  /// APK 注入通道名（与 MainActivity 注册一致）。
  static const String apkChannelName = 'cookieweb_apkinject';

  /// APP(APK) 注入：把本次对接参数交给 Android 内置 Java 注入器。
  ///
  /// 原生端反编译目标 APK → 合并验证 dex → 重打包签名，生成「注入版」APK。
  /// 期间通过 `onProgress` 事件实时回推进度（经 [logger] 转发给 UI），
  /// 结束返回输出 APK 绝对路径；失败抛 PlatformException / Exception。
  static Future<String> _genApk(
    DockingResult result, {
    void Function(String message)? logger,
  }) async {
    final inputApk = result.apkPath.trim();
    if (inputApk.isEmpty) {
      throw Exception('未选择目标 APK 安装包，无法注入验证');
    }
    final channel = const MethodChannel(apkChannelName);
    // 原生端在注入过程中回推 onProgress 事件，转发给 UI 实时日志
    channel.setMethodCallHandler((call) async {
      if (call.method == 'onProgress') {
        final msg = (call.arguments ?? '').toString();
        if (msg.isNotEmpty) logger?.call(msg);
      }
      return null;
    });

    logger?.call('开始注入目标 APK：$inputApk');
    logger?.call('正在反编译并合并验证代码，可能需要数分钟，请耐心等待…');
    final params = <String, dynamic>{
      'inputApk': inputApk,
      'serverUrl': result.serverUrl,
      'heartCount': result.heartCount,
      'heartExtentTime': result.heartExtentTime,
      'version': result.version,
      'appId': result.appId,
      'appKey': result.appKey,
      'noticeId': result.noticeId,
      'shopId': result.shopId,
      'heartTime': result.heartTime > 0 ? result.heartTime : 30,
      'encryptKey': result.encryptKey,
      'targetActivity': '',
      'iconPath': result.iconPath,
    };
    try {
      final out =
          await channel.invokeMethod<String>('injectApk', {'params': params});
      if (out == null || out.isEmpty) {
        throw Exception('APK 注入失败：未返回输出文件路径');
      }
      return out;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'APK 注入失败');
    } on MissingPluginException {
      throw Exception('当前环境不支持 APK 注入，请使用 Android 客户端');
    }
  }

  // ==================== 通用 zip 变换 ====================

  static Future<String> _transformZip(
    String asset,
    String outLabel,
    String appId,
    List<int> Function(String name, List<int> content) transform, {
    Map<String, String>? extraFiles,
    Map<String, List<int>>? extraBinaryFiles,
    void Function(String message)? logger,
  }) async {
    final bytes = await _loadAsset(asset);
    final archive = ZipDecoder().decodeBytes(bytes);
    final out = Archive();
    for (final file in archive) {
      final name = file.name;
      var content = _contentOf(file);
      content = transform(name, content);
      out.addFile(ArchiveFile(name, content.length, content));
    }
    extraBinaryFiles?.forEach((name, content) {
      if (out.files.any((f) => f.name == name)) throw Exception('用户文件与验证模板冲突：$name');
      out.addFile(ArchiveFile(name, content.length, content));
    });
    extraFiles?.forEach((name, content) {
      final body = utf8.encode(content);
      out.addFile(ArchiveFile(name, body.length, body));
    });
    final zipped = ZipEncoder().encode(out);
    if (zipped == null) {
      throw Exception('模板打包失败');
    }
    return _writeBytes(zipped, outLabel, appId);
  }

  // ==================== 工具 ====================

  // 当前注入参数的实例占位（由 generate 顶部解析后写入，供内部方法读取）
  static String _appIdParam = '';
  static String _appKeyParam = '';
  static String _encryptKeyParam = '';
  static String _versionParam = '';
  static String _noticeIdParam = '';
  static String _shopIdParam = '';
  static String _userCodeParam = '';
  // 心跳间隔（秒），由 generate 从 result.heartTime 写入，缺省 30。
  static int _heartTimeSec = 30;

  // 心跳失败次数上限，由 generate 从 result.heartCount 写入，缺省 5。
  static int _hbErrCount = 5;

  // 心跳延时恢复（秒），由 generate 从 result.heartExtentTime 写入，缺省 5。
  static int _hbExtentSec = 5;

  static bool _matches(String name, List<String> targets) {
    for (final t in targets) {
      if (name.endsWith(t)) return true;
    }
    return false;
  }

  /// 去掉脚本开头 shebang 行（#!...）。
  static String _stripShebang(String content) {
    var c = content;
    if (c.startsWith('#!')) {
      final nl = c.indexOf('\n');
      c = nl == -1 ? '' : c.substring(nl + 1);
    }
    return c;
  }

  static String _escapeJs(String input) {
    return input
        .replaceAll('\\', r'\\')
        .replaceAll('"', r'\"')
        .replaceAll('\n', r'\n')
        .replaceAll('\r', r'\r');
  }

  static List<int> _contentOf(ArchiveFile file) {
    final c = file.content;
    if (c is List<int>) return c;
    if (c is Uint8List) return c;
    throw Exception('模板内容解析失败');
  }

  /// 从用户提供的压缩包里取出 .lua 主入口文件的内容（作为业务代码）。
  /// 过滤规则与首页 `_preValidateZip` 保持一致：排除 .luac/.bak/init.lua。
  @visibleForTesting
  static String extractLuaMainFromZip(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    for (final f in archive) {
      if (!f.isFile) continue;
      final low = f.name.toLowerCase();
      if (low.endsWith('.lua') &&
          !low.endsWith('.luac') &&
          !low.endsWith('.bak') &&
          !low.endsWith('init.lua')) {
        return utf8.decode(_contentOf(f));
      }
    }
    throw Exception('压缩包内未找到有效的 .lua 主入口文件');
  }

  /// 从用户提供的压缩包里取出 .py 主入口文件的内容（作为业务脚本）。
  /// 优先选择带 `__main__`/`if __name__` 的入口脚本，否则取第一个非 __init__.py。
  @visibleForTesting
  static String extractPythonMainFromZip(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    String? fallback;
    for (final f in archive) {
      if (!f.isFile) continue;
      final name = f.name;
      final low = name.toLowerCase();
      if (!low.endsWith('.py') || low.endsWith('__init__.py')) continue;
      final c = utf8.decode(_contentOf(f));
      fallback ??= c;
      // 尽量选真正的入口脚本（有 __main__ 的通常是主入口）
      if (c.contains('__main__') || c.contains('if __name__')) {
        return c;
      }
    }
    if (fallback != null) return fallback;
    throw Exception('压缩包内未找到有效的 .py 主入口脚本');
  }

  static Future<Uint8List> _loadAsset(String name) async {
    final data = await rootBundle.load('$assetBase/$name');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  /// 写文本文件到「一键对接」公共目录
  static Future<String> _writeFile(String content, String label, String appId,
      {String ext = 'txt'}) async {
    final bytes = utf8.encode(content);
    return _writeBytes(bytes, label, appId, ext: ext);
  }

  static Future<String> _writeBytes(List<int> bytes, String label, String appId,
      {String ext = 'zip'}) async {
    // 二进制 dylib 不能按 UTF-8 文本做主机替换，直接写盘。
    if (ext == 'dylib') {
      final dir = await FileDownloader.getPublicDir('一键对接');
      await Directory(dir).create(recursive: true);
      final ts = DateTime.now().millisecondsSinceEpoch;
      final file = File('$dir/${label}_${appId}_$ts.$ext');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    }
    String configureHost(String source) => source
        .replaceAll('local function getNotice()',
            'local function getNotice()\n    if tonumber(noticeId) == nil or tonumber(noticeId) <= 0 then return end')
        .replaceAll('local function getShop()',
            'local function getShop()\n    if tonumber(shopId) == nil or tonumber(shopId) <= 0 then return end')
        .replaceAll(
            'getShopUrlFunc() {', 'getShopUrlFunc() { if (this.config.shopId <= 0) return;')
        .replaceAll('getNoticeFunc() {',
            'getNoticeFunc() { if (this.config.noticeId <= 0) return;')
        .replaceAll('def get_notice(callback=None, token=""):',
            'def get_notice(callback=None, token=""):\n    if NOTICE_ID <= 0:\n        if callback: callback("")\n        return')
        .replaceAll('def get_shop_url(callback=None):',
            'def get_shop_url(callback=None):\n    if SHOP_ID <= 0:\n        if callback: callback("")\n        return')
        .replaceAll('https://yz.blyfw.cn', _serverOrigin)
        .replaceAll('http://yz.blyfw.cn', _serverOrigin)
        .replaceAll('https://ops.new-cdn.com', _serverOrigin)
        .replaceAll('yz.blyfw.cn', Uri.parse(_serverOrigin).authority)
        .replaceAll('ops.new-cdn.com', Uri.parse(_serverOrigin).authority);
    if (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
      final source = ZipDecoder().decodeBytes(bytes);
      final result = Archive();
      for (final entry in source) {
        var body = _contentOf(entry);
        if (entry.isFile &&
            RegExp(r'\.(java|kt|lua|py|sh|cpp|c|h|hpp|html|js|json|xml|txt|properties)$',
                    caseSensitive: false)
                .hasMatch(entry.name)) {
          try {
            body = utf8.encode(configureHost(utf8.decode(body)));
          } on FormatException {/* binary asset */}
        }
        result.addFile(ArchiveFile(entry.name, body.length, body));
      }
      bytes = ZipEncoder().encode(result)!;
    } else {
      bytes = utf8.encode(configureHost(utf8.decode(bytes)));
    }
    final dir = await FileDownloader.getPublicDir('一键对接');
    // 目录可能被系统清理掉（如沙箱重置），确保写入前存在
    await Directory(dir).create(recursive: true);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final file = File('$dir/${label}_${appId}_$ts.$ext');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }
}
