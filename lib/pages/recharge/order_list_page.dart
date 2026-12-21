import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../widgets/glass.dart';

/// «订单记录» 页
/// 合并展示 VIP/会员订单（/vip/order，已通）与充值订单（/center/self_order、
/// /center/order，容错）。任一接口失败或未开放时不影响其它数据展示。
class OrderListPage extends StatefulWidget {
  const OrderListPage({super.key});

  @override
  State<OrderListPage> createState() => _OrderListPageState();
}

class _OrderListPageState extends State<OrderListPage> {
  bool _loading = true;
  final List<Map<String, dynamic>> _orders = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    _orders.clear();
    await Future.wait([
      _loadVipOrders(),
    ]);
    if (mounted) {
      setState(() {
        _orders.sort((a, b) => (b['_time'] ?? '')
            .toString()
            .compareTo((a['_time'] ?? '').toString()));
        _loading = false;
      });
    }
  }

  Future<void> _loadVipOrders() async {
    try {
      final res =
          await Api.getVipOrders({'current': 1, 'pagesSize': 50, 'status': 3});
      if (res['code'] == 1) {
        for (final o in _extractList(res)) {
          _orders.add({
            ...o,
            '_type': (o['goodsName'] ?? '平台订单').toString(),
            '_time':
                _str(o, ['createTime', 'create_time', 'payTime', 'createDate']),
          });
        }
      }
    } catch (_) {}
  }

  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is Map) {
      if (data['data'] is List)
        data = data['data'];
      else if (data['records'] is List)
        data = data['records'];
      else if (data['list'] is List)
        data = data['list'];
      else if (data['rows'] is List) data = data['rows'];
    }
    if (data is List) {
      return data
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
    return [];
  }

  String _str(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final v = map[k];
      if (v != null && '$v'.isNotEmpty && '$v' != 'null') return '$v';
    }
    return '';
  }

  String _statusText(Map<String, dynamic> o) {
    final s = (o['status'] ?? o['orderStatus'] ?? 0).toString();
    switch (s) {
      case '1':
        return '已支付';
      case '2':
        return '已完成';
      case '-1':
        return '已取消';
      case '-2':
        return '退款中';
      default:
        return '待支付';
    }
  }

  Color _statusColor(Map<String, dynamic> o) {
    final s = (o['status'] ?? o['orderStatus'] ?? 0).toString();
    switch (s) {
      case '1':
        return AppColors.success;
      case '2':
        return AppColors.info;
      case '-1':
        return AppColors.textLight;
      case '-2':
        return AppColors.warning;
      default:
        return AppColors.warning;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('订单记录'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _load,
            child: _loading && _orders.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _orders.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 160),
                          Center(
                            child: Text('暂无订单',
                                style: TextStyle(color: AppColors.textLight)),
                          ),
                        ],
                      )
                    : ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        itemCount: _orders.length,
                        itemBuilder: (context, index) =>
                            _buildCard(_orders[index]),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(Map<String, dynamic> o) {
    final orderNo =
        _str(o, ['orderNo', 'orderSn', 'order_id', 'orderId', 'id']);
    final amount = double.tryParse(
        _str(o, ['money', 'amount', 'price', 'totalPrice', 'total_amount']));
    final time = _str(o, ['_time']);
    final type = _str(o, ['_type']) == '充值订单' ? '充值订单' : '会员订单';

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: type == '充值订单'
                      ? AppColors.tagOrangeBg
                      : AppColors.tagPurpleBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(type,
                    style: TextStyle(
                        fontSize: 11,
                        color: type == '充值订单'
                            ? AppColors.warning
                            : AppColors.purple)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '单号：$orderNo',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textMain),
                ),
              ),
              Text(
                '￥${amount?.toStringAsFixed(2) ?? '0.00'}',
                style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(time.isEmpty ? '—' : time,
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textLight)),
              Text(_statusText(o),
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _statusColor(o))),
            ],
          ),
        ],
      ),
    );
  }
}
