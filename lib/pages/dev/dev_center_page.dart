import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../models/app_model.dart';
import '../../widgets/glass.dart';

/// 开发者中心（汇总所有开发者功能，按应用/模块分组入口）
class DevCenterPage extends StatefulWidget {
  const DevCenterPage({super.key});

  @override
  State<DevCenterPage> createState() => _DevCenterPageState();
}

class _DevCenterPageState extends State<DevCenterPage> {
  List<AppModel> _apps = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadApps();
  }

  Future<void> _loadApps() async {
    setState(() => _loading = true);
    try {
      final res = await Api.getAppList({
        'current': 1,
        'pagesSize': 100,
        'appName': '',
        'appId': 0,
        'appType': 3,
      });
      final list = _extractList(res);
      final apps = list.map((e) => AppModel.fromJson(e)).toList();
      if (mounted) {
        setState(() => _apps = apps);
      }
    } catch (_) {
      if (mounted) setState(() => _apps = []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is Map) {
      for (final k in ['data', 'records', 'list', 'rows']) {
        if (data[k] is List) {
          data = data[k];
          break;
        }
      }
    }
    if (data is List) {
      return data.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    return [];
  }

  /// 跳转功能页
  void _go(String route) {
    Navigator.of(context).pushNamed(route);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('开发者中心'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.textSub),
            onPressed: _loadApps,
          ),
        ],
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _loadApps,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (_loading)
                  Padding(
                    padding: const EdgeInsets.all(40),
                    child: Center(
                      child: CircularProgressIndicator(color: AppColors.primary),
                    ),
                  )
                else if (_apps.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(
                        child: Text('暂无应用，请先在「应用管理」创建',
                            style: TextStyle(color: AppColors.textLight))),
                  )
                else ...[
                  // 自助与推广（接口列表/调用记录/返回码/安全配置等已迁移至「应用管理」）
                  _buildSection('自助与推广', [
                    _item('接口统计', Icons.bar_chart, AppColors.info,
                        () => _go('/apiStats')),
                    _item('推广中心', Icons.campaign, AppColors.primary,
                        () => _go('/generalization')),
                    _item('自助中心(会员)', Icons.workspace_premium, AppColors.gold,
                        () => _go('/vipCenter')),
                    _item('应用大厅(仓库)', Icons.store, AppColors.accentGreen,
                        () => _go('/hall')),
                  ]),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(String title, List<Widget> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
          child: Text(title,
              style: const TextStyle(
                  fontSize: 14,
                  color: AppColors.textLight,
                  fontWeight: FontWeight.w600)),
        ),
        GlassCard(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          padding: EdgeInsets.zero,
          radius: 14,
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                items[i],
                if (i != items.length - 1)
                  const Divider(height: 1, indent: 52, color: AppColors.borderLight),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _item(String title, IconData icon, Color color, VoidCallback onTap,
      {String? tag}) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: color, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 14, color: AppColors.textMain)),
            ),
            if (tag != null)
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.tagPurpleBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(tag,
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.purple)),
              ),
            const Icon(Icons.chevron_right, size: 20, color: AppColors.textLight),
          ],
        ),
      ),
    );
  }
}
