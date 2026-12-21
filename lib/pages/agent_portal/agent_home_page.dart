import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../services/remote_update_service.dart';
import '../../widgets/feedback_panel.dart';
import '../../widgets/glass.dart';
import '../../widgets/remote_dialog.dart';
import '../mine/about_page.dart';
import '../settings/settings_page.dart';
import 'agent_common.dart';

/// 代理端首页（对应网页端 /agt/agent-home）
/// 展示：轮播图 + 余额/应用数统计 + 激活统计图表 + 功能宫格入口
class AgentHomePage extends StatefulWidget {
  const AgentHomePage({super.key});

  @override
  State<AgentHomePage> createState() => _AgentHomePageState();
}

class _AgentHomePageState extends State<AgentHomePage> {
  // 轮播图：优先拉取平台广告（/center/adv），失败回退到内置品牌图
  final List<Map<String, dynamic>> _swiperList = [];
  int _currentIndex = 0;
  final PageController _pageController = PageController();
  Timer? _swiperTimer;

  @override
  void initState() {
    super.initState();
    _loadAdv();
    _checkRemoteConfig();
  }

  /// 启动时拉取远程公告 + 更新检查（与开发者首页一致）。
  /// 无条件走统一检查入口：公告内容变化 → 先弹公告；有新版本 → 再弹更新。
  /// 代理登录进主页后公告/更新也能自动弹出，无需手动点「检查更新」。
  Future<void> _checkRemoteConfig() async {
    final cfg = await RemoteUpdateService.instance.fetchConfig();
    if (!mounted) return;
    await RemoteCardDialog.checkForUpdate(context, config: cfg);
  }

  @override
  void dispose() {
    _swiperTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  /// 加载轮播图数据。
  /// 优先请求代理端广告接口（后端开放后返回远程图片，与开发者端一致）；
  /// 接口未开放/请求失败时回退到内置品牌图，避免代理端首页空白。
  ///
  /// 注意：不能请求开发者端广告接口（/developer/center/adv）——用代理凭证
  /// 访问会返回 -3999，触发会话失效把代理登出。代理广告接口路径以
  /// /agent/common/adv 为候选，后端开放后在此处即可显示远程轮播图。
  Future<void> _loadAdv() async {
    if (!mounted) return;
    try {
      final res = await Api.getAgentAdv();
      if (res['code'] == 1 && res['data'] is List) {
        final list = (res['data'] as List)
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
        if (list.isNotEmpty && mounted) {
          setState(() {
            _swiperList
              ..clear()
              ..addAll(list.map((ad) {
                return {
                  'id': ad['id'],
                  'image': (ad['url'] ??
                          ad['image'] ??
                          ad['img'] ??
                          ad['pic'] ??
                          '')
                      .toString(),
                  'title': (ad['title'] ?? ad['name'] ?? '').toString(),
                  'clickUrl': (ad['clickUrl'] ??
                          ad['link'] ??
                          ad['url'] ??
                          '')
                      .toString(),
                };
              }));
          });
          _startSwiperTimer();
          return;
        }
      }
    } catch (_) {
      // 接口未开放或失败，回退到内置品牌图
    }
    if (!mounted) return;
    setState(() {
      _swiperList
        ..clear()
        ..addAll(_defaultBanners());
    });
    _startSwiperTimer();
  }

  /// 内置品牌轮播图（代理端无广告接口时的兜底展示）
  List<Map<String, dynamic>> _defaultBanners() {
    return [
      {
        'image': '',
        'title': '欢迎使用喵咕网络验证代理中心',
        'subtitle': '单码 · 会员 · 下级代理一站式管理',
        'gradient': AppColors.primaryGradient,
      },
      {
        'image': '',
        'title': '平台公告与活动通知',
        'subtitle': '最新优惠活动、系统公告第一时间推送',
        'gradient': AppColors.vipGradient,
      },
    ];
  }

  /// 轮播每 3 秒自动切换（多张时循环）
  void _startSwiperTimer() {
    _swiperTimer?.cancel();
    if (_swiperList.length < 2) return;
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

  void _push(String route, {Object? args}) {
    Navigator.of(context).pushNamed(route, arguments: args);
  }

  /// 打开客服中心（与开发者端一致：远程配置的客服 QQ/微信/邮箱等）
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(title: const Text('代理中心'), actions: [IconButton(tooltip: '客服中心', icon: const Icon(Icons.notifications_outlined), onPressed: _openService)]),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _loadAdv,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              // 顶部留出约 3 个文字高度的间距，让轮播图整体下移，避免贴顶
              padding: const EdgeInsets.only(top: 48, bottom: 24),
              children: [
                _buildCarousel(),
                const SizedBox(height: 14),
                _buildMenuGrid(),
                const SizedBox(height: 14),
                const AgentActivationChart(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 顶部轮播图：优先展示平台广告，无广告时展示内置品牌图。
  /// 与开发者端首页一致的自动轮播 + 底部指示点。
  Widget _buildCarousel() {
    if (_swiperList.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          SizedBox(
            height: 118,
            child: PageView.builder(
              controller: _pageController,
              itemCount: _swiperList.length,
              onPageChanged: (index) =>
                  setState(() => _currentIndex = index),
              itemBuilder: (context, index) {
                final item = _swiperList[index];
                final image = (item['image'] ?? '').toString();
                final title = (item['title'] ?? '').toString();
                final subtitle = (item['subtitle'] ?? '').toString();
                final gradient =
                    item['gradient'] as LinearGradient? ?? AppColors.primaryGradient;
                return GestureDetector(
                  onTap: () => _onSwiperItemClick(item),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.10),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: image.isEmpty
                        ? Container(
                            decoration: BoxDecoration(gradient: gradient),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 18, vertical: 16),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  if (subtitle.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: Colors.white70, fontSize: 12),
                                    ),
                                  ],
                                ],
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
                                  decoration: BoxDecoration(gradient: gradient),
                                  child: Center(
                                    child: Text(
                                      title.isEmpty ? '喵咕网络验证' : title,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 17,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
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
              children: [
                for (var i = 0; i < _swiperList.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _currentIndex ? 16 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == _currentIndex
                          ? AppColors.primary
                          : AppColors.primary.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// 点击轮播图：有跳转链接则打开，否则打开客服中心
  void _onSwiperItemClick(Map<String, dynamic> item) {
    final clickUrl = (item['clickUrl'] ?? '').toString();
    if (clickUrl.isNotEmpty) {
      Navigator.of(context).pushNamed('/webview', arguments: {'url': clickUrl});
      return;
    }
    _openService();
  }

  /// 功能宫格：单码应用 / 会员应用 / 下级代理 / 对接大厅 / 应用申请 / 站内信 / 充值 / 订单
  /// 与开发者端首页一致的液态玻璃宫格：无实底白块、图标透明显现、固定行高
  Widget _buildMenuGrid() {
    final g = AppColors.gridColors;
    final items = [
      _GridItem('单码应用', Icons.confirmation_number_outlined, g[0],
          () => _push('/agentSingle')),
      _GridItem('会员应用', Icons.card_membership_outlined, g[1],
          () => _push('/agentMember')),
      _GridItem('下级代理', Icons.people_outline, g[2],
          () => _push('/agentLevel')),
      _GridItem('对接大厅', Icons.store_mall_directory_outlined, g[3],
          () => _push('/agentDock')),
      _GridItem('应用申请', Icons.assignment_outlined, g[4],
          () => _push('/agentApply')),
      _GridItem('客服中心', Icons.headset_mic, g[5], _openService),
      _GridItem('余额充值', Icons.payment_outlined, g[6],
          () => _push('/agentRecharge')),
      _GridItem('订单历史', Icons.receipt_long_outlined, g[7],
          () => _push('/agentOrders')),
      // 设置 / 关于我们（与开发者端「我的」页一致，功能全量搬运）
      _GridItem('设置', Icons.settings_outlined, g[0],
          () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsPage()))),
      _GridItem('关于我们', Icons.info_outline, g[1],
          () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const AboutPage()))),
    ];
    final rows = <Widget>[];
    for (var r = 0; r < items.length; r += 4) {
      final rowItems = items
          .skip(r)
          .take(4)
          .map((it) => Expanded(child: it))
          .toList();
      rows.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(children: rowItems),
      ));
    }
    return Column(children: rows);
  }
}

/// 宫格项：玻璃卡片（无边框、无阴影），图标透明显现
class _GridItem extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _GridItem(this.title, this.icon, this.color, this.onTap);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 86,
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
            Icon(icon, color: color, size: 28),
            const SizedBox(height: 8),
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
