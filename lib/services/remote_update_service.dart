import 'package:flutter/services.dart';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/utils/system.dart';

/// 远程公告 + 更新配置
/// 数据源：公司提供的 QQ 收藏/微云分享链接，其 HTML 里嵌入了如下规范：
///   公告：...<br/>版本：1.0.0<br/>更新内容：...<br/>强制更新：是/否<br/>是否直链：是/否<br/>更新链接：...<br/>外部更新链接：...<br/>反馈QQ：...<br/>反馈群：...
class RemoteUpdateConfig {
  final String announcement;
  final String version;
  final String updateContent;
  final bool forceUpdate;
  final bool isDirectLink;
  final String updateUrl;

  /// 外部更新链接（跳浏览器下载），来自「外部更新链接 / 外部下载链接」等字段。
  /// 当 [isDirectLink] 为否（网盘分享页）时，内部下载不可用，需走外部下载。
  final String externalUpdateUrl;

  /// iOS 专属更新链接，来自公告「ios更新链接」字段。
  /// iOS 端优先使用；若后台未填则回退到通用的 [updateUrl]。
  final String iosUpdateUrl;

  /// iOS 专属外部更新链接，来自公告「ios外部更新链接」字段。
  /// iOS 端跳浏览器下载时优先使用；若后台未填则回退到 [externalUpdateUrl]。
  final String iosExternalUpdateUrl;

  /// 反馈联系 QQ（私聊），来自「反馈QQ / 客服QQ」等字段
  final String feedbackQQ;

  /// 反馈 QQ 群（加群），来自「反馈群 / 群号」等字段
  final String feedbackGroup;

  const RemoteUpdateConfig({
    this.announcement = '',
    this.version = '',
    this.updateContent = '',
    this.forceUpdate = false,
    this.isDirectLink = false,
    this.updateUrl = '',
    this.externalUpdateUrl = '',
    this.iosUpdateUrl = '',
    this.iosExternalUpdateUrl = '',
    this.feedbackQQ = '',
    this.feedbackGroup = '',
  });

  bool get hasUpdateUrl => updateUrl.isNotEmpty;

  /// 是否有外部下载链接
  bool get hasExternalUrl => externalUpdateUrl.isNotEmpty;

  /// 是否 iOS 平台（iOS 不能像安卓那样应用内装 APK，更新只走浏览器）。
  /// 测试时可通过 [RemoteUpdateService.debugOverrideIsIOS] 覆盖。
  bool get isIOSPlatform =>
      RemoteUpdateService.debugOverrideIsIOS ?? System.isIOS();

  /// 当前平台实际使用的更新链接：iOS 优先取 ios 专属，回退通用。
  String get effectiveUpdateUrl => isIOSPlatform
      ? (iosUpdateUrl.isNotEmpty ? iosUpdateUrl : updateUrl)
      : updateUrl;

  /// 当前平台实际使用的外部下载链接：iOS 优先取 ios 专属，回退通用。
  String get effectiveExternalUrl => isIOSPlatform
      ? (iosExternalUpdateUrl.isNotEmpty
          ? iosExternalUpdateUrl
          : externalUpdateUrl)
      : externalUpdateUrl;

  /// 当前平台是否有可用更新链接（决定弹不弹更新框）。
  bool get hasEffectiveUpdateUrl =>
      effectiveUpdateUrl.isNotEmpty || effectiveExternalUrl.isNotEmpty;

  /// 是否完全为空（拉取失败时的空配置，用于判断是否需要重试）
  bool get isEmpty =>
      announcement.isEmpty &&
      version.isEmpty &&
      updateContent.isEmpty &&
      updateUrl.isEmpty &&
      externalUpdateUrl.isEmpty &&
      iosUpdateUrl.isEmpty &&
      iosExternalUpdateUrl.isEmpty;

  factory RemoteUpdateConfig.empty() => const RemoteUpdateConfig();
}

/// 远程公告 / 更新检查服务
class RemoteUpdateService {
  RemoteUpdateService._();

  static final RemoteUpdateService instance = RemoteUpdateService._();

  /// 仅测试用：覆盖平台判断以分别验证 iOS / 安卓选链；生产环境保持 null。
  static bool? debugOverrideIsIOS;

  /// 公司的远程配置分享链接（QQ 收藏/微云）
  static const String sourceUrl =
      'https://sharechain.qq.com/bb031769ee6e4f5c33497c63c74be2f8?qq_aio_chat_type=2';

  /// 本机当前版本号（随发布同步更新；与 pubspec 的 version 保持一致）
  static String localVersion = '未知';
  static Future<void> loadInstalledVersion() async {
    try {
    final value = await const MethodChannel('cookieweb_save').invokeMethod<String>('getAppVersion');
    if (value != null && value.isNotEmpty) localVersion = value;
    } on PlatformException { localVersion = '未知'; } on MissingPluginException { localVersion = '未知'; }
  }

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      followRedirects: true,
      maxRedirects: 5,
      headers: {
        // 关键：必须使用桌面 Chrome UA。服务器对移动端 UA 返回无 config 的
        // 精简页（71KB），仅桌面 UA 返回含 html_content 的完整页（165KB）。
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,'
                'image/webp,*/*;q=0.8',
        'Accept-Language': 'zh-CN,zh;q=0.9',
      },
    ),
  );

  /// 拉取并解析远程配置；失败时返回空配置（静默降级，不打扰用户）。
  /// 首次拉取失败（网络未就绪/超时等）时，短暂延迟后重试一次，
  /// 避免登录进主页时公告/更新漏弹。
  Future<RemoteUpdateConfig> fetchConfig() async {
    var cfg = await _fetchOnceSafe();
    if (!cfg.isEmpty) return cfg;
    await Future.delayed(const Duration(seconds: 2));
    return _fetchOnceSafe();
  }

  Future<RemoteUpdateConfig> _fetchOnceSafe() async {
    try {
      return await _fetchOnce();
    } catch (_) {
      return RemoteUpdateConfig.empty();
    }
  }

  Future<RemoteUpdateConfig> _fetchOnce() async {
    final resp = await _dio.get<String>(sourceUrl);
    final html = resp.data ?? '';
    final content = _extractHtmlContent(html);
    return _parse(content);
  }

  /// 从页面 HTML 中精准提取 html_content / brief 中的结构化文本。
  /// 兼容两种位置：
  ///   1) "html_content":"..."（含 <br/> 与 JSON 转义 \u003C 等）
  ///   2) "brief":"..."（rich_media_summary 内）
  String _extractHtmlContent(String html) {
    String? best;
    for (final key in ['html_content', 'brief', 'summary']) {
      final idx = html.indexOf('"$key"');
      if (idx < 0) continue;
      // 向后找到冒号后的第一个引号作为起点
      final colon = html.indexOf(':', idx);
      if (colon < 0) continue;
      final qStart = html.indexOf('"', colon);
      if (qStart < 0) continue;
      final qEnd = _findClosingQuote(html, qStart + 1);
      if (qEnd < 0) continue;
      final raw = html.substring(qStart + 1, qEnd);
      // 先做一次 JSON 反转义（处理 \u003C、\\、\n、\" 等），再转义为 <br/> 的 <
      String decoded = _jsonUnescape(raw);
      if (decoded.isNotEmpty && (best == null || decoded.length > best.length)) {
        best = decoded;
      }
    }
    return best ?? '';
  }

  /// 找到未转义的结束引号（处理 \" 转义）
  int _findClosingQuote(String s, int start) {
    var i = start;
    while (i < s.length) {
      final c = s[i];
      if (c == r'\') {
        i += 2;
        continue;
      }
      if (c == '"') return i;
      i++;
    }
    return -1;
  }

  /// 尝试 JSON 解码字符串；失败则原样返回
  String _jsonUnescape(String raw) {
    try {
      final v = jsonDecode('"$raw"');
      return v is String ? v : raw;
    } catch (_) {
      // 非严格 JSON 时手动替换常见转义
      return raw
          .replaceAll(r'\u003C', '<')
          .replaceAll(r'\u003E', '>')
          .replaceAll(r'\/', '/')
          .replaceAll(r'\"', '"');
    }
  }

  /// 仅测试用：直接调用真实解析逻辑。
  RemoteUpdateConfig parseForTest(String content) => _parse(content);

  /// 解析结构化文本为配置对象。
  /// 兼容分隔符：<br/>、\n、\r\n；字段匹配「键：值」。
  RemoteUpdateConfig _parse(String content) {
    if (content.isEmpty) return RemoteUpdateConfig.empty();

    final map = <String, String>{};
    final lines = content
        .replaceAll('<br/>', '\n')
        .replaceAll('<br>', '\n')
        .replaceAll('<BR/>', '\n')
        .split(RegExp(r'[\r\n]+'));

    // 字段白名单：只有行首是这些「已知字段名 + 冒号」才算新字段起始。
    // 其它一律视为上一个字段的续行——这样更新内容里的编号行（1:优化 / 2:修复）、
    // URL（http://）等带冒号的内容都不会被误判成新字段而丢失。
    const fieldKeys = <String>{
      '公告', '公告内容', '通知', 'announcement',
      '版本', '版本号', 'version', 'ver',
      '更新内容', '更新日志', '更新说明', 'changelog',
      '强制更新', '是否强制', 'force', 'forceUpdate',
      '是否直链', '直链', 'direct', 'directLink',
      '更新链接', '下载链接', '下载地址', 'apk', 'url',
      '外部更新链接', '外部下载链接', '外部链接', '外链', '浏览器下载链接', 'externalUrl', 'external',
      'ios更新链接', 'iOS更新链接', 'IOS更新链接', '苹果更新链接', 'iosUpdateUrl',
      'ios外部更新链接', 'iOS外部更新链接', 'IOS外部更新链接', '苹果外部更新链接', 'iosExternalUpdateUrl',
      '反馈QQ', '客服QQ', '意见QQ', '联系QQ', 'QQ', 'qq',
      '反馈群', '群号', 'QQ群', '加群QQ', 'group',
    };
    bool isFieldKey(String k) => fieldKeys.contains(k);

    // 逐行解析：带已知字段名 → 开新字段；其余（含编号行/空行/URL）→ 作为续行拼回上一字段。
    // 兼容两种写法：字段名与值同一行（更新内容：xxx），或字段名单独一行值在下面（更新内容：\n2222\n111）。
    String? lastKey;
    for (final rawLine in lines) {
      final line = rawLine.trimLeft(); // 保留内容行右侧缩进，仅去掉行首空白
      if (line.trim().isEmpty) continue;
      final idx = line.indexOf('：');
      final idx2 = idx < 0 ? line.indexOf(':') : idx;
      if (idx2 > 0) {
        final key = line.substring(0, idx2).trim();
        if (isFieldKey(key)) {
          final value = line.substring(idx2 + 1).trim();
          map[key] = value;
          lastKey = key;
          continue;
        }
      }
      // 非字段名行 → 视为上一个字段的续行，用 \n 连接
      if (lastKey != null) {
        final prev = map[lastKey] ?? '';
        final continuation = line.trimRight();
        if (continuation.isNotEmpty) {
          map[lastKey] = prev.isEmpty ? continuation : '$prev\n$continuation';
        }
      }
    }

    // 用一组可能的键名取值（兼容后台改键名）
    String take(List<String> keys) {
      for (final k in keys) {
        final v = map[k];
        if (v != null && v.isNotEmpty) return v;
      }
      return '';
    }

    bool isYes(String v) {
      final t = v.trim().toLowerCase();
      return v == '是' || t == 'yes' || t == 'true' || t == '1' || t == '强制更新';
    }

    // —— 反馈联系方式（支持「反馈QQ」/「反馈群」独立字段，也兼容当前后台
    //    用两条「反馈群」存的写法：按出现顺序，第 1 条=联系QQ，第 2 条=加群）
    String qq = take(const ['反馈QQ', '客服QQ', '意见QQ', '联系QQ', 'QQ', 'qq']);
    String group = take(const ['反馈群', '群号', 'QQ群', '加群QQ', 'group']);
    if (qq.isEmpty && group.isEmpty) {
      // 都没有独立字段，则看所有的“反馈*”键，收集数字并按序分配
      final feedbackKeys = map.keys
          .where((k) => k.contains('反馈') || k.contains('联系') || k.contains('QQ'))
          .toList();
      final values = <String>{};
      for (final k in feedbackKeys) {
        final v = map[k]?.trim() ?? '';
        if (v.isNotEmpty) values.add(v);
      }
      final list = values.toList();
      if (list.isNotEmpty) qq = list.first;
      if (list.length > 1) group = list.length > 1 ? list[1] : '';
    }
    // 去掉纯数字外的杂字符（可能带 「、空格、括号等）
    String clean(String s) {
      final m = RegExp(r'\d{4,}').firstMatch(s);
      return m?.group(0) ?? '';
    }

    return RemoteUpdateConfig(
      announcement: take(const ['公告', '公告内容', '通知', 'announcement']),
      version: take(const ['版本', '版本号', 'version', 'ver']),
      updateContent: take(const ['更新内容', '更新日志', '更新说明', 'changelog']),
      forceUpdate:
          isYes(take(const ['强制更新', '是否强制', 'force', 'forceUpdate'])),
      isDirectLink:
          isYes(take(const ['是否直链', '直链', 'direct', 'directLink'])),
      updateUrl: take(const ['更新链接', '下载链接', '下载地址', 'apk', 'url']),
      externalUpdateUrl: take(const [
        '外部更新链接',
        '外部下载链接',
        '外部链接',
        '外链',
        '浏览器下载链接',
        'externalUrl',
        'external',
      ]),
      // iOS 专属链接：后台公告已带这两个字段，iOS 端按平台自动取用，
      // 不再下载到安卓 APK。兼容大小写写法。
      iosUpdateUrl: take(const [
        'ios更新链接',
        'iOS更新链接',
        'IOS更新链接',
        '苹果更新链接',
        'iosUpdateUrl',
      ]),
      iosExternalUpdateUrl: take(const [
        'ios外部更新链接',
        'iOS外部更新链接',
        'IOS外部更新链接',
        '苹果外部更新链接',
        'iosExternalUpdateUrl',
      ]),
      feedbackQQ: clean(qq),
      feedbackGroup: clean(group),
    );
  }

  /// 版本号比较：a > b 返回正数，a < b 返回负数，相等返回 0。
  /// 支持 "1.0.0"、"v1.2.3" 等多段数字版本。
  int compareVersion(String a, String b) {
    final av = _digits(a);
    final bv = _digits(b);
    final len = av.length > bv.length ? av.length : bv.length;
    for (var i = 0; i < len; i++) {
      final an = i < av.length ? av[i] : 0;
      final bn = i < bv.length ? bv[i] : 0;
      if (an != bn) return an.compareTo(bn);
    }
    return 0;
  }

  /// 提取版本号中的数字段（忽略非数字前缀如 v / V）
  List<int> _digits(String s) {
    final m = RegExp(r'(?:^|[vV]?)(\d+(?:\.\d+)*)').firstMatch(s);
    if (m == null) return const [];
    return m.group(1)!
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
  }
}