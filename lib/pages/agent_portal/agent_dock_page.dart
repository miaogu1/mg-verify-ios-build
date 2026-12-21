import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import '../../widgets/gradient_button.dart';
import 'agent_common.dart';

/// 代理端对接大厅（对应网页端 /agt/hall/dock）
///
/// 仓库列表：GET /agent/repository/list
///  - 入参 current / pagesSize，返回 data.records 数组，
///    每条含 repository 对象（id/name/remark/logo/createTime/recommend）与
///    appCount（应用数）/ proxyCount（已代理数）。
///  - ListView 分页：ScrollController 触底加载，current 递增。
///
/// 点击仓库进入详情页（AgentRepositoryDetailPage）：
///  - GET /agent/repository/{id}/detail 返回 data.repository + data.goods
///  - 每个 good 含 id/appId/appName/agentBuyMoney/autoReview/remark/status，
///    status：0=未代理 1=等待审核 2=未通过 3=已代理
///  - 「申请代理」：POST /agent/repository/proxy/single/{goodId}，成功后刷新
class AgentDockPage extends StatefulWidget {
  const AgentDockPage({super.key});

  @override
  State<AgentDockPage> createState() => _AgentDockPageState();
}

class _AgentDockPageState extends State<AgentDockPage> {
  final ScrollController _scrollController = ScrollController();
  final List<Map<String, dynamic>> _records = [];
  int _current = 1;
  static const int _pageSize = 12;
  bool _loading = false;
  bool _hasMore = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// 触底加载更多
  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      _loadMore();
    }
  }

  /// 首次加载 / 下拉刷新
  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final res = await Api.agentRepositoryList(
          {'current': 1, 'pagesSize': _pageSize});
      if (!mounted) return;
      final records = _extractRecords(res);
      setState(() {
        _records
          ..clear()
          ..addAll(records);
        _current = 1;
        _hasMore = records.length >= _pageSize;
      });
    } catch (_) {
      if (mounted) setState(() => _hasMore = false);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 触底分页加载（current 递增）
  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    setState(() => _loading = true);
    try {
      final next = _current + 1;
      final res = await Api.agentRepositoryList(
          {'current': next, 'pagesSize': _pageSize});
      if (!mounted) return;
      final records = _extractRecords(res);
      setState(() {
        _records.addAll(records);
        _current = next;
        _hasMore = records.length >= _pageSize;
      });
    } catch (_) {
      if (mounted) setState(() => _hasMore = false);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 从响应中提取 records 数组
  List<Map<String, dynamic>> _extractRecords(Map<String, dynamic> res) {
    final data = res['data'];
    if (data is Map && data['records'] is List) {
      return (data['records'] as List)
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
    return [];
  }

  /// 取 record 内的 repository 对象
  Map<String, dynamic> _repository(Map<String, dynamic> record) {
    final repo = record['repository'];
    if (repo is Map) return repo.cast<String, dynamic>();
    return {};
  }

  /// 安全读取字符串字段（空值回退）
  String _str(Map<String, dynamic> map, List<String> keys,
      [String fallback = '']) {
    for (final k in keys) {
      final v = map[k];
      if (v != null && '$v'.isNotEmpty && '$v' != 'null') return '$v';
    }
    return fallback;
  }

  /// 打开仓库详情页
  void _openDetail(Map<String, dynamic> record) {
    final repo = _repository(record);
    final id = repo['id'];
    if (id == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            AgentRepositoryDetailPage(repositoryId: id, initial: repo),
      ),
    );
  }

  /// 仓库卡片
  Widget _buildItemCard(Map<String, dynamic> record, int index) {
    final repo = _repository(record);
    final name = _str(repo, ['name']);
    final remark = _str(repo, ['remark']);
    final logo = AppConstants.resolveFileUrl(_str(repo, ['logo', 'icon', 'img']));
    final appCount = fmtNum(record['appCount']);
    final proxyCount = fmtNum(record['proxyCount']);

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      radius: 14,
      onTap: () => _openDetail(record),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 仓库 Logo：有图片显示图片，否则占位图标
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: logo.isEmpty ? AppColors.primaryGradient : null,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: logo.isEmpty
                      ? const Icon(Icons.storefront_outlined,
                          color: Colors.white, size: 28)
                      : Image.network(
                          logo,
                          width: 52,
                          height: 52,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            decoration: BoxDecoration(
                              gradient: AppColors.primaryGradient,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(Icons.storefront_outlined,
                                color: Colors.white, size: 28),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? '未命名仓库' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textMain),
                    ),
                    if (remark.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        remark,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSub,
                            height: 1.4),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _statItem(Icons.apps_outlined, '应用 $appCount', AppColors.primary),
              const SizedBox(width: 16),
              _statItem(
                  Icons.people_outline, '已代理 $proxyCount', AppColors.accentGreen),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statItem(IconData icon, String text, Color color) {
    return Row(
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 4),
        Text(text,
            style: const TextStyle(fontSize: 12, color: AppColors.textSub)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: const GlassNavBar(title: '对接大厅'),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _load,
            child: _records.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 160),
                      if (_loading)
                        Center(
                          child: CircularProgressIndicator(
                              color: AppColors.primary),
                        )
                      else
                        const Column(
                          children: [
                            Icon(Icons.store_mall_directory_outlined,
                                size: 56, color: AppColors.textLight),
                            SizedBox(height: 12),
                            Text('暂无仓库',
                                style: TextStyle(
                                    fontSize: 14, color: AppColors.textLight)),
                          ],
                        ),
                    ],
                  )
                : ListView.builder(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    itemCount: _records.length + (_hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index >= _records.length) {
                        return Padding(
                          padding: const EdgeInsets.all(12),
                          child: Center(
                            child: _loading
                                ? SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.primary),
                                  )
                                : const Text('没有更多了',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textLight)),
                          ),
                        );
                      }
                      return _buildItemCard(_records[index], index);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// 仓库详情 / 申请代理页（对应网页端 /agt/hall/dock_detail）
///
/// GET /agent/repository/{id}/detail 返回 data.repository（仓库信息）+
/// data.goods（仓库内应用数组），每个 good 字段：
///   id / appId / appName / agentBuyMoney（代理价格，>0 付费）/
///   autoReview（2=自动审核）/ remark / status（0未代理 1等待审核 2未通过 3已代理）
///
/// 「申请代理」：POST /agent/repository/proxy/single/{goodId}
///   付费应用需余额充足（agentBuyMoney），审核通过后扣款。
class AgentRepositoryDetailPage extends StatefulWidget {
  final dynamic repositoryId;
  final Map<String, dynamic>? initial;

  const AgentRepositoryDetailPage({
    super.key,
    required this.repositoryId,
    this.initial,
  });

  @override
  State<AgentRepositoryDetailPage> createState() =>
      _AgentRepositoryDetailPageState();
}

class _AgentRepositoryDetailPageState extends State<AgentRepositoryDetailPage> {
  Map<String, dynamic> _repo = {};
  List<Map<String, dynamic>> _goods = [];
  bool _loading = true;
  String? _applyingGoodId;

  @override
  void initState() {
    super.initState();
    _repo = Map<String, dynamic>.from(widget.initial ?? {});
    _load();
  }

  /// 加载仓库详情 + 应用商品
  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Api.agentRepositoryDetail('${widget.repositoryId}');
      if (!mounted) return;
      final data = res['data'];
      if (data is Map) {
        final map = data.cast<String, dynamic>();
        setState(() {
          if (map['repository'] is Map) {
            _repo = (map['repository'] as Map).cast<String, dynamic>();
          }
          if (map['goods'] is List) {
            _goods = (map['goods'] as List)
                .whereType<Map>()
                .map((e) => e.cast<String, dynamic>())
                .toList();
          }
        });
      }
    } catch (_) {
      // 详情加载失败不阻塞，保留传入的初始数据
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 申请代理应用
  Future<void> _apply(Map<String, dynamic> good) async {
    final id = good['id'];
    if (id == null || _applyingGoodId != null) return;
    setState(() => _applyingGoodId = '$id');
    try {
      final res = await Api.agentRepositoryProxy('$id');
      if (!mounted) return;
      if (res['code'] == 1) {
        showToast('申请成功', success: true);
        await _load();
      } else {
        showToast(res['msg']?.toString() ?? '申请失败');
      }
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '申请失败');
    } finally {
      if (mounted) setState(() => _applyingGoodId = null);
    }
  }

  /// 安全读取字符串字段（空值回退）
  String _str(Map<String, dynamic> map, List<String> keys,
      [String fallback = '']) {
    for (final k in keys) {
      final v = map[k];
      if (v != null && '$v'.isNotEmpty && '$v' != 'null') return '$v';
    }
    return fallback;
  }

  /// 应用状态标签（0可申请 1等待审核 2未通过 3已代理）
  (String, Color)? _statusTag(int status) {
    switch (status) {
      case 0:
        return ('可申请', AppColors.primary);
      case 1:
        return ('等待审核', AppColors.warning);
      case 2:
        return ('未通过', AppColors.danger);
      case 3:
        return ('已代理', AppColors.success);
      default:
        return null;
    }
  }

  /// 应用商品卡片
  Widget _buildGoodsCard(Map<String, dynamic> good) {
    final appName = _str(good, ['appName', 'name', 'title']);
    final remark = _str(good, ['remark', 'desc', 'description']);
    final status = int.tryParse('${good['status'] ?? 0}') ?? 0;
    final tag = _statusTag(status);
    final money = double.tryParse('${good['agentBuyMoney'] ?? 0}') ?? 0;
    final autoReview = int.tryParse('${good['autoReview'] ?? 0}') ?? 0;
    final applying = _applyingGoodId == '${good['id']}';

    return GlassCard(
      padding: const EdgeInsets.all(14),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  appName.isEmpty ? '未命名应用' : appName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textMain),
                ),
              ),
              if (tag != null) StatusTag(tag.$1, color: tag.$2),
            ],
          ),
          if (remark.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              remark,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 13, color: AppColors.textSub, height: 1.4),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                money > 0 ? '代理价 ¥${fmtMoney(money)}' : '免费',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: money > 0 ? AppColors.danger : AppColors.success,
                ),
              ),
              const SizedBox(width: 12),
              if (autoReview == 2)
                const StatusTag('自动审核', color: AppColors.accentGreen),
            ],
          ),
          if (status == 0) ...[
            const SizedBox(height: 12),
            GradientButton(
              text: '申请代理',
              height: 40,
              fontSize: 14,
              loading: applying,
              onPressed: applying ? null : () => _apply(good),
            ),
          ],
        ],
      ),
    );
  }

  /// 仓库信息头部卡片
  Widget _buildHeader() {
    final name = _str(_repo, ['name']);
    final remark = _str(_repo, ['remark']);
    final createTime = _str(_repo, ['createTime']);
    final logo =
        AppConstants.resolveFileUrl(_str(_repo, ['logo', 'icon', 'img']));

    return GlassCard(
      padding: const EdgeInsets.all(16),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // 仓库 Logo：有图片显示图片，否则占位图标
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: logo.isEmpty ? AppColors.primaryGradient : null,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: logo.isEmpty
                      ? const Icon(Icons.storefront_outlined,
                          color: Colors.white, size: 28)
                      : Image.network(
                          logo,
                          width: 52,
                          height: 52,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            decoration: BoxDecoration(
                              gradient: AppColors.primaryGradient,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(Icons.storefront_outlined,
                                color: Colors.white, size: 28),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? '未命名仓库' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textMain),
                    ),
                    if (createTime.isNotEmpty)
                      Text(createTime,
                          style: const TextStyle(
                              fontSize: 11, color: AppColors.textLight)),
                  ],
                ),
              ),
            ],
          ),
          if (remark.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(remark,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textSub, height: 1.4)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: const GlassNavBar(title: '仓库详情'),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                _buildHeader(),
                const SizedBox(height: 16),
                Text(
                  '仓库应用 ${_goods.length}',
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textMain),
                ),
                const SizedBox(height: 10),
                if (_loading && _goods.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 60),
                    child: Center(
                      child: CircularProgressIndicator(
                          color: AppColors.primary),
                    ),
                  )
                else if (_goods.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 60),
                    child: Column(
                      children: [
                        Icon(Icons.inbox_outlined,
                            size: 56, color: AppColors.textLight),
                        SizedBox(height: 12),
                        Text('该仓库暂无应用',
                            style: TextStyle(
                                fontSize: 14, color: AppColors.textLight)),
                      ],
                    ),
                  )
                else
                  ..._goods.map((g) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _buildGoodsCard(g),
                      )),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
