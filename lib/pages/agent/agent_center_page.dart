import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../core/storage/storage.dart';
import '../../core/utils/system.dart';
import '../../widgets/glass.dart';
import '../../widgets/app_dialog.dart';

/// 成功提示文案：服务端成功响应 msg 固定为「ok」（response.OKData），
/// 直接弹出来就是一个「ok」两个字，这里换成各操作自己的友好文案。
String respMsg(Map<String, dynamic> res, String fallback) {
  final m = (res['msg'] ?? '').toString().trim();
  if (m.isEmpty || m == 'ok' || m == '获取成功') return fallback;
  return m;
}

/// 代理中心“全部应用”的虚拟应用 ID（仅在应用类型“全部”时提供）
const String kAllAppsId = '__all__';

/// 代理中心主页面
/// 入口：首页「代理管理」
/// 包含：代理列表 / 分组管理 / 申请审核 / 代理默认规则
class AgentCenterPage extends StatefulWidget {
  const AgentCenterPage({super.key});

  @override
  State<AgentCenterPage> createState() => _AgentCenterPageState();
}

class _AgentCenterPageState extends State<AgentCenterPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  // 当前应用类型：0=单码应用, 1=会员应用, 2=全部（默认全部，
  // 进页面应用下拉就直接列出单码+会员全部应用，不用来回切换）
  String _appType = '2';
  String? _selectedAppId;
  String _selectedAppName = '';
  int _selectedAppType = 0;
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(_onTabChanged);
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabController.index == _tabIndex) return;
    setState(() => _tabIndex = _tabController.index);
  }

  /// 应用被选中（子组件回调）
  void _onAppSelected(String? id, String name, int type) {
    setState(() {
      _selectedAppId = id;
      _selectedAppName = name;
      _selectedAppType = type;
    });
  }

  /// 单码/会员切换（提升到本页做单一数据源，避免子组件每次重建都弹回默认值）
  void _onAppTypeChanged(String type) {
    setState(() => _appType = type);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: AppColors.pageBg,
        appBar: AppBar(
          title: const Text('代理中心'),
          elevation: 0,
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            tabs: const [
              Tab(text: '代理列表'),
              Tab(text: '分组管理'),
              Tab(text: '申请审核'),
              Tab(text: '代理规则'),
            ],
          ),
        ),
        body: Stack(
          children: [
            const GlassBackground(),
            TabBarView(
              controller: _tabController,
              children: [
                AgentListTab(
                  appType: _appType,
                  onAppTypeChanged: _onAppTypeChanged,
                  onAppSelected: _onAppSelected,
                  selectedAppId: _selectedAppId,
                  selectedAppName: _selectedAppName,
                ),
                AgentGroupTab(active: _tabIndex == 1),
                AgentApplyTab(
                  selectedAppId: _selectedAppId,
                ),
                AgentRuleTab(
                  selectedAppId: _selectedAppId,
                  selectedAppType: _selectedAppType,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// ====================================================================
/// 应用选择组件（对应后端 AncApps）
/// ====================================================================
class _AppSelector extends StatefulWidget {
  const _AppSelector(
      {super.key,
      required this.appType,
      required this.onAppTypeChanged,
      required this.onSelected});

  final String appType;
  final void Function(String type) onAppTypeChanged;
  final void Function(String? id, String name, int type) onSelected;

  @override
  State<_AppSelector> createState() => _AppSelectorState();
}

class _AppSelectorState extends State<_AppSelector> {
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _apps = [];
  List<Map<String, dynamic>> _filtered = [];
  String? _chosen;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_applyFilter);
    _load();
  }

  @override
  void didUpdateWidget(_AppSelector old) {
    super.didUpdateWidget(old);
    // 单码/会员切换由父级驱动（单一数据源），切换后重新加载对应列表
    if (old.appType != widget.appType) {
      _searchCtrl.clear();
      _filtered = [];
      // 切换类型统一回到「该类型下的全部应用」，避免沿用旧类型选中的应用
      _chosen = kAllAppsId;
      _load();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String get _allAppsLabel {
    if (widget.appType == '0') return '全部单码应用（全部代理）';
    if (widget.appType == '1') return '全部会员应用（全部代理）';
    return '全部应用（单码+会员全部代理）';
  }

  String _nameOf(String id) {
    if (id == kAllAppsId) return _allAppsLabel;
    for (final e in _filtered) {
      if ((e['id'] ?? '').toString() == id) {
        return (e['name'] ?? '').toString();
      }
    }
    return '';
  }

  int _typeOf(String id) {
    if (id == kAllAppsId) return -1;
    for (final e in _filtered) {
      if ((e['id'] ?? '').toString() == id) {
        return int.tryParse('${e['type'] ?? 0}') ?? 0;
      }
    }
    return 0;
  }

  Future<void> _load() async {
    // 记录本次请求的类型；返回后若类型已切换则丢弃，避免旧请求覆盖新类型列表
    final reqType = widget.appType;
    try {
      final res = await Api.getAgentApps(reqType);
      if (reqType != widget.appType) return; // 已切换类型，丢弃过期响应
      if (res['code'] == 1 && res['data'] is List) {
        final list = (res['data'] as List)
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
        setState(() {
          _apps = list;
          _applyFilter();
          // 应用类型“全部”默认选中“全部应用”
          if (_chosen == null) {
            _chosen = kAllAppsId;
          }
          // 当前选中项在切换后不存在时，自动回退到可选项第一条
          if (_chosen == null ||
              (_chosen != kAllAppsId &&
                  !_filtered.any(
                      (e) => (e['id'] ?? '').toString() == _chosen))) {
            _chosen = _filtered.isNotEmpty
                ? (_filtered.first['id'] ?? '').toString()
                : null;
          }
          widget.onSelected(
            _chosen,
            _chosen == null ? '' : _nameOf(_chosen!),
            _chosen == null ? 0 : _typeOf(_chosen!),
          );
        });
      } else {
        showToast(respMsg(res, '应用加载失败'));
      }
    } catch (_) {
      showToast('应用加载失败，请检查网络');
    }
  }

  /// 按名称客户端过滤
  void _applyFilter() {
    final kw = _searchCtrl.text.trim().toLowerCase();
    setState(() {
      _filtered = _apps
          .where((e) =>
              kw.isEmpty ||
              (e['name'] ?? '').toString().toLowerCase().contains(kw))
          .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
                // 应用搜索置顶（与开发者端应用列表一致）
        TextField(
          controller: _searchCtrl,
          decoration: InputDecoration(
            hintText: '搜索应用名称',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searchCtrl.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () => _searchCtrl.clear(),
                  ),
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 8),
// 单码 / 会员 应用切换
        Row(
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: '2', label: Text('全部')),
                ButtonSegment(value: '0', label: Text('单码应用')),
                ButtonSegment(value: '1', label: Text('会员应用')),
              ],
              selected: {widget.appType},
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              onSelectionChanged: (s) {
                // 只改父级类型，reload 由父级重建触发 didUpdateWidget 完成，
                // 此处不再手动 _load()（否则会用旧的 widget.appType 拉错类型并竞态覆盖）
                widget.onAppTypeChanged(s.first);
                _searchCtrl.clear();
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        // 应用搜索
        TextField(
          controller: _searchCtrl,
          decoration: InputDecoration(
            hintText: '搜索应用名称',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searchCtrl.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () => _searchCtrl.clear(),
                  ),
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _chosen,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: '选择应用',
            prefixIcon: Icon(Icons.apps),
            isDense: true,
          ),
          items: [
            DropdownMenuItem(
              value: kAllAppsId,
              child: Text(_allAppsLabel),
            ),
            ..._filtered.map((e) => DropdownMenuItem(
                  value: (e['id'] ?? '').toString(),
                  child: Text(
                    (e['name'] ?? '').toString(),
                    overflow: TextOverflow.ellipsis,
                  ),
                )),
          ],
          onChanged: (v) {
            if (v == null) return;
            setState(() {
              _chosen = v;
            });
            widget.onSelected(v, _nameOf(v), _typeOf(v));
          },
        ),
      ],
    );
  }
}

/// ====================================================================
/// 代理列表 Tab
/// ====================================================================
class AgentListTab extends StatefulWidget {
  const AgentListTab({
    super.key,
    required this.appType,
    required this.onAppTypeChanged,
    required this.onAppSelected,
    this.selectedAppId,
    this.selectedAppName,
  });

  final String appType;
  final void Function(String type) onAppTypeChanged;
  final void Function(String? id, String name, int type) onAppSelected;
  final String? selectedAppId;
  final String? selectedAppName;

  @override
  State<AgentListTab> createState() => _AgentListTabState();
}

class _AgentListTabState extends State<AgentListTab> {
  // 搜索字段: all=账号或名称都能搜 / name=代理名称 / username=代理账号
  String _searchField = 'all';
  final _searchCtrl = TextEditingController();
  // 服务端 GET /agent/{appId} 是全量返回（不支持 agentName/agentUsername 参数），
  // 搜索在本地过滤: _allAgents 存全量, _agents 为过滤后展示集
  List<Map<String, dynamic>> _allAgents = [];

  // 稳定 key：未选应用时 build 走 ListView、已选后走 Column，两种根结构切换会
  // 重建子树；给选择器固定 GlobalKey 让其 State 跨结构切换存活，避免反复重载闪烁。
  final _selectorKey = GlobalKey<_AppSelectorState>();

  List<Map<String, dynamic>> _agents = [];
  String _agentKey = ''; // 对接密钥
  bool _loading = false;

  String? get _appId => widget.selectedAppId;

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(AgentListTab old) {
    super.didUpdateWidget(old);
    // 单码/会员切换时，即使仍停留在「全部应用」也必须重新拉取该类型下的全部代理
    if (old.selectedAppId != widget.selectedAppId ||
        old.appType != widget.appType) {
      _load();
    }
  }

  Future<void> _load() async {
    if (_appId == null) return;
    if (_appId == kAllAppsId) {
      await _loadAllApps();
      return;
    }
    setState(() => _loading = true);
    try {
      // 服务端该接口全量返回（agentName/agentUsername 参数无效），搜索由本地过滤
      final res = await Api.getAgentList({
        'appId': _appId,
        'agentId': 0,
      });
      if (res['code'] == 1) {
        final data = res['data'] is Map
            ? (res['data'] as Map).cast<String, dynamic>()
            : <String, dynamic>{};
        final list = data['data'] is List
            ? (data['data'] as List)
                  .whereType<Map>()
                  .map((e) => e.cast<String, dynamic>())
                  .toList()
            : <Map<String, dynamic>>[];
        if (!mounted) return;
        setState(() {
          _agentKey = (data['key'] ?? '').toString();
          _allAgents = list;
          _applyAgentFilter();
        });
      } else {
        showToast(respMsg(res, '代理列表加载失败'));
      }
    } catch (_) {
      showToast('代理列表加载失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// “全部应用”模式：逐个应用拉取代理并合并展示（接口按应用维度授权）
  Future<void> _loadAllApps() async {
    setState(() => _loading = true);
    try {
      final appsRes = await Api.getAgentApps(widget.appType);
      if (appsRes['code'] != 1 || appsRes['data'] is! List) {
        showToast(respMsg(appsRes, '应用加载失败'));
        return;
      }
      final apps = (appsRes['data'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      // 并行拉取每个应用的代理列表，避免逐个串行等待导致长时间转圈
      final futures = apps.map((app) async {
        final appId = (app['id'] ?? '').toString();
        if (appId.isEmpty) return <Map<String, dynamic>>[];
        try {
          final res = await Api.getAgentList({'appId': appId, 'agentId': 0});
          if (res['code'] != 1 || res['data'] is! Map) {
            return <Map<String, dynamic>>[];
          }
          final data = (res['data'] as Map).cast<String, dynamic>();
          final list = data['data'] is List ? data['data'] as List : const [];
          return list.whereType<Map>().map((e) {
            final row = Map<String, dynamic>.from(e);
            row['appId'] = appId;
            row['appName'] = (app['name'] ?? '').toString();
            return row;
          }).toList();
        } catch (_) {
          return <Map<String, dynamic>>[];
        }
      }).toList();
      final results = await Future.wait(futures);
      final merged = <Map<String, dynamic>>[];
      for (final part in results) {
        merged.addAll(part);
      }
      if (!mounted) return;
      setState(() {
        _agentKey = '';
        _allAgents = merged;
        _applyAgentFilter();
      });
    } catch (_) {
      if (mounted) showToast('代理列表加载失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 本地过滤代理：按搜索字段匹配名称/账号（全部=两者任一命中）
  void _applyAgentFilter() {
    final kw = _searchCtrl.text.trim().toLowerCase();
    bool hit(Map<String, dynamic> a, String key) =>
        (a[key] ?? '').toString().toLowerCase().contains(kw);
    setState(() {
      _agents = kw.isEmpty
          ? List.of(_allAgents)
          : _allAgents.where((a) {
              switch (_searchField) {
                case 'name':
                  return hit(a, 'agentName');
                case 'username':
                  return hit(a, 'agentUsername');
                default:
                  return hit(a, 'agentName') || hit(a, 'agentUsername');
              }
            }).toList();
    });
  }

  /// 触发搜索（本地过滤，回第 1 页）
  void _doAgentSearch() {
    _applyAgentFilter();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.selectedAppId == null) {
      return ListView(
        children: [
          _AppSelector(
              key: _selectorKey,
              appType: widget.appType,
              onAppTypeChanged: widget.onAppTypeChanged,
              onSelected: widget.onAppSelected),
          const Center(
            child: Text('请选择应用', style: TextStyle(color: AppColors.textLight)),
          ),
        ],
      );
    }
    return Column(
      children: [
        _AppSelector(
          key: _selectorKey,
          appType: widget.appType,
          onAppTypeChanged: widget.onAppTypeChanged,
          onSelected: widget.onAppSelected,
        ),
        // 对接密钥展示
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.tagOrangeBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.tagOrangeBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '对接密钥（发送给代理，申请时填写此处即可）',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSub),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _agentKey.isEmpty ? '选择应用后显示' : _agentKey,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textMain),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy, size: 18),
                      color: AppColors.primary,
                      onPressed: () async {
                        if (_agentKey.isEmpty) return;
                        await System.copyToClipboard(_agentKey);
                        showToast('已复制对接密钥', success: true);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        // 搜索栏：字段下拉（全部/代理名称/代理账号）+ 输入框 + 搜索按钮
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.border),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _searchField,
                    isDense: true,
                    style: const TextStyle(
                        fontSize: 13, color: AppColors.textMain),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('全部')),
                      DropdownMenuItem(value: 'name', child: Text('代理名称')),
                      DropdownMenuItem(
                          value: 'username', child: Text('代理账号')),
                    ],
                    onChanged: (v) {
                      if (v == null || v == _searchField) return;
                      setState(() => _searchField = v);
                      _doAgentSearch();
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _doAgentSearch(),
                  decoration: InputDecoration(
                    hintText: _searchField == 'name'
                        ? '输入代理名称搜索'
                        : (_searchField == 'username'
                            ? '输入代理账号搜索'
                            : '输入代理账号或名称搜索'),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 44,
                child: FilledButton(
                  onPressed: _doAgentSearch,
                  child: const Text('搜索'),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 8),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: () {
                    return _load();
                  },
                  child: _agents.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 60),
                            Center(
                              child: Text('暂无代理',
                                  style: TextStyle(color: AppColors.textLight)),
                            ),
                          ],
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 16),
                          itemCount: _agents.length,
                          itemBuilder: (ctx, i) =>
                              _buildAgentCard(_agents[i]),
                        ),
                ),
        ),
      ],
    );
  }

  Widget _buildAgentCard(Map<String, dynamic> agent) {
    final role = (agent['agentRole'] ?? 0).toString() == '0'
        ? '总代理'
        : ((agent['agentRole'] ?? 1).toString() == '1' ? '一级代理' : '二级代理');
    final disabled = (agent['isDisable'] ?? 0).toString() == '1';
    final id = (agent['id'] ?? '').toString();
    final agentId = (agent['agentId'] ?? '').toString();
    final appId = (agent['appId'] ?? widget.selectedAppId ?? '').toString();

    return GlassCard(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.all(14),
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  (agent['agentName'] ?? '').toString(),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: role == '总代理'
                      ? AppColors.tagBlueBg
                      : (role == '一级代理'
                          ? AppColors.tagOrangeBg
                          : AppColors.tagGreenBg),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(role,
                    style: const TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: disabled
                      ? AppColors.tagOrangeBg
                      : AppColors.tagGreenBg,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(disabled ? '禁用中' : '正常',
                    style: TextStyle(
                        fontSize: 12,
                        color: disabled
                            ? AppColors.danger
                            : AppColors.success)),
              ),
            ],
          ),
          if (widget.selectedAppId == kAllAppsId) ...[
            const SizedBox(height: 4),
            Text(
              '应用：${agent['appName'] ?? appId}',
              style: const TextStyle(fontSize: 13, color: AppColors.info),
            ),
          ],
          const SizedBox(height: 8),
          Text('代理账户：${(agent['agentUsername'] ?? '').toString()}',
              style: const TextStyle(fontSize: 13, color: AppColors.textSub)),
          const SizedBox(height: 4),
          Text('代理余额：${(agent['money'] ?? 0).toString()}',
              style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('对接密钥：${(agent['agentKey'] ?? '').toString()}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: AppColors.textSub)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            children: [
              _permTag('解绑', agent['hasUnbind']),
              _permTag('禁用卡密', agent['hasDisable']),
              _permTag('操作时间', agent['hasDoTime']),
              _permTag('开设下级', agent['hasChildren']),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _opBtn('充值', Icons.add_circle_outline, () =>
                  _openRecharge(agentId, id, appId)),
              _opBtn('权限', Icons.admin_panel_settings_outlined, () =>
                  _openAuth(agent)),
              _opBtn('专属价格', Icons.price_change_outlined, () =>
                  _openPrivatePrice(agentId, appId)),
              _opBtn('删除', Icons.delete_outline, () => _deleteAgent(id)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _permTag(String label, dynamic v) {
    final has = (v ?? 0).toString() == '0';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label：',
            style: const TextStyle(fontSize: 12, color: AppColors.textLight)),
        Text(
          has ? '有权限' : '无权限',
          style: TextStyle(
              fontSize: 12,
              color: has ? AppColors.success : AppColors.danger),
        ),
      ],
    );
  }

  Widget _opBtn(String label, IconData icon, VoidCallback onTap) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(label, style: const TextStyle(fontSize: 13)),
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primary,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
    );
  }

  // ---- 操作对话框 ----

  void _openRecharge(String agentId, String id, String appId) {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AppDialog(
        title: const Text('代理充值'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('注意：该充值不允许填入负数',
                style: TextStyle(fontSize: 12, color: AppColors.warning)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true),
              decoration: const InputDecoration(
                labelText: '填入要新增的金额',
                suffixText: '元',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () async {
              final money = double.tryParse(ctrl.text.trim()) ?? 0;
              if (money <= 0) {
                showToast('请输入充值金额');
                return;
              }
              final res =
                  await Api.rechargeAgent(agentId, appId, money);
              if (res['code'] == 1) {
                Navigator.pop(ctx);
                showToast(respMsg(res, '充值成功'), success: true);
                _load();
              } else {
                showToast(respMsg(res, '充值失败'));
              }
            },
            child: const Text('确定充值'),
          ),
        ],
      ),
    );
  }

  void _openAuth(Map<String, dynamic> agent) {
    final agentId = (agent['agentId'] ?? '').toString();
    final appId = (agent['appId'] ?? _appId ?? '').toString();
    final data = {
      'appId': appId,
      'agentId': agentId,
      'hasUnbind': agent['hasUnbind'],
      'hasDoTime': agent['hasDoTime'] ?? 0,
      'hasDisable': agent['hasDisable'],
      'hasChildren': agent['hasChildren'],
      'isDisable': agent['isDisable'],
    };
    // 用一个局部可编辑 map
    var editing = Map<String, dynamic>.from(data);
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AppDialog(
          title: const Text('修改代理权限'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '回收权限会同时影响该代理的下级。',
                  style: TextStyle(fontSize: 12, color: AppColors.warning),
                ),
                const SizedBox(height: 6),
                _switchRow(ctx, editing, setState, 'hasUnbind', '解绑权限'),
                _switchRow(ctx, editing, setState, 'hasDoTime', '操作时间权限'),
                _switchRow(ctx, editing, setState, 'hasDisable', '禁用密钥权限'),
                _switchRow(
                    ctx, editing, setState, 'hasChildren', '添加下级代理权限'),
                _switchRow(ctx, editing, setState, 'isDisable', '代理状态(禁用)'),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(
              onPressed: () async {
                final res = await Api.updateAgentAuth(editing);
                if (res['code'] == 1) {
                  Navigator.pop(ctx);
                  showToast(respMsg(res, '修改成功'), success: true);
                  _load();
                } else {
                  showToast(respMsg(res, '修改失败'));
                }
              },
              child: const Text('确定授权'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _switchRow(BuildContext ctx, Map<String, dynamic> data,
      StateSetter setState, String key, String label) {
    // 权限字段 0=允许、1=回收（与网站端一致）；开关打开=允许
    final isStatus = key == 'isDisable';
    final allowed = (data[key] ?? 1).toString() == '0';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: const TextStyle(fontSize: 14, color: AppColors.textMain)),
          ),
          Switch(
            value: isStatus ? (data[key] ?? 0).toString() == '1' : allowed,
            onChanged: (v) => setState(() {
              data[key] = isStatus ? (v ? '1' : '0') : (v ? '0' : '1');
            }),
          ),
        ],
      ),
    );
  }

  void _openPrivatePrice(String agentId, String appId) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _PrivatePriceSheet(
        appId: appId,
        agentId: agentId,
        onChanged: () {
          Navigator.pop(ctx);
          _load();
        },
      ),
    );
  }

  void _deleteAgent(String id) {
    showDialog(
      context: context,
      builder: (ctx) => AppDialog(
        title: const Text('删除代理授权'),
        content: const Text('确定要删除该代理授权吗？此操作不可恢复。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.danger),
            onPressed: () async {
              final res = await Api.deleteAgent(id);
              if (res['code'] == 1) {
                Navigator.pop(ctx);
                showToast(respMsg(res, '删除成功'), success: true);
                _load();
              } else {
                showToast(respMsg(res, '删除失败'));
              }
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }
}

/// ====================================================================
/// 专属价格分组选择弹层
/// ====================================================================
class _PrivatePriceSheet extends StatefulWidget {
  const _PrivatePriceSheet({
    required this.appId,
    required this.agentId,
    this.onChanged,
  });

  final String appId;
  final String agentId;
  final VoidCallback? onChanged;

  @override
  State<_PrivatePriceSheet> createState() => _PrivatePriceSheetState();
}

class _PrivatePriceSheetState extends State<_PrivatePriceSheet> {
  List<Map<String, dynamic>> _groups = [];
  String _boundGroupId = '';
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      // 已绑定分组
      final bound = await Api.getAgentBoundGroup(
          appId: widget.appId, agentId: widget.agentId);
      String boundId = '';
      final bd = bound['data'];
      if (bd is Map) {
        boundId = (bd['id'] ?? '').toString();
      } else if (bd != null) {
        boundId = bd.toString();
      }
      // 全部分组
      final res = await Api.getAgentGroupList({'current': 1, 'pagesSize': 100});
      if (res['code'] == 1 && res['data'] is Map) {
        final list = ((res['data'] as Map)['data'] is List)
            ? ((res['data'] as Map)['data'] as List)
                  .whereType<Map>()
                  .map((e) => e.cast<String, dynamic>())
                  .toList()
            : <Map<String, dynamic>>[];
        setState(() {
          _groups = list;
          _boundGroupId = boundId;
        });
      } else {
        showToast(respMsg(res, '分组加载失败'));
      }
    } catch (_) {
      showToast('加载失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _bind(String groupId) async {
    final res = await Api.bindAgentGroup(
        appId: widget.appId, agentId: widget.agentId, groupId: groupId);
    if (res['code'] == 1) {
      showToast(respMsg(res, '设置成功'), success: true);
      widget.onChanged?.call();
    } else {
      showToast(respMsg(res, '设置失败'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('设置代理专属价格',
                style:
                    TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text('为该代理选择一个价格分组，即可覆盖默认制卡价格',
                style:
                    TextStyle(fontSize: 13, color: AppColors.textLight)),
            const SizedBox(height: 16),
            Flexible(
              child: _loading
                  ? const SizedBox(
                      height: 60,
                      child: Center(child: CircularProgressIndicator()))
                  : ListView(
                      shrinkWrap: true,
                      children: _groups
                          .map((g) => ListTile(
                                title: Text(
                                    (g['groupName'] ?? '').toString()),
                                subtitle: Text(
                                  _pricePreview(g),
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: (g['id'] ?? '').toString() ==
                                        _boundGroupId
                                    ? Text('已选中',
                                        style: TextStyle(
                                            color: AppColors.primary))
                                    : const Icon(Icons.check_circle_outline),
                                selected: (g['id'] ?? '').toString() ==
                                    _boundGroupId,
                                onTap: () => _bind((g['id'] ?? '').toString()),
                              ))
                          .toList(),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  String _pricePreview(Map<String, dynamic> g) {
    return '小时${g['moneyHour']} 天${g['moneyDay']} 周${g['moneyWeek']} '
        '月${g['moneyMonth']} 季${g['moneyQuarter']} 年${g['moneyYear']} '
        '注册码${g['register'] ?? 0}';
  }
}

/// ====================================================================
/// 分组管理 Tab
/// ====================================================================
class AgentGroupTab extends StatefulWidget {
  const AgentGroupTab({super.key, this.active = true});

  final bool active;

  @override
  State<AgentGroupTab> createState() => _AgentGroupTabState();
}

class _AgentGroupTabState extends State<AgentGroupTab> {
  List<Map<String, dynamic>> _groups = [];
  bool _loading = false;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(AgentGroupTab old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Api.getAgentGroupList({'current': 1, 'pagesSize': 100});
      if (res['code'] == 1 && res['data'] is Map) {
        final list = ((res['data'] as Map)['data'] is List)
            ? ((res['data'] as Map)['data'] as List)
                  .whereType<Map>()
                  .map((e) => e.cast<String, dynamic>())
                  .toList()
            : <Map<String, dynamic>>[];
        setState(() => _groups = list);
      } else {
        showToast(respMsg(res, '分组加载失败'));
      }
    } catch (_) {
      showToast('分组加载失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openEditor([Map<String, dynamic>? group]) {
    showDialog(
      context: context,
      builder: (_) => _GroupEditorDialog(group: group, onSaved: _load),
    );
  }

  void _deleteSelected() {
    if (_selected.isEmpty) {
      showToast('请先选择要删除的分组');
      return;
    }
    final ids = _selected.join(',');
    showDialog(
      context: context,
      builder: (ctx) => AppDialog(
        title: const Text('删除选中分组'),
        content: const Text('确定删除选中的分组吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            style:
                FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () async {
              final res = await Api.deleteAgentGroup(ids);
              if (res['code'] == 1) {
                Navigator.pop(ctx);
                showToast(respMsg(res, '删除成功'), success: true);
                _selected.clear();
                _load();
              } else {
                showToast(respMsg(res, '删除失败'));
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
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          margin: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.tagGreenBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.tagGreenBorder),
          ),
          child: const Text(
            '您可以设置多个专属价格分组，然后将某个代理设置到该组下，即可覆盖设置的代理默认制卡价格',
            style: TextStyle(
                fontSize: 12, color: AppColors.accentGreen),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              FilledButton.icon(
                onPressed: () => _openEditor(),
                icon: const Icon(Icons.add),
                label: const Text('添加分组'),
              ),
              const SizedBox(width: 12),
              TextButton.icon(
                onPressed: _deleteSelected,
                icon: const Icon(Icons.delete_outline),
                label: const Text('删除选中分组'),
                style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger),
              ),
            ],
          ),
        ),
        const Divider(height: 16),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _groups.isEmpty
                  ? const Center(
                      child: Text('暂无分组',
                          style: TextStyle(color: AppColors.textLight)))
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: _groups.length,
                      itemBuilder: (ctx, i) {
                        final g = _groups[i];
                        final id = (g['id'] ?? '').toString();
                        final checked = _selected.contains(id);
                        return CheckboxListTile(
                          value: checked,
                          controlAffinity:
                              ListTileControlAffinity.leading,
                          title: Text((g['groupName'] ?? '').toString()),
                          subtitle: Text(
                            _priceOnly(g),
                            style: const TextStyle(fontSize: 12),
                          ),
                          secondary: TextButton(
                            onPressed: () => _openEditor(g),
                            child: const Text('编辑'),
                          ),
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _selected.add(id);
                              } else {
                                _selected.remove(id);
                              }
                            });
                          },
                        );
                      },
                    ),
        ),
      ],
    );
  }

  String _priceOnly(Map<String, dynamic> g) {
    final keys = const [
      'moneyHour',
      'moneyDay',
      'moneyWeek',
      'moneyHalfMonth',
      'moneyMonth',
      'moneyQuarter',
      'moneyHalfYear',
      'moneyYear',
      'moneyAlways',
      'moneyCount',
      'register'
    ];
    final labels = const [
      '小时卡',
      '天卡',
      '周卡',
      '半月卡',
      '月卡',
      '季度卡',
      '半年卡',
      '年卡',
      '永久卡',
      '次数卡',
      '注册码'
    ];
    final parts = <String>[];
    for (int j = 0; j < keys.length; j++) {
      parts.add('${labels[j]} ${g[keys[j]] ?? 0}');
    }
    return parts.join('  ');
  }
}

/// 分组编辑对话框
class _GroupEditorDialog extends StatefulWidget {
  const _GroupEditorDialog({this.group, this.onSaved});

  final Map<String, dynamic>? group;
  final VoidCallback? onSaved;

  @override
  State<_GroupEditorDialog> createState() => _GroupEditorDialogState();
}

class _GroupEditorDialogState extends State<_GroupEditorDialog> {
  final _nameCtrl = TextEditingController();
  final _priceCtrls = <String, TextEditingController>{};

  static const _keys = [
    'moneyHour',
    'moneyDay',
    'moneyWeek',
    'moneyHalfMonth',
    'moneyMonth',
    'moneyQuarter',
    'moneyHalfYear',
    'moneyYear',
    'moneyAlways',
    'moneyCount',
    'register'
  ];
  static const _labels = [
    '小时卡',
    '天卡',
    '周卡',
    '半月卡',
    '月卡',
    '季度卡',
    '半年卡',
    '年卡',
    '永久卡',
    '次数卡',
    '注册码'
  ];

  @override
  void initState() {
    super.initState();
    final g = widget.group ?? <String, dynamic>{};
    _nameCtrl.text = (g['groupName'] ?? '').toString();
    for (final k in _keys) {
      _priceCtrls[k] = TextEditingController(
          text: (g[k] ?? 0).toString());
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    for (final c in _priceCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty) {
      showToast('请输入组名称');
      return;
    }
    final data = <String, dynamic>{
      'groupName': _nameCtrl.text.trim(),
    };
    final g = widget.group;
    if (g != null && g['id'] != null) {
      data['id'] = g['id'];
    }
    for (final k in _keys) {
      data[k] = double.tryParse(_priceCtrls[k]!.text.trim()) ?? 0;
    }
    final res = await Api.saveAgentGroup(data);
    if (res['code'] == 1) {
      if (mounted) Navigator.pop(context);
      showToast(respMsg(res, '保存成功'), success: true);
      widget.onSaved?.call();
    } else {
      showToast(respMsg(res, '保存失败'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: Text(widget.group == null ? '新增代理分组' : '编辑代理分组'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('设置为0即禁止制卡',
                  style: TextStyle(
                      fontSize: 12, color: AppColors.warning)),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                maxLength: 64,
                decoration: const InputDecoration(
                    labelText: '分组名称', hintText: '请输入组名称'),
              ),
              const SizedBox(height: 4),
              for (int i = 0; i < _keys.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    controller: _priceCtrls[_keys[i]],
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    decoration: InputDecoration(
                      labelText: '${_labels[i]}价格',
                      suffixText: '元',
                      isDense: true,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消')),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}

/// ====================================================================
/// 申请审核 Tab
/// ====================================================================
class AgentApplyTab extends StatefulWidget {
  const AgentApplyTab({super.key, this.selectedAppId});

  final String? selectedAppId;

  @override
  State<AgentApplyTab> createState() => _AgentApplyTabState();
}

class _AgentApplyTabState extends State<AgentApplyTab> {
  List<Map<String, dynamic>> _list = [];
  bool _loading = false;
  int _applyPage = 1;
  final int _applyPageSize = 8;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.selectedAppId != null &&
        widget.selectedAppId != kAllAppsId) _load();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted &&
          widget.selectedAppId != null &&
          widget.selectedAppId != kAllAppsId) {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(AgentApplyTab old) {
    super.didUpdateWidget(old);
    if (old.selectedAppId != widget.selectedAppId) {
      _load();
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (widget.selectedAppId == null ||
        widget.selectedAppId == kAllAppsId) return;
    if (!silent) setState(() => _loading = true);
    try {
      final res = await Api.getAgentApplyList(
          {'current': 1, 'pagesSize': 50, 'appId': widget.selectedAppId});
      if (res['code'] == 1 && res['data'] is Map) {
        final list = ((res['data'] as Map)['data'] is List)
            ? ((res['data'] as Map)['data'] as List)
                  .whereType<Map>()
                  .map((e) => e.cast<String, dynamic>())
                  .toList()
            : <Map<String, dynamic>>[];
        if (mounted) setState(() => _list = list);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loading = false);
      }
      if (!silent) showToast('申请列表加载失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _clearHandled() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: const Text('清空已处理申请'),
        content: const Text('确认清空已批准和已驳回的申请记录？待处理记录会保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认清空')),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      final res = await Api.clearHandledAuditLogs(widget.selectedAppId);
      if (res['code'] != 1) throw ApiException(respMsg(res, '清空失败'));
      showToast('已清空已处理申请', success: true);
      _applyPage = 1;
      await _load();
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '清空失败');
    }
  }

  void _review(Map<String, dynamic> item, int status) {
    final act = status == 1 ? '通过' : '驳回';
    showDialog(
      context: context,
      builder: (ctx) => AppDialog(
        title: Text('${act}该申请'),
        content: Text('您确定要${act}该申请吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () async {
              final res = await Api.reviewAgentApply({
                'id': item['id'],
                'status': status,
                'appId': widget.selectedAppId,
                'key': item['agentKey'],
              });
              if (res['code'] == 1) {
                Navigator.pop(ctx);
                showToast(respMsg(res, '操作成功'), success: true);
                _load();
              } else {
                showToast(respMsg(res, '操作失败'));
              }
            },
            child: Text(act),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.selectedAppId == null ||
        widget.selectedAppId == kAllAppsId) {
      return const Center(
          child: Text('请先选择应用',
              style: TextStyle(color: AppColors.textLight)));
    }
    return _loading
        ? const Center(child: CircularProgressIndicator())
        : _list.isEmpty
            ? RefreshIndicator(
                onRefresh: _load,
                child: ListView(children: const [
                  SizedBox(height: 60),
                  Center(
                      child: Text('暂无申请',
                          style: TextStyle(color: AppColors.textLight))),
                ]),
              )
            : RefreshIndicator(
                onRefresh: _load,
                child: Column(
                  children: [
                    if (_list.any((e) => (e['status'] ?? 0).toString() != '0'))
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                          child: TextButton.icon(
                            onPressed: _clearHandled,
                            icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                            label: const Text('清空已处理'),
                          ),
                        ),
                      ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: () {
                          final pages = (_list.length / _applyPageSize).ceil();
                          final cur = _applyPage.clamp(1, pages < 1 ? 1 : pages);
                          final start = (cur - 1) * _applyPageSize;
                          return _list.skip(start).take(_applyPageSize).length;
                        }(),
                        itemBuilder: (ctx, i) {
                          final pages = (_list.length / _applyPageSize).ceil();
                          final cur = _applyPage.clamp(1, pages < 1 ? 1 : pages);
                          final start = (cur - 1) * _applyPageSize;
                          return _buildCard(_list.skip(start).take(_applyPageSize).toList()[i]);
                        },
                      ),
                    ),
                    if (_list.length > _applyPageSize)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('第 $_applyPage / ${(_list.length / _applyPageSize).ceil()} 页',
                                style: const TextStyle(fontSize: 13, color: AppColors.textSub)),
                            Row(children: [
                              OutlinedButton(
                                onPressed: _applyPage <= 1 ? null : () => setState(() => _applyPage--),
                                child: const Text('上一页'),
                              ),
                              const SizedBox(width: 10),
                              OutlinedButton(
                                onPressed: _applyPage >= (_list.length / _applyPageSize).ceil()
                                    ? null
                                    : () => setState(() => _applyPage++),
                                child: const Text('下一页'),
                              ),
                            ]),
                          ],
                        ),
                      ),
                  ],
                ),
              );
  }

  Widget _buildCard(Map<String, dynamic> item) {
    final status = (item['status'] ?? 0).toString();
    final statusText = status == '0'
        ? '等待处理'
        : (status == '1' ? '申请成功' : '申请被拒');
    final statusColor = status == '0'
        ? AppColors.warning
        : (status == '1' ? AppColors.success : AppColors.danger);

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  (item['agentNickname'] ?? '').toString(),
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
              Text(statusText,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: statusColor)),
            ],
          ),
          const SizedBox(height: 6),
          Text('申请理由：${(item['reason'] ?? '').toString()}',
              style: const TextStyle(fontSize: 13, color: AppColors.textSub)),
          const SizedBox(height: 4),
          Text('申请时间：${(item['createTime'] ?? '').toString()}',
              style: const TextStyle(fontSize: 13, color: AppColors.textSub)),
          if (status == '0') ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => _review(item, 2),
                  style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger),
                  child: const Text('驳回'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => _review(item, 1),
                  child: const Text('通过'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// ====================================================================
/// 代理默认规则 Tab（单码/会员应用代理金字塔）
/// ====================================================================
class AgentRuleTab extends StatefulWidget {
  const AgentRuleTab({
    super.key,
    this.selectedAppId,
    this.selectedAppType = 0,
  });

  final String? selectedAppId;
  final int selectedAppType;

  @override
  State<AgentRuleTab> createState() => _AgentRuleTabState();
}

class _AgentRuleTabState extends State<AgentRuleTab> {
  int _level = 0; // 0总代理 1一级 2二级
  final Map<String, TextEditingController> _ctrls = {
    'moneyHour': TextEditingController(),
    'moneyDay': TextEditingController(),
    'moneyWeek': TextEditingController(),
    'moneyHalfMonth': TextEditingController(),
    'moneyMonth': TextEditingController(),
    'moneyQuarter': TextEditingController(),
    'moneyHalfYear': TextEditingController(),
    'moneyYear': TextEditingController(),
    'moneyAlways': TextEditingController(),
    'moneyCount': TextEditingController(),
    'register': TextEditingController(),
  };
  bool _loading = false;

  bool get _isMember => widget.selectedAppType == 1;

  static const _levelLabels = ['总代理', '一级代理', '二级代理'];
  static const _priceKeys = [
    'moneyHour',
    'moneyDay',
    'moneyWeek',
    'moneyHalfMonth',
    'moneyMonth',
    'moneyQuarter',
    'moneyHalfYear',
    'moneyYear',
    'moneyAlways'
  ];
  static const _priceLabels = [
    '小时卡',
    '天卡',
    '周卡',
    '半月卡',
    '月卡',
    '季度卡',
    '半年卡',
    '年卡',
    '永久卡'
  ];

  @override
  void initState() {
    super.initState();
    // 若进入本 Tab 前应用已被选中（例如从其他 Tab 切回时已选好），立即加载
    if (widget.selectedAppId != null &&
        widget.selectedAppId != kAllAppsId) {
      _load();
    }
    // 一级代理及以上需预判依赖是否可用，避免切换到该等级时误报“请重试”
  }

  void _fillZeros() {
    for (final c in _ctrls.values) {
      c.text = '0';
    }
  }

  /// 本地缓存 key（按应用 + 等级区分），用于保存后回显兜底：
  /// 即使后端回读字段与本地不一致，只要本地缓存存在，重新进入也不会被重置
  String get _cacheKey =>
      'agent_rule_${widget.selectedAppType}_${widget.selectedAppId ?? ''}_$_level';

  /// 把当前输入框值写入本地缓存
  Future<void> _persistLocal() async {
    try {
      final m = <String, dynamic>{
        for (final e in _ctrls.entries)
          e.key: double.tryParse(e.value.text.trim()) ?? 0,
      };
      await Storage.setString(_cacheKey, jsonEncode(m));
    } catch (_) {}
  }

  /// 尝试从本地缓存回显；返回是否有可用缓存
  bool _restoreLocal() {
    final raw = Storage.getString(_cacheKey);
    if (raw == null || raw.isEmpty) return false;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return false;
      var found = false;
      for (final e in _ctrls.entries) {
        final v = m[e.key];
        if (v != null && '$v'.isNotEmpty) {
          e.value.text = '$v';
          found = true;
        }
      }
      return found;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(AgentRuleTab old) {
    super.didUpdateWidget(old);
    if (old.selectedAppId != widget.selectedAppId ||
        old.selectedAppType != widget.selectedAppType) {
      _load();
    }
  }

  Future<void> _load() async {
    if (widget.selectedAppId == null ||
        widget.selectedAppId == kAllAppsId) return;
    setState(() => _loading = true);
    // 先回显本地缓存，保证切换等级、重新进入时已保存的数据不被重置；
    // 后端返回成功后再以真实数据覆盖并刷新缓存。
    _restoreLocal();
    try {
      // quiet: 该等级暂无配置时后端可能返回非1，此处不弹“请重试”，
      // 而是统一按“无配置”处理，保留缓存或填写 0 供用户设置后保存。
      final res = _isMember
          ? await Api.getAgentRule('$_level', widget.selectedAppId!,
              quiet: true)
          : await Api.getSingleAgentRule('$_level', widget.selectedAppId!,
              quiet: true);
      var hasReal = false;
      final real = <String, dynamic>{};
      if (res['code'] == 1 && res['data'] is Map) {
        final data = (res['data'] as Map).cast<String, dynamic>();
        for (final e in _ctrls.entries) {
          final v = data[e.key];
          if (v != null) {
            e.value.text = '$v';
            real[e.key] = v;
            hasReal = true;
          }
        }
      }
      if (hasReal) {
        // 后端有真实数据：覆盖输入并写缓存
        try {
          await Storage.setString(_cacheKey, jsonEncode(real));
        } catch (_) {}
      } else if (!_restoreLocal()) {
        // 后端无配置且无本地缓存：填 0 供用户编辑
        _fillZeros();
        await _persistLocal();
      }
    } catch (_) {
      // 加载失败（可能是该等级尚无配置）：保留缓存值，不打断用户输入
      if (!_restoreLocal()) _fillZeros();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (widget.selectedAppId == null ||
        widget.selectedAppId == kAllAppsId) {
      showToast('请选择具体应用');
      return;
    }
    final data = <String, dynamic>{
      'appId': widget.selectedAppId,
      'level': _level,
    };
    final keys = _isMember
        ? [..._priceKeys, 'register']
        : [..._priceKeys, 'moneyCount'];
    for (final key in keys) {
      data[key] = double.tryParse(_ctrls[key]!.text.trim()) ?? 0;
    }
    final res = _isMember
        ? await Api.saveAgentRule(data)
        : await Api.saveSingleAgentRule(data);
    if (res['code'] == 1) {
      // 保存成功：同步写本地缓存，保证重进 / 切换等级后能回显
      await _persistLocal();
      showToast(respMsg(res, '配置保存成功'), success: true);
    } else {
      showToast(respMsg(res, '保存失败'));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.selectedAppId == null ||
        widget.selectedAppId == kAllAppsId) {
      return const Center(
          child: Text('请先选择应用',
              style: TextStyle(color: AppColors.textLight)));
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Text('代理金字塔最多叠加三级',
                style: TextStyle(fontSize: 12, color: AppColors.info)),
          ],
        ),
        const SizedBox(height: 12),
        SegmentedButton<int>(
          segments: _levelLabels
              .map((e) => ButtonSegment(value: _levelLabels.indexOf(e), label: Text(e)))
              .toList(),
          selected: {_level},
          onSelectionChanged: (s) {
            setState(() => _level = s.first);
            _load();
          },
        ),
        const SizedBox(height: 16),
        Text(_isMember ? '充值卡价格' : '单码价格',
            style:
                const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        for (int i = 0; i < _priceKeys.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              controller: _ctrls[_priceKeys[i]],
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: '${_priceLabels[i]}价格',
                suffixText: '元',
                isDense: true,
              ),
            ),
          ),
        if (!_isMember)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              controller: _ctrls['moneyCount'],
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '次数卡价格',
                suffixText: '元',
                isDense: true,
              ),
            ),
          ),
        if (_isMember)
          TextField(
            controller: _ctrls['register'],
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: '注册卡价格',
              suffixText: '元',
              isDense: true,
            ),
          ),
        const SizedBox(height: 8),
        const Text('若您不想让代理制某种类型的密钥，请填写0即可；若想单独给某个代理设置不同的价格，请跳转至代理中心处设置。',
            style: TextStyle(fontSize: 12, color: AppColors.warning)),
        const SizedBox(height: 16),
        SizedBox(
          height: 48,
          child: FilledButton(
            onPressed: _save,
            child: _loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('保存配置'),
          ),
        ),
      ],
    );
  }
}
