import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'docking_api.dart';
import '../../core/network/api_client.dart';

/// 用户在对接过程中主动取消（版本取消 / 变量取消 / 任一环节返回）时抛出。
/// 调用方捕获后应中止整个对接流程、不继续下一步、也不跨到结果页。
class DockingCanceledException implements Exception {
  DockingCanceledException([this.message = '']);
  final String message;
  @override
  String toString() => '对接已取消';
}

/// 对接流程的回调日志接口（页面用实现类展示实时日志）
abstract class DockingLogger {
  void log(String message);
}

/// 空日志实现
class _VoidLogger implements DockingLogger {
  @override
  void log(String message) {}
}

/// 变量匹配结果（对应 Java VarMatchResult）
class VarMatchResult {
  int noticeId; // -1 表示需要创建
  int shopId; // -1 表示需要创建
  bool needCreate;
  bool needUserSelect;

  VarMatchResult({
    this.noticeId = -1,
    this.shopId = -1,
    this.needCreate = false,
    this.needUserSelect = false,
  });
}

/// 注入类型配置（对应 Java InjectionTypeConfig）
class InjectionTypeConfig {
  final String type;
  final String title;
  final String description;
  final int encryptType; // 0不加密 1AES 2DES 3RC4 4RSA 5SM4 7DH 8自定义
  final int encodeType; // 1=16进制 2=Base64
  final int signType; // 0不签名 1MD5 2SHA1 3SHA256 4SM3
  final int signTimeSub; // 时间戳验证ms

  const InjectionTypeConfig({
    required this.type,
    required this.title,
    required this.description,
    required this.encryptType,
    required this.encodeType,
    required this.signType,
    required this.signTimeSub,
  });
}

/// 接口安全配置（对应 Java SecurityConfig）
class SecurityConfig {
  int appId;
  int encryptType;
  int encodeType;
  int reqType;
  int resType;
  int safeCode;
  int signType;
  int signRule;
  int signTimeSub;
  Map<String, dynamic> encryptKey;
  String signAlgorithm;

  SecurityConfig({
    this.appId = 0,
    this.encryptType = 0,
    this.encodeType = 1,
    this.reqType = 0,
    this.resType = 0,
    this.safeCode = 0,
    this.signType = 0,
    this.signRule = 0,
    this.signTimeSub = 0,
    Map<String, dynamic>? encryptKey,
    this.signAlgorithm = '{"all":[]}',
  }) : encryptKey = encryptKey ?? {};

  factory SecurityConfig.fromMap(Map<String, dynamic> map) {
    return SecurityConfig(
      appId: _i(map['appId']),
      encryptType: _i(map['encryptType']),
      encodeType: _i(map['encodeType'], 1),
      reqType: _i(map['reqType']),
      resType: _i(map['resType']),
      safeCode: _i(map['safeCode']),
      signType: _i(map['signType']),
      signRule: _i(map['signRule']),
      signTimeSub: _i(map['signTimeSub']),
      encryptKey: _parseEncryptKey(map['encryptKey']),
      signAlgorithm: _s(map['signAlgorithm'], '{"all":[]}'),
    );
  }

  Map<String, dynamic> toMap() => {
        'appId': appId,
        'encryptType': encryptType,
        'encodeType': encodeType,
        'reqType': reqType,
        'resType': resType,
        'safeCode': safeCode,
        'signType': signType,
        'signRule': signRule,
        'signTimeSub': signTimeSub,
        'encryptKey': encodeEncryptKey(encryptKey),
        'signAlgorithm': signAlgorithm,
      };

  static int _i(dynamic v, [int fallback = 0]) =>
      v is int ? v : int.tryParse(v?.toString() ?? '') ?? fallback;
  static String _s(dynamic v, [String fallback = '']) =>
      v?.toString() ?? fallback;

  static Map<String, dynamic> _parseEncryptKey(dynamic v) {
    if (v == null) return {};
    Map<String, dynamic> copy(Map m) {
      final out = <String, dynamic>{};
      m.forEach((k, val) => out[k.toString()] = val);
      return out;
    }

    if (v is Map) return copy(v);
    final s = v.toString();
    if (s.isEmpty || s == 'null') return {};
    try {
      final d = jsonDecode(s);
      if (d is Map) return copy(d);
    } catch (_) {}
    return {};
  }
}

/// 对接结果（对应 Java FetchResult）
class DockingResult {
  final String injectionType;
  bool needShopLink;
  int appId;
  String appKey;
  String appName;
  String version;
  int noticeId;
  int shopId;
  SecurityConfig? securityConfig;
  String encryptKey;

  /// 该应用安全配置里的心跳间隔（秒）。对接注入时据此自动配置模板心跳。
  /// 默认 30；对接流程会读取后台安全配置，写入了用户改过的值则用改后的值。
  int heartTime;

  /// 心跳连续失败次数上限（多少条失败包内判定掉线）。默认 5。
  int heartCount;

  /// 心跳延时恢复（秒）。默认 5。
  int heartExtentTime;

  final String serverUrl;
  final List<String> logs;
  List<String> allVersionNums = [];
  List<int> allVarIds = [];
  List<String> allVarNames = [];

  /// 用户选择的业务代码文件内容（一键对接注入用，H5 无需）。
  /// 由首页选择文件后随流程带入，仅本次会话传递，不落持久化。
  String userCode;

  /// 用户选择的原始文件落盘的临时路径（当选择的是二进制/压缩包时使用）。
  /// 压缩包类注入（andlua/shell 等）需解压该文件，不再当作文本处理。
  String userCodePath;

  /// 用户选择的文件是否为 .zip 压缩包。true 时模板注入会解压重打包，
  /// 而不是把压缩包当文本塞进去。
  bool userCodeIsZip;

  /// H5 模式：登录后跳转 URL（H5 无需选择文件，改填跳转地址）。
  String h5RedirectUrl;

  /// APP(APK) 注入：目标安装包路径（二进制，仅路径，不读进内存）。
  String apkPath;

  /// APP(APK) 注入：用户上传的自定义应用图标路径（可空）。
  String iconPath;

  /// IPA 注入：用户自选的 dylib 路径（多个用换行分隔，本地文件，不上传）。
  String dylibPaths;

  /// IPA 自定义签名：用户本地 p12 证书路径（私钥不上传服务器）。
  String p12Path;

  /// IPA 自定义签名：p12 密码。
  String p12Password;

  /// IPA 自定义签名：描述文件 .mobileprovision 路径。
  String provPath;

  /// iOS动态库注入：防剥离保护开关。开启后验证库被篡改/剥离/调试时 App 闪退。
  bool antiTamper;

  DockingResult({
    required this.injectionType,
    this.needShopLink = false,
    this.appId = 0,
    this.appKey = '',
    this.appName = '',
    this.version = '',
    this.noticeId = 0,
    this.shopId = 0,
    this.securityConfig,
    this.encryptKey = '',
    this.heartTime = 30,
    this.heartCount = 5,
    this.heartExtentTime = 5,
    this.userCode = '',
    this.userCodePath = '',
    this.userCodeIsZip = false,
    this.h5RedirectUrl = '',
    this.apkPath = '',
    this.iconPath = '',
    this.dylibPaths = '',
    this.p12Path = '',
    this.p12Password = '',
    this.provPath = '',
    this.antiTamper = false,
    String? serverUrl,
    List<String>? logs,
  })  : serverUrl = serverUrl ?? Uri.parse(ApiClient.instance.baseUrl).origin,
        logs = logs ?? [];

  void log(String message) => logs.add(message);

  /// 序列化为路由可传递的 Map
  Map<String, dynamic> toSnapshot() => {
        'injectionType': injectionType,
        'serverUrl': serverUrl,
        'needShopLink': needShopLink,
        'appId': appId,
        'appKey': appKey,
        'appName': appName,
        'version': version,
        'noticeId': noticeId,
        'shopId': shopId,
        'encryptKey': encryptKey,
        'heartTime': heartTime,
        'heartCount': heartCount,
        'heartExtentTime': heartExtentTime,
        'userCode': userCode,
        'userCodePath': userCodePath,
        'userCodeIsZip': userCodeIsZip,
        'h5RedirectUrl': h5RedirectUrl,
        'apkPath': apkPath,
        'iconPath': iconPath,
        'dylibPaths': dylibPaths,
        'p12Path': p12Path,
        'p12Password': p12Password,
        'provPath': provPath,
        'antiTamper': antiTamper,
        'logs': logs,
        'securityConfig': securityConfig?.toMap(),
      };

  /// 从路由参数 Map 恢复
  factory DockingResult.fromSnapshot(Map<String, dynamic> map) => DockingResult(
        injectionType: (map['injectionType'] ?? '').toString(),
        needShopLink: (map['needShopLink'] as bool?) ?? false,
        appId: (map['appId'] as int?) ?? 0,
        appKey: (map['appKey'] ?? '').toString(),
        appName: (map['appName'] ?? '').toString(),
        version: (map['version'] ?? '').toString(),
        noticeId: (map['noticeId'] as int?) ?? 0,
        shopId: (map['shopId'] as int?) ?? 0,
        encryptKey: (map['encryptKey'] ?? '').toString(),
        serverUrl: map['serverUrl'] as String?,
        heartTime: (map['heartTime'] as int?) ?? 30,
        heartCount: (map['heartCount'] as int?) ?? 5,
        heartExtentTime: (map['heartExtentTime'] as int?) ?? 5,
        userCode: (map['userCode'] ?? '').toString(),
        userCodePath: (map['userCodePath'] ?? '').toString(),
        userCodeIsZip: (map['userCodeIsZip'] as bool?) ?? false,
        h5RedirectUrl: (map['h5RedirectUrl'] ?? '').toString(),
        apkPath: (map['apkPath'] ?? '').toString(),
        iconPath: (map['iconPath'] ?? '').toString(),
        dylibPaths: (map['dylibPaths'] ?? '').toString(),
        p12Path: (map['p12Path'] ?? '').toString(),
        p12Password: (map['p12Password'] ?? '').toString(),
        provPath: (map['provPath'] ?? '').toString(),
        antiTamper: (map['antiTamper'] as bool?) ?? false,
        logs: (map['logs'] as List?)?.map((e) => e.toString()).toList() ?? [],
        securityConfig: map['securityConfig'] is Map
            ? SecurityConfig.fromMap(
                (map['securityConfig'] as Map).cast<String, dynamic>())
            : null,
      );
}

/// 注入类型配置映射（对应 Java getInjectionTypeConfig，去掉 apk）。
///
/// 公司要求：一键对接的「改配置」从公司提供的「推荐使用说明」TXT 读取配置，
/// 改 TXT 即可实现更改配置。因此这里不再只写死常量，而是
///  1. 内置一套默认配置（TXT 缺失/读取失败时兜底，保证不崩）；
///  2. 启动/进页时 [loadFromTxt] 读取 `assets/usage/*.txt`，用 TXT 里的
///     「后台配置要求」解析出加密/编码/签名/时间戳，覆盖默认配置。
class DockingTypes {
  /// 各语言 TXT 定义：type / 展示标题 / asset 路径 / 默认配置（兜底）
  static const List<_TxtDef> _defs = [
    _TxtDef(
      type: 'java',
      title: 'Java AndroidStudio',
      asset: 'assets/usage/java-DH-aes-androidstudio-推荐使用说明.txt',
      defEncrypt: 7,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 60000,
    ),
    _TxtDef(
      type: 'java_aide',
      title: 'Java AIDE',
      asset: 'assets/usage/java-aide-dh-aes-推荐使用说明.txt',
      defEncrypt: 7,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 60000,
    ),
    _TxtDef(
      type: 'lua',
      title: 'Lua',
      asset: 'assets/usage/lua-rsa-推荐使用说明.txt',
      defEncrypt: 4,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 60000,
    ),
    _TxtDef(
      type: 'python',
      title: 'Python',
      asset: 'assets/usage/python-DH-AES-推荐使用说明.txt',
      defEncrypt: 7,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 60000,
    ),
    _TxtDef(
      type: 'shell_dh',
      title: 'Shell DH',
      asset: 'assets/usage/shell-DH-aes-推荐使用说明.txt',
      defEncrypt: 7,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 60000,
    ),
    _TxtDef(
      type: 'shell_rc4',
      title: 'Shell RC4',
      asset: 'assets/usage/shell-rc4使用说明.txt',
      defEncrypt: 3,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 0,
    ),
    _TxtDef(
      type: 'cpp_dh',
      title: 'C++ 电脑端 DH',
      asset: 'assets/usage/cpp-DH-AES-电脑端-推荐使用说明.txt',
      defEncrypt: 7,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 60000,
    ),
    _TxtDef(
      type: 'cpp_aide',
      title: 'C++ AIDE DH',
      asset: 'assets/usage/cpp-dh-aide-推荐使用说明.txt',
      defEncrypt: 7,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 60000,
    ),
    _TxtDef(
      type: 'andlua',
      title: 'AndLua',
      asset: 'assets/usage/andlua-DH-AES-推荐使用说明.txt',
      defEncrypt: 7,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 60000,
    ),
    _TxtDef(
      type: 'h5',
      title: 'H5',
      asset: 'assets/usage/h5-DH-AES-推荐使用说明.txt',
      defEncrypt: 7,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 60000,
    ),
    _TxtDef(
      type: 'ios_dylib',
      title: 'iOS 动态库',
      asset: 'assets/usage/ios-dylib-推荐使用说明.txt',
      defEncrypt: 7,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 60000,
    ),
    _TxtDef(
      type: 'apk',
      title: 'APP(APK) 注入',
      asset: 'assets/usage/apk-DH-AES-推荐使用说明.txt',
      defEncrypt: 7,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 60000,
    ),
    _TxtDef(
      type: 'ipa_sign',
      title: 'iOS动态库注入',
      asset: 'assets/usage/ios-dylib-推荐使用说明.txt',
      defEncrypt: 7,
      defEncode: 2,
      defSign: 3,
      defTimeSub: 60000,
    ),
  ];

  /// 当前生效的配置列表。初始为默认（TXT 兜底值），[loadFromTxt] 后为 TXT 解析值。
  static List<InjectionTypeConfig> all = _defaultsFromDefs();

  static bool _loaded = false;

  /// 析构默认（TXT 兜底）配置列表
  static List<InjectionTypeConfig> _defaultsFromDefs() {
    return _defs
        .map((d) => d.toConfig(
            description: '${d.title} 网络验证对接\n\n后台配置要求：\n'
                '加密方式：${encryptTypeNameOf(d.defEncrypt)}\n'
                '加密编码方式：${d.defEncode == 2 ? 'Base64编码' : '16进制编码'}\n'
                '请求加密方式：全部加密\n响应加密方式：全部加密\n随机数防劫持：开\n'
                '签名方式：${signTypeNameOf(d.defSign)}\n'
                '服务端时间差验证：${d.defTimeSub}'))
        .toList();
  }

  /// 从 `assets/usage/*.txt` 读取各语言配置并覆盖 [all]。
  /// 单个 TXT 读取/解析失败时保留兜底值，不影响整体。
  static Future<void> loadFromTxt() async {
    final list = <InjectionTypeConfig>[];
    for (final d in _defs) {
      String raw = '';
      try {
        raw = await rootBundle.loadString(d.asset);
      } catch (_) {
        // 该 TXT 缺失：用默认兜底
      }
      list.add(parseTxtConfig(d, raw));
    }
    if (list.isNotEmpty) {
      all = list;
    }
    _loaded = true;
  }

  /// 是否已从 TXT 加载过配置
  static bool get loaded => _loaded;

  /// 根据类型取配置；未知类型回退 DH/AES/Base64/SHA256
  static InjectionTypeConfig get(String type) {
    for (final c in all) {
      if (c.type == type) return c;
    }
    return all.firstWhere((e) => e.type == 'python',
        orElse: () => (all.isNotEmpty
            ? all.first
            : _defs.first.toConfig(description: _defs.first.title)));
  }

  /// 解析单个 TXT 的「后台配置要求」为 [InjectionTypeConfig]。
  /// 解析不到某字段时回退到 [d] 的默认值，保证可用。
  static InjectionTypeConfig parseTxtConfig(_TxtDef d, String raw) {
    final encrypt = _parseEncryptType(raw, d.defEncrypt);
    final encode = _parseEncodeType(raw, d.defEncode);
    final sign = _parseSignType(raw, d.defSign);
    final timeSub = _parseTimeSub(raw, d.defTimeSub);
    return d.toConfig(
      description: raw.trim().isNotEmpty ? raw.trim() : '${d.title} 网络验证对接',
      encryptOverride: encrypt,
      encodeOverride: encode,
      signOverride: sign,
      timeSubOverride: timeSub,
    );
  }

  // ============ TXT 字段解析 ============

  /// 加密方式 → encryptType
  static int _parseEncryptType(String raw, int def) {
    final line = _findLine(raw, '加密方式');
    if (line == null) return def;
    final l = line.toLowerCase();
    if (l.contains('dh')) return 7;
    if (l.contains('rc4')) return 3;
    if (l.contains('rsa')) return 4;
    if (l.contains('sm4')) return 5;
    if (l.contains('sm2')) return 6;
    if (l.contains('aes')) return 1;
    if (l.contains('des')) return 2;
    if (l.contains('自定义')) return 8;
    if (l.contains('不加密')) return 0;
    return def;
  }

  /// 加密编码方式 → encodeType（1=16进制 2=Base64）
  static int _parseEncodeType(String raw, int def) {
    final line = _findLine(raw, '编码方式');
    if (line == null) return def;
    final l = line.toLowerCase();
    if (l.contains('hex') || l.contains('16') || l.contains('进制')) return 1;
    if (l.contains('base64') || l.contains('64')) return 2;
    return def;
  }

  /// 签名方式 → signType（0不签名 1MD5 2SHA1 3SHA256 4SM3）
  static int _parseSignType(String raw, int def) {
    final line = _findLine(raw, '签名方式');
    if (line == null) return def;
    final l = line.toLowerCase();
    if (l.contains('md5')) return 1;
    if (l.contains('sha1')) return 2;
    if (l.contains('sm3') || l.contains('国密')) return 4;
    if (l.contains('sha256') || l.contains('sha')) return 3;
    if (l.contains('不签名') || l.contains('无')) return 0;
    return def;
  }

  /// 时间差验证（ms）→ signTimeSub；无法识别数字时回退默认
  static int _parseTimeSub(String raw, int def) {
    final line = _findLine(raw, '时间');
    if (line == null) return def;
    final m = RegExp(r'(\d+)').firstMatch(line);
    if (m == null) return def;
    return int.tryParse(m.group(1)!) ?? def;
  }

  /// 找到包含任意 [keywords] 的行（去掉行首编号/冒号前缀），无则返回 null
  static String? _findLine(String raw, String keyword) {
    final lines = raw.split(RegExp(r'[\r\n]+'));
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty || !line.contains(keyword)) continue;
      // 去掉行首如 "1、" "2、"
      var t = line.replaceFirst(RegExp(r'^\s*\d+[、.．)）:：]\s*'), '').trim();
      // 去掉中文/英文冒号及其后半部，保留值
      final idxC = t.indexOf('：');
      final idxE = t.indexOf(':');
      final idx = idxC >= 0 && idxE >= 0
          ? (idxC < idxE ? idxC : idxE)
          : (idxC >= 0 ? idxC : idxE);
      if (idx >= 0) t = t.substring(idx + 1).trim();
      return t;
    }
    return null;
  }

  static String encryptTypeNameOf(int t) {
    switch (t) {
      case 7:
        return 'DH密钥交换 + AES';
      case 3:
        return 'RC4对称加密';
      case 4:
        return 'RSA非对称加密';
      case 1:
        return 'AES';
      case 2:
        return 'DES';
      case 5:
        return 'SM4';
      case 6:
        return 'SM2';
      case 8:
        return '自定义';
      case 0:
        return '不加密';
      default:
        return '#$t';
    }
  }

  static String signTypeNameOf(int t) {
    switch (t) {
      case 1:
        return 'MD5';
      case 2:
        return 'SHA1';
      case 3:
        return 'SHA256';
      case 4:
        return 'SM3';
      default:
        return '无';
    }
  }
}

/// 单个语言的 TXT 定义与默认（兜底）配置
class _TxtDef {
  final String type;
  final String title;
  final String asset;
  final int defEncrypt;
  final int defEncode;
  final int defSign;
  final int defTimeSub;

  const _TxtDef({
    required this.type,
    required this.title,
    required this.asset,
    required this.defEncrypt,
    required this.defEncode,
    required this.defSign,
    required this.defTimeSub,
  });

  InjectionTypeConfig toConfig({
    required String description,
    int? encryptOverride,
    int? encodeOverride,
    int? signOverride,
    int? timeSubOverride,
  }) {
    return InjectionTypeConfig(
      type: type,
      title: title,
      description: description,
      encryptType: encryptOverride ?? defEncrypt,
      encodeType: encodeOverride ?? defEncode,
      signType: signOverride ?? defSign,
      signTimeSub: timeSubOverride ?? defTimeSub,
    );
  }
}

/// 异常类型：token 过期
class TokenExpiredException implements Exception {
  final String message;
  TokenExpiredException(this.message);
  @override
  String toString() => message;
}

/// 一键对接编排服务（对应 Java MiaoguAPI.fetchAll + ensureSecurityConfig）
class DockingService {
  DockingService._([DockingApi? api]) : _api = api ?? const DockingRemoteApi();

  /// 仅测试用：注入假后端数据源
  @visibleForTesting
  DockingService.test([DockingApi? api])
      : _api = api ?? const DockingRemoteApi();

  final DockingApi _api;

  static final DockingService instance = DockingService._();
  final Random _rnd = Random.secure();

  /// 列表提取
  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is Map) {
      dynamic sub = data['data'];
      if (sub is! List) sub = data['records'];
      if (sub is! List) sub = data['list'];
      if (sub is! List) sub = data['rows'];
      data = sub;
    }
    // 兼容变量接口顶层 list（data 已落为 List 或非 List）
    if (data is Map && data['list'] is List) data = data['list'];
    if (data is List) {
      return data
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
    return [];
  }

  String _s(dynamic v, [String fallback = '']) => v?.toString() ?? fallback;

  int _i(dynamic v, [int fallback = 0]) =>
      v is int ? v : int.tryParse(v?.toString() ?? '') ?? fallback;

  /// 随机密钥（与后端前端 Hie() 一致，62字符集）
  String randomKey([int length = 32]) {
    const chars =
        "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
    final sb = StringBuffer();
    for (var i = 0; i < length; i++) {
      sb.write(chars[_rnd.nextInt(chars.length)]);
    }
    return sb.toString();
  }

  /// 校验响应是否为成功或抛异常
  void _checkResponse(Map<String, dynamic> res, String action) {
    final code = _i(res['code']);
    if (code == 1) return;
    if (code == -3999) {
      throw TokenExpiredException('登录已过期，请重新登录');
    }
    throw Exception('$action失败: ${_s(res['msg'], '未知错误')}');
  }

  // ==================== 应用 & 版本 ====================

  Future<List<Map<String, dynamic>>> _allPages(
      Future<Map<String, dynamic>> Function(Map<String, dynamic>) fetch,
      Map<String, dynamic> filter) async {
    final rows = <Map<String, dynamic>>[];
    String? previous;
    for (var page = 1; page <= 1000; page++) {
      final response =
          await fetch({...filter, 'current': page, 'pagesSize': 100});
      _checkResponse(response, '获取列表');
      final batch = _extractList(response);
      final fingerprint = jsonEncode(batch);
      if (batch.isNotEmpty && previous == fingerprint)
        throw Exception('分页响应重复，请检查服务器分页');
      previous = fingerprint;
      rows.addAll(batch);
      final data = response['data'];
      final total = data is Map ? _i(data['total'], -1) : -1;
      if (batch.length < 100 || (total >= 0 && rows.length >= total))
        return rows;
    }
    throw Exception('列表超过安全读取上限');
  }

  /// 获取应用列表（兼容选择器）
  Future<List<Map<String, dynamic>>> fetchAppList() async {
    return _allPages(
        _api.getAppList, {'appName': '', 'appId': 0, 'appType': 3});
  }

  /// 获取最新版本号
  Future<String> fetchLatestVersion(int appId) async {
    final res = await _api.getVersionList({
      'current': 1,
      'pagesSize': 100,
      'appId': appId,
    });
    _checkResponse(res, '获取版本列表');
    final list = _extractList(res);
    if (list.isEmpty) return '';
    try {
      final nums =
          list.map((e) => _s(e['num'])).where((n) => n.isNotEmpty).toList();
      nums.sort((a, b) {
        final av = double.tryParse(a.replaceAll('v', '')) ?? 0;
        final bv = double.tryParse(b.replaceAll('v', '')) ?? 0;
        return bv.compareTo(av);
      });
      if (nums.isNotEmpty) return nums.first;
    } catch (_) {}
    return _s(list.first['num']);
  }

  /// 确保版本存在（幂等）。
  ///
  /// 后台 `POST /version` 新增版本需必填 [versionName]（版本名）+ [versionNum]（版本号）。
  /// 之前只传 appId/num 漏了 name，导致服务端持续返回「添加版本信息失败」。
  /// 因此这里补齐字段、并先查重：已存在则直接通过；不存在才创建；
  /// 创建时即便接口报“已存在/重复”的错误，只要刷新后确实存在，也按成功处理。
  Future<void> ensureVersion(
    int appId,
    String versionNum, {
    String versionName = '',
  }) async {
    // 1) 已存在 → 直接通过
    if (_versionExists(await _safeVersionNums(appId), versionNum)) {
      return;
    }
    final name = versionName.trim().isNotEmpty ? versionName : versionNum;
    // 2) 不存在 → 创建（补齐版本名 name，对齐管理页 getVersion 新增字段）
    try {
      final res = await _api.addVersion({
        'appId': appId,
        'num': versionNum,
        'name': name,
      });
      _checkResponse(res, '创建版本号');
    } catch (e) {
      // 3) 创建报错（多为“版本已存在/同名报名”）→ 刷新确认存在即视为成功
      if (_versionExists(await _safeVersionNums(appId), versionNum)) {
        return;
      }
      rethrow;
    }
  }

  /// 容错地获取版本号列表（失败返回空列表）
  Future<List<String>> _safeVersionNums(int appId) async {
    try {
      return await fetchVersionNums(appId);
    } catch (_) {
      return const [];
    }
  }

  bool _versionExists(List<String> nums, String version) {
    if (version.isEmpty) return false;
    final v = version.trim();
    return nums.any((n) =>
        n.trim() == v ||
        n.replaceAll('v', '').trim() == v.replaceAll('v', '').trim());
  }

  /// 获取版本号列表（供选择器）
  Future<List<String>> fetchVersionNums(int appId) async {
    final list = await _allPages(_api.getVersionList, {'appId': appId});
    return list.map((e) => _s(e['num'])).where((n) => n.isNotEmpty).toList();
  }

  // ==================== 变量 & 智能匹配 ====================

  /// 获取变量列表
  Future<List<Map<String, dynamic>>> fetchVariableList(int appId) async {
    final list = await _allPages(_api.getVariableList, {'appId': appId});
    return list.map((e) {
      final m = Map<String, dynamic>.from(e);
      m['id'] = m['id']?.toString() ?? '';
      return m;
    }).toList();
  }

  /// 查找变量 ID，不存在返回 -1
  Future<int> findVariableId(int appId, String varName) async {
    final vars = await fetchVariableList(appId);
    for (final v in vars) {
      if (varName == _s(v['name'])) {
        return _i(v['id']);
      }
    }
    return -1;
  }

  /// 创建变量（不存在才创建），返回变量 ID
  Future<int> ensureVariable(
      int appId, String varName, String defaultContent) async {
    final existingId = await findVariableId(appId, varName);
    if (existingId > 0) return existingId;
    final res = await _api.addVariable({
      'appId': appId,
      'name': varName,
      'content': defaultContent,
    });
    _checkResponse(res, '创建变量[$varName]');
    return findVariableId(appId, varName);
  }

  /// 变量智能匹配（对应 Java matchVariables）
  Future<VarMatchResult> matchVariables(int appId, bool needShopLink) async {
    final result = VarMatchResult();
    final vars = await fetchVariableList(appId);
    if (vars.isEmpty) {
      result.noticeId = -1;
      result.shopId = -1;
      result.needCreate = true;
      return result;
    }

    final ids = <int>[];
    final names = <String>[];
    for (final v in vars) {
      ids.add(_i(v['id']));
      names.add(_s(v['name']));
    }

    // 记录公告/店铺是否「按名称唯一确定」；
    // 没按名称命中而靠顺序兜底的，视为待用户确认，避免猜错角色。
    var noticeFoundByName = false;
    var shopFoundByName = false;

    // 1. 按名称找公告
    var noticeIdx = -1;
    for (var i = 0; i < names.length; i++) {
      final name = names[i];
      if (name == '公告' || name.contains('公告')) {
        noticeIdx = i;
        result.noticeId = ids[i];
        noticeFoundByName = true;
        break;
      }
    }

    // 2. 按名称找店铺
    var shopIdx = -1;
    if (needShopLink) {
      const shopKeywords = ['店铺链接', '店铺', '购卡店铺', '购卡', '卡密', '购买'];
      for (var i = 0; i < names.length; i++) {
        if (i == noticeIdx) continue;
        for (final kw in shopKeywords) {
          if (names[i].contains(kw)) {
            shopIdx = i;
            result.shopId = ids[i];
            shopFoundByName = true;
            break;
          }
        }
        if (shopIdx >= 0) break;
      }
    }

    // 3. 按名称没找到，按顺序分配（标记为待确认）
    if (noticeIdx < 0) {
      result.noticeId = ids[0]; // 第一个作为公告
      noticeIdx = 0;
      if (needShopLink && shopIdx < 0) {
        if (ids.length > 1) {
          result.shopId = ids[1];
          shopIdx = 1;
        }
      }
    }

    // 4. 需要店铺但没找到且仅1个变量：店铺需创建
    if (needShopLink && shopIdx < 0 && result.shopId == -1) {
      if (noticeIdx >= 0 && ids.length >= 2) {
        result.shopId = ids[1];
      } else {
        result.shopId = -1; // 待创建
      }
    }

    // 5. 存在多个变量且公告/店铺任一无法按名称唯一确定 → 需要用户选择
    //     （即使只有 2 个变量、即使已按顺序兜底，也交给用户确认）
    if (vars.length > 1 &&
        (!noticeFoundByName || (needShopLink && !shopFoundByName))) {
      result.needUserSelect = true;
    }
    return result;
  }

  // ==================== 接口安全配置 ====================

  /// 获取接口安全配置
  Future<SecurityConfig> fetchSecurityConfig(int appId) async {
    final res = await _api.getEncryptionConfig(appId.toString());
    _checkResponse(res, '获取接口安全配置');
    final data = res['data'];
    if (data is! Map) throw Exception('接口安全配置数据异常');
    return SecurityConfig.fromMap(data.cast<String, dynamic>());
  }

  /// 保存接口安全配置（必须含 signAlgorithm 字段）
  Future<void> updateSecurityConfig(SecurityConfig config) async {
    final res = await _api.saveEncryptionConfig(config.toMap());
    _checkResponse(res, '保存接口安全配置');
  }

  /// 补全 encryptKey 结构
  void ensureEncryptKeyStructure(Map<String, dynamic> ek) {
    ek.putIfAbsent('aes', () => '');
    ek.putIfAbsent('aesMode', () => {'mode': 0, 'iv': ''});
    ek.putIfAbsent('rc4', () => '');
    ek.putIfAbsent('des', () => '');
    ek.putIfAbsent('sm4', () => '');
    ek.putIfAbsent('rsa', () => {'publicKey': '', 'privateKey': ''});
    ek.putIfAbsent('sm2', () => {'publicKey': '', 'privateKey': ''});
    ek.putIfAbsent('dh', () => {'publicKey': '', 'privateKey': '', 'mode': ''});
    ek.putIfAbsent(
        'custom', () => {'type': 'js', 'encrypt': '', 'decrypt': ''});
    ek.putIfAbsent('globalToken', () => 0);
    ek.putIfAbsent('globalMac', () => 0);
  }

  /// 生成 RSA 密钥对（后台 API）
  Future<Map<String, dynamic>?> generateRsaKey() async {
    final res = await _api.generateRsaKeys();
    _checkResponse(res, '生成 Rsa 密钥');
    if (res['data'] is Map) return (res['data'] as Map).cast<String, dynamic>();
    return null;
  }

  /// 生成 DH 密钥对（后台 API）
  Future<Map<String, dynamic>?> generateDhKey() async {
    final res = await _api.genDhKey();
    _checkResponse(res, '生成 DH 密钥');
    if (res['data'] is Map) return (res['data'] as Map).cast<String, dynamic>();
    return null;
  }

  /// DH/AES/RSA 等密钥名称映射（用于文案）
  String encryptTypeName(int t) {
    switch (t) {
      case 0:
        return '不加密';
      case 1:
        return 'AES';
      case 2:
        return 'DES';
      case 3:
        return 'RC4';
      case 4:
        return 'RSA';
      case 5:
        return 'SM4';
      case 6:
        return 'SM2';
      case 7:
        return 'DH';
      case 8:
        return '自定义';
      default:
        return '未知($t)';
    }
  }

  String reqTypeName(int t) {
    switch (t) {
      case 0:
        return '不加密';
      case 1:
        return '仅加密参数值';
      default:
        return '全部加密';
    }
  }

  String signTypeName(int t) {
    switch (t) {
      case 0:
        return '不签名';
      case 1:
        return 'MD5';
      case 2:
        return 'SHA1';
      case 3:
        return 'SHA256';
      case 4:
        return 'SM3';
      default:
        return '未知($t)';
    }
  }

  /// 获取最终加密密钥字符串（对应 Java getEncryptKey）
  String getEncryptKey(SecurityConfig config, int encType) {
    final ek = config.encryptKey;
    if (encType == 0) return '';
    if (encType == 1) return _s(ek['aes']);
    if (encType == 2) return _s(ek['des']);
    if (encType == 3) return _s(ek['rc4']);
    if (encType == 5) return _s(ek['sm4']);
    if (encType == 4) {
      final r = ek['rsa'];
      if (r is Map) return _s(r['publicKey']);
      return '';
    }
    if (encType == 6) {
      final r = ek['sm2'];
      if (r is Map) return _s(r['publicKey']);
      return '';
    }
    if (encType == 7) {
      final r = ek['dh'];
      if (r is Map) return _s(r['publicKey']);
      return '';
    }
    if (encType == 8) {
      final c = ek['custom'];
      if (c is Map) return _s(c['encrypt']);
      return '';
    }
    return '';
  }

  /// 加密配置变更清单（供弹窗确认）
  List<String> diffSecurityConfig(
      SecurityConfig config, InjectionTypeConfig type) {
    final changes = <String>[];
    void cmp(String label, String cur, String req) {
      if (cur != req) changes.add('$label：$cur → $req');
    }

    cmp('加密方式', encryptTypeName(config.encryptType),
        encryptTypeName(type.encryptType));
    cmp('编码方式', config.encodeType == 2 ? 'Base64' : '16进制',
        type.encodeType == 2 ? 'Base64' : '16进制');
    cmp('请求加密', reqTypeName(config.reqType), '全部加密');
    cmp('响应加密', config.resType == 1 ? '全部加密' : '不加密', '全部加密');
    cmp('随机数防劫持', config.safeCode == 1 ? '开' : '关', '开');
    cmp('签名方式', signTypeName(config.signType), signTypeName(type.signType));
    cmp('签名规则', config.signRule == 0 ? '方式一' : '方式二', '方式二');
    cmp('时间戳验证', config.signTimeSub > 0 ? '${config.signTimeSub}ms' : '关闭',
        type.signTimeSub > 0 ? '${type.signTimeSub}ms' : '关闭');
    return changes;
  }

  /// 应用类型（加密方式+编码+签名+时间戳）的不一致校验（不含密钥）
  bool securityFieldsMatch(SecurityConfig config, InjectionTypeConfig type) {
    return config.encryptType == type.encryptType &&
        config.encodeType == type.encodeType &&
        config.reqType == 2 &&
        config.resType == 1 &&
        config.safeCode == 1 &&
        config.signType == type.signType &&
        config.signRule == 1 &&
        config.signTimeSub == type.signTimeSub;
  }

  /// 四步：版本号
  ///
  /// [resolveVersion]：存在版本号时调用，由 UI 让用户选择目标版本。
  ///   返回非空版本号则使用该版本（不存在会自动创建并补 name）；
  ///   返回 null 表示用户取消 → 抛出 [DockingCanceledException]，中止整个对接。
  Future<String> ensureVersionStep(int appId, DockingResult result,
      {Future<String?> Function(List<String> versions)? resolveVersion,
      DockingLogger? logger}) async {
    final log = logger ?? _VoidLogger();
    // 先取全部版本号
    List<String> allNums = [];
    try {
      allNums = await fetchVersionNums(appId);
    } catch (_) {}
    result.allVersionNums = List.of(allNums);

    final distinct = allNums.toSet().toList();

    // 提供了选择回调 → 让用户选/新建；用户取消 → 中止
    if (resolveVersion != null) {
      final picked = await resolveVersion(distinct);
      if (picked == null) throw DockingCanceledException('用户取消选择版本号');
      final v = picked.trim().isNotEmpty ? picked.trim() : result.appName;
      if (v.isEmpty) {
        throw Exception('版本号为空，无法创建');
      }
      if (!distinct.contains(v)) {
        log.log('创建版本号: $v');
        await ensureVersion(appId, v, versionName: result.appName);
      } else {
        log.log('版本号（用户选择）: $v');
      }
      return v;
    }

    // 未提供回调 → 取最新（按数值倒序）；没有则用应用名建新版本
    var version = await fetchLatestVersion(appId);
    if (version.isEmpty) {
      final v = result.appName.isNotEmpty ? result.appName : '1.0.0';
      log.log('后台无版本号，用应用名创建: $v');
      await ensureVersion(appId, v, versionName: result.appName);
      version = v;
    }
    log.log('版本号: $version');
    return version;
  }

  /// 四步：公告/购卡变量
  ///
  /// 原则：拉取变量后先让用户主动选择「公告」与「购卡（店铺）」各用哪个变量；
  ///   提示 new（-1）表示该角色没得选/要新建；没有可选项时才由 UI 询问是否创建。
  /// [resolveVariables]：存在变量时调用，由 UI 让用户分别选择/新建公告、购卡变量。
  ///   返回 [公告, 购卡]。每项编码：-1 新建；0 不使用；>0 使用该变量ID。返回 null 表示用户取消。
  /// [confirmCreateVariable]：公告/购卡没有可用选项（无变量可建或用尽）时，由 UI 询问是否创建；
  ///   返回 true 才创建（公告→「公告」、购卡→「店铺」默认名+默认内容），false 则不创建。
  Future<void> ensureVariablesStep(
      int appId, bool needShopLink, DockingResult result,
      {Future<List<int>?> Function(List<Map<String, dynamic>> vars,
              int savedNoticeId, int savedShopId)?
          resolveVariables,
      Future<bool> Function(String varName, String defaultContent)?
          confirmCreateVariable,
      DockingLogger? logger,
      int preferNoticeId = -2,
      int preferShopId = -2}) async {
    final log = logger ?? _VoidLogger();
    final vars = await fetchVariableList(appId);
    // 校验手工指定的变量是否属于当前 appId。注入哪个应用就用哪个应用的配置，
    // 任何不属于本应用变量列表的 ID（例如切换应用后残留的旧公告ID）一律视为未指定，
    // 重新走智能匹配/弹窗，避免把别的应用的变量写进本应用。
    final validIds = vars.map((v) => _i(v['id'])).toSet();
    final preferNoticeValid = preferNoticeId == 0 ||
        preferNoticeId == -1 ||
        validIds.contains(preferNoticeId);
    final preferShopValid = preferShopId == 0 ||
        preferShopId == -1 ||
        validIds.contains(preferShopId);
    var noticeProvided = preferNoticeId > -2 && preferNoticeValid;
    var shopProvided = preferShopId > -2 && preferShopValid;
    if (!preferNoticeValid && preferNoticeId > 0) {
      log.log('公告变量ID ${preferNoticeId} 不属当前应用(应用${appId})，已重置待重新选择');
    }
    if (!preferShopValid && preferShopId > 0) {
      log.log('购卡变量ID ${preferShopId} 不属当前应用(应用${appId})，已重置待重新选择');
    }

    // 仅对“未手工指定”的角色做智能匹配（手工指定的角色不再猜，直接用用户决定）
    VarMatchResult? varMatch;
    if (!noticeProvided || (needShopLink && !shopProvided)) {
      varMatch = await matchVariables(appId, needShopLink);
    }

    // 手工指定：直接采用用户决定；未指定：用智能匹配兜底
    int noticeId = noticeProvided ? preferNoticeId : (varMatch?.noticeId ?? -1);
    int shopId = shopProvided ? preferShopId : (varMatch?.shopId ?? -1);

    // 只有“未手工指定”的角色才再次弹窗让用户选
    final needPromptNotice = !noticeProvided;
    final needPromptShop = needShopLink && !shopProvided;
    if (vars.isNotEmpty &&
        resolveVariables != null &&
        (needPromptNotice || needPromptShop)) {
      final picked = await resolveVariables(vars, noticeId, shopId);
      // 用户取消变量选择 → 中止整个对接
      if (picked == null) {
        throw DockingCanceledException('用户取消选择变量');
      }
      if (picked.isNotEmpty) {
        if (needPromptNotice) {
          final n = picked[0];
          noticeId = n < 0 ? -1 : (n > 0 ? n : 0); // 新建/用已有/不用
        }
        if (needPromptShop && picked.length > 1) {
          final s = picked[1];
          shopId = s < 0 ? -1 : (s > 0 ? s : 0);
        }
      }
    }

    // 公告变量：用已有 / 新建 / 询问创建
    if (noticeId > 0) {
      result.noticeId = noticeId;
      log.log('公告变量ID: ${result.noticeId}');
    } else if (noticeId == -1) {
      log.log('新建公告变量');
      result.noticeId = await ensureVariable(appId, '公告', '欢迎使用本程序');
      log.log('公告变量ID(新建): ${result.noticeId}');
    } else {
      final create = confirmCreateVariable == null
          ? true
          : await confirmCreateVariable('公告', '欢迎使用本程序');
      if (create) {
        log.log('后台无公告变量，创建「公告」');
        result.noticeId = await ensureVariable(appId, '公告', '欢迎使用本程序');
        log.log('公告变量ID(新建): ${result.noticeId}');
      } else {
        log.log('未创建公告变量');
        result.noticeId = 0;
      }
    }

    // 购卡（店铺链接）变量
    if (needShopLink) {
      if (shopId > 0) {
        result.shopId = shopId;
        log.log('购卡变量ID: ${result.shopId}');
      } else if (shopId == -1) {
        log.log('新建购卡（店铺）变量');
        result.shopId = await ensureVariable(appId, '店铺', '');
        log.log('购卡变量ID(新建): ${result.shopId}');
      } else {
        final create = confirmCreateVariable == null
            ? true
            : await confirmCreateVariable('店铺', '');
        if (create) {
          log.log('后台无购卡变量，创建「店铺」');
          result.shopId = await ensureVariable(appId, '店铺', '');
          log.log('购卡变量ID(新建): ${result.shopId}');
        } else {
          log.log('未创建购卡变量');
          result.shopId = 0;
        }
      }
    }

    // 缓存完整变量列表
    try {
      result.allVarIds = vars.map((e) => _i(e['id'])).toList();
      result.allVarNames = vars.map((e) => _s(e['name'])).toList();
    } catch (_) {}
  }

  /// 四步：接口安全配置（含密钥生成）。
  /// [confirmChanges]：配置不一致时调用，返回 true 才改写；null 则直接改写（不提示）。
  Future<(SecurityConfig, String)> ensureSecurityConfigStep(
      int appId, InjectionTypeConfig type, DockingLogger logger,
      {Future<bool> Function(List<String> changes)? confirmChanges}) async {
    final requiredEncryptType = type.encryptType;
    final requiredEncodeType = type.encodeType;
    final requiredSignType = type.signType;
    final requiredSignTimeSub = type.signTimeSub;
    const requiredReqType = 2;
    const requiredResType = 1;
    const requiredSafeCode = 1;
    const requiredSignRule = 1;

    logger.log('正在获取后台接口安全配置...');
    final config = await fetchSecurityConfig(appId);
    final originalConfig = SecurityConfig.fromMap(config.toMap());

    logger.log('已获取后台配置:');
    logger.log(
        '  加密方式: ${encryptTypeName(config.encryptType)} (需要: ${encryptTypeName(requiredEncryptType)})');
    logger.log(
        '  编码方式: ${config.encodeType == 2 ? "Base64" : "16进制"} (需要: ${requiredEncodeType == 2 ? "Base64" : "16进制"})');
    logger.log(
        '  请求加密: ${reqTypeName(config.reqType)} (需要: ${reqTypeName(requiredReqType)})');
    logger.log(
        '  响应加密: ${config.resType == 1 ? "全部加密" : "不加密"} (需要: ${requiredResType == 1 ? "全部加密" : "不加密"})');
    logger.log(
        '  随机数防劫持: ${config.safeCode == 1 ? "开" : "关"} (需要: ${requiredSafeCode == 1 ? "开" : "关"})');
    logger.log(
        '  签名方式: ${signTypeName(config.signType)} (需要: ${signTypeName(requiredSignType)})');
    logger.log(
        '  签名规则: 方式${config.signRule == 0 ? "一" : "二"} (需要: 方式${requiredSignRule == 0 ? "一" : "二"})');
    logger.log(
        '  时间戳验证: ${config.signTimeSub > 0 ? "${config.signTimeSub}ms" : "关闭"} (需要: ${requiredSignTimeSub > 0 ? "${requiredSignTimeSub}ms" : "关闭"})');

    // 步骤2：逐项核对
    var needUpdate = false;
    if (config.encryptType != requiredEncryptType) {
      config.encryptType = requiredEncryptType;
      needUpdate = true;
    }
    if (config.encodeType != requiredEncodeType) {
      config.encodeType = requiredEncodeType;
      needUpdate = true;
    }
    if (config.signType != requiredSignType) {
      config.signType = requiredSignType;
      needUpdate = true;
    }
    if (config.signTimeSub != requiredSignTimeSub) {
      config.signTimeSub = requiredSignTimeSub;
      needUpdate = true;
    }
    if (config.reqType != requiredReqType) {
      config.reqType = requiredReqType;
      needUpdate = true;
    }
    if (config.resType != requiredResType) {
      config.resType = requiredResType;
      needUpdate = true;
    }
    if (config.safeCode != requiredSafeCode) {
      config.safeCode = requiredSafeCode;
      needUpdate = true;
    }
    if (config.signRule != requiredSignRule) {
      config.signRule = requiredSignRule;
      needUpdate = true;
    }

    ensureEncryptKeyStructure(config.encryptKey);

    if (requiredEncryptType == 7 &&
        (config.encryptKey['dh'] as Map)['mode'] != 'AES') {
      (config.encryptKey['dh'] as Map)['mode'] = 'AES';
      needUpdate = true;
    }
    if (needUpdate) {
      // 生成变更清单供确认
      final changes = <String>[];
      if (requiredEncryptType == 7 &&
          (originalConfig.encryptKey['dh'] is! Map ||
              (originalConfig.encryptKey['dh'] as Map)['mode'] != 'AES'))
        changes.add('DH 对称算法调整为 AES');
      void cmp(String label, String cur, String req) {
        if (cur != req) changes.add('$label：$cur → $req');
      }

      cmp('加密方式', encryptTypeName(originalConfig.encryptType),
          encryptTypeName(requiredEncryptType));
      cmp('编码方式', originalConfig.encodeType == 2 ? 'Base64' : '16进制',
          requiredEncodeType == 2 ? 'Base64' : '16进制');
      cmp('请求加密', reqTypeName(originalConfig.reqType), '全部加密');
      cmp('响应加密', originalConfig.resType == 1 ? '全部加密' : '不加密', '全部加密');
      cmp('随机数防劫持', originalConfig.safeCode == 1 ? '开' : '关', '开');
      cmp('签名方式', signTypeName(originalConfig.signType),
          signTypeName(requiredSignType));
      cmp('签名规则', originalConfig.signRule == 0 ? '方式一' : '方式二', '方式二');
      cmp(
          '时间戳验证',
          originalConfig.signTimeSub > 0
              ? '${originalConfig.signTimeSub}ms'
              : '关闭',
          requiredSignTimeSub > 0 ? '${requiredSignTimeSub}ms' : '关闭');

      if (confirmChanges != null) {
        final confirmed = await confirmChanges(changes);
        if (!confirmed) {
          throw Exception('已取消修改接口安全配置');
        }
      }

      logger.log('配置变更已确认，正在准备完整密钥配置...');
    } else {
      logger.log('所有配置项已与说明一致，无需修改');
    }

    // 步骤3：检查密钥，缺失则生成
    var needGenKey = false;
    if (requiredEncryptType == 1) {
      final aesKey = _s(config.encryptKey['aes']);
      if (aesKey.isEmpty) {
        logger.log('AES密钥不存在，正在生成（32位）...');
        config.encryptKey['aes'] = randomKey(32);
        needGenKey = true;
      }
    } else if (requiredEncryptType == 2) {
      final desKey = _s(config.encryptKey['des']);
      if (desKey.isEmpty) {
        logger.log('DES密钥不存在，正在生成（8位）...');
        config.encryptKey['des'] = randomKey(8);
        needGenKey = true;
      }
    } else if (requiredEncryptType == 3) {
      final rc4Key = _s(config.encryptKey['rc4']);
      if (rc4Key.isEmpty) {
        logger.log('RC4密钥不存在，正在生成（32位）...');
        config.encryptKey['rc4'] = randomKey(32);
        needGenKey = true;
      }
    } else if (requiredEncryptType == 5) {
      final sm4Key = _s(config.encryptKey['sm4']);
      if (sm4Key.isEmpty) {
        logger.log('SM4密钥不存在，正在生成（16位）...');
        config.encryptKey['sm4'] = randomKey(16);
        needGenKey = true;
      }
    } else if (requiredEncryptType == 4) {
      final r = config.encryptKey['rsa'];
      final rsaKey = r is Map ? _s(r['publicKey']) : '';
      if (rsaKey.isEmpty || _s((r as Map)['privateKey']).isEmpty) {
        logger.log('RSA密钥对不存在，正在调用后台API生成...');
        final kp = await generateRsaKey();
        if (kp != null) {
          config.encryptKey['rsa'] = {
            'publicKey': _s(kp['public']),
            'privateKey': _s(kp['private']),
          };
          needGenKey = true;
        }
      }
    } else if (requiredEncryptType == 7) {
      final d = config.encryptKey['dh'];
      final dhKey = d is Map ? _s(d['publicKey']) : '';
      if (dhKey.isEmpty || _s((d as Map)['privateKey']).isEmpty) {
        logger.log('DH密钥对不存在，正在调用后台API生成...');
        final kp = await generateDhKey();
        if (kp != null) {
          var dh = d;
          if (dh is! Map) dh = <String, dynamic>{};
          dh['publicKey'] = _s(kp['public']);
          dh['privateKey'] = _s(kp['private']);
          if (_s(dh['mode']).isEmpty) dh['mode'] = 'AES';
          config.encryptKey['dh'] = dh;
          needGenKey = true;
        }
      }
    }

    if (requiredEncryptType == 7) {
      final dh = config.encryptKey['dh'] as Map;
      if (dh['mode'] != 'AES') {
        dh['mode'] = 'AES';
        needUpdate = true;
      }
      if (_s(dh['privateKey']).isEmpty) throw Exception('DH 私钥缺失，配置未保存');
    }
    if (getEncryptKey(config, requiredEncryptType).isEmpty) {
      throw Exception('密钥生成失败，配置未保存');
    }
    // 配置与密钥一次保存，避免中间状态。
    if (needGenKey || needUpdate) {
      logger.log('正在保存包含新密钥的配置...');
      await updateSecurityConfig(config);
      logger.log('配置保存成功');
    }

    // 重新获取
    logger.log('正在重新获取后台配置以确认密钥...');
    final finalConfig = await fetchSecurityConfig(appId);
    logger.log('━━━ 最终接口安全配置 ━━━');
    logger.log('  加密方式: ${encryptTypeName(finalConfig.encryptType)}');
    logger.log('  编码方式: ${finalConfig.encodeType == 2 ? "Base64" : "16进制"}');
    logger.log('  请求加密: ${reqTypeName(finalConfig.reqType)}');
    logger.log('  响应加密: ${finalConfig.resType == 1 ? "全部加密" : "不加密"}');
    logger.log('  随机数防劫持: ${finalConfig.safeCode == 1 ? "已开启" : "关闭"}');
    logger.log('  签名方式: ${signTypeName(finalConfig.signType)}');
    logger.log('  签名规则: 方式${finalConfig.signRule == 0 ? "一" : "二"}');
    logger.log(
        '  时间戳验证: ${finalConfig.signTimeSub > 0 ? "${finalConfig.signTimeSub}ms" : "关闭"}');

    final finalKey = getEncryptKey(finalConfig, finalConfig.encryptType);
    if (finalKey.isEmpty ||
        finalKey != getEncryptKey(config, requiredEncryptType) ||
        finalConfig.encryptType != requiredEncryptType ||
        finalConfig.encodeType != requiredEncodeType ||
        finalConfig.signType != requiredSignType ||
        finalConfig.signRule != requiredSignRule ||
        finalConfig.reqType != requiredReqType ||
        finalConfig.resType != requiredResType ||
        finalConfig.safeCode != requiredSafeCode ||
        finalConfig.signTimeSub != requiredSignTimeSub ||
        (requiredEncryptType == 7 &&
            (finalConfig.encryptKey['dh'] as Map)['mode'] != 'AES')) {
      throw Exception('后台配置回读不一致，已停止生成，请检查接口安全配置');
    }
    logger.log('密钥及安全配置回读一致');
    return (finalConfig, finalKey);
  }

  /// 完整一键对接流程（对应 Java fetchAll）
  ///
  /// [resolveVersion]：后台存在版本号时调用，由 UI 让用户选择目标版本；
  ///   返回 'new'/空则用应用名建新版本。
  /// [resolveVariables]：存在多个变量且无法按名称唯一确定公告/店铺变量时调用，
  ///   由 UI 让用户选择公告变量ID与店铺变量ID，返回 [noticeId, shopId]。
  /// [confirmCreateVariable]：公告/店铺不存在时调用，由 UI 询问用户是否创建；true 才创建。
  Future<DockingResult> fetchAll(
    String injectionType,
    int selectedAppId, {
    bool needShopLink = false,
    DockingLogger? logger,
    Future<bool> Function(List<String> changes)? confirmChanges,
    Future<String?> Function(List<String> versions)? resolveVersion,
    Future<List<int>?> Function(List<Map<String, dynamic>> vars,
            int savedNoticeId, int savedShopId)?
        resolveVariables,
    Future<bool> Function(String varName, String defaultContent)?
        confirmCreateVariable,
    // 手工指定的变量决定：-2 未手工指定（走自动/弹窗）；-1 新建；0 不用；>0 用该变量。
    // 由首页手动模式在选择后锁定并带入，流程不再重复弹窗。
    int preferNoticeId = -2,
    int preferShopId = -2,
  }) async {
    final L = logger ?? _VoidLogger();
    final result = DockingResult(injectionType: injectionType);
    final type = DockingTypes.get(injectionType);

    // 1. 确定应用
    final apps = await fetchAppList();
    Map<String, dynamic>? app;
    if (selectedAppId > 0) {
      for (final a in apps) {
        if (_i(a['id']) == selectedAppId) {
          app = a;
          break;
        }
      }
      if (app == null) throw Exception('应用不存在或不可用');
    } else {
      for (final a in apps) {
        if (_i(a['isDisable']) == 0 &&
            _i(a['isDelete']) == 0 &&
            _i(a['type']) == 0) {
          app = a;
          break;
        }
      }
      if (app == null) throw Exception('没有可用的单码应用');
    }
    result.appId = _i(app['id']);
    result.appKey = _s(app['appKey']);
    result.appName = _s(app['name']);
    L.log('获取应用: ${result.appName} (ID:${result.appId})');

    // 2. 版本号（多版本时由 resolveVersion 让用户选择；否则取最新）
    result.version = await ensureVersionStep(
      result.appId,
      result,
      resolveVersion: resolveVersion,
      logger: L,
    );

    // 3. 变量（多变量且无法按名称唯一确定时由 resolveVariables 让用户选择；
    //    无公告/店铺时由 confirmCreateVariable 让用户确认是否创建）
    await ensureVariablesStep(
      result.appId,
      needShopLink,
      result,
      resolveVariables: resolveVariables,
      confirmCreateVariable: confirmCreateVariable,
      preferNoticeId: preferNoticeId,
      preferShopId: preferShopId,
      logger: L,
    );

    // 4. 接口安全
    final sec = await ensureSecurityConfigStep(result.appId, type, L,
        confirmChanges: confirmChanges);
    result.securityConfig = sec.$1;
    result.encryptKey = sec.$2;

    // 4.5 心跳间隔：读取后台安全配置(/unbind)的心跳值。
    // 与加密配置一致——检测到心跳不是默认 30 秒（或失败次数/延时恢复不是默认 5）时，
    // 弹窗询问用户，确认后把心跳保存到后台；取消则保留当前值。
    await ensureHeartbeatStep(
      result,
      L,
      confirmChanges: confirmChanges,
    );

    return result;
  }

  /// 后台安全配置心跳默认值（秒）。所有模板统一按此默认给用户。
  static const int defaultHeartTime = 30;

  /// 后台安全配置「最大心跳失败次数」默认值。所有模板统一按此默认给用户。
  static const int defaultHeartCount = 5;

  /// 后台安全配置「心跳延时恢复」默认值。所有模板统一按此默认给用户。
  static const int defaultHeartExtentTime = 5;

  /// 读取并对接心跳配置（心跳间隔 + 最大失败次数 + 延时恢复）：
  ///  - 读取后台安全配置(/unbind)的 heartTime 与 heartCount / heartExtentTime；
  ///  - 若有任何一项不是默认值（心跳 30 秒、失败次数 5、延时恢复 5），
  ///    则通过 [confirmChanges] 弹窗询问用户，确认后一并改写保存到后台；
  ///  - 后台读取异常时按默认值兜底。
  ///
  /// 返回改写后的心跳间隔（秒），供模板注入使用；并把最终生效的
  /// heartCount / heartExtentTime 一并写回 [result]，供注入器使用。
  Future<int> ensureHeartbeatStep(
    DockingResult result,
    DockingLogger logger, {
    Future<bool> Function(List<String> changes)? confirmChanges,
  }) async {
    final appId = result.appId;
    const appType = 0; // 当前注入模板仅支持单码应用。
    final defaultHt = defaultHeartTime;
    final defaultHc = defaultHeartCount;
    final defaultHe = defaultHeartExtentTime;
    int currentHt = defaultHt;
    int currentHc = defaultHc;
    int currentHe = defaultHe;

    // 读取后台心跳（含整体安全配置，保存时才不丢字段）
    Map<String, dynamic> safe = <String, dynamic>{};
    try {
      final res = await _api.getSecurityConfig(appId.toString(), appType);
      _checkResponse(res, '读取心跳配置');
      dynamic container = res;
      if (container is Map && container['data'] is Map) {
        container = container['data'];
      }
      if (container is Map) {
        safe = (container as Map).cast<String, dynamic>();
      }
      final rawHt = safe['heartTime'];
      final ht = int.tryParse(rawHt?.toString() ?? '') ?? 0;
      currentHt = ht > 0 ? ht : defaultHt;

      final rawHc = safe['heartCount'];
      final hc = int.tryParse(rawHc?.toString() ?? '') ?? 0;
      currentHc = hc > 0 ? hc : defaultHc;

      final rawHe = safe['heartExtentTime'];
      final he = int.tryParse(rawHe?.toString() ?? '') ?? 0;
      currentHe = he > 0 ? he : defaultHe;
    } catch (e) {
      throw Exception('读取心跳配置失败，已停止生成：$e');
    }
    logger.log('后台安全配置心跳: 间隔 $currentHt 秒、最大失败次数 $currentHc、延时恢复 $currentHe '
        '（默认 $defaultHt 秒 / $defaultHc 次 / $defaultHe）');

    // 全部已是默认值：无需修改
    if (currentHt == defaultHt &&
        currentHc == defaultHc &&
        currentHe == defaultHe) {
      logger.log('心跳配置均已按默认值（$defaultHt 秒 / $defaultHc 次 / $defaultHe），无需修改');
      result
        ..heartTime = defaultHt
        ..heartCount = defaultHc
        ..heartExtentTime = defaultHe;
      return defaultHt;
    }

    // 与默认不一致：弹窗询问用户是否一并改成默认值
    final changes = <String>[
      '心跳间隔：$currentHt 秒 → $defaultHt 秒',
      if (currentHc != defaultHc) '最大心跳失败次数：$currentHc → $defaultHc',
      if (currentHe != defaultHe) '心跳延时恢复：$currentHe → $defaultHe',
    ];
    if (confirmChanges != null) {
      final confirmed = await confirmChanges(changes);
      if (!confirmed) {
        logger.log('用户选择保留心跳当前配置（间隔 $currentHt 秒）');
        result
          ..heartTime = currentHt
          ..heartCount = currentHc
          ..heartExtentTime = currentHe;
        return currentHt;
      }
    }

    // 确认修改：把三项心跳配置写入后台安全配置并保存
    logger.log('检测到心跳配置不一致，正在按默认值改写并保存到后台...');
    try {
      safe['appId'] = appId;
      safe['heartTime'] = defaultHt;
      safe['heartCount'] = defaultHc;
      safe['heartExtentTime'] = defaultHe;
      final saved = await _api.saveSecurityConfig(safe, appType);
      _checkResponse(saved, '保存心跳配置');
      final checked = await _api.getSecurityConfig(appId.toString(), appType);
      _checkResponse(checked, '核对心跳配置');
      final actual = checked['data'] is Map ? checked['data'] as Map : checked;
      if (_i(actual['heartTime']) != defaultHt ||
          _i(actual['heartCount']) != defaultHc ||
          _i(actual['heartExtentTime']) != defaultHe) {
        throw Exception('心跳参数回读不一致');
      }
      logger
          .log('心跳配置已保存为 间隔 $defaultHt 秒 / 失败次数 $defaultHc / 延时恢复 $defaultHe');
      result
        ..heartTime = defaultHt
        ..heartCount = defaultHc
        ..heartExtentTime = defaultHe;
      return defaultHt;
    } catch (_) {
      throw Exception('心跳配置保存失败，已停止生成');
    }
  }
}

/// 编码 encryptKey 为 JSON 字符串
String encodeEncryptKey(Map<String, dynamic> ek) {
  return jsonEncode(ek);
}
