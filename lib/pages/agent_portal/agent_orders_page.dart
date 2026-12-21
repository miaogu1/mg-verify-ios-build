import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../widgets/glass.dart';
import 'agent_common.dart';

/// 代理端订单历史（对应网页端 /agt/center 订单）
///
/// 订单列表：GET /agent/recharge/order-history，
/// 入参 current / pagesSize / status（0待支付 1已支付 3全部）。
/// 注意：响应结构为顶层 {code, msg, count, list}，list 为订单数组（不在 data 里）。
/// 订单元素含 orderNum / money / status(1已支付 0待支付) / createTime / finishTime。
class AgentOrdersPage extends StatefulWidget {
  const AgentOrdersPage({super.key});

  @override
  State<AgentOrdersPage> createState() => _AgentOrdersPageState();
}

class _AgentOrdersPageState extends State<AgentOrdersPage> {
  final ScrollController _scrollController = ScrollController();
  final List<Map<String, dynamic>> _orders = [];
  int _current = 1;
  static const int _pageSize = 10;
  bool _loading = false;
  bool _hasMore = true;
  int _status = 3; // 3全部 0待支付 1已支付

  static const List<Map<String, dynamic>> _statusOptions = [
    {'value': 3, 'label': '全部'},
    {'value': 0, 'label': '待支付'},
    {'value': 1, 'label': '已支付'},
  ];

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

  /// 首次加载 / 下拉刷新 / 切换状态
  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final res = await Api.agentOrderHistory(
          {'current': 1, 'pagesSize': _pageSize, 'status': _status});
      if (!mounted) return;
      final list = _extractList(res);
      setState(() {
        _orders
          ..clear()
          ..addAll(list);
        _current = 1;
        _hasMore = list.length >= _pageSize;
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
      final res = await Api.agentOrderHistory(
          {'current': next, 'pagesSize': _pageSize, 'status': _status});
      if (!mounted) return;
      final list = _extractList(res);
      setState(() {
        _orders.addAll(list);
        _current = next;
        _hasMore = list.length >= _pageSize;
      });
    } catch (_) {
      if (mounted) setState(() => _hasMore = false);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 从响应中提取顶层 list 订单数组
  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    final list = res['list'];
    if (list is List) {
      return list
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
    return [];
  }

  /// 切换状态筛选
  void _switchStatus(int status) {
    if (_status == status) return;
    setState(() => _status = status);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: const GlassNavBar(title: '订单历史'),
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
            children: [
              _buildStatusFilter(),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: _orders.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            const SizedBox(height: 120),
                            if (_loading)
                              Center(
                                child: CircularProgressIndicator(
                                    color: AppColors.primary),
                              )
                            else
                              const Column(
                                children: [
                                  Icon(Icons.receipt_long_outlined,
                                      size: 56, color: AppColors.textLight),
                                  SizedBox(height: 12),
                                  Text('暂无订单',
                                      style: TextStyle(
                                          fontSize: 14,
                                          color: AppColors.textLight)),
                                ],
                              ),
                          ],
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          itemCount: _orders.length + (_hasMore ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index >= _orders.length) {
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
                            return _buildOrderCard(_orders[index]);
                          },
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 状态筛选：全部(3) / 待支付(0) / 已支付(1)
  Widget _buildStatusFilter() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: _statusOptions.map((o) {
          final sel = _status == o['value'];
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(o['label'] as String),
              selected: sel,
              onSelected: (_) => _switchStatus(o['value'] as int),
              selectedColor: AppColors.primary.withOpacity(0.12),
              labelStyle: TextStyle(
                color: sel ? AppColors.primary : AppColors.textSub,
                fontSize: 13,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  /// 订单卡片：订单号 / 金额 / 状态 / 下单时间 / 完成时间
  Widget _buildOrderCard(Map<String, dynamic> order) {
    final orderNum = order['orderNum']?.toString() ?? '';
    final money = fmtMoney(order['money']);
    final paid = (order['status'] ?? 0).toString() == '1';
    final createTime = order['createTime']?.toString() ?? '';
    final finishTime = order['finishTime']?.toString() ?? '';
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '订单号：${orderNum.isEmpty ? '--' : orderNum}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textMain),
                ),
              ),
              StatusTag(
                paid ? '已支付' : '待支付',
                color: paid ? AppColors.success : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '金额：¥$money',
            style: const TextStyle(
                fontSize: 15,
                color: AppColors.danger,
                fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            '下单时间：${createTime.isEmpty ? '--' : createTime}',
            style: const TextStyle(fontSize: 12, color: AppColors.textSub),
          ),
          if (finishTime.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '完成时间：$finishTime',
              style: const TextStyle(fontSize: 12, color: AppColors.textSub),
            ),
          ],
        ],
      ),
    );
  }
}
