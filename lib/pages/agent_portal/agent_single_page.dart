import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/card_time_sheet.dart';
import '../../widgets/glass.dart';
import '../../widgets/generated_cards_dialog.dart';
import '../../widgets/gradient_button.dart';
import 'agent_common.dart';
import 'agent_create_card_page.dart';
import 'agent_export_dialog.dart';
import 'agent_price_cache.dart';
import 'agent_app_list_widgets.dart';
import '../cardConfig/card_import_page.dart';

/// 代理端单码应用页（对应网页端 /agt/agent-single）
/// 功能：选择应用 → 展示单码价格 → 卡密列表（触底分页）→
///       添加卡密 / 导入自定义 / 批量操作（启用/禁用/解绑/增减时间/删除）
class AgentSinglePage extends StatefulWidget {
  const AgentSinglePage({
    super.key,
    this.fixedAppId,
    this.fixedAppName,
    this.openAdd = false,
    this.openImport = false,
  });

  final String? fixedAppId;
  final String? fixedAppName;
  final bool openAdd;
  final bool openImport;

  @override
  State<AgentSinglePage> createState() => _AgentSinglePageState();
}

class _AgentSinglePageState extends State<AgentSinglePage> {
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
  final Set<String> _priceLoadingApps = {};
  final Map<String, Map<String, dynamic>> _appPrices = {};

  // 单码价格
  Map<String, dynamic> _price = {};
  bool _priceLoading = false;
  bool _adjustingTime = false;
  int _listRequest = 0;

  bool get _canAdjustTime => _price['hasDoTime']?.toString() == '0';

  // 卡密列表（触底分页）
  final List<Map<String, dynamic>> _cards = [];
  final Set<String> _selected = {};
  final Set<String> _expandedCards = {};
  int _total = 0;
  int _current = 1;
  int _totalPages = 1;
  static const int _pagesSize = 20;
  bool _loading = false;
  final ScrollController _scrollCtrl = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  String _keyword = '';

  // 筛选条件（与网页端一致）：卡密类型 / 卡密状态
  int _cardType = 9; // 9=不限
  int _cardDisable = 3; // 3=全部

  /// 价格字段顺序（与 kCardTypeLabels 0..9 一一对应）
  static const List<String> _priceKeys = [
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
  ];

  @override
  void initState() {
    super.initState();
    if (widget.fixedAppId != null && widget.fixedAppId!.isNotEmpty) {
      _appId = widget.fixedAppId!;
      _appName = widget.fixedAppName ?? '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _loadPrice();
          _loadCards(reset: true);
          if (widget.openAdd) _showAddDialog();
          if (widget.openImport) _showImportDialog();
        }
      });
    } else {
      _appSearchCtrl.addListener(() => setState(() => _appPage = 1));
      _loadAgentApps();
    }
  }

  Future<void> _loadAgentApps() async {
    AgentPriceCache.clear();
    setState(() => _appsLoading = true);
    try {
      final res = await Api.agentApps('0');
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

  /// 应用卡片上的生成卡密：直接打开生成页，返回后仍停留在应用列表
  Future<void> _generateForApp(String appId, String appName) async {
    if (appId.isEmpty) return;
    var price = await AgentPriceCache.single(appId) ?? <String, dynamic>{};
    if (mounted && price.isNotEmpty) {
      setState(() => _appPrices[appId] = price);
    }
    final enabledTypes = <int>[];
    for (var i = 0; i < _priceKeys.length; i++) {
      final p = double.tryParse('${price[_priceKeys[i]] ?? 0}') ?? 0;
      if (p > 0) enabledTypes.add(i);
    }
    if (enabledTypes.isEmpty) {
      showToast('该应用暂无已启用的卡密类型');
      return;
    }
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
          builder: (_) => AgentCreateCardPage(
                appName: appName,
                enabledTypes: enabledTypes,
              )),
    );
    if (result == null || !mounted) return;
    try {
      final response = await Api.agentSingleCreate({
        'appId': int.tryParse(appId) ?? appId,
        'keyType': result['keyType'],
        'keyUnit': result['keyUnit'],
        'keyComposition': result['keyComposition'],
        'keyLength': result['keyLength'],
        'keyCount': result['keyCount'],
        'keyPrefix': result['keyPrefix'] ?? '',
        'keyMark': result['keyMark'] ?? '',
        'keySuffix': result['keySuffix'] ?? '',
      });
      if (!mounted) return;
      await showGeneratedCardsDialog(context, response['data']);
    } on ApiException {
      // ApiClient 已弹出服务端真实原因
    } catch (_) {
      showToast('添加失败');
    }
  }

  Future<void> _loadAppPrice(String appId) async {
    if (_appPrices.containsKey(appId) || _priceLoadingApps.contains(appId)) {
      return;
    }
    setState(() => _priceLoadingApps.add(appId));
    try {
      final data = await AgentPriceCache.single(appId);
      if (!mounted) return;
      if (data != null) {
        setState(() => _appPrices[appId] = data);
      }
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
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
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
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('我的余额：¥${fmtMoney(price['myselfMoney'])}',
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.danger,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (var i = 0; i < _priceKeys.length; i++)
                                _priceChip(
                                  kCardTypeLabels[i] ?? '类型$i',
                                  price[_priceKeys[i]],
                                ),
                            ],
                          ),
                        ],
                      ),
          ),
      ],
    );
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    _appSearchCtrl.dispose();
    super.dispose();
  }

  /// 选择应用：重置列表与价格后重新加载
  void _onAppSelected(String? id, String name) {
    setState(() {
      _appId = id ?? '';
      _appName = name;
      _cards.clear();
      _selected.clear();
      _expandedCards.clear();
      _price = {};
      _total = 0;
      _current = 1;
      _keyword = '';
      _searchCtrl.clear();
      _cardType = 9;
      _cardDisable = 3;
    });
    if (_appId.isNotEmpty) {
      _loadPrice();
      _loadCards(reset: true);
    }
  }

  /// 筛选条件变化：重置列表后重新加载
  void _onFilterChanged() {
    setState(() {
      _cards.clear();
      _selected.clear();
      _current = 1;
    });
    if (_appId.isNotEmpty) _loadCards(reset: true);
  }

  /// 加载单码价格
  Future<void> _loadPrice() async {
    if (_appId.isEmpty) return;
    setState(() => _priceLoading = true);
    try {
      final appId = _appId;
      final res = await Api.agentSinglePrice(appId);
      if (!mounted || appId != _appId) return;
      if (res['code'] == 1 && res['data'] is Map) {
        if (mounted) {
          setState(() {
            _price = (res['data'] as Map).cast<String, dynamic>();
            _priceLoading = false;
          });
        }
      } else {
        if (mounted) setState(() => _priceLoading = false);
      }
    } catch (_) {
      if (mounted) setState(() => _priceLoading = false);
    }
  }

  /// 加载卡密列表（reset=true 回到第 1 页；与开发者端一致的服务端分页）
  Future<void> _loadCards({bool reset = false}) async {
    if (_appId.isEmpty || (_loading && !reset)) return;
    final request = ++_listRequest;
    if (reset) _current = 1;
    setState(() => _loading = true);
    try {
      final res = await Api.agentSingleList({
        'current': _current,
        'pagesSize': _pagesSize,
        'appId': int.parse(_appId),
        'card': _keyword,
        'cardType': _cardType,
        'cardDisable': _cardDisable,
      });
      if (request != _listRequest) return;
      final (list, total) = _parseList(res);
      if (mounted) {
        setState(() {
          _cards
            ..clear()
            ..addAll(list);
          _total = total;
          _totalPages = (total / _pagesSize).ceil().clamp(1, 1 << 31);
          if (_current > _totalPages) _current = _totalPages;
        });
      }
    } catch (_) {
      if (mounted && request == _listRequest) showToast('获取卡密列表失败');
    } finally {
      if (mounted && request == _listRequest) setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    await Future.wait([_loadPrice(), _loadCards(reset: true)]);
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
      if (_selected.length == _cards.length) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(_cards.map((c) => (c['id'] ?? '').toString()));
      }
    });
  }

  /// 搜索卡密
  void _search() {
    setState(() {
      _keyword = _searchCtrl.text.trim();
      _cards.clear();
      _selected.clear();
      _current = 1;
    });
    if (_appId.isNotEmpty) _loadCards(reset: true);
  }

  /// 单个删除卡密
  Future<void> _deleteOne(Map<String, dynamic> card) async {
    final id = (card['id'] ?? '').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除卡密'),
        content: Text('确定删除卡密「${card['card']}」吗？'),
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
      await Api.agentSingleDelete({
        'marks': id,
        'appId': int.parse(_appId),
      });
      showToast('删除成功', success: true);
      setState(() => _selected.remove(id));
      _loadCards(reset: true);
    } on ApiException {
      // ApiClient 已弹出服务端真实原因
    } catch (_) {
      showToast('删除失败');
    }
  }

  // ========== 添加卡密 ==========

  Future<void> _showAddDialog() async {
    if (_appId.isEmpty) {
      showToast('请先选择应用');
      return;
    }
    if (_price.isEmpty) {
      _price = await AgentPriceCache.single(_appId) ?? _price;
    }
    final enabledTypes = <int>[];
    for (var i = 0; i < _priceKeys.length; i++) {
      final p = double.tryParse('${_price[_priceKeys[i]] ?? 0}') ?? 0;
      if (p > 0) enabledTypes.add(i);
    }
    if (enabledTypes.isEmpty) {
      showToast('该应用暂无已启用的卡密类型');
      return;
    }
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
          builder: (_) => AgentCreateCardPage(
                appName: _appName,
                enabledTypes: enabledTypes,
              )),
    );
    if (result == null || !mounted) return;
    try {
      final response = await Api.agentSingleCreate({
        'appId': int.parse(_appId),
        'keyType': result['keyType'],
        'keyUnit': result['keyUnit'],
        'keyComposition': result['keyComposition'],
        'keyLength': result['keyLength'],
        'keyCount': result['keyCount'],
        'keyPrefix': result['keyPrefix'] ?? '',
        'keyMark': result['keyMark'] ?? '',
        'keySuffix': result['keySuffix'] ?? '',
      });
      if (!mounted) return;
      _loadCards(reset: true);
      await showGeneratedCardsDialog(context, response['data']);
    } on ApiException {
      // ApiClient 已弹出服务端真实原因
    } catch (_) {
      showToast('添加失败');
    }
  }

  // ========== 导入自定义 ==========

  Future<void> _showImportDialog() async {
    if (_appId.isEmpty) {
      showToast('请先选择应用');
      return;
    }
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _ImportCardDialog(),
    );
    if (result == null || !mounted) return;
    final cards = (result['cards'] ?? '').toString().trim();
    if (cards.isEmpty) {
      showToast('请输入卡密内容');
      return;
    }
    try {
      // 与网页端一致：cardType / unit / cards(字符串) / cardSplit(数字 0分号 1竖线 2换行 3空格) / doTimeOpen
      final response = await Api.agentSingleImport({
        'appId': int.parse(_appId),
        'cardType': 0,
        'unit': 1,
        'cards': cards,
        'cardSplit': result['cardSplit'],
        'doTimeOpen': false,
        'cardEndTime': null,
        'cardFromTime': null,
        'cardTime': [],
      });
      if (!mounted) return;
      showToast(response['msg']?.toString() ?? '导入成功', success: true);
      _loadCards(reset: true);
    } on ApiException catch (e) {
      if (mounted) showToast(e.message);
    }
  }

  // ========== 批量操作 ==========

  Future<void> _adjustTime() async {
    if (_adjustingTime || !_canAdjustTime || _selected.isEmpty) return;
    final appId = _appId;
    final ids = _cards
        .where((card) => _selected.contains(card['id'].toString()) &&
            card['type'].toString() != '9' &&
            (card['endTime'] ?? '').toString().isNotEmpty)
        .map((card) => int.parse(card['id'].toString()))
        .toSet();
    if (ids.isEmpty) {
      showToast('请选择已使用且有到期时间的非次数卡');
      return;
    }
    final change = await showCardTimeSheet(context, ids.length);
    if (!mounted || change == null || appId != _appId || !_canAdjustTime) return;

    setState(() => _adjustingTime = true);
    try {
      final response = await Api.agentSingleSetTime({
        'appId': int.parse(appId),
        'ids': ids.toList(),
        'doCondition': 2, // 仅勾选的卡密
        'doTime': change.seconds.toString(),
        'doType': change.doType,
      });
      if (!mounted || appId != _appId) return;
      showToast(response['msg']?.toString() ?? '时间调整完成', success: true);
      setState(_selected.clear);
      await _loadCards(reset: true);
    } on ApiException {
      // ApiClient 已展示服务端错误，保留勾选。
    } finally {
      if (mounted) setState(() => _adjustingTime = false);
    }
  }

  Future<void> _batchDisable(int status) async {
    try {
      await Api.agentSingleDisable({
        'marks': _selected.join(','),
        'appId': int.parse(_appId),
        'status': status,
      });
      showToast(status == 0 ? '批量启用成功' : '批量禁用成功', success: true);
      setState(_selected.clear);
      _loadCards(reset: true);
    } on ApiException {
      // ApiClient 已弹出服务端真实原因（如“您没有禁用权限”）
    } catch (_) {
      showToast('操作失败');
    }
  }

  Future<void> _batchUnbind() async {
    try {
      await Api.agentSingleUnbind({
        'marks': _selected.join(','),
        'appId': int.parse(_appId),
      });
      showToast('批量解绑成功', success: true);
      setState(_selected.clear);
      _loadCards(reset: true);
    } on ApiException {
      // ApiClient 已弹出服务端真实原因（如“您没有禁用权限”）
    } catch (_) {
      showToast('操作失败');
    }
  }

  Future<void> _batchDelete() async {
    try {
      await Api.agentSingleDelete({
        'marks': _selected.join(','),
        'appId': int.parse(_appId),
      });
      showToast('批量删除成功', success: true);
      setState(_selected.clear);
      _loadCards(reset: true);
    } on ApiException {
      // ApiClient 已弹出服务端真实原因
    } catch (_) {
      showToast('批量删除失败');
    }
  }

  // ========== UI ==========

  @override
  Widget build(BuildContext context) {
    if (widget.fixedAppId == null || widget.fixedAppId!.isEmpty) {
      return _buildAppListPage();
    }
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: const GlassNavBar(title: '单码应用'),
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
            children: [
              if (widget.fixedAppId == null)
                AgentAppSelector(
                  appType: '0',
                  selectedAppId: _appId.isEmpty ? null : _appId,
                  selectedAppName: _appName,
                  onSelected: _onAppSelected,
                )
              else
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
              Expanded(child: _buildList()),
              // 批量操作条/底部操作栏固定在页面底部
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: _selected.isNotEmpty
                    ? _buildBatchBar()
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildList() {
    if (_appId.isEmpty) {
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
        padding: const EdgeInsets.only(top: 6, bottom: 16),
        children: [
          _buildListHeader(),
          if (_loading && _cards.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                  child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_cards.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text('暂无卡密数据',
                    style:
                        TextStyle(fontSize: 13, color: AppColors.textLight)),
              ),
            )
          else ...[
            for (final card in _cards) _buildCardItem(card),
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
            const SizedBox(height: 8),
          ],
          if (_total > 0) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildPagination(),
            ),
          ],
        ],
      ),
    );
  }

  /// 代理端单码应用卡片列表：点击「卡密列表」进入该应用的卡密列表页
  Widget _buildAppListPage() {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: const GlassNavBar(title: '单码应用'),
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
                          controller: _appSearchCtrl, label: '搜索应用名称'),
                      Expanded(
                        child: _filteredApps.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: const [
                                  SizedBox(height: 160),
                                  Center(
                                    child: Text('暂无单码应用',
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
                                          color: AppColors.info
                                              .withOpacity(0.10),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                        ),
                                        child: const Icon(Icons.apps,
                                            color: AppColors.info, size: 24),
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
                                                _tag('单码应用',
                                                    AppColors.info),
                                                const SizedBox(width: 5),
                                                _tag(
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
                                            : () => _generateForApp(id, name),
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
                                              : () => Navigator.of(context)
                                                  .push(MaterialPageRoute(
                                            builder: (_) => AgentSinglePage(
                                              fixedAppId: id,
                                              fixedAppName: name,
                                            ),
                                          )),
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(0, 38),
                                            foregroundColor: AppColors.info,
                                            side: BorderSide(
                                                color: AppColors.info
                                                    .withOpacity(0.4)),
                                          ),
                                          child: const Text('卡密列表',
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
                                                    isMember: false,
                                                  ),
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(0, 38),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 4),
                                            foregroundColor: AppColors.info,
                                            side: BorderSide(
                                                color: AppColors.info
                                                    .withOpacity(0.4)),
                                          ),
                                          child: const Text('导出卡密',
                                              style: TextStyle(fontSize: 11)),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: id.isEmpty
                                              ? null
                                              : () => Navigator.of(context)
                                                  .push(MaterialPageRoute(
                                            builder: (_) =>
                                                const CardImportPage(),
                                            settings: RouteSettings(
                                              arguments: {
                                                'agent': true,
                                                'app': {
                                                  'id': int.tryParse(id) ?? id,
                                                  'appId': id,
                                                  'name': name,
                                                  'type': 0,
                                                  'money': app['money'] ?? '0',
                                                },
                                              },
                                            ),
                                          )),
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(0, 38),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 4),
                                            foregroundColor: AppColors.primary,
                                            side: BorderSide(
                                                color: AppColors.primary
                                                    .withOpacity(0.4)),
                                          ),
                                          child: const Text('导入卡密',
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

  Widget _tag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(text, style: TextStyle(fontSize: 10, color: color)),
    );
  }

  /// 单码价格卡：各类型单价 + 我的余额
  Widget _buildPriceCard() {
    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(14),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '单码价格',
                style: TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Text(
                '我的余额：¥${fmtMoney(_price['myselfMoney'])}',
                style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_priceLoading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(8),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _priceKeys.length; i++)
                  _priceChip(
                      kCardTypeLabels[i] ?? '类型$i', _price[_priceKeys[i]]),
              ],
            ),
        ],
      ),
    );
  }

  Widget _priceChip(String label, dynamic value) {
    final price = double.tryParse('${value ?? 0}') ?? 0;
    final disabled = price <= 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: disabled
            ? AppColors.textLight.withOpacity(0.10)
            : AppColors.primary.withOpacity(0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        disabled ? '$label 禁售' : '$label ¥${fmtMoney(value)}',
        style: TextStyle(
            fontSize: 12,
            color: disabled ? AppColors.textLight : AppColors.textMain),
      ),
    );
  }

  Widget _buildListHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '卡密列表',
                style: TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Text(
                _selected.isEmpty ? '共 $_total 条' : '已选 ${_selected.length} 条',
                style: const TextStyle(fontSize: 12, color: AppColors.textLight),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 搜索框 + 搜索按键（与开发者端一致）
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
          // 筛选：卡密类型 + 卡密状态（与网页端一致）
          Row(
            children: [
              Expanded(
                child: _filterDropdown(
                  value: _cardType,
                  items: kCardTypeOptions,
                  onChanged: (v) {
                    if (v == null || v == _cardType) return;
                    _cardType = v;
                    _onFilterChanged();
                  },
                ),
              ),
              const SizedBox(width: 8),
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
    final allChecked = _selected.length == _cards.length && _cards.isNotEmpty;
    return Row(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _cards.isEmpty ? null : _toggleSelectAll,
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
              ? '本页共 ${_cards.length} 条'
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

  /// 悬浮批量操作条：选中卡密后悬浮在底部取代「添加卡密/导入自定义」栏，
  /// 卡密拉到列表底部也能直接操作，不用再滚回顶部
  Widget _buildBatchBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withOpacity(0.3)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.14),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 8,
        children: [
          Text(
            '已选 ${_selected.length} 项',
            style: const TextStyle(
                fontSize: 12, color: AppColors.textMain, fontWeight: FontWeight.w600),
          ),
          _batchBtn('启用', () => _batchDisable(0)),
          _batchBtn('禁用', () => _batchDisable(1)),
          _batchBtn('解绑', _batchUnbind),
          if (_canAdjustTime)
            _batchBtn(_adjustingTime ? '处理中' : '增减时间', _adjustTime),
          _batchBtn('删除', _batchDelete, danger: true),
          _batchBtn('取消', () => setState(_selected.clear)),
        ],
      ),
    );
  }

  // ========== 分页（与开发者端卡密列表一致） ==========

  void _scrollToTop() {
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.animateTo(0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut);
    }
  }

  void _goToFirstPage() {
    if (_current != 1) {
      setState(() => _current = 1);
      _loadCards();
    }
  }

  void _goToPrevPage() {
    if (_current > 1) {
      setState(() => _current--);
      _loadCards();
    }
  }

  void _goToNextPage() {
    if (_current < _totalPages) {
      setState(() => _current++);
      _loadCards();
    }
  }

  void _goToLastPage() {
    if (_current != _totalPages) {
      setState(() => _current = _totalPages);
      _loadCards();
    }
  }

  Widget _buildPagination() {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      radius: 12,
      shadow: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('$_pagesSize条/页',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSub)),
              const SizedBox(width: 16),
              Text('共 $_total 条',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSub)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _pageBtn('首页', _current == 1, _goToFirstPage),
              const SizedBox(width: 6),
              _pageBtn('上一页', _current == 1, _goToPrevPage),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  '$_current/$_totalPages',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              _pageBtn('下一页', _current >= _totalPages, _goToNextPage),
              const SizedBox(width: 6),
              _pageBtn('尾页', _current >= _totalPages, _goToLastPage),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pageBtn(String text, bool disabled, VoidCallback onTap) {
    return GestureDetector(
      onTap: disabled ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: disabled
              ? Colors.white.withOpacity(0.18)
              : Colors.white.withOpacity(0.42),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: Colors.white.withOpacity(disabled ? 0.25 : 0.7),
          ),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            color: disabled ? const Color(0xFFC0C4CC) : AppColors.textMain,
          ),
        ),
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

  /// 是否已过期：endTime 非空且早于当前时间
  bool _isExpired(Map<String, dynamic> card) {
    final raw = (card['endTime'] ?? '').toString();
    if (raw.isEmpty) return false;
    final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (parsed == null) return false;
    return parsed.isBefore(DateTime.now());
  }

  /// 到期时间 + 倒计时（与开发者端卡密列表一致）
  String _endTimeWithCountdown(dynamic endTime) {
    final raw = (endTime ?? '').toString();
    if (raw.isEmpty) return '未使用';
    final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (parsed == null) return raw;
    try {
      final remain = parsed.difference(DateTime.now());
      if (remain.isNegative) return '$raw（已到期）';
      final days = remain.inDays;
      final hours = remain.inHours % 24;
      if (days > 0) return '$raw（剩 $days 天 $hours 小时）';
      final mins = remain.inMinutes % 60;
      final hours2 = remain.inHours;
      if (hours2 > 0) return '$raw（剩 $hours2 小时 $mins 分）';
      return '$raw（剩 ${remain.inSeconds} 秒）';
    } catch (_) {
      return raw;
    }
  }

  /// 卡片副标题摘要（与开发者端一致：状态 · 备注 · 设备码）
  String _rowSubtitle(Map<String, dynamic> card) {
    final mark = (card['mark'] ?? '').toString().trim();
    final status = (card['isDisable'] ?? 0) == 0 ? '正常' : '禁用';
    final mac = (card['mac'] ?? '').toString().trim();
    final parts = <String>['状态:$status'];
    if (mark.isNotEmpty) parts.add('备注:$mark');
    if (mac.isNotEmpty) parts.add('设备码:$mac');
    return parts.join(' · ');
  }

  /// 单个卡密卡片（与开发者端卡密列表同款式：卡号 + 摘要行 + 类型标签 + 行内操作,
  /// 详情统一收进展开区行式展示）
  Widget _buildCardItem(Map<String, dynamic> card) {
    final id = (card['id'] ?? '').toString();
    final isSelected = _selected.contains(id);
    final expanded = _expandedCards.contains(id);
    final expired = _isExpired(card);
    final isDisable = (card['isDisable'] ?? 0) == 1;
    final type = int.tryParse((card['type'] ?? -1).toString()) ?? -1;
    final dotColor = expired
        ? const Color(0xFFE53935)
        : (isSelected ? AppColors.info : AppColors.textLight);
    final cardText = (card['card'] ?? '').toString();
    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: EdgeInsets.zero,
      radius: 12,
      child: Column(
        children: [
          InkWell(
            onTap: () => _toggleSelect(id),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Row(
                children: [
                  Icon(
                    isSelected
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: isSelected ? AppColors.info : AppColors.textLight,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: dotColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                cardText,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: expired
                                      ? const Color(0xFFE53935)
                                      : AppColors.textMain,
                                  fontWeight: (expired || isSelected)
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _rowSubtitle(card),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: expired
                          ? const Color(0xFFFFEBEE)
                          : AppColors.tagBlueBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      expired ? '已过期' : (kCardTypeLabels[type] ?? '未知类型'),
                      style: TextStyle(
                        fontSize: 12,
                        color: expired
                            ? const Color(0xFFE53935)
                            : AppColors.info,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: '复制卡密',
                    icon: const Icon(Icons.copy,
                        size: 18, color: AppColors.textLight),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: cardText));
                      if (mounted) showToast('卡密已复制', success: true);
                    },
                  ),
                  IconButton(
                    tooltip: '删除',
                    icon: const Icon(Icons.delete_outline,
                        size: 20, color: AppColors.textLight),
                    onPressed: () => _deleteOne(card),
                  ),
                  InkWell(
                    onTap: () => setState(() {
                      if (expanded) {
                        _expandedCards.remove(id);
                      } else {
                        _expandedCards.add(id);
                      }
                    }),
                    child: Icon(
                      expanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 20,
                      color: AppColors.textLight,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: const BoxDecoration(
                color: Color(0xFFFAFAFA),
                border:
                    Border(top: BorderSide(color: AppColors.borderLight)),
              ),
              child: Column(
                children: [
                  _meta('卡密状态',
                      expired ? '已过期' : (isDisable ? '禁用中' : '正常')),
                  _meta('卡密类型', kCardTypeLabels[type] ?? '未知类型'),
                  _meta('卡密备注',
                      (card['mark'] ?? '').toString().isEmpty
                          ? '无'
                          : card['mark'].toString()),
                  _meta('绑定设备',
                      (card['mac'] ?? '').toString().isEmpty
                          ? '未绑定'
                          : card['mac'].toString()),
                  _meta('IP',
                      (card['ip'] ?? '').toString().isEmpty
                          ? '未登录'
                          : card['ip'].toString()),
                  _meta('创建时间', card['createTime']),
                  _meta('使用时间',
                      (card['fromTime'] ?? card['useTime'] ?? '')
                              .toString()
                              .isEmpty
                          ? '未使用'
                          : (card['fromTime'] ?? card['useTime']).toString()),
                  _meta('最后登录',
                      (card['lastLoginTime'] ?? '').toString().isEmpty
                          ? '未登录'
                          : card['lastLoginTime'].toString()),
                  _meta('到期时间', _endTimeWithCountdown(card['endTime'])),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _meta(String label, dynamic value) {
    final s = value == null || '$value'.isEmpty || '$value' == 'null'
        ? '--'
        : '$value';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Semantics(label: '$label：$s', child: ExcludeSemantics(child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 84, child: Text(label, style: const TextStyle(fontSize: 14, color: AppColors.textSub))),
          const SizedBox(width: 10),
          Expanded(child: Text(s, style: const TextStyle(fontSize: 14, color: AppColors.textMain, height: 1.5))),
        ],
      ))),
    );
  }

  Widget _buildBottomBar() {
    return Row(
      children: [
        Expanded(
          child: GradientButton(
            text: '添加卡密',
            height: 44,
            fontSize: 14,
            onPressed: _showAddDialog,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GradientButton(
            text: '导入自定义',
            height: 44,
            fontSize: 14,
            gradient: AppColors.vipGradient,
            onPressed: _showImportDialog,
          ),
        ),
      ],
    );
  }
}

/// 添加卡密对话框：keyType / keyUnit / keyComposition / keyLength / keyCount / keyPrefix / keyMark / keySuffix
/// 与网页端 AncAddCardAgent 组件字段一致
/// 导入自定义卡密对话框：输入 cards / cardSplit
class _ImportCardDialog extends StatefulWidget {
  const _ImportCardDialog();

  @override
  State<_ImportCardDialog> createState() => _ImportCardDialogState();
}

class _ImportCardDialogState extends State<_ImportCardDialog> {
  // cardSplit 数字：0=分号 ;  1=竖线 |  2=换行  3=空格（与网页端后端一致）
  static const List<Map<String, dynamic>> _splits = [
    {'value': 0, 'label': '分号 ;'},
    {'value': 1, 'label': '竖线 |'},
    {'value': 2, 'label': '一行一个'},
    {'value': 3, 'label': '一个空格'},
  ];

  final _cardsCtrl = TextEditingController();
  int _cardSplit = 0;

  @override
  void dispose() {
    _cardsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('导入自定义卡密'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _cardsCtrl,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: '卡密内容',
              hintText: '多个卡密用分隔符隔开',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _cardSplit,
            isExpanded: true,
            decoration:
                const InputDecoration(labelText: '分隔符', isDense: true),
            items: _splits
                .map((o) => DropdownMenuItem(
                      value: o['value'] as int,
                      child: Text(o['label'] as String),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _cardSplit = v ?? 0),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
          onPressed: () => Navigator.of(context).pop({
            'cards': _cardsCtrl.text.trim(),
            'cardSplit': _cardSplit,
          }),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
