import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 会员应用-作业类型管理（对应 uni-app 的 workType.vue）
/// 独立入口，支持作业类型的列表、新增、编辑，便于开发者维护会员作业分类。
class WorkTypePage extends StatefulWidget {
  const WorkTypePage({super.key});

  @override
  State<WorkTypePage> createState() => _WorkTypePageState();
}

class _WorkTypePageState extends State<WorkTypePage> {
  String _appId = '';
  bool _didInit = false;

  final List<Map<String, dynamic>> _list = [];
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInit) return;
    _didInit = true;
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final app = args?['app'];
    if (app is Map) {
      final map = app.cast<String, dynamic>();
      _appId = (map['id'] ?? map['appId'] ?? '').toString();
    } else {
      _appId = (args?['appId'] ?? '').toString();
    }
    _load();
  }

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
      return data.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    return [];
  }

  String _str(Map<String, dynamic> m, String key, [String fallback = '-']) {
    final v = m[key];
    return v == null ? fallback : v.toString();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Api.getWorkTypeList({'appId': _appId});
      if (!mounted) return;
      setState(() {
        _list
          ..clear()
          ..addAll(_extractList(res));
      });
    } catch (_) {
      if (mounted) showToast('作业类型加载失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新增作业类型'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '请输入类型名称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      final res = await Api.addWorkType({'appId': _appId, 'name': name});
      if (res['code'] == 1) {
        showToast('新增成功', success: true);
        _load();
      } else {
        showToast(res['msg']?.toString() ?? '新增失败');
      }
    } catch (_) {
      // 已提示
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('作业类型'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                GestureDetector(
                  onTap: _add,
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text('新增作业类型',
                        style: TextStyle(color: Colors.white, fontSize: 15)),
                  ),
                ),
                const SizedBox(height: 12),
                if (_loading)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: CircularProgressIndicator(color: AppColors.primary),
                    ),
                  )
                else if (_list.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(
                      child: Text('暂无作业类型，点击上方按钮新增',
                          style: TextStyle(color: AppColors.textLight)),
                    ),
                  )
                else
                  ..._list.map((m) => GlassCard(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        radius: 12,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _str(m, 'name', _str(m, 'typeName', '-')),
                                style: const TextStyle(
                                    fontSize: 15, color: AppColors.textMain),
                              ),
                            ),
                            const Icon(Icons.chevron_right,
                                size: 20, color: AppColors.textLight),
                          ],
                        ),
                      )),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }
}