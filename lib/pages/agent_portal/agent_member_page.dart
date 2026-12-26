import 'package:flutter/material.dart';

import '../../core/constants.dart';
import 'agent_card_compositions.dart';
import 'agent_card_length.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import '../../widgets/generated_cards_dialog.dart';
import '../../widgets/gradient_button.dart';
import 'agent_common.dart';
import '../cardConfig/card_settings_page.dart';
import 'agent_export_dialog.dart';
import 'agent_price_cache.dart';
import 'agent_app_list_widgets.dart';
import '../../widgets/app_dialog.dart';

/// 代理端会员应用页（对应网页端 /agt/agent-member）
/// 两个 Tab：注册码 / 充值码，各自支持分页列表、添加、批量启用/禁用/删除
class AgentMemberPage extends StatefulWidget {
  const AgentMemberPage({
    super.key,
    this.fixedAppId,
    this.fixedAppName,
    this.initialTab = 0,
  });

  final String? fixedAppId;
  final String? fixedAppName;
  final int initialTab;

  @override
  State<AgentMemberPage> createState() => _AgentMemberPageState();
}

class _AgentMemberPageState extends State<AgentMemberPage> {
  String _appId = '';
  String _appName = '';
  List<Map<String, dynamic>> _agentApps = [];
  bool _appsLoading = true;
  final TextEditingController _appSearchCtrl = TextEditingController();
  int _appPage = 1;
  static const int _appPagesSize = 10;

  List<Map<String, dynamic>> get _filteredApps {
    final kw = _appSearchCtrl.text.trim().toLowerCase();
    if (kw.isEmpty) return _agentApps;
    return _agentApps.where((app) {
      final name = '${app['appName'] ?? app['name'] ?? ''}'.toLowerCase();
      return name.contains(kw);
    }).toList();
  }

  List<Map<String, dynamic>> get _visibleApps {
    final start = (_appPage - 1) * _appPagesSize;
    final filtered = _filteredApps;
    if (start >= filtered.length) return [];
    return filtered.sublist(start, (_appPage * _appPagesSize).clamp(0, filtered.length));
  }

  int get _appTotalPages {
    final total = _filteredApps.length;
    return total <= 0 ? 1 : ((total + _appPagesSize - 1) ~/ _appPagesSize);
  }
  final Set<String> _expandedPriceApps = {};
  final Set<String> _expandedCards = {};
  final Set<String> _priceLoadingApps = {};
  final Map<String, Map<String, dynamic>> _appPrices = {};

  @override
  void initState() {
    super.initState();
    if (widget.fixedAppId != null && widget.fixedAppId!.isNotEmpty) {
      _appId = widget.fixedAppId!;
      _appName = widget.fixedAppName ?? '';
    } else {
      _appSearchCtrl.addListener(() => setState(() => _appPage = 1));
      _loadAgentApps();
    }
  }

  @override
  void dispose() {
    _appSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAgentApps() async {
    AgentPriceCache.clear();
    setState(() => _appsLoading = true);
    try {
      final res = await Api.agentApps('1');
      if (!mounted) return;
      final list = res['data'] is List
          ? (res['data'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];
      setState(() {
        _agentApps = list;
        _appsLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _appsLoading = false);
    }
  }

  Future<void> _loadAppPrice(String appId) async {
    if (_appPrices.containsKey(appId) || _priceLoadingApps.contains(appId)) {
      return;
    }
    setState(() => _priceLoadingApps.add(appId));
    try {
      final data = await Future.wait([
        AgentPriceCache.register(appId),
        AgentPriceCache.recharge(appId),
      ]);
      if (!mounted) return;
      final reg = data[0] ?? <String, dynamic>{};
      final recharge = data[1] ?? <String, dynamic>{};
      setState(() {
        _appPrices[appId] = {'register': reg, 'recharge': recharge};
      });
    } catch (_) {
      // 价格加载失败保留空状态
    } finally {
      if (mounted) setState(() => _priceLoadingApps.remove(appId));
    }
  }

  Widget _appPriceSection(String appId) {
    final expanded = _expandedPriceApps.contains(appId);
    final price = _appPrices[appId];
    final loading = _priceLoadingApps.contains(appId);
    const rechargeKeys = [
      'moneyHour',
      'moneyDay',
      'moneyWeek',
      'moneyHalfMonth',
      'moneyMonth',
      'moneyQuarter',
      'moneyHalfYear',
      'moneyYear',
      'moneyAlways',
    ];
    return Column(
      children: [
        InkWell(
          onTap: () {
            setState(() {
              if (expanded) {
                _expandedPriceApps.remove(appId);
              } else {
                _expandedPriceApps.add(appId);
                _loadAppPrice(appId);
              }
            });
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
            child: Row(
              children: [
                const Icon(Icons.price_change_outlined,
                    size: 16, color: AppColors.textLight),
                const SizedBox(width: 6),
                Text(expanded ? '收起价格' : '查看价格',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSub)),
                const Spacer(),
                Icon(expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18, color: AppColors.textLight),
              ],
            ),
          ),
        ),
        if (expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: loading
                ? const Center(
                    child: Padding(
                    padding: EdgeInsets.all(8),
                    child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  ))
                : price == null
                    ? const Text('价格加载失败',
                        style: TextStyle(
                            fontSize: 12, color: AppColors.textLight))
                    : Builder(builder: (context) {
                        final reg = price['register'] is Map
                            ? Map<String, dynamic>.from(price['register'] as Map)
                            : <String, dynamic>{};
                        final recharge = price['recharge'] is Map
                            ? Map<String, dynamic>.from(
                                price['recharge'] as Map)
                            : <String, dynamic>{};
                        final regPrice = double.tryParse(
                                '${reg['money'] ?? reg['register'] ?? reg['price'] ?? 0}') ??
                            0;
                        final balance =
                            recharge['myselfMoney'] ?? reg['myselfMoney'] ?? 0;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('我的余额：¥${fmtMoney(balance)}',
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.danger,
                                    fontWeight: FontWeight.w600)),
                            const SizedBox(height: 6),
                            Text(
                                regPrice > 0
                                    ? '注册码：¥${fmtMoney(regPrice)}'
                                    : '注册码：禁售',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: regPrice > 0
                                        ? AppColors.purple
                                        : AppColors.textLight,
                                    fontWeight: FontWeight.w600)),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (var i = 0; i < rechargeKeys.length; i++)
                                  Builder(builder: (context) {
                                    final p = double.tryParse(
                                            '${recharge[rechargeKeys[i]] ?? 0}') ??
                                        0;
                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: p > 0
                                            ? AppColors.purple.withOpacity(0.08)
                                            : AppColors.textLight
                                                .withOpacity(0.10),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        p > 0
                                            ? '${kCardTypeLabels[i] ?? '类型$i'} ¥${fmtMoney(p)}'
                                            : '${kCardTypeLabels[i] ?? '类型$i'} 禁售',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: p > 0
                                                ? AppColors.textMain
                                                : AppColors.textLight),
                                      ),
                                    );
                                  }),
                              ],
                            ),
                          ],
                        );
                      }),
          ),
      ],
    );
  }

  void _onAppSelected(String? id, String name) {
    setState(() {
      _appId = id ?? '';
      _appName = name;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.fixedAppId == null || widget.fixedAppId!.isEmpty) {
      return _buildAppListPage();
    }
    final isRecharge = widget.initialTab == 1;
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: GlassNavBar(title: isRecharge ? '充值码列表' : '注册码列表'),
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: Row(
                  children: [
                    Icon(Icons.apps, size: 18, color: AppColors.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(_appName,
                          style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textMain)),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _MemberCodeList(
                  type: isRecharge ? 'recharge' : 'register',
                  appId: _appId,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 代理端会员应用卡片列表：点击注册码/充值码进入对应卡密列表。
  Widget _buildAppListPage() {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: const GlassNavBar(title: '会员应用'),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _loadAgentApps,
            child: _appsLoading
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    children: [
                      AgentAppSearchBar(
                          controller: _appSearchCtrl, label: '搜索应用名称', onSearch: () => FocusScope.of(context).unfocus()),
                      Expanded(
                        child: _filteredApps.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: const [
                                  SizedBox(height: 160),
                                  Center(
                                    child: Text('暂无会员应用',
                                        style: TextStyle(
                                            color: AppColors.textLight)),
                                  ),
                                ],
                              )
                            : ListView.builder(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 8, 16, 24),
                                itemCount: _visibleApps.length + 1,
                                itemBuilder: (context, index) {
                                  if (index == _visibleApps.length) {
                                    return AgentAppPagination(
                                      current: _appPage,
                                      pages: _appTotalPages,
                                      total: _filteredApps.length,
                                      onPage: (p) =>
                                          setState(() => _appPage = p),
                                    );
                                  }
                                  final app = _visibleApps[index];
                          final id = '${app['appId'] ?? app['id'] ?? ''}';
                          final name =
                              '${app['appName'] ?? app['name'] ?? '未命名'}';
                          return GlassCard(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: EdgeInsets.zero,
                            radius: 14,
                            child: Column(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 44,
                                        height: 44,
                                        decoration: BoxDecoration(
                                          color: AppColors.purple
                                              .withOpacity(0.10),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                        ),
                                        child: const Icon(Icons.workspace_premium,
                                            color: AppColors.purple, size: 24),
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(name,
                                                maxLines: 1,
                                                overflow:
                                                    TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                    fontSize: 16,
                                                    fontWeight:
                                                        FontWeight.bold,
                                                    color:
                                                        AppColors.textMain)),
                                            const SizedBox(height: 5),
                                            Row(
                                              children: [
                                                _mTag('会员应用',
                                                    AppColors.purple),
                                                const SizedBox(width: 5),
                                                _mTag(
                                                    '${app['isDisable'] == 1 ? '停用' : '正常'}',
                                                    app['isDisable'] == 1
                                                        ? AppColors.warning
                                                        : AppColors.success),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      FilledButton(
                                        onPressed: id.isEmpty
                                            ? null
                                            : () => _openGenerate(id, name, 0),
                                        style: FilledButton.styleFrom(
                                          backgroundColor: AppColors.primary,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 9),
                                          minimumSize: const Size(0, 34),
                                        ),
                                        child: const Text('生成卡密',
                                            style: TextStyle(fontSize: 12)),
                                      ),
                                    ],
                                  ),
                                ),
                                const Divider(height: 1),
                                Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: id.isEmpty
                                              ? null
                                              : () =>
                                                  _openMemberList(id, name, 0),
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(0, 38),
                                            foregroundColor:
                                                AppColors.purple,
                                            side: BorderSide(
                                                color: AppColors.purple
                                                    .withOpacity(0.4)),
                                          ),
                                          child: const Text('注册码列表',
                                              style: TextStyle(fontSize: 11)),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: FilledButton(
                                          onPressed: id.isEmpty
                                              ? null
                                              : () =>
                                                  _openMemberList(id, name, 1),
                                          style: FilledButton.styleFrom(
                                            minimumSize: const Size(0, 38),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 4),
                                            backgroundColor: AppColors.purple,
                                          ),
                                          child: const Text('充值码列表',
                                              style: TextStyle(fontSize: 11)),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: id.isEmpty
                                              ? null
                                              : () => showAgentExportDialog(
                                                    context,
                                                    appId: id,
                                                    appName: name,
                                                    isMember: true,
                                                  ),
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(0, 38),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 4),
                                            foregroundColor: AppColors.purple,
                                            side: BorderSide(
                                                color: AppColors.purple
                                                    .withOpacity(0.4)),
                                          ),
                                          child: const Text('导出卡密',
                                              style: TextStyle(fontSize: 11)),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                _appPriceSection(id),
                              ],
                            ),
                          );
                        },
                            ),
                          ),
                    ],
                          ),
          ),
        ],
      ),
    );
  }

  Future<void> _openGenerate(String id, String name, int category) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const CardSettingsPage(),
        settings: RouteSettings(arguments: {
          'app': {
            'id': int.tryParse(id) ?? id,
            'appId': id,
            'name': name,
            'type': 1,
          },
          'agent': true,
          'category': category,
        }),
      ),
    );
  }

  void _openMemberList(String id, String name, int tab) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AgentMemberPage(
          fixedAppId: id,
          fixedAppName: name,
          initialTab: tab,
        ),
      ),
    );
  }

  Widget _mTag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(text, style: TextStyle(fontSize: 10, color: color)),
    );
  }
}

/// 会员应用-注册码/充值码列表（分页 + 勾选批量操作）
class _MemberCodeList extends StatefulWidget {
  final String type; // 'register' | 'recharge'
  final String appId;
  const _MemberCodeList({required this.type, required this.appId});

  @override
  State<_MemberCodeList> createState() => _MemberCodeListState();
}

class _MemberCodeListState extends State<_MemberCodeList> {
  final Set<String> _expandedCards = {};
  final List<Map<String, dynamic>> _list = [];
  final Set<String> _selected = {};
  int _total = 0;
  int _current = 1;
  int _totalPages = 1;
  static const int _pagesSize = 10;
  bool _loading = false;
  bool _hasMore = true;
  final ScrollController _scrollCtrl = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  String _keyword = '';

  // 筛选条件（与网页端一致）：卡密类型 / 卡密状态
  int _cardType = 9; // 9=不限
  int _cardDisable = 3; // 3=全部

  bool get _isRegister => widget.type == 'register';

  @override
  void initState() {
    super.initState();
    if (widget.appId.isNotEmpty) _load(reset: true);
  }

  @override
  void didUpdateWidget(covariant _MemberCodeList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appId != widget.appId) {
      _selected.clear();
      _list.clear();
      _current = 1;
      _hasMore = true;
      _loading = false;
      _keyword = '';
      _searchCtrl.clear();
      _cardType = 9;
      _cardDisable = 3;
      if (widget.appId.isNotEmpty) _load(reset: true);
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollCtrl.position.extentAfter < 200) {
      if (_hasMore && !_loading) _load();
    }
  }

  /// 加载列表（reset=true 回到第一页，否则加载下一页）
  Future<void> _load({bool reset = false}) async {
    if (widget.appId.isEmpty || _loading) return;
    final page = reset ? 1 : _current;
    setState(() => _loading = true);
    try {
      final Map<String, dynamic> res;
      if (_isRegister) {
        res = await Api.agentRegisterList({
          'current': page,
          'pagesSize': _pagesSize,
          'appId': int.parse(widget.appId),
          'card': _keyword,
          'cardType': _cardType,
          'cardDisable': _cardDisable,
        });
      } else {
        res = await Api.agentRechargeList({
          'current': page,
          'pagesSize': _pagesSize,
          'appId': int.parse(widget.appId),
          'card': _keyword,
          'cardType': _cardType,
          'cardDisable': _cardDisable,
        });
      }
      final (list, total) = _parseList(res);
      if (mounted) {
        setState(() {
          _list
            ..clear()
            ..addAll(list);
          _current = page;
          _total = total;
          _totalPages = total <= 0
              ? 1
              : ((total + _pagesSize - 1) ~/ _pagesSize);
          _hasMore = false;
        });
      }
    } catch (_) {
      if (mounted) showToast('获取列表失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _goPage(int page) {
    if (page < 1 || page > _totalPages || page == _current) return;
    setState(() => _current = page);
    _load();
  }

  Widget _buildPagination() {
    final pages = _totalPages;
    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      radius: 14,
      shadow: false,
      child: Column(
        children: [
          Text('第 $_current/$pages 页 · 共 $_total 条',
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

  /// 解析 {data:{data:[...], total:N}}，兼容 data 直接为数组
  (List<Map<String, dynamic>>, int) _parseList(Map<String, dynamic> res) {
    final data = res['data'];
    if (data is List) {
      final list = data
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      return (list, list.length);
    }
    if (data is Map) {
      final list = data['data'] is List
          ? (data['data'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];
      final total = int.tryParse(
              (data['total'] ?? list.length).toString()) ??
          list.length;
      return (list, total);
    }
    return (<Map<String, dynamic>>[], 0);
  }

  Future<void> _refresh() async {
    await _load(reset: true);
  }

  void _toggleSelect(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
    });
  }

  /// 全选 / 取消全选（当前已加载页）
  void _toggleSelectAll() {
    setState(() {
      if (_selected.length == _list.length) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(_list.map((c) => (c['id'] ?? '').toString()));
      }
    });
  }

  /// 搜索
  void _search() {
    setState(() {
      _keyword = _searchCtrl.text.trim();
      _list.clear();
      _selected.clear();
      _current = 1;
      _hasMore = true;
    });
    if (widget.appId.isNotEmpty) _load(reset: true);
  }

  /// 筛选条件变化：重置列表后重新加载
  void _onFilterChanged() {
    setState(() {
      _list.clear();
      _selected.clear();
      _current = 1;
      _hasMore = true;
    });
    if (widget.appId.isNotEmpty) _load(reset: true);
  }

  /// 单个删除
  Future<void> _deleteOne(Map<String, dynamic> item) async {
    final id = (item['id'] ?? '').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: const Text('删除'),
        content: Text('确定删除「${item['card']}」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      if (_isRegister) {
        await Api.agentRegisterDelete({
          'marks': id,
          'appId': int.parse(widget.appId),
        });
      } else {
        await Api.agentRechargeDelete({
          'marks': id,
          'appId': int.parse(widget.appId),
        });
      }
      showToast('删除成功', success: true);
      setState(() => _selected.remove(id));
      _load(reset: true);
    } on ApiException {
      // ApiClient 已弹出服务端真实原因
    } catch (_) {
      showToast('删除失败');
    }
  }

  // ========== 添加 ==========

  Future<void> _showAddDialog() async {
    if (widget.appId.isEmpty) {
      showToast('请先选择应用');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const CardSettingsPage(),
        settings: RouteSettings(arguments: {
          'app': {
            'id': int.tryParse(widget.appId) ?? widget.appId,
            'appId': widget.appId,
            'name': '会员应用',
            'type': 1,
          },
          'agent': true,
          'category': _isRegister ? 1 : 0,
        }),
      ),
    );
    if (!mounted) return;
    _load(reset: true);
  }

  // ========== 批量操作 ==========

  Future<void> _batchDisable(int status) async {
    try {
      if (_isRegister) {
        await Api.agentRegisterDisable({
          'marks': _selected.join(','),
          'appId': int.parse(widget.appId),
          'status': status,
        });
      } else {
        await Api.agentRechargeDisable({
          'marks': _selected.join(','),
          'appId': int.parse(widget.appId),
          'status': status,
        });
      }
      showToast(status == 0 ? '批量启用成功' : '批量禁用成功', success: true);
      setState(_selected.clear);
      _load(reset: true);
    } on ApiException {
      // ApiClient 已弹出服务端真实原因（如“您没有禁用权限”）
    } catch (_) {
      showToast('操作失败');
    }
  }

  Future<void> _batchDelete() async {
    try {
      if (_isRegister) {
        await Api.agentRegisterDelete({
          'marks': _selected.join(','),
          'appId': int.parse(widget.appId),
        });
      } else {
        await Api.agentRechargeDelete({
          'marks': _selected.join(','),
          'appId': int.parse(widget.appId),
        });
      }
      showToast('批量删除成功', success: true);
      setState(_selected.clear);
      _load(reset: true);
    } on ApiException {
      // ApiClient 已弹出服务端真实原因
    } catch (_) {
      showToast('批量删除失败');
    }
  }

  // ========== UI ==========

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Column(
          children: [
            _buildHeader(),
            Expanded(child: _buildList()),
          ],
        ),
        if (_selected.isNotEmpty)
          Positioned(
            left: 16,
            right: 16,
            bottom: 12,
            child: _buildBatchBar(),
          ),
      ],
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _isRegister ? '注册码列表' : '充值码列表',
                  style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.textMain,
                      fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                _selected.isEmpty ? '共 $_total 条' : '已选 ${_selected.length} 条',
                style: const TextStyle(fontSize: 12, color: AppColors.textLight),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 搜索框 + 搜索按键
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.borderLight),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.search,
                          size: 18, color: AppColors.textLight),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _search(),
                          decoration: const InputDecoration(
                            hintText: '搜索卡密',
                            isDense: true,
                            border: InputBorder.none,
                            hintStyle: TextStyle(
                                fontSize: 13, color: AppColors.textLight),
                          ),
                          style: const TextStyle(
                              fontSize: 13, color: AppColors.textMain),
                        ),
                      ),
                      if (_keyword.isNotEmpty)
                        GestureDetector(
                          onTap: () {
                            _searchCtrl.clear();
                            _search();
                          },
                          child: const Icon(Icons.close,
                              size: 16, color: AppColors.textLight),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _search,
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text('搜索',
                      style: TextStyle(
                          fontSize: 13,
                          color: Colors.white,
                          fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 筛选：卡密状态（注册码无卡密类型字段）
          Row(
            children: [
              Expanded(
                child: _filterDropdown(
                  value: _cardDisable,
                  items: kCardDisableOptions,
                  onChanged: (v) {
                    if (v == null || v == _cardDisable) return;
                    _cardDisable = v;
                    _onFilterChanged();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _buildSelectAllBar(),
        ],
      ),
    );
  }

  Widget _buildSelectAllBar() {
    final allChecked = _selected.length == _list.length && _list.isNotEmpty;
    return Row(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _list.isEmpty ? null : _toggleSelectAll,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Icon(
                  allChecked
                      ? Icons.check_box
                      : Icons.check_box_outline_blank,
                  size: 20,
                  color: allChecked ? AppColors.primary : AppColors.textLight,
                ),
                const SizedBox(width: 6),
                Text(
                  allChecked ? '取消全选' : '全选本页',
                  style: TextStyle(
                      fontSize: 13,
                      color: allChecked
                          ? AppColors.primary
                          : AppColors.textMain),
                ),
              ],
            ),
          ),
        ),
        const Spacer(),
        Text(
          _selected.isEmpty
              ? '本页共 ${_list.length} 条'
              : '已选 ${_selected.length} 条',
          style: const TextStyle(fontSize: 12, color: AppColors.textLight),
        ),
      ],
    );
  }

  /// 筛选下拉框（类型/状态）
  Widget _filterDropdown({
    required int value,
    required List<Map<String, dynamic>> items,
    required ValueChanged<int?> onChanged,
  }) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: value,
          isExpanded: true,
          isDense: true,
          icon: const Icon(Icons.arrow_drop_down,
              size: 18, color: AppColors.textLight),
          style: const TextStyle(
              fontSize: 12.5, color: AppColors.textMain),
          items: items
              .map((o) => DropdownMenuItem(
                    value: o['value'] as int,
                    child: Text(
                      o['label'] as String,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ))
              .toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }

  /// 批量操作栏：勾选后出现在列表顶部，直接提供启用/禁用/删除/取消
  Widget _buildBatchBar() {
    if (_selected.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.primary.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withOpacity(0.25)),
      ),
      child: Row(
        children: [
          Text(
            '已选 ${_selected.length} 项',
            style: const TextStyle(
                fontSize: 12,
                color: AppColors.textMain,
                fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          _batchBtn('启用', () => _batchDisable(0)),
          _batchBtn('禁用', () => _batchDisable(1)),
          _batchBtn('删除', _batchDelete, danger: true),
          _batchBtn('取消', () => setState(_selected.clear)),
        ],
      ),
    );
  }

  Widget _batchBtn(String text, VoidCallback onTap, {bool danger = false}) {
    final color = danger ? AppColors.danger : AppColors.primary;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.10),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          style: TextStyle(
              fontSize: 12, color: color, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _buildList() {
    if (widget.appId.isEmpty) {
      return const Center(
        child: Text('请先选择应用',
            style: TextStyle(fontSize: 13, color: AppColors.textLight)),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        controller: _scrollCtrl,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (_loading && _list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                  child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text('暂无数据',
                    style:
                        TextStyle(fontSize: 13, color: AppColors.textLight)),
              ),
            )
          else ...[
            for (final item in _list) _buildCardItem(item),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(
                  child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                ),
              ),
            if (_total > 0) _buildPagination(),
          ],
        ],
      ),
    );
  }

  Widget _buildCardItem(Map<String, dynamic> item) {
    final id = (item['id'] ?? '').toString();
    final isSelected = _selected.contains(id);
    final expanded = _expandedCards.contains(id);
    final isDisable = (item['isDisable'] ?? 0) == 1;
    final isUsed = (item['isUsed'] ?? 0) == 1;
    final type = int.tryParse((item['type'] ?? -1).toString()) ?? -1;
    final typeLabel = _isRegister
        ? '注册码'
        : (kCardTypeLabels[type] ?? '充值码');
    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(14),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () => _toggleSelect(id),
                child: Icon(
                  isSelected
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: isSelected ? AppColors.primary : AppColors.textLight,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  (item['card'] ?? '').toString(),
                  style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.textMain,
                      fontWeight: FontWeight.w600),
                ),
              ),
              StatusTag(typeLabel, color: AppColors.primary),
              const SizedBox(width: 6),
              StatusTag(
                isDisable ? '禁用' : '正常',
                color: isDisable ? AppColors.danger : AppColors.success,
              ),
              const SizedBox(width: 6),
              StatusTag(
                isUsed ? '已使用' : '未使用',
                color: isUsed ? AppColors.warning : AppColors.info,
              ),
              const SizedBox(width: 6),
              // 单个删除：右侧小删除图标
              GestureDetector(
                onTap: () => _deleteOne(item),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: AppColors.danger.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(Icons.delete_outline,
                      size: 18, color: AppColors.danger),
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                onTap: () => setState(() {
                  if (expanded) {
                    _expandedCards.remove(id);
                  } else {
                    _expandedCards.add(id);
                  }
                }),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    size: 20,
                    color: AppColors.textLight,
                  ),
                ),
              ),
            ],
          ),
          if (expanded) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                _meta('创建时间', item['createTime']),
                _meta('使用时间', item['usedTime'] ?? item['useTime'] ?? item['use_time']),
                if (item['mark'] != null && '${item['mark']}'.isNotEmpty)
                  _meta('备注', item['mark']),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _meta(String label, dynamic value) {
    final s = value == null || '$value'.isEmpty || '$value' == 'null'
        ? '--'
        : '$value';
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Text(
        '$label：$s',
        softWrap: true,
        style: const TextStyle(fontSize: 12, color: AppColors.textLight),
      ),
    );
  }
}

/// 添加注册码/充值码对话框：keyType / keyUnit / keyComposition / keyLength / keyCount / keyPrefix / keyMark / keySuffix
/// 与网页端 AncAddCardAgent 组件字段一致
class _AddCodeDialog extends StatefulWidget {
  final String title;
  final bool isRegister;
  const _AddCodeDialog({required this.title, this.isRegister = false});

  @override
  State<_AddCodeDialog> createState() => _AddCodeDialogState();
}

class _AddCodeDialogState extends State<_AddCodeDialog> {
  static const List<Map<String, dynamic>> _typeOptions = [
    {'value': 0, 'label': '小时卡'},
    {'value': 1, 'label': '天卡'},
    {'value': 2, 'label': '周卡'},
    {'value': 3, 'label': '半月卡'},
    {'value': 4, 'label': '月卡'},
    {'value': 5, 'label': '季度卡'},
    {'value': 6, 'label': '半年卡'},
    {'value': 7, 'label': '年卡'},
    {'value': 8, 'label': '永久卡'},
  ];

  int _keyType = 0;
  final _keyUnitCtrl = TextEditingController(text: '1');
  int _keyComposition = agentCardCompositions.keys.first;
  int _keyLength = 0;
  final _keyCountCtrl = TextEditingController(text: '1');
  final _keyPrefixCtrl = TextEditingController();
  final _keyMarkCtrl = TextEditingController();
  final _keySuffixCtrl = TextEditingController();

  @override
  void dispose() {
    _keyUnitCtrl.dispose();
    _keyCountCtrl.dispose();
    _keyPrefixCtrl.dispose();
    _keyMarkCtrl.dispose();
    _keySuffixCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!widget.isRegister) ...[
              DropdownButtonFormField<int>(
                initialValue: _keyType,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: '卡密类型', isDense: true),
                items: _typeOptions
                    .map((o) => DropdownMenuItem(
                          value: o['value'] as int,
                          child: Text(o['label'] as String),
                        ))
                    .toList(),
              onChanged: (v) => setState(() => _keyType = v ?? 0),
            ),
              const SizedBox(height: 10),
            ],
            DropdownButtonFormField<int>(
              initialValue: _keyComposition,
              isExpanded: true,
              decoration: const InputDecoration(
                  labelText: '生成规则', isDense: true),
              items: agentCardCompositions.entries
                  .map((o) => DropdownMenuItem(
                        value: o.key,
                        child: Text(o.value),
                      ))
                  .toList(),
              onChanged: (v) =>
                  setState(() => _keyComposition = v ?? _keyComposition),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<int>(
              initialValue: _keyLength,
              items: agentCardLengthOptions,
              onChanged: (v) => setState(() => _keyLength = v ?? _keyLength),
              decoration: const InputDecoration(labelText: '密钥长度', isDense: true),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _keyCountCtrl,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: '生成数量', isDense: true),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _keyPrefixCtrl,
              decoration:
                  const InputDecoration(labelText: '前缀(可选)', isDense: true),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _keySuffixCtrl,
              decoration:
                  const InputDecoration(labelText: '后缀(可选)', isDense: true),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
          onPressed: () {
            final unit = int.tryParse(_keyUnitCtrl.text.trim()) ?? 1;
            final count = int.tryParse(_keyCountCtrl.text.trim()) ?? 1;
            if (count <= 0) {
              showToast('生成数量必须大于0');
              return;
            }
            Navigator.of(context).pop({
              'keyType': _keyType,
              'keyUnit': unit,
              'keyComposition': _keyComposition,
              'keyLength': _keyLength,
              'keyCount': count,
              'keyPrefix': _keyPrefixCtrl.text.trim(),
              'keyMark': _keyMarkCtrl.text.trim(),
              'keySuffix': _keySuffixCtrl.text.trim(),
            });
          },
          child: const Text('确定'),
        ),
      ],
    );
  }
}
