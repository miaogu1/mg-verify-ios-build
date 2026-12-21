import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 仓库审核记录列表（对应 web 端 /dev/hall/repository_log 审核列表页）
///
/// Web 端已抓包确认：
///  - 审核列表接口：GET /api/developer/repository/audit-logs
///    入参 current / pagesSize / repositoryId / appId / status
///  - 审核状态下拉枚举：全部状态 / 等待审核(0) / 未通过(1) / 已通过(2)
///  - 「搜索」「重置」触发的均为该接口的分页查询
///  - 审核通过/拒绝采用与 web 端一致的 REST 语义接口（PUT approve/reject）
class RepositoryAuditPage extends StatefulWidget {
  const RepositoryAuditPage({super.key});

  @override
  State<RepositoryAuditPage> createState() => _RepositoryAuditPageState();
}

class _RepositoryAuditPageState extends State<RepositoryAuditPage> {
  bool _loading = false;

  // 筛选
  final TextEditingController _repoIdCtrl = TextEditingController();
  final TextEditingController _appIdCtrl = TextEditingController();
  int _statusFilter = -1; // -1 全部, 0 等待审核, 1 未通过, 2 已通过

  // 数据与分页
  List<Map<String, dynamic>> _list = [];
  int _current = 1;
  final int _pageSize = 20;
  int _total = 0;
  bool _hasMore = true;

  @override
  void initState() {
    super.initState();
    _load(1);
  }

  @override
  void dispose() {
    _repoIdCtrl.dispose();
    _appIdCtrl.dispose();
    super.dispose();
  }

  /// 加载审核列表
  Future<void> _load(int page) async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final repoId = _repoIdCtrl.text.trim();
      final appId = _appIdCtrl.text.trim();
      final data = <String, dynamic>{
        'current': page,
        'pagesSize': _pageSize,
        if (repoId.isNotEmpty) 'repositoryId': repoId,
        if (appId.isNotEmpty) 'appId': appId,
        if (_statusFilter >= 0) 'status': _statusFilter,
      };
      final res = await Api.getRepositoryAuditLogs(data);
      if (!mounted) return;
      final items = _extractAuditList(res);
      final total = int.tryParse('${res['data'] is Map ? res['data']['count'] ?? res['data']['total'] ?? 0 : 0}') ?? 0;
      setState(() {
        if (page <= 1) {
          _list = items;
        } else {
          _list.addAll(items);
        }
        _current = page;
        _total = (total > 0 ? total : _list.length);
        _hasMore = _list.length < _total;
      });
    } catch (_) {
      if (mounted) setState(() => _hasMore = false);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 提取审核列表数组（兼容多种数据层级）
  List<Map<String, dynamic>> _extractAuditList(Map<String, dynamic> res) {
    final data = res['data'];
    if (data is Map) {
      if (data['list'] is List) {
        return (data['list'] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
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

  String _str(Map<String, dynamic> map, List<String> keys, [String fallback = '']) {
    for (final k in keys) {
      final v = map[k];
      if (v != null && '$v'.isNotEmpty && '$v' != 'null') return '$v';
    }
    return fallback;
  }

  /// 记录标题
  String _title(Map<String, dynamic> item) {
    return _str(item, ['repoName', 'repositoryName', 'name', 'title', 'appName']);
  }

  /// 审核状态（兼容 web 枚举 0等待/1未通过/2已通过）
  (String, Color)? _statusOf(Map<String, dynamic> item) {
    final raw = item['status'] ?? item['auditStatus'] ?? item['audit_status'];
    if (raw == null) return null;
    final s = int.tryParse('$raw') ?? -1;
    switch (s) {
      case 0:
        return ('等待审核', const Color(0xFFE6A23C));
      case 1:
        return ('未通过', AppColors.danger);
      case 2:
        return ('已通过', AppColors.success);
      default:
        return null;
    }
  }

  /// 审核操作：通过 / 拒绝
  Future<void> _handleAudit(Map<String, dynamic> item, bool approve) async {
    final id = item['id'] ?? item['repoId'] ?? item['repositoryId'];
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFF7F8FB),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(approve ? '通过审核' : '拒绝审核',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        content: Text(
          approve
              ? '确定通过仓库「${_title(item).isEmpty ? '未命名仓库' : _title(item)}」的审核吗？'
              : '确定拒绝仓库「${_title(item).isEmpty ? '未命名仓库' : _title(item)}」的审核吗？',
          style: const TextStyle(fontSize: 14, color: AppColors.textSub),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: approve ? AppColors.success : AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(approve ? '确定通过' : '确定拒绝'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      setState(() => _loading = true);
      if (approve) {
        await Api.approveRepositoryAudit(id);
      } else {
        await Api.rejectRepositoryAudit(id);
      }
      showToast(approve ? '审核已通过' : '已拒绝', success: approve);
      await _load(1);
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '操作失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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

  Widget _buildItem(Map<String, dynamic> item, int index) {
    final status = _statusOf(item);
    final repoId = _str(item, ['id', 'repoId', 'repositoryId']);
    final appId = _str(item, ['appId', 'app_id']);
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _title(item).isEmpty ? '未命名仓库' : _title(item),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textMain),
                ),
              ),
              if (status != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: status.$2.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: status.$2.withOpacity(0.6), width: 0.6),
                  ),
                  child: Text(status.$1, style: TextStyle(fontSize: 11, color: status.$2)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              if (repoId.isNotEmpty)
                Text('仓库ID：$repoId', style: const TextStyle(fontSize: 12, color: AppColors.textSub)),
              if (appId.isNotEmpty)
                Text('应用ID：$appId', style: const TextStyle(fontSize: 12, color: AppColors.textSub)),
            ],
          ),
          if (status != null && status.$1 == '等待审核') ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _actionBtn(Icons.check_circle_outline, '通过', AppColors.success,
                    () => _handleAudit(item, true)),
                const SizedBox(width: 10),
                _actionBtn(Icons.cancel_outlined, '拒绝', AppColors.danger,
                    () => _handleAudit(item, false)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(title: const Text('仓库审核')),
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
            children: [
              // 筛选区
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _repoIdCtrl,
                            style: const TextStyle(fontSize: 13),
                            decoration: InputDecoration(
                              hintText: '仓库ID',
                              isDense: true,
                              filled: true,
                              fillColor: Colors.white,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: const BorderRadius.all(Radius.circular(8)),
                                borderSide: BorderSide(color: AppColors.border),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: const BorderRadius.all(Radius.circular(8)),
                                borderSide: BorderSide(color: AppColors.primary),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _appIdCtrl,
                            style: const TextStyle(fontSize: 13),
                            decoration: InputDecoration(
                              hintText: '应用ID',
                              isDense: true,
                              filled: true,
                              fillColor: Colors.white,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: const BorderRadius.all(Radius.circular(8)),
                                borderSide: BorderSide(color: AppColors.border),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: const BorderRadius.all(Radius.circular(8)),
                                borderSide: BorderSide(color: AppColors.primary),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _buildStatusDropdown(),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: () {
                            _repoIdCtrl.clear();
                            _appIdCtrl.clear();
                            setState(() => _statusFilter = -1);
                            _load(1);
                          },
                          child: const Text('重置'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              minimumSize: const Size(72, 40)),
                          onPressed: () => _load(1),
                          child: const Text('搜索', style: TextStyle(color: Colors.white)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _list.isEmpty && !_loading
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 100),
                          Center(child: Icon(Icons.fact_check_outlined, size: 56, color: AppColors.textLight)),
                          SizedBox(height: 12),
                          Center(
                            child: Text('暂无审核记录', style: TextStyle(fontSize: 14, color: AppColors.textLight)),
                          ),
                        ],
                      )
                    : ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        itemCount: _list.length + (_hasMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= _list.length) {
                            if (_loading) {
                              return const Padding(
                                padding: EdgeInsets.all(16),
                                child: Center(child: CircularProgressIndicator()),
                              );
                            }
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) _load(_current + 1);
                            });
                            return const SizedBox(height: 40);
                          }
                          return _buildItem(_list[index], index);
                        },
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 审核状态下拉
  Widget _buildStatusDropdown() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: _statusFilter,
          isDense: true,
          style: const TextStyle(fontSize: 13, color: AppColors.textMain),
          items: const [
            DropdownMenuItem(value: -1, child: Text('全部状态')),
            DropdownMenuItem(value: 0, child: Text('等待审核')),
            DropdownMenuItem(value: 1, child: Text('未通过')),
            DropdownMenuItem(value: 2, child: Text('已通过')),
          ],
          onChanged: (v) {
            if (v == null) return;
            setState(() => _statusFilter = v);
            _load(1);
          },
        ),
      ),
    );
  }
}