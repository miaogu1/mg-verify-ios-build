import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../widgets/glass.dart';

/// 商城订单列表页（对应 uni-app 的 shopOrder.vue）
/// 路由：/shopOrders，arguments：{'appId': xxx}
class ShopOrderPage extends StatefulWidget {
  const ShopOrderPage({super.key});

  @override
  State<ShopOrderPage> createState() => _ShopOrderPageState();
}

class _ShopOrderPageState extends State<ShopOrderPage> {
  String _appId = '';

  List<Map<String, dynamic>> _orderList = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (args?['appId'] ?? '').toString();
    _loadOrders();
  }

  /// 从响应中提取订单数组（兼容多种数据层级）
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

  /// 拉取商城订单
  Future<void> _loadOrders() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final res = await Api.getShopOrders({
        'appId': _appId,
        'current': 1,
        'pagesSize': 20,
      });
      if (mounted) {
        setState(() => _orderList = _extractList(res));
      }
    } catch (_) {
      if (mounted) setState(() => _orderList = []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 订单状态展示（兼容字符串/数字）
  String _statusText(Map<String, dynamic> order) {
    final s = (order['status'] ?? 0).toString();
    switch (s) {
      case '1':
        return '已支付';
      case '2':
        return '已发货';
      case '3':
        return '已完成';
      case '-1':
        return '已取消';
      default:
        return '待支付';
    }
  }

  Color _statusColor(Map<String, dynamic> order) {
    final s = (order['status'] ?? 0).toString();
    switch (s) {
      case '1':
        return AppColors.success;
      case '2':
        return AppColors.info;
      case '3':
        return AppColors.purple;
      case '-1':
        return AppColors.danger;
      default:
        return AppColors.warning;
    }
  }

  String _money(dynamic v) {
    final n = double.tryParse('$v') ?? 0;
    return n.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('商城订单'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _loadOrders,
            child: _loading && _orderList.isEmpty
                ? Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  )
                : _orderList.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 120),
                          Center(
                            child: Text(
                              '暂无订单数据',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textLight,
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(12),
                        itemCount: _orderList.length,
                        itemBuilder: (context, index) =>
                            _buildOrderCard(_orderList[index]),
                      ),
          ),
        ],
      ),
    );
  }

  /// 订单卡片
  Widget _buildOrderCard(Map<String, dynamic> order) {
    final orderNo =
        (order['orderNo'] ?? order['orderSn'] ?? order['id'] ?? '').toString();
    final goodsName =
        (order['goodsName'] ?? order['name'] ?? '').toString();
    final moneyStr = _money(
        order['money'] ?? order['price'] ?? order['totalPrice'] ?? 0);
    final username =
        (order['username'] ?? order['userName'] ?? order['nickname'] ?? '')
            .toString();
    final createTime =
        (order['createTime'] ?? order['createDate'] ?? '').toString();

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        goodsName.isEmpty ? '订单商品' : goodsName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          color: AppColors.textMain,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      _statusText(order),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _statusColor(order),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '订单号：$orderNo',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSub),
                    ),
                    Text(
                      '￥$moneyStr',
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                if (username.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '购买用户：$username',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSub),
                  ),
                ],
                if (createTime.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '下单时间：$createTime',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textLight),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}