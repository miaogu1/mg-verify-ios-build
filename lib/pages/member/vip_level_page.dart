import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 会员等级 / 成长值规则（对应网站会员应用的「等级与成长」「成长值规则」）
class VipLevelPage extends StatefulWidget {
  const VipLevelPage({super.key, this.embedded = false, this.appId});

  final bool embedded;
  final String? appId;

  @override
  State<VipLevelPage> createState() => _VipLevelPageState();
}

class _VipLevelPageState extends State<VipLevelPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _initialTabApplied = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialTabApplied) return;
    _initialTabApplied = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      final tab = int.tryParse('${args['tab'] ?? ''}') ?? 0;
      if (tab >= 0 && tab < 2) {
        _tabController.index = tab;
      }
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabBar = TabBar(
      controller: _tabController,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      indicatorColor: AppColors.primary,
      labelColor: AppColors.primary,
      unselectedLabelColor: AppColors.textLight,
      tabs: const [
        Tab(text: '会员等级'),
        Tab(text: '成长值规则'),
      ],
    );
    final tabView = TabBarView(
      controller: _tabController,
      children: [
        _LevelTab(appId: widget.appId),
        _GrowthTab(appId: widget.appId),
      ],
    );
    if (widget.embedded) {
      return Stack(
        children: [
          const GlassBackground(),
          Column(
            children: [
              tabBar,
              Expanded(child: tabView),
            ],
          ),
        ],
      );
    }
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('等级与成长'),
        bottom: tabBar,
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          tabView,
        ],
      ),
    );
  }
}

/// 空数据占位
class _EmptyView extends StatelessWidget {
  const _EmptyView({this.needIdle = false});
  final bool needIdle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        needIdle ? '暂无数据' : '暂无数据',
        style: const TextStyle(fontSize: 14, color: AppColors.textLight),
      ),
    );
  }
}

// ===================== Tab1 会员等级 =====================

class _LevelTab extends StatefulWidget {
  const _LevelTab({this.appId});

  final String? appId;

  @override
  State<_LevelTab> createState() => _LevelTabState();
}

class _LevelTabState extends State<_LevelTab> {
  String _appId = '';
  final List<Map<String, dynamic>> _list = [];
  int _current = 1;
  static const int _pagesSize = 10;

  int get _totalPages =>
      _list.isEmpty ? 1 : ((_list.length + _pagesSize - 1) ~/ _pagesSize);

  List<Map<String, dynamic>> get _visibleList {
    final start = (_current - 1) * _pagesSize;
    if (start >= _list.length) return [];
    return _list.sublist(
        start, (_current * _pagesSize).clamp(0, _list.length));
  }

  void _goPage(int page) {
    if (page < 1 || page > _totalPages || page == _current) return;
    setState(() => _current = page);
  }

  @override
  void initState() {
    super.initState();
    _initId();
    _load();
  }

  void _initId() {
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (widget.appId ?? args?['appId'] ?? '').toString();
  }

  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is String) {
      try {
        data = jsonDecode(data);
      } catch (_) {
        data = null;
      }
    }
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

  String _str(Map<String, dynamic> m, String key, [String fallback = '-']) {
    final v = m[key];
    return v == null ? fallback : v.toString();
  }

  Future<void> _load() async {
    try {
      final res = await Api.getVipUserLevel({'appId': _appId});
      if (!mounted) return;
      setState(() {
        _list
          ..clear()
          ..addAll(_extractList(res));
        if (_current > _totalPages) _current = _totalPages;
      });
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _addEdit([Map<String, dynamic>? origin]) async {
    final isEdit = origin != null;
    final levelCtrl = TextEditingController(
        text: isEdit ? _str(origin, 'level', '') : '');
    final nameCtrl = TextEditingController(
        text: isEdit
            ? _str(origin, 'levelName', _str(origin, 'name', ''))
            : '');
    final growthCtrl = TextEditingController(
        text: isEdit
            ? _str(origin, 'growth', _str(origin, 'exp', ''))
            : '');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEdit ? '编辑成长等级' : '新增成长等级'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: levelCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '等级编号'),
              ),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: '等级名称'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: growthCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '所需成长值'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final level = int.tryParse(levelCtrl.text.trim()) ?? 0;
    final name = nameCtrl.text.trim();
    final growth = int.tryParse(growthCtrl.text.trim()) ?? 0;
    if (level <= 0 || name.isEmpty) {
      showToast('请填写等级编号和等级名称');
      return;
    }
    final levels = _list
        .map((e) => {
              'level': int.tryParse(_str(e, 'level', '0')) ?? 0,
              'levelName': _str(e, 'levelName', _str(e, 'name', '')),
              'growth': int.tryParse(
                      _str(e, 'growth', _str(e, 'exp', '0'))) ??
                  0,
            })
        .toList();
    if (isEdit) {
      final oldLevel = int.tryParse(_str(origin, 'level', '0')) ?? 0;
      final idx = levels.indexWhere((e) => e['level'] == oldLevel);
      final item = {'level': level, 'levelName': name, 'growth': growth};
      if (idx >= 0) {
        levels[idx] = item;
      } else {
        levels.add(item);
      }
    } else {
      levels.add({'level': level, 'levelName': name, 'growth': growth});
    }
    levels.sort((a, b) =>
        (a['growth'] as int).compareTo(b['growth'] as int));
    try {
      final res = await Api.saveVipUserLevel({
        'appId': _appId,
        'level': jsonEncode(levels),
      });
      if (res['code'] == 1) {
        showToast('保存成功', success: true);
        _load();
      } else {
        showToast(res['msg']?.toString() ?? '保存失败');
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _delete(Map<String, dynamic> level) async {
    final levelNo = _str(level, 'level', _str(level, 'id', ''));
    if (levelNo.isEmpty || levelNo == '-') {
      showToast('缺少等级ID');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除等级'),
        content: const Text('确定要删除该等级吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final res = await Api.deleteVipUserLevel(levelNo, _appId);
      if (res['code'] == 1) {
        showToast('删除成功', success: true);
        _load();
      } else {
        showToast(res['msg']?.toString() ?? '删除失败');
      }
    } catch (_) {
      // 已提示
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _addButton(),
          const SizedBox(height: 12),
          if (_list.isEmpty)
            const _EmptyView(needIdle: true)
          else
            ..._visibleList.map(_card),
          if (_list.isNotEmpty) _buildPagination(),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildPagination() {
    final pages = _totalPages;
    return GlassCard(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      radius: 14,
      shadow: false,
      child: Column(
        children: [
          Text('第 $_current/$pages 页 · 共 ${_list.length} 条',
              style: const TextStyle(fontSize: 12, color: AppColors.textSub)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: _current > 1 ? () => _goPage(1) : null,
                child: const Text('首页'),
              ),
              TextButton(
                onPressed: _current > 1 ? () => _goPage(_current - 1) : null,
                child: const Text('上一页'),
              ),
              TextButton(
                onPressed:
                    _current < pages ? () => _goPage(_current + 1) : null,
                child: const Text('下一页'),
              ),
              TextButton(
                onPressed: _current < pages ? () => _goPage(pages) : null,
                child: const Text('尾页'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _addButton() {
    return GestureDetector(
      onTap: _addEdit,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: AppColors.primaryGradient,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Text('新增等级',
            style: TextStyle(color: Colors.white, fontSize: 15)),
      ),
    );
  }

  Widget _card(Map<String, dynamic> m) {
    final level = _str(m, 'level', '-');
    final name = _str(m, 'levelName', _str(m, 'name', '-'));
    final growth = _str(m, 'growth', _str(m, 'exp', '-'));
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('L$level · $name',
              style: const TextStyle(
                  fontSize: 16,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('所需成长值：$growth',
              style: const TextStyle(fontSize: 13, color: AppColors.textSub)),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _miniBtn('编辑', AppColors.primary, () => _addEdit(m)),
              const SizedBox(width: 10),
              _miniBtn('删除', AppColors.danger, () => _delete(m)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniBtn(String text, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withOpacity(0.4)),
        ),
        child: Text(text, style: TextStyle(fontSize: 12, color: color)),
      ),
    );
  }
}

// ===================== Tab2 成长值配置 =====================

class _GrowthTab extends StatefulWidget {
  const _GrowthTab({this.appId});

  final String? appId;

  @override
  State<_GrowthTab> createState() => _GrowthTabState();
}

class _GrowthTabState extends State<_GrowthTab> {
  String _appId = '';

  /// 与网站成长值规则字段保持一致：签到分普通/会员，权益含 9 档
  static const _benefitLabels = {
    'hour': '充值小时卡',
    'day': '充值天卡',
    'week': '充值周卡',
    'halfMonth': '充值半月卡',
    'month': '充值月卡',
    'quarter': '充值季度卡',
    'halfYear': '充值半年卡',
    'year': '充值年卡',
    'always': '充值永久卡',
  };

  final Map<String, TextEditingController> _ctrls = {
    for (final k in _benefitLabels.keys) k: TextEditingController(),
  };
  final _signNoVipCtrl = TextEditingController();
  final _signIsVipCtrl = TextEditingController();

  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (widget.appId ?? args?['appId'] ?? '').toString();
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    _signNoVipCtrl.dispose();
    _signIsVipCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await Api.getGrowthConfig({'appId': _appId});
      if (!mounted) return;
      final data = res['data'];
      if (data is Map) {
        final map = data.cast<String, dynamic>();
        dynamic sign = map['sign'];
        if (sign is String && sign.isNotEmpty) {
          try {
            sign = jsonDecode(sign);
          } catch (_) {
            sign = null;
          }
        }
        if (sign is Map) {
          _signNoVipCtrl.text = (sign['noVip'] ?? '').toString();
          _signIsVipCtrl.text = (sign['isVip'] ?? '').toString();
        }
        for (final k in _ctrls.keys) {
          final v = map[k];
          if (v != null) {
            _ctrls[k]!.text = v.toString();
          }
        }
        setState(() => _loaded = true);
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _save() async {
    final noVip = int.tryParse(_signNoVipCtrl.text.trim()) ?? 0;
    final isVip = int.tryParse(_signIsVipCtrl.text.trim()) ?? 0;
    final payload = <String, dynamic>{
      'appId': _appId,
      'sign': jsonEncode({'noVip': noVip, 'isVip': isVip}),
    };
    for (final k in _ctrls.keys) {
      payload[k] = int.tryParse(_ctrls[k]!.text.trim()) ?? 0;
    }
    try {
      final res = await Api.saveGrowthConfig(payload);
      if (res['code'] == 1) {
        showToast('保存成功', success: true);
      } else {
        showToast(res['msg']?.toString() ?? '保存失败');
      }
    } catch (_) {
      // 已提示
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!_loaded)
          const Center(
              child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('暂无数据', style: TextStyle(color: AppColors.textLight)),
          ))
        else ...[
          GlassCard(
            padding: const EdgeInsets.all(14),
            radius: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '签到赠送成长值',
                  style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textMain,
                      fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                _rowCtrl(
                    '普通用户签到', _signNoVipCtrl, '每次签到赠送成长值'),
                const Divider(height: 20, color: AppColors.borderLight),
                _rowCtrl(
                    '会员用户签到', _signIsVipCtrl, '每次签到赠送成长值'),
                const Divider(height: 20, color: AppColors.borderLight),
                const Text(
                  '充值卡兑换赠送成长值',
                  style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textMain,
                      fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                const Text(
                  '会员兑换对应充值卡时获得的成长值',
                  style: TextStyle(fontSize: 12, color: AppColors.textLight),
                ),
                const SizedBox(height: 8),
                for (final k in _benefitLabels.keys) ...[
                  _row(k, _benefitLabels[k]!),
                  if (k != _benefitLabels.keys.last)
                    const Divider(height: 20, color: AppColors.borderLight),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: _save,
            child: Container(
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: AppColors.primaryGradient,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text('保存配置',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _row(String key, String label) {
    return _rowCtrl(label, _ctrls[key]!, '兑换时赠送成长值');
  }

  Widget _rowCtrl(
      String label, TextEditingController controller, String hint) {
    return Row(
      children: [
        SizedBox(
          width: 112,
          child: Text(label,
              style: const TextStyle(
                  fontSize: 14,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w500)),
        ),
        Expanded(
          child: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 14, color: AppColors.textMain),
            decoration: InputDecoration(
              isDense: true,
              hintText: hint,
              hintStyle: const TextStyle(
                  fontSize: 13, color: AppColors.textLight),
            ),
          ),
        ),
      ],
    );
  }
}

// ===================== Tab3 签到日志 =====================

class _SignLogTab extends StatefulWidget {
  const _SignLogTab();

  @override
  State<_SignLogTab> createState() => _SignLogTabState();
}

class _SignLogTabState extends State<_SignLogTab> {
  String _appId = '';
  final List<Map<String, dynamic>> _list = [];

  @override
  void initState() {
    super.initState();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (args?['appId'] ?? '').toString();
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
      return data
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
    return [];
  }

  String _str(Map<String, dynamic> m, String key, [String fallback = '-']) {
    final v = m[key];
    return v == null ? fallback : v.toString();
  }

  Future<void> _load() async {
    try {
      final res = await Api.getVipUserSigns({
        'appId': _appId,
        'current': 1,
        'pagesSize': 20,
      });
      if (!mounted) return;
      setState(() {
        _list
          ..clear()
          ..addAll(_extractList(res));
      });
    } catch (_) {
      // 已提示
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: _list.isEmpty
          ? const SingleChildScrollView(
              physics: AlwaysScrollableScrollPhysics(),
              child: SizedBox(height: 300, child: _EmptyView(needIdle: true)))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: _list.map(_card).toList(),
            ),
    );
  }

  Widget _card(Map<String, dynamic> m) {
    final username = _str(m, 'username', _str(m, 'userName', '-'));
    final signTime =
        _str(m, 'signTime', _str(m, 'createTime', _str(m, 'time', '-')));
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      radius: 12,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(username,
                    style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.textMain,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('签到时间：$signTime',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textLight)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ===================== Tab4 作业类型 =====================

class _WorkTypeTab extends StatefulWidget {
  const _WorkTypeTab();

  @override
  State<_WorkTypeTab> createState() => _WorkTypeTabState();
}

class _WorkTypeTabState extends State<_WorkTypeTab> {
  String _appId = '';
  final List<Map<String, dynamic>> _list = [];

  @override
  void initState() {
    super.initState();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (args?['appId'] ?? '').toString();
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
      return data
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
    return [];
  }

  String _str(Map<String, dynamic> m, String key, [String fallback = '-']) {
    final v = m[key];
    return v == null ? fallback : v.toString();
  }

  Future<void> _load() async {
    try {
      final res = await Api.getWorkTypeList({'appId': _appId});
      if (!mounted) return;
      setState(() {
        _list
          ..clear()
          ..addAll(_extractList(res));
      });
    } catch (_) {
      // 已提示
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
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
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
          if (_list.isEmpty)
            const _EmptyView(needIdle: true)
          else
            ..._list.map((m) => GlassCard(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  radius: 12,
                  child: Text(
                    _str(m, 'name', _str(m, 'typeName', '-')),
                    style: const TextStyle(
                        fontSize: 15, color: AppColors.textMain),
                  ),
                )),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
