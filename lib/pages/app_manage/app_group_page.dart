import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// «应用分组» 管理页（对应 uni-app 的应用分组）
/// 路由参数：appId（也可来自 app map）
class AppGroupPage extends StatefulWidget {
  const AppGroupPage({super.key});

  @override
  State<AppGroupPage> createState() => _AppGroupPageState();
}

class _AppGroupPageState extends State<AppGroupPage> {
  String _appId = '';

  List<Map<String, dynamic>> _groups = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      _appId = (args['appId'] ?? '').toString();
    }
    if (_appId.isEmpty && args is Map) {
      final app = args['app'];
      if (app is Map) {
        _appId = (app['appId'] ?? app['id'] ?? '').toString();
      }
    }
    _loadGroups();
  }

  /// 加载应用分组列表
  Future<void> _loadGroups() async {
    if (_loading) return;
    if (_appId.isEmpty) {
      showToast('应用ID无效');
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await Api.getAppGroupList({
        'appId': _appId,
        'current': 1,
        'pagesSize': 20,
      });
      final list = _extractList(res);
      if (mounted) setState(() => _groups = list);
    } catch (_) {
      if (mounted) setState(() => _groups = []);
      showToast('获取分组列表失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 防御式提取分组列表（兼容 List / {data:[...]} / {list:[...]} 等结构）
  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is Map) {
      if (data['data'] is List) {
        data = data['data'];
      } else if (data['records'] is List) {
        data = data['records'];
      } else if (data['list'] is List) {
        data = data['list'];
      }
    }
    if (data is List) {
      return data
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
    return [];
  }

  String _groupName(Map<String, dynamic> g) =>
      (g['groupName'] ?? g['name'] ?? g['title'] ?? '未命名分组').toString();

  String _groupDesc(Map<String, dynamic> g) {
    final id = (g['id'] ?? '').toString();
    final countKeys = <String>['count', 'num', 'memberCount', 'appCount'];
    for (final k in countKeys) {
      final v = g[k];
      if (v != null) {
        return '成员/应用数量：$v';
      }
    }
    final sub = g['remark'] ?? g['desc'] ?? g['description'];
    if (sub != null && sub.toString().isNotEmpty) {
      return sub.toString();
    }
    return id.isEmpty ? '暂无分组详情' : '分组ID：$id';
  }

  String _groupId(Map<String, dynamic> g) => (g['id'] ?? '').toString();

  /// 新增/编辑分组
  void _openEditor([Map<String, dynamic>? group]) {
    final ctrl = TextEditingController(text: group == null ? '' : _groupName(group));
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(group == null ? '新增分组' : '编辑分组'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '请输入分组名称'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () async {
              final name = ctrl.text.trim();
              if (name.isEmpty) {
                showToast('请输入分组名称');
                return;
              }
              final data = <String, dynamic>{
                'appId': _appId,
                'name': name,
                'groupName': name,
              };
              final gid = group == null ? '' : _groupId(group);
              if (gid.isNotEmpty) {
                data['id'] = group!['id'];
              }
              try {
                final res = await Api.saveAppGroup(data);
                if (res['code'] == 1) {
                  Navigator.pop(ctx);
                  showToast(res['msg']?.toString() ?? '保存成功', success: true);
                  _loadGroups();
                } else {
                  showToast(res['msg']?.toString() ?? '保存失败');
                }
              } catch (_) {
                Navigator.pop(ctx);
                showToast('保存失败');
              }
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  /// 删除分组
  void _deleteGroup(Map<String, dynamic> group) {
    final gid = _groupId(group);
    if (gid.isEmpty) {
      showToast('分组ID无效');
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除应用分组'),
        content: Text('确定要删除「${_groupName(group)}」分组吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () async {
              try {
                final res = await Api.deleteAppGroup(gid);
                if (res['code'] == 1) {
                  Navigator.pop(ctx);
                  showToast(res['msg']?.toString() ?? '删除成功', success: true);
                  _loadGroups();
                } else {
                  Navigator.pop(ctx);
                  showToast(res['msg']?.toString() ?? '删除失败');
                }
              } catch (_) {
                Navigator.pop(ctx);
                showToast('删除失败');
              }
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('应用分组'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          _loading && _groups.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _groups.isEmpty
                  ? RefreshIndicator(
                      onRefresh: _loadGroups,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 120),
                          Center(
                            child: Text('暂无分组',
                                style: TextStyle(
                                    fontSize: 14,
                                    color: AppColors.textLight)),
                          ),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadGroups,
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        itemCount: _groups.length,
                        itemBuilder: (ctx, i) => _buildGroupCard(_groups[i]),
                      ),
                    ),
          // 悬浮新增按钮
          Positioned(
            right: 20,
            bottom: 30,
            child: GestureDetector(
              onTap: _openEditor,
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withOpacity(0.4),
                      blurRadius: 16,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: const Icon(Icons.add, color: Colors.white, size: 30),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 分组卡片
  Widget _buildGroupCard(Map<String, dynamic> group) {
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.folder_outlined, color: AppColors.primary, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _groupName(group),
                  style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.textMain,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(_groupDesc(group),
              style: const TextStyle(
                  fontSize: 13, color: AppColors.textSub)),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => _openEditor(group),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('编辑'),
                style: TextButton.styleFrom(
                    foregroundColor: AppColors.info),
              ),
              const SizedBox(width: 4),
              TextButton.icon(
                onPressed: () => _deleteGroup(group),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('删除'),
                style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger),
              ),
            ],
          ),
        ],
      ),
    );
  }
}