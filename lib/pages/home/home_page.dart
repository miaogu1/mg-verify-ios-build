import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../providers/theme_provider.dart';
import '../../core/storage/storage.dart';
import '../../services/remote_update_service.dart';
import '../../widgets/activation_chart.dart';
import '../../widgets/feedback_panel.dart';
import '../../widgets/glass.dart';
import '../../widgets/remote_dialog.dart';
import '../dev/docking_template_page.dart';
import 'developer_message_page.dart';

/// 首页（对应 uni-app 的 index.vue）
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final PageController _pageController = PageController();
  int _currentIndex = 0;
  Timer? _swiperTimer;

  /// 功能宫格横向分页控制器与当前页
  final PageController _gridController = PageController();
  int _gridIndex = 0;

  List<Map<String, dynamic>> _swiperList = [
    {'image': '', 'title': '广告推荐1', 'clickUrl': ''},
  ];
  bool _loadingAds = false;

  // 置顶「最新活动」卡片：有进行中/待领活动时置顶展示，带红点提示
  Map<String, dynamic>? _topActivity;
  bool _activityUnread = false;

  /// 开发者站内信未读数（用于铃铛红点；无未读时为 0 不显示）
  int _messageUnread = 0;
  bool _loadingMessage = false;

  @override
  void initState() {
    super.initState();
    _loadAdvertisements();
    _checkRemoteConfig();
    _loadTopActivity();
    _loadMessageUnread();
    _startSwiperTimer();
  }

  @override
  void dispose() {
    _swiperTimer?.cancel();
    _pageController.dispose();
    _gridController.dispose();
    super.dispose();
  }

  /// 加载置顶「最新活动」卡片
  Future<void> _loadTopActivity() async {
    try {
      final res = await Api.getActivities({'current': 1, 'pagesSize': 5});
      if (res['code'] != 1 || res['data'] == null) return;
      dynamic data = res['data'];
      List<Map<String, dynamic>> list = [];
      if (data is Map && data['data'] is List) {
        list = (data['data'] as List)
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
      } else if (data is List) {
        list = data
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
      }
      if (list.isEmpty) return;
      // 优先取进行中的活动（status==0）
      final active = list.where((a) {
        final s = int.tryParse((a['status'] ?? 0).toString()) ?? 0;
        return s == 0;
      }).toList();
      final target = active.isNotEmpty ? active.first : list.first;
      final activityId = (target['id'] ?? '').toString();
      final seenId = Storage.getString(AppConstants.topActivitySeenKey) ?? '';
      if (mounted) {
        setState(() {
          _topActivity = target;
          // 新活动（未读过）且进行中 → 亮红点；否则红点熄灭
          _activityUnread =
              activityId.isNotEmpty && activityId != seenId && active.isNotEmpty;
        });
      }
    } catch (_) {
      // 加载失败静默不展示
    }
  }

  /// 点击置顶活动卡：记录已读、熄灭红点，并跳转到最新活动列表
  void _openTopActivity() {
    final id = (_topActivity?['id'] ?? '').toString();
    if (id.isNotEmpty) {
      Storage.setString(AppConstants.topActivitySeenKey, id);
      setState(() => _activityUnread = false);
    }
    Navigator.of(context).pushNamed('/activityList');
  }

  /// 加载开发者站内信未读数（铃铛红点）。读取失败静默，红点不显示。
  Future<void> _loadMessageUnread() async {
    if (_loadingMessage) return;
    setState(() => _loadingMessage = true);
    try {
      final res = await Api.developerMessagePanel();
      if (!mounted) return;
      dynamic data = res['data'];
      final unread = (data is Map && data['unreadCount'] != null)
          ? int.tryParse(data['unreadCount'].toString()) ?? 0
          : 0;
      setState(() => _messageUnread = unread > 0 ? unread : 0);
    } catch (_) {
      // 静默失败
    } finally {
      if (mounted) setState(() => _loadingMessage = false);
    }
  }

  /// 进入开发者站内信列表；返回时刷新未读数
  Future<void> _openDeveloperMessage() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const DeveloperMessagePage()),
    );
    if (mounted) _loadMessageUnread();
  }

  /// 右上角站内信铃铛：点击进站内信列表，有未读则右上角亮红点并显示数量
  Widget _buildMessageBell() {
    return GestureDetector(
      onTap: _openDeveloperMessage,
      behavior: HitTestBehavior.opaque,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.glassFill,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.glassBorder),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(
              Icons.notifications_none,
              size: 22,
              color: AppColors.primary,
            ),
          ),
          if (_messageUnread > 0)
            Positioned(
              top: -2,
              right: -2,
              child: Container(
                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.danger,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Text(
                  _messageUnread > 99 ? '99+' : '$_messageUnread',
                  style: const TextStyle(
                    fontSize: 10,
                    color: Colors.white,
                    height: 1,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

/// 轮播每 3 秒自动切换到下一张（多张时循环，末尾回到第一张）
  void _startSwiperTimer() {
    _swiperTimer?.cancel();
    _swiperTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || _swiperList.length < 2) return;
      final next = (_currentIndex + 1) % _swiperList.length;
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    });
  }

  /// 加载平台广告
  Future<void> _loadAdvertisements() async {
    if (_loadingAds) return;
    setState(() => _loadingAds = true);
    try {
      final res = await Api.getPlatformAdv();
      if (res['code'] == 1 && res['data'] is List) {
        final list = (res['data'] as List)
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
        if (list.isNotEmpty) {
          setState(() {
            _swiperList = list.map((ad) {
              return {
                'id': ad['id'],
                'image': (ad['url'] ??
                        ad['image'] ??
                        ad['img'] ??
                        ad['pic'] ??
                        '')
                    .toString(),
                'title': (ad['title'] ?? ad['name'] ?? '').toString(),
                'clickUrl': (ad['clickUrl'] ?? ad['link'] ?? ad['url'] ?? '')
                    .toString(),
              };
            }).toList();
          });
        }
      }
    } catch (_) {
      // 加载失败使用默认数据
    } finally {
      if (mounted) setState(() => _loadingAds = false);
    }
  }

  /// 跳转页面
  void _goToPage(String route) {
    Navigator.of(context).pushNamed(route);
  }

  /// 打开客服中心
  void _openService() {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '客服中心',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textMain,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                '如需帮助，请通过以下方式联系我们',
                style: TextStyle(fontSize: 13, color: AppColors.textLight),
              ),
              const SizedBox(height: 16),
              FutureBuilder<RemoteUpdateConfig>(
                future: RemoteUpdateService.instance.fetchConfig(),
                builder: (context, snap) {
                  final cfg = snap.data ?? RemoteUpdateConfig.empty();
                  return FeedbackPanel(config: cfg);
                },
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  /// 启动时拉取远程公告 + 更新检查。
  /// 无条件走统一检查入口：内部按优先级判断
  ///   1. 有新版本 → 更新弹窗
  ///   2. 更新内容变化 → 更新内容弹窗
  ///   3. 公告内容变化 → 公告弹窗
  /// 这样登录进入主页后，公告变化也会自动弹出，无需手动点「检查更新」。
  Future<void> _checkRemoteConfig() async {
    final cfg = await RemoteUpdateService.instance.fetchConfig();
    if (!mounted) return;
    await RemoteCardDialog.checkForUpdate(context, config: cfg);
  }

  /// 点击广告
  void _onSwiperItemClick(Map<String, dynamic> item) {
    final clickUrl = (item['clickUrl'] ?? '').toString();
    if (clickUrl.isNotEmpty) {
      Navigator.of(context).pushNamed(
        '/webview',
        arguments: {'url': clickUrl},
      );
    } else {
      showToast('该广告暂无链接');
    }
  }

  @override
  Widget build(BuildContext context) {
    // 监听配色切换，宫格图标颜色随配色板联动刷新
    context.watch<ThemeProvider>();
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      body: Stack(
        children: [
          const GlassBackground(),
          SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 顶部栏：标题占位 + 右侧站内信铃铛（独立一行，点击清晰不遮挡）
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        _buildMessageBell(),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  // 置顶最新活动卡片（有活动时显示，带红点）
                  if (_topActivity != null) ...[
                    _buildTopActivityCard(),
                    const SizedBox(height: 12),
                  ],
                  _buildAdSwiper(),
                  const SizedBox(height: 20),
                  _buildFunctionGrid(),
                  // 宫格与下方图表拉开间距，避免视觉上贴得太近或被遮盖
                  const SizedBox(height: 28),
                  // 卡密激活可视化（真实后端统计图表）
                  const ActivationChart(),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 置顶「最新活动」卡片：外带回弹、标题带红点、点击进入活动列表
  Widget _buildTopActivityCard() {
    final activity = _topActivity;
    if (activity == null) return const SizedBox.shrink();
    String field(List<String> keys, [String fb = '']) {
      for (final k in keys) {
        final v = activity[k];
        if (v != null && v.toString().isNotEmpty) return v.toString();
      }
      return fb;
    }

    final title = field(['title', 'name'], '最新活动');
    final content = field(['content', 'desc', 'brief'], '')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll(RegExp(r'\s+'), ' ');
    // 活动时间
    final fromTime = field(['fromTime']);
    final endTime = field(['endTime']);
    final timeText =
        (fromTime.isEmpty && endTime.isEmpty) ? '' : '$fromTime 至 $endTime';
    // 进行中状态
    final status = int.tryParse(field(['status'], '0')) ?? 0;
    final isActive = status == 0;

    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      radius: 14,
      onTap: _openTopActivity,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFFFF9A3C), Color(0xFFFA7C22)],
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.local_activity,
                color: Colors.white, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          color: AppColors.textMain,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    // 红点（像群代办一样常驻提示有未读）
                    if (_activityUnread) ...[
                      const SizedBox(width: 6),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: AppColors.danger,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    if (isActive)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [AppColors.primary, AppColors.primaryEnd],
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          '活动进行中',
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
                if (content.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    content,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSub,
                    ),
                  ),
                ],
                if (timeText.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    timeText,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textLight,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Icon(Icons.chevron_right,
              color: AppColors.textLight, size: 20),
        ],
      ),
    );
  }

  /// 广告轮播
  Widget _buildAdSwiper() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          SizedBox(
            height: 120,
            child: PageView.builder(
              controller: _pageController,
              itemCount: _swiperList.length,
              onPageChanged: (index) =>
                  setState(() => _currentIndex = index),
              itemBuilder: (context, index) {
                final item = _swiperList[index];
                final image = (item['image'] ?? '').toString();
                final title = (item['title'] ?? '').toString();
                return GestureDetector(
                  onTap: () => _onSwiperItemClick(item),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: image.isEmpty
                        ? Container(
                            color: AppColors.primary,
                            child: Center(
                              child: Text(
                                title.isEmpty ? 'cookieWeb' : title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          )
                        : Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.network(
                                image,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  color: AppColors.primary,
                                  child: Center(
                                    child: Text(
                                      title.isEmpty ? 'cookieWeb' : title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              // 轮播图标题（与代理端首页一致：图片左下角半透明标签）
                              if (title.isNotEmpty)
                                Positioned(
                                  left: 12,
                                  bottom: 10,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.35),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 11),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                  ),
                );
              },
            ),
          ),
          if (_swiperList.length > 1) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_swiperList.length, (index) {
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: index == _currentIndex ? 16 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: index == _currentIndex
                        ? AppColors.primary
                        : AppColors.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                );
              }),
            ),
          ],
        ],
      ),
    );
  }

  /// 功能宫格（可左右滑动，每页最多 8 个：2 行 × 4 列）
  /// 格子高度固定，宫格总高随当前页行数自适应，避免宽屏下溢出盖住下方内容，
  /// 也避免第二页格子少时留下大片空白。
  Widget _buildFunctionGrid() {
    final g = AppColors.gridColors;
    final items = <_GridItem>[
      // 第一页：高频主功能（开发者中心为冗余入口已被移除）
      _GridItem(
        title: '应用管理',
        icon: Icons.apps,
        color: g[0],
        onTap: () => _goToPage('/appList'),
      ),
      _GridItem(
        title: '卡密管理',
        icon: Icons.card_membership,
        color: g[1],
        onTap: () => _goToPage('/cardConfig'),
      ),
      _GridItem(
        title: '最新活动',
        icon: Icons.local_activity,
        color: g[2],
        onTap: () => _goToPage('/activityList'),
      ),
      _GridItem(
        title: '推广大使',
        icon: Icons.campaign,
        color: g[3],
        onTap: () => _goToPage('/generalization'),
      ),
      _GridItem(
        title: '一键对接',
        icon: Icons.link,
        color: g[4],
        onTap: () {
          // 仅开发者可用：代理身份提示切换，开发者跳转一键对接
          if (Storage.getSavedIsAgent()) {
            showToast('一键对接为开发者功能，请切换为开发者账号');
          } else {
            Navigator.of(context).pushNamed('/docking');
          }
        },
      ),
      _GridItem(
        title: '代理管理',
        icon: Icons.group,
        color: g[5],
        onTap: () => _goToPage('/agentCenter'),
      ),
      _GridItem(
        title: '客服中心',
        icon: Icons.headset_mic,
        color: g[6],
        onTap: _openService,
      ),
      _GridItem(
        title: '资源库',
        icon: Icons.store,
        color: g[7],
        onTap: () => _goToPage('/hall'),
      ),
      // 第二页：扩展功能（会员中心已移除，入口在「我的」页内）
      _GridItem(
        title: '每日签到',
        icon: Icons.event_available,
        color: g[0],
        onTap: () => _goToPage('/signLog'),
      ),
      _GridItem(
        title: '接口统计',
        icon: Icons.bar_chart,
        color: g[1],
        onTap: () => _goToPage('/apiStats'),
      ),
      // 对接模板：下载对接插件模板（对应 web 端 系统工具-对接模板）
      _GridItem(
        title: '对接模板',
        icon: Icons.download,
        color: g[2],
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const DockingTemplatePage(),
          ),
        ),
      ),
      // 接口文档（站外文档，WebView 打开）
      _GridItem(
        title: '接口文档',
        icon: Icons.menu_book,
        color: g[3],
        onTap: () => Navigator.of(context).pushNamed(
          '/webview',
          arguments: {
            'url': AppConstants.apiDocUrl,
            'title': '接口文档',
          },
        ),
      ),
      // 数据大屏（打开开发者网站真实大屏，自动注入当前开发者 token）
      _GridItem(
        title: '数据大屏',
        icon: Icons.dashboard_customize,
        color: g[4],
        onTap: () => Navigator.of(context).pushNamed(
          '/webview',
          arguments: {
            'url': AppConstants.dataScreenUrl,
            'title': '数据大屏',
            'devToken': Storage.getString(AppConstants.tokenKey) ?? '',
          },
        ),
      ),
    ];

    // 按每页 8 个切分
    const pageSize = 8;
    final pageCount = (items.length / pageSize).ceil();
    final pages = <List<_GridItem>>[];
    for (var i = 0; i < items.length; i += pageSize) {
      pages.add(
          items.sublist(i, i + pageSize > items.length ? items.length : i + pageSize));
    }

    // 宫格总高取所有页中的最大行数，保证切换分页时高度不变，
    // 下方「卡密激活可视化」等模块位置固定，不随分页上下跳动
    // 每行 = 格子高 _kGridItemHeight + 上下各 6 的内边距，故行距合计 +12
    final maxRows = pages
        .map((p) => (p.length / 4).ceil())
        .reduce((a, b) => a > b ? a : b);
    final gridHeight = maxRows * (_kGridItemHeight + 12);

    return Column(
      children: [
        SizedBox(
          height: gridHeight,
          child: PageView.builder(
            controller: _gridController,
            itemCount: pageCount,
            onPageChanged: (i) => setState(() => _gridIndex = i),
            itemBuilder: (context, pageIndex) {
              final pageItems = pages[pageIndex];
              final rows = <Widget>[];
              for (var r = 0; r < pageItems.length; r += 4) {
                final rowItems = pageItems
                    .skip(r)
                    .take(4)
                    .map((item) => Expanded(child: item))
                    .toList();
                rows.add(Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(children: rowItems),
                ));
              }
              return Column(
                mainAxisAlignment:
                    MainAxisAlignment.start,
                children: rows,
              );
            },
          ),
        ),
        if (pageCount > 1)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(pageCount, (i) {
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _gridIndex ? 16 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == _gridIndex
                        ? AppColors.primary
                        : AppColors.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                );
              }),
            ),
          ),
      ],
    );
  }
}

/// 宫格网格项固定高度（含上下间距感），保证各屏高度一致、不随屏宽膨胀
const double _kGridItemHeight = 86;

/// 宫格项
class _GridItem extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _GridItem({
    required this.title,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // 格子高度由宫格行高统一控制（固定），不再用 AspectRatio 强制正方形，
    // 避免宽屏下高度膨胀溢出盖住下方内容；宽度由行内 Expanded 决定。
    return SizedBox(
      height: _kGridItemHeight,
      child: GlassCard(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.all(8),
        radius: 18,
        onTap: onTap,
        showBorder: false,
        shadow: false,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // 图标统一放进固定大小的圆角容器内居中显示，
            // 避免不同 Material 图标字形大小天然不一致导致视觉参差
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 26),
            ),
            const SizedBox(height: 8),
            // 名称：固定一行、超长自动缩小，避免撑开不对齐
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                title,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMain,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
