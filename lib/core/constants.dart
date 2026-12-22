import 'package:flutter/material.dart';

/// 全局常量与主题色
class AppColors {
  /// ---------- 主题色（可运行时切换）----------
  // 以下字段为当前生效配色，由 ThemeProvider 在启动时/切换配色板时通过
  // [applyPalette] 动态写入，所有页面读取这些字段即可全局换色。
  static Color primaryStart = defaultPalette.primaryStart;
  static Color primaryEnd = defaultPalette.primaryEnd;
  static Color primary = defaultPalette.primary;
  static Color gold = defaultPalette.gold;
  static Color vipStart = defaultPalette.vipStart;
  static Color vipEnd = defaultPalette.vipEnd;

  /// 首页功能宫格的图标点缀色（随配色板联动）
  static List<Color> gridColors = defaultPalette.gridColors;

  /// 应用一套配色板，全局生效
  static void applyPalette(ThemePalette palette) {
    primaryStart = palette.primaryStart;
    primaryEnd = palette.primaryEnd;
    primary = palette.primary;
    gold = palette.gold;
    vipStart = palette.vipStart;
    vipEnd = palette.vipEnd;
    gridColors = palette.gridColors;
  }

  /// 默认配色板（iOS 风格）
  static ThemePalette get defaultPalette => PalettePresets.ios;

  /// 主渐变
  static LinearGradient get primaryGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [primaryStart, primaryEnd],
      );

  /// 会员应用渐变
  static LinearGradient get vipGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [vipStart, vipEnd],
      );

  // ---------- 基础中性色（不随配色板变化）----------

  // 背景色（液态玻璃：淡白渐变底 + 半透明卡片）
  // pageBg 作为 Scaffold 底色，偏柔和浅色，配合 GlassBackground 光斑形成磨砂透视层。
  static const Color pageBg = Color(0xFFEDF3FF);
  static const Color pageBg2 = Color(0xFFF2EFFF);
  static const Color cardBg = Colors.white;

  /// 页面渐变背景（供 Scaffold 或 GlassBackground 使用）
  static const LinearGradient pageGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFE8F1FF), Color(0xFFF3EFFF), Color(0xFFFAFDFF)],
  );

  /// 半透明白：玻璃卡片主体（随底色透出光斑）
  static const Color glassFill = Color(0xB3FFFFFF); // 70% 白
  static const Color glassFillStrong = Color(0xE6FFFFFF); // 90% 白
  static const Color glassBorder = Color(0x99FFFFFF); // 60% 白描边
  static const Color glassHighlight = Color(0xFFFFFFFF);

  // 文本色
  static const Color textMain = Color(0xFF333333);
  static const Color textSub = Color(0xFF666666);
  static const Color textLight = Color(0xFF999999);

  // 边框
  static const Color border = Color(0xFFE0E0E0);
  static const Color borderLight = Color(0xFFEEEEEE);

  // 功能色
  static const Color success = Color(0xFF52C41A);
  static const Color warning = Color(0xFFFA8C16);
  static const Color danger = Color(0xFFFF4D4F);
  static const Color info = Color(0xFF1890FF);
  static const Color accentGreen = Color(0xFF2E8B7B);
  static const Color purple = Color(0xFF723FA8);

  // 标签背景
  static const Color tagBlueBg = Color(0xFFE6F7FF);
  static const Color tagBlueBorder = Color(0xFF91D5FF);
  static const Color tagPurpleBg = Color(0xFFF9F0FF);
  static const Color tagPurpleBorder = Color(0xFFD3ADF7);
  static const Color tagGreenBg = Color(0xFFF6FFED);
  static const Color tagGreenBorder = Color(0xFFB7EB8F);
  static const Color tagOrangeBg = Color(0xFFFFF2E8);
  static const Color tagOrangeBorder = Color(0xFFFFD591);

  /// 删除按钮渐变
  static const LinearGradient dangerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFF6B6B), Color(0xFFEE5A52)],
  );
}

/// 一套配色板（主题色方案）
class ThemePalette {
  final String id;
  final String name;
  final String desc;

  /// 渐变起点 / 终点 / 主色
  final Color primaryStart;
  final Color primaryEnd;
  final Color primary;

  /// 香槟金点缀（VIP / 强调）
  final Color gold;

  /// VIP 会员渐变
  final Color vipStart;
  final Color vipEnd;

  /// 首页宫格图标点缀色（8 项）
  final List<Color> gridColors;

  const ThemePalette({
    required this.id,
    required this.name,
    required this.desc,
    required this.primaryStart,
    required this.primaryEnd,
    required this.primary,
    required this.gold,
    required this.vipStart,
    required this.vipEnd,
    required this.gridColors,
  });

  LinearGradient get primaryGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [primaryStart, primaryEnd],
      );

  LinearGradient get vipGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [vipStart, vipEnd],
      );
}

/// 内置配色板集合
class PalettePresets {
  PalettePresets._();

  static const String defaultId = 'ios';

  static final List<ThemePalette> all = [
    ios,
    deepNavy,
    obsidianGold,
    jade,
    burgundy,
    slate,
  ];

  /// 根据 id 取配色板，找不到回退默认
  static ThemePalette get(String id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return ios;
  }

  /// 0. iOS 风格（默认）：浅蓝渐变 + 系统蓝，清爽现代
  static const ThemePalette ios = ThemePalette(
    id: 'ios',
    name: 'iOS 简约',
    desc: '清爽现代',
    primaryStart: Color(0xFF5AC8FA),
    primaryEnd: Color(0xFF007AFF),
    primary: Color(0xFF007AFF),
    gold: Color(0xFFFF9F0A),
    vipStart: Color(0xFFFFD60A),
    vipEnd: Color(0xFFFF9500),
    gridColors: [
      Color(0xFF007AFF),
      Color(0xFF34C759),
      Color(0xFFFF9500),
      Color(0xFFFF3B30),
      Color(0xFF5AC8FA),
      Color(0xFFAF52DE),
      Color(0xFFFF2D55),
      Color(0xFF8E8E93),
    ],
  );

  /// 1. 深邃藏蓝（默认）：沉稳商务
  static const ThemePalette deepNavy = ThemePalette(
    id: 'deepNavy',
    name: '深邃藏蓝',
    desc: '沉稳商务',
    primaryStart: Color(0xFF1B2E52),
    primaryEnd: Color(0xFF2A63B8),
    primary: Color(0xFF20477F),
    gold: Color(0xFFC3A05F),
    vipStart: Color(0xFFD6BE84),
    vipEnd: Color(0xFFA9844A),
    gridColors: [
      Color(0xFF1B2E52),
      Color(0xFFC3A05F),
      Color(0xFFC9795B),
      Color(0xFF2E8B7B),
      Color(0xFF4A6FA5),
      Color(0xFF3B5A8F),
      Color(0xFFB0627E),
      Color(0xFF6B7280),
    ],
  );

  /// 2. 鎏金典黑：黑金高定
  static const ThemePalette obsidianGold = ThemePalette(
    id: 'obsidianGold',
    name: '鎏金典黑',
    desc: '黑金奢华',
    primaryStart: Color(0xFF1F2026),
    primaryEnd: Color(0xFF3E4452),
    primary: Color(0xFF2F3440),
    gold: Color(0xFFC9A961),
    vipStart: Color(0xFFE3CB8C),
    vipEnd: Color(0xFFA9813F),
    gridColors: [
      Color(0xFFC9A961),
      Color(0xFF3E4452),
      Color(0xFF8A7A5C),
      Color(0xFF5B7A7E),
      Color(0xFF4A5A70),
      Color(0xFF37425A),
      Color(0xFF9A5B4E),
      Color(0xFF6E6E78),
    ],
  );

  /// 3. 翡翠墨绿：高级自然
  static const ThemePalette jade = ThemePalette(
    id: 'jade',
    name: '翡翠墨绿',
    desc: '高级自然',
    primaryStart: Color(0xFF0E4D43),
    primaryEnd: Color(0xFF178A6F),
    primary: Color(0xFF126E5B),
    gold: Color(0xFFC8A45C),
    vipStart: Color(0xFFD9BF85),
    vipEnd: Color(0xFFA3814A),
    gridColors: [
      Color(0xFF0E4D43),
      Color(0xFFC8A45C),
      Color(0xFF4E7A5E),
      Color(0xFF3AA08B),
      Color(0xFF6B7C4E),
      Color(0xFF2E6E5E),
      Color(0xFF9A6E4E),
      Color(0xFF5A6E63),
    ],
  );

  /// 4. 勃艮第酒红：复古奢雅
  static const ThemePalette burgundy = ThemePalette(
    id: 'burgundy',
    name: '勃艮第酒红',
    desc: '复古奢雅',
    primaryStart: Color(0xFF4A1620),
    primaryEnd: Color(0xFF9E2B3E),
    primary: Color(0xFF6E1E2C),
    gold: Color(0xFFC8A45C),
    vipStart: Color(0xFFE0C58C),
    vipEnd: Color(0xFFA88548),
    gridColors: [
      Color(0xFF4A1620),
      Color(0xFFC8A45C),
      Color(0xFF9E2B3E),
      Color(0xFF7A4E4E),
      Color(0xFF9A6B4A),
      Color(0xFF5E2A3A),
      Color(0xFFC0795A),
      Color(0xFF6E5860),
    ],
  );

  /// 5. 静谧雾蓝：清冷高级灰蓝
  static const ThemePalette slate = ThemePalette(
    id: 'slate',
    name: '静谧雾蓝',
    desc: '清冷高级',
    primaryStart: Color(0xFF334155),
    primaryEnd: Color(0xFF64748B),
    primary: Color(0xFF475569),
    gold: Color(0xFFA78B5A),
    vipStart: Color(0xFFCFBC8C),
    vipEnd: Color(0xFF96804A),
    gridColors: [
      Color(0xFF334155),
      Color(0xFFA78B5A),
      Color(0xFF7A8293),
      Color(0xFF5B7A84),
      Color(0xFF6B7C9E),
      Color(0xFF4E6375),
      Color(0xFF9A7A94),
      Color(0xFF6E7684),
    ],
  );
}

/// 全局常量
class AppConstants {
  static const String appName = '喵咕网络验证';

  /// 默认接口地址（主域名）
  static const String baseUrl = String.fromEnvironment('MG_API_BASE_URL',
      defaultValue: 'https://ops.new-cdn.com/api/developer');

  /// 当前 MG Go 服务地址；避免写操作在 Java/Go 之间自动重放。
  static const List<String> apiDomains = [
    baseUrl, // MG Go 默认服务；打包时可指定 MG_API_BASE_URL
  ];

  static const String tokenKey = 'token';

  /// 代理端 token 存储键（与开发者 token 完全独立）
  static const String agentTokenKey = 'agentAccessToken';

  /// 桌面浏览器 UA：易支付/支付宝据此返回 PC 端扫码页而非「拉起 App」的手机版。
  /// 下单、出码解析、WebView 兜底三处共用一个，确保支付全程都是电脑端。
  static const String desktopUA =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  /// 移动端 UA：QQ 授权页据此返回「一键登录」手机版（可直接拉起 QQ App 授权），
  /// 用于 QQ 一键登录模式。
  static const String mobileUA =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  /// 上次弹窗时记录的公告指纹（公告内容）。
  /// 用于判断公告是否发生变化：变了即使点过「不再提示」也要重新弹窗。
  static const String announcementFingerprintKey = 'announcement_fingerprint';

  /// 已读的最新置顶活动 id（用于首页红点熄灭判断）
  static const String topActivitySeenKey = 'top_activity_seen_id';

  /// 文件/图片资源域名（上传接口返回的 downloadUrl / 仓库 logo 均为相对路径，
  /// 如 /api/common/file/download/xxx，Flutter 的 Image.network 无法加载相对路径，
  /// 需拼接该域名转成完整 URL）
  static String get fileBaseUrl => Uri.parse(baseUrl).origin;

  /// 接口文档站（内嵌 WebView 加载，替代接口安全页里的接口地址列表）
  static const String apiDocUrl = 'https://yzwendan.blyfw.cn/';

  /// 开发者数据大屏（站外 WebView）
  static const String dataScreenUrl =
      'https://ops.new-cdn.com/dev/developer-home?screen=1';

  /// 把后端返回的相对路径（如 /api/common/file/download/xxx）转成可加载的完整 URL。
  /// 已是 http(s) 完整地址则原样返回；空值返回空串。
  static String resolveFileUrl(String? path) {
    if (path == null || path.isEmpty) return '';
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    return '$fileBaseUrl$path';
  }
}
