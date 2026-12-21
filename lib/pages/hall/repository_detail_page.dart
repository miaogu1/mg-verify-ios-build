import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 仓库详情 / 应用管理页（对应 web 端 /dev/hall/repository_details?id=）
///
/// 已抓包确认的真实接口与数据模型：
///  - 仓库详情：GET /repository/{id}
///     返回 data：{id, devId, name, createTime, remark, logo, recommend,
///                 sort, review(0等待/1未通过/2已通过), status(1隐藏/2显示)}
///  - 仓库应用列表：GET /repository/{id}/goods?current=&pagesSize=
///     返回顶层 {code,msg,count,list}，list 为商品数组，商品字段：
///     {id, repositoryId, devId, status(1隐藏/2显示), remark, agentBuyMoney,
///      createTime, appId, sort, autoReview(1手动/2自动), parentId, appName}
///  - 添加应用：POST /repository/goods/add
///     入参 repositoryId / appId / agentBuyMoney / remark / status /
///          autoReview / parentId(可选) / sort
///  - 更新应用：PUT /repository/goods/update（同上 + id）
///  - 删除应用：DELETE /repository/goods/{id}
///  - 应用选择器：GET /app/all（data.data 数组，含 id/name/appKey）
///  - 上级代理：GET /repository/goods/proxied-agents?appId=（data 数组）
class RepositoryDetailPage extends StatefulWidget {
  final dynamic repositoryId;
  final Map<String, dynamic>? initial;

  const RepositoryDetailPage({
    super.key,
    required this.repositoryId,
    this.initial,
  });

  @override
  State<RepositoryDetailPage> createState() => _RepositoryDetailPageState();
}

class _RepositoryDetailPageState extends State<RepositoryDetailPage> {
  bool _loading = false;
  bool _loadingGoods = false;

  // 仓库详情
  Map<String, dynamic> _repo = {};

  // 应用（商品）列表
  List<Map<String, dynamic>> _goods = [];
  int _current = 1;
  final int _pageSize = 20;
  int _total = 0;
  bool _hasMore = true;

  // 搜索
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchKw = '';

  @override
  void initState() {
    super.initState();
    _repo = Map<String, dynamic>.from(widget.initial ?? {});
    _loadDetail();
    _loadGoods(1);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _str(Map<String, dynamic> map, List<String> keys, [String fallback = '']) {
    for (final k in keys) {
      final v = map[k];
      if (v != null && '$v'.isNotEmpty && '$v' != 'null') return '$v';
    }
    return fallback;
  }

  /// 加载仓库详情
  Future<void> _loadDetail() async {
    try {
      final res = await Api.getRepositoryDetail(widget.repositoryId);
      if (mounted && res['data'] is Map) {
        setState(() {
          _repo = (res['data'] as Map).cast<String, dynamic>();
        });
      }
    } catch (_) {
      // 详情加载失败不阻塞，保留传入的初始数据
    }
  }

  /// 加载应用列表
  Future<void> _loadGoods(int page) async {
    if (_loadingGoods) return;
    setState(() => _loadingGoods = true);
    try {
      final data = <String, dynamic>{
        'current': page,
        'pagesSize': _pageSize,
        if (_searchKw.isNotEmpty) 'keyword': _searchKw,
      };
      final res = await Api.getRepositoryGoods(widget.repositoryId, data);
      if (!mounted) return;
      final items = _extractGoodsList(res);
      final total = int.tryParse('${res['count'] ?? res['total'] ?? 0}') ?? 0;
      setState(() {
        if (page <= 1) {
          _goods = items;
        } else {
          _goods.addAll(items);
        }
        _current = page;
        _total = (total > 0 ? total : _goods.length);
        _hasMore = _goods.length < _total;
      });
    } catch (_) {
      if (mounted) setState(() => _hasMore = false);
    } finally {
      if (mounted) setState(() => _loadingGoods = false);
    }
  }

  /// 提取商品列表数组（返回顶层 list / data.list / data.data / data 数组）
  List<Map<String, dynamic>> _extractGoodsList(Map<String, dynamic> res) {
    if (res['list'] is List) {
      return (res['list'] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    final data = res['data'];
    if (data is Map) {
      if (data['list'] is List) {
        return (data['list'] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      }
      if (data['data'] is List) {
        return (data['data'] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      }
      if (data['records'] is List) {
        return (data['records'] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      }
    }
    if (data is List) {
      return data.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    return [];
  }

  /// 仓库显示状态（status：1隐藏 2显示）
  (String, Color)? _repoStatus() {
    final raw = _repo['status'];
    if (raw == null) return null;
    final s = int.tryParse('$raw') ?? -1;
    switch (s) {
      case 1:
        return ('隐藏中', AppColors.textLight);
      case 2:
        return ('显示中', AppColors.success);
      default:
        return null;
    }
  }

  /// 仓库审核状态（review：0等待 1未通过 2已通过）
  (String, Color)? _repoReview() {
    final raw = _repo['review'];
    if (raw == null) return null;
    final s = int.tryParse('$raw') ?? -1;
    switch (s) {
      case 0:
        return ('待审核', const Color(0xFFE6A23C));
      case 1:
        return ('未通过', AppColors.danger);
      case 2:
        return ('已审核', AppColors.success);
      default:
        return null;
    }
  }

  /// 商品显示状态（status：1隐藏 2显示）
  (String, Color)? _goodsStatus(Map<String, dynamic> item) {
    final raw = item['status'];
    if (raw == null) return null;
    final s = int.tryParse('$raw') ?? -1;
    switch (s) {
      case 1:
        return ('隐藏', AppColors.textLight);
      case 2:
        return ('显示', AppColors.success);
      default:
        return null;
    }
  }

  /// 商品自动审核（autoReview：1手动 2自动）
  (String, Color)? _goodsAutoReview(Map<String, dynamic> item) {
    final raw = item['autoReview'];
    if (raw == null) return null;
    final s = int.tryParse('$raw') ?? -1;
    switch (s) {
      case 1:
        return ('手动审核', AppColors.info);
      case 2:
        return ('自动审核', AppColors.accentGreen);
      default:
        return null;
    }
  }

  Widget _badge((String, Color) label) {
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: label.$2.withOpacity(0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: label.$2.withOpacity(0.6), width: 0.6),
      ),
      child: Text(label.$1, style: TextStyle(fontSize: 11, color: label.$2)),
    );
  }

  Widget _actionBtn(IconData icon, String label, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 13, color: color)),
          ],
        ),
      ),
    );
  }

  /// 编辑仓库（名称 / 介绍 / 排序 / 显示状态）
  Future<void> _editRepo() async {
    final nameCtrl = TextEditingController(text: _str(_repo, ['name']));
    final remarkCtrl = TextEditingController(text: _str(_repo, ['remark']));
    final sortCtrl = TextEditingController(text: _str(_repo, ['sort'], '0'));
    final selectedStatus = await showDialog<int>(
      context: context,
      builder: (ctx) => _RepoInfoEditDialog(
        nameCtrl: nameCtrl,
        remarkCtrl: remarkCtrl,
        sortCtrl: sortCtrl,
        status: int.tryParse('${_repo['status'] ?? 2}') ?? 2,
      ),
    );
    if (selectedStatus == null || !mounted) return;
    final sort = int.tryParse(sortCtrl.text) ?? 0;
    final body = <String, dynamic>{
      'id': _repo['id'],
      'name': nameCtrl.text.trim(),
      'remark': remarkCtrl.text.trim(),
      'sort': sort,
      'status': selectedStatus,
    };
    try {
      setState(() => _loading = true);
      await Api.updateRepository(body);
      showToast('修改成功', success: true);
      await _loadDetail();
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '保存失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 删除仓库（二次确认）
  Future<void> _deleteRepo() async {
    final id = _repo['id'];
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFF7F8FB),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('删除仓库', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        content: Text(
          '确定要删除仓库「${_str(_repo, ['name']).isEmpty ? '未命名仓库' : _str(_repo, ['name'])}」吗？删除后无法恢复。',
          style: const TextStyle(fontSize: 14, color: AppColors.textSub),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      setState(() => _loading = true);
      await Api.deleteRepository(id);
      showToast('删除成功', success: true);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '删除失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 打开添加/编辑应用弹窗
  Future<void> _openGoodsEdit([Map<String, dynamic>? item]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => _GoodsEditDialog(
        repositoryId: widget.repositoryId,
        initial: item,
      ),
    );
    if (saved == true && mounted) {
      await _loadGoods(1);
      await _loadDetail();
    }
  }

  /// 删除应用（二次确认）
  Future<void> _deleteGoods(Map<String, dynamic> item) async {
    final id = item['id'];
    if (id == null) return;
    final name = _str(item, ['appName', 'name']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFF7F8FB),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('移除应用', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        content: Text(
          '确定从仓库移除应用「${name.isEmpty ? '未命名应用' : name}」吗？',
          style: const TextStyle(fontSize: 14, color: AppColors.textSub),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定移除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      setState(() => _loading = true);
      await Api.deleteRepositoryGoods(id);
      showToast('移除成功', success: true);
      await _loadGoods(1);
      await _loadDetail();
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '移除失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 仓库信息头部卡片
  Widget _buildHeader() {
    final status = _repoStatus();
    final review = _repoReview();
    final name = _str(_repo, ['name']);
    final id = _str(_repo, ['id']);
    final remark = _str(_repo, ['remark']);
    final sort = _str(_repo, ['sort'], '0');
    final createTime = _str(_repo, ['createTime']);
    final logo = AppConstants.resolveFileUrl(_str(_repo, ['logo', 'icon', 'img']));

    return GlassCard(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 14),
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
                    gradient: logo.isEmpty
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF5AC8FA), Color(0xFF007AFF)],
                          )
                        : null,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: logo.isEmpty
                      ? const Icon(Icons.storefront_outlined, color: Colors.white, size: 28)
                      : Image.network(
                          logo,
                          width: 52,
                          height: 52,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFF5AC8FA), Color(0xFF007AFF)],
                              ),
                              borderRadius: BorderRadius.all(Radius.circular(12)),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(Icons.storefront_outlined, color: Colors.white, size: 28),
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
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textMain),
                    ),
                    if (id.isNotEmpty)
                      Text('#$id', style: const TextStyle(fontSize: 13, color: AppColors.textLight)),
                  ],
                ),
              ),
            ],
          ),
          if (status != null || review != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (status != null) _badge(status),
                if (review != null) _badge(review),
              ],
            ),
          ],
          if (remark.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(remark, style: const TextStyle(fontSize: 13, color: AppColors.textSub, height: 1.4)),
          ],
          const SizedBox(height: 12),
          // 统计行：应用数量 / 排序 / 创建时间
          Row(
            children: [
              _statItem('$_total', '应用数量'),
              const SizedBox(width: 20),
              _statItem(sort, '排序优先级'),
              const Spacer(),
              if (createTime.isNotEmpty)
                Text(createTime, style: const TextStyle(fontSize: 11, color: AppColors.textLight)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _actionBtn(Icons.edit_outlined, '编辑仓库', AppColors.primary, _editRepo),
              const SizedBox(width: 10),
              _actionBtn(Icons.delete_outline, '删除', AppColors.danger, _deleteRepo),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statItem(String value, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textMain)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textLight)),
      ],
    );
  }

  /// 应用列表项
  Widget _buildGoodsItem(Map<String, dynamic> item, int index) {
    final appName = _str(item, ['appName', 'name', 'title']);
    final remark = _str(item, ['remark', 'desc', 'description']);
    final status = _goodsStatus(item);
    final autoReview = _goodsAutoReview(item);
    final appId = _str(item, ['appId', 'app_id']);
    final money = _str(item, ['agentBuyMoney', 'price'], '0');
    final sort = _str(item, ['sort'], '0');
    final createTime = _str(item, ['createTime']);

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      const Color(0xFF5AC8FA),
                      const Color(0xFF007AFF),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: const Icon(Icons.apps, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      appName.isEmpty ? '未命名应用' : appName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textMain),
                    ),
                    if (appId.isNotEmpty)
                      Text('应用ID：$appId', style: const TextStyle(fontSize: 11, color: AppColors.textLight)),
                  ],
                ),
              ),
              if (status != null) _badge(status),
            ],
          ),
          if (remark.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(remark, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: AppColors.textSub, height: 1.4)),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              if (autoReview != null)
                Text('审核：${autoReview.$1}',
                    style: TextStyle(fontSize: 12, color: autoReview.$2)),
              Text('代理价：$money', style: const TextStyle(fontSize: 12, color: AppColors.textSub)),
              Text('排序：$sort', style: const TextStyle(fontSize: 12, color: AppColors.textSub)),
              if (createTime.isNotEmpty)
                Text(createTime, style: const TextStyle(fontSize: 12, color: AppColors.textLight)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _actionBtn(Icons.edit_outlined, '编辑', AppColors.primary, () => _openGoodsEdit(item)),
              const SizedBox(width: 10),
              _actionBtn(Icons.delete_outline, '移除', AppColors.danger, () => _deleteGoods(item)),
            ],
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
        title: const Text('仓库详情'),
        actions: [
          IconButton(
            onPressed: () {
              _loadDetail();
              _loadGoods(1);
            },
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
          ),
        ],
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    await _loadDetail();
                    await _loadGoods(1);
                  },
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 100),
                    children: [
                      _buildHeader(),
                      // 应用管理标题 + 搜索 + 添加
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Row(
                          children: [
                            Text('应用管理 $_total',
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textMain)),
                            const Spacer(),
                            FilledButton.icon(
                              onPressed: () => _openGoodsEdit(),
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                minimumSize: const Size(0, 36),
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                                visualDensity: VisualDensity.compact,
                              ),
                              icon: const Icon(Icons.add, size: 18, color: Colors.white),
                              label: const Text('添加应用', style: TextStyle(fontSize: 13, color: Colors.white)),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: TextField(
                          controller: _searchCtrl,
                          style: const TextStyle(fontSize: 14),
                          onSubmitted: (v) {
                            _searchKw = v.trim();
                            _loadGoods(1);
                          },
                          decoration: InputDecoration(
                            hintText: '搜索应用名称...',
                            hintStyle: const TextStyle(fontSize: 13, color: AppColors.textLight),
                            prefixIcon: const Icon(Icons.search, size: 20),
                            suffixIcon: _searchCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      _searchKw = '';
                                      _loadGoods(1);
                                    },
                                  )
                                : null,
                            isDense: true,
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(vertical: 0),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: AppColors.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: AppColors.border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: AppColors.primary),
                            ),
                          ),
                        ),
                      ),
                      // 应用列表
                      if (_goods.isEmpty && !_loadingGoods)
                        Padding(
                          padding: const EdgeInsets.only(top: 60),
                          child: Column(
                            children: [
                              const Icon(Icons.inbox_outlined, size: 56, color: AppColors.textLight),
                              const SizedBox(height: 12),
                              const Text(
                                '该仓库还没有添加任何应用，点击上方「添加应用」开始添加',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 14, color: AppColors.textLight),
                              ),
                            ],
                          ),
                        )
                      else
                        ..._goods.asMap().entries.map((e) => Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              child: _buildGoodsItem(e.value, e.key),
                            )),
                      if (_hasMore && _goods.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Center(
                            child: _loadingGoods
                                ? const CircularProgressIndicator()
                                : TextButton(
                                    onPressed: () => _loadGoods(_current + 1),
                                    child: const Text('加载更多', style: TextStyle(fontSize: 13, color: AppColors.info)),
                                  ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_loading)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                color: Colors.black.withOpacity(0.05),
                alignment: Alignment.center,
                child: const CircularProgressIndicator(),
              ),
            ),
        ],
      ),
    );
  }
}

/// 仓库信息编辑弹窗（名称/介绍/排序）
class _RepoInfoEditDialog extends StatefulWidget {
  final TextEditingController nameCtrl;
  final TextEditingController remarkCtrl;
  final TextEditingController sortCtrl;
  final int status;

  const _RepoInfoEditDialog({
    required this.nameCtrl,
    required this.remarkCtrl,
    required this.sortCtrl,
    required this.status,
  });

  @override
  State<_RepoInfoEditDialog> createState() => _RepoInfoEditDialogState();
}

class _RepoInfoEditDialogState extends State<_RepoInfoEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late int _status;

  @override
  void initState() {
    super.initState();
    _status = widget.status;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('编辑仓库',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
                const SizedBox(height: 18),
                TextFormField(
                  controller: widget.nameCtrl,
                  decoration: const InputDecoration(
                    labelText: '仓库名称',
                    hintText: '请输入仓库名称',
                    prefixIcon: Icon(Icons.store_outlined),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? '请输入仓库名称' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: widget.remarkCtrl,
                  decoration: const InputDecoration(
                    labelText: '仓库介绍',
                    hintText: '请输入仓库介绍（可选）',
                    prefixIcon: Icon(Icons.description_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: widget.sortCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '排序值',
                    hintText: '数字越小越靠前',
                    prefixIcon: Icon(Icons.sort),
                  ),
                ),
                const SizedBox(height: 14),
                // 显示状态（对齐 web 端：status 1隐藏 2显示）
                const Text('显示状态', style: TextStyle(fontSize: 13, color: AppColors.textSub)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _statusRadio('隐藏', 1),
                    const SizedBox(width: 18),
                    _statusRadio('显示', 2),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                      onPressed: () {
                        if (_formKey.currentState!.validate()) {
                          Navigator.pop(context, _status);
                        }
                      },
                      child: const Text('保存', style: TextStyle(color: Colors.white)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 显示状态单选
  Widget _statusRadio(String label, int value) {
    return InkWell(
      onTap: () => setState(() => _status = value),
      borderRadius: BorderRadius.circular(6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _status == value ? Icons.radio_button_checked : Icons.radio_button_off,
            size: 18,
            color: _status == value ? AppColors.primary : AppColors.textLight,
          ),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  color: _status == value ? AppColors.textMain : AppColors.textSub)),
        ],
      ),
    );
  }
}

/// 添加/编辑应用弹窗（对齐 web 端「添加应用」表单）
/// 字段：应用选择 / 代理价格 / 商品描述(≤500) / 显示状态 / 自动审核 / 上级代理 / 排序
class _GoodsEditDialog extends StatefulWidget {
  final dynamic repositoryId;
  final Map<String, dynamic>? initial;

  const _GoodsEditDialog({required this.repositoryId, this.initial});

  @override
  State<_GoodsEditDialog> createState() => _GoodsEditDialogState();
}

class _GoodsEditDialogState extends State<_GoodsEditDialog> {
  final _formKey = GlobalKey<FormState>();

  bool _loadingApps = false;
  bool _loadingAgents = false;

  // 应用选择器数据
  List<Map<String, dynamic>> _apps = [];

  // 上级代理数据
  List<Map<String, dynamic>> _agents = [];

  // 表单值
  Map<String, dynamic>? _selectedApp;
  final _moneyCtrl = TextEditingController();
  final _remarkCtrl = TextEditingController();
  final _sortCtrl = TextEditingController();
  int _status = 2; // 1隐藏 2显示
  int _autoReview = 1; // 1手动 2自动
  Map<String, dynamic>? _selectedAgent;

  bool get _isEdit => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    if (init != null) {
      _moneyCtrl.text = '${init['agentBuyMoney'] ?? 0}';
      _remarkCtrl.text = '${init['remark'] ?? ''}';
      _sortCtrl.text = '${init['sort'] ?? 0}';
      _status = int.tryParse('${init['status'] ?? 2}') ?? 2;
      _autoReview = int.tryParse('${init['autoReview'] ?? 1}') ?? 1;
    } else {
      _sortCtrl.text = '0';
    }
    _loadApps();
  }

  @override
  void dispose() {
    _moneyCtrl.dispose();
    _remarkCtrl.dispose();
    _sortCtrl.dispose();
    super.dispose();
  }

  /// 加载可选应用（GET /app/all，data.data 数组）
  Future<void> _loadApps() async {
    setState(() => _loadingApps = true);
    try {
      final res = await Api.getAppList({'current': 1, 'pagesSize': 100});
      if (!mounted) return;
      final data = res['data'];
      List<Map<String, dynamic>> list = [];
      if (data is Map) {
        if (data['data'] is List) {
          list = (data['data'] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        } else if (data['list'] is List) {
          list = (data['list'] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        }
      } else if (data is List) {
        list = data.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      }
      setState(() {
        _apps = list;
        // 编辑模式：回填已选应用
        if (_isEdit) {
          final appId = '${widget.initial?['appId'] ?? ''}';
          if (appId.isNotEmpty) {
            _selectedApp = _apps.where((a) => '${a['id']}' == appId).firstOrNull;
          }
        }
      });
      // 编辑模式：加载上级代理
      if (_isEdit) {
        final appId = '${widget.initial?['appId'] ?? ''}';
        if (appId.isNotEmpty) _loadAgents(appId);
      }
    } catch (_) {
      // 应用列表加载失败不阻塞
    } finally {
      if (mounted) setState(() => _loadingApps = false);
    }
  }

  /// 加载已代理本应用的代理列表（GET /repository/goods/proxied-agents?appId=）
  Future<void> _loadAgents(String appId) async {
    setState(() => _loadingAgents = true);
    try {
      final res = await Api.getProxiedAgents(appId);
      if (!mounted) return;
      final data = res['data'];
      List<Map<String, dynamic>> list = [];
      if (data is List) {
        list = data.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      }
      setState(() {
        _agents = list;
        if (_isEdit) {
          final parentId = '${widget.initial?['parentId'] ?? ''}';
          if (parentId.isNotEmpty) {
            _selectedAgent = _agents.where((a) => '${a['id']}' == parentId).firstOrNull;
          }
        }
      });
    } catch (_) {
      // 忽略
    } finally {
      if (mounted) setState(() => _loadingAgents = false);
    }
  }

  String _appName(Map<String, dynamic> app) {
    return '${app['name'] ?? ''}'.trim().isEmpty
        ? '应用#${app['id']}'
        : '${app['name']}（ID:${app['id']}）';
  }

  String _agentName(Map<String, dynamic> agent) {
    return '${agent['name'] ?? agent['nickname'] ?? agent['username'] ?? ''}'.trim().isEmpty
        ? '代理#${agent['id']}'
        : '${agent['name'] ?? agent['nickname'] ?? agent['username']}';
  }

  /// 保存（新增或更新）
  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedApp == null) {
      showToast('请选择要操作的应用');
      return;
    }
    final money = double.tryParse(_moneyCtrl.text.trim()) ?? 0;
    final sort = int.tryParse(_sortCtrl.text.trim()) ?? 0;
    final body = <String, dynamic>{
      if (_isEdit) 'id': widget.initial?['id'],
      'repositoryId': widget.repositoryId,
      'appId': _selectedApp?['id'],
      'agentBuyMoney': money,
      'remark': _remarkCtrl.text.trim(),
      'status': _status,
      'autoReview': _autoReview,
      'sort': sort,
      if (_selectedAgent != null) 'parentId': _selectedAgent?['id'],
    };
    try {
      if (_isEdit) {
        await Api.updateRepositoryGoods(body);
      } else {
        await Api.addRepositoryGoods(body);
      }
      if (mounted) {
        showToast(_isEdit ? '修改成功' : '添加成功', success: true);
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '保存失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_isEdit ? '编辑应用' : '添加应用',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
                const SizedBox(height: 18),
                // 应用选择
                const Text('请选择您要操作的应用',
                    style: TextStyle(fontSize: 13, color: AppColors.textSub)),
                const SizedBox(height: 6),
                _dropdown<Map<String, dynamic>>(
                  value: _selectedApp,
                  hint: '请选择',
                  enabled: !_isEdit,
                  items: _apps.map((a) {
                    return DropdownMenuItem<Map<String, dynamic>>(
                      value: a,
                      child: Text(_appName(a),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                    );
                  }).toList(),
                  onChanged: (v) {
                    setState(() {
                      _selectedApp = v;
                      _selectedAgent = null;
                      _agents = [];
                    });
                    if (v != null) _loadAgents('${v['id']}');
                  },
                ),
                const SizedBox(height: 14),
                // 代理价格
                TextFormField(
                  controller: _moneyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: '代理价格',
                    hintText: '若非0则代理对接此应用需要付费',
                    prefixIcon: Icon(Icons.payments_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                // 商品描述
                TextFormField(
                  controller: _remarkCtrl,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: '商品描述',
                    hintText: '请输入商品描述（可选）',
                    alignLabelWithHint: true,
                    prefixIcon: Icon(Icons.description_outlined),
                  ),
                ),
                const SizedBox(height: 4),
                // 显示状态
                const Text('显示状态', style: TextStyle(fontSize: 13, color: AppColors.textSub)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _radio('隐藏', 1, _status, (v) => setState(() => _status = v)),
                    const SizedBox(width: 18),
                    _radio('显示', 2, _status, (v) => setState(() => _status = v)),
                  ],
                ),
                const SizedBox(height: 12),
                // 自动审核
                const Text('自动审核', style: TextStyle(fontSize: 13, color: AppColors.textSub)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _radio('手动审核', 1, _autoReview, (v) => setState(() => _autoReview = v)),
                    const SizedBox(width: 18),
                    _radio('自动审核', 2, _autoReview, (v) => setState(() => _autoReview = v)),
                  ],
                ),
                const SizedBox(height: 4),
                const Text('开启自动审核后无需审核，代理直接对接成功',
                    style: TextStyle(fontSize: 11, color: AppColors.textLight)),
                const SizedBox(height: 12),
                // 上级代理
                const Text('上级代理', style: TextStyle(fontSize: 13, color: AppColors.textSub)),
                const SizedBox(height: 6),
                _dropdown<Map<String, dynamic>>(
                  value: _selectedAgent,
                  hint: _loadingAgents ? '加载中...' : '请选择审批通过后分配的上级',
                  items: _agents.map((a) {
                    return DropdownMenuItem<Map<String, dynamic>>(
                      value: a,
                      child: Text(_agentName(a),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                    );
                  }).toList(),
                  onChanged: (v) => setState(() => _selectedAgent = v),
                ),
                const SizedBox(height: 4),
                const Text('选择已代理本应用的代理作为上级，审批通过后新代理将自动分配至其下',
                    style: TextStyle(fontSize: 11, color: AppColors.textLight)),
                const SizedBox(height: 12),
                // 排序
                TextFormField(
                  controller: _sortCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '排序',
                    hintText: '数字越小越靠前',
                    prefixIcon: Icon(Icons.sort),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                      onPressed: _loadingApps ? null : _save,
                      child: const Text('保存', style: TextStyle(color: Colors.white)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _radio(String label, int value, int current, ValueChanged<int> onChanged) {
    return InkWell(
      onTap: () => onChanged(value),
      borderRadius: BorderRadius.circular(6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            current == value ? Icons.radio_button_checked : Icons.radio_button_off,
            size: 18,
            color: current == value ? AppColors.primary : AppColors.textLight,
          ),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 13, color: current == value ? AppColors.textMain : AppColors.textSub)),
        ],
      ),
    );
  }

  /// 下拉选择器（用 DropdownButton 绑定 value，支持异步回填选中项）
  Widget _dropdown<T>({
    required T? value,
    required String hint,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
    bool enabled = true,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: enabled ? Colors.white : const Color(0xFFF5F5F5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          isDense: true,
          hint: Text(hint, style: const TextStyle(fontSize: 13, color: AppColors.textLight)),
          style: const TextStyle(fontSize: 13, color: AppColors.textMain),
          items: items,
          onChanged: enabled ? onChanged : null,
        ),
      ),
    );
  }
}
