import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/storage/storage.dart';
import '../agent_portal/agent_home_page.dart';
import '../agent_portal/agent_center_page.dart';
import '../home/home_page.dart';
import '../mine/mine_page.dart';

/// 主 Tab 页（对应 uni-app 的 tabBar：首页 / 我的）
/// 代理登录后切换为「代理首页 / 代理个人中心」两套页面
class MainTabPage extends StatefulWidget {
  const MainTabPage({super.key});

  @override
  State<MainTabPage> createState() => _MainTabPageState();
}

class _MainTabPageState extends State<MainTabPage> {
  int _currentIndex = 0;

  // 用 GlobalKey 访问 MinePage 状态，切换时刷新签到与用户信息
  final _mineKey = GlobalKey<MinePageState>();

  late final List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    // 代理登录 → 代理门户（代理首页 + 代理个人中心）
    final isAgent = Storage.getSavedIsAgent();
    if (isAgent) {
      _pages = [
        const AgentHomePage(),
        const AgentPortalCenterPage(),
      ];
    } else {
      _pages = [
        const HomePage(),
        MinePage(key: _mineKey),
      ];
    }
  }

  void _onTabTap(int index) {
    setState(() => _currentIndex = index);
    // 切到「我的」时刷新签到状态（登录后首次进入也能自动判定已签到）
    if (index == 1 && !Storage.getSavedIsAgent()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _mineKey.currentState?.refresh();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: _pages,
      ),
      bottomNavigationBar: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.6),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withOpacity(0.6),
                  width: 0.6,
                ),
              ),
            ),
            child: SafeArea(
              top: false,
              child: BottomNavigationBar(
                currentIndex: _currentIndex,
                onTap: _onTabTap,
                type: BottomNavigationBarType.fixed,
                backgroundColor: Colors.transparent,
                elevation: 0,
                selectedItemColor: AppColors.primary,
                unselectedItemColor: AppColors.textLight,
                selectedFontSize: 12,
                unselectedFontSize: 12,
                items: const [
                  BottomNavigationBarItem(
                    icon: Icon(Icons.home_outlined),
                    activeIcon: Icon(Icons.home),
                    label: '首页',
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.person_outline),
                    activeIcon: Icon(Icons.person),
                    label: '我的',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
