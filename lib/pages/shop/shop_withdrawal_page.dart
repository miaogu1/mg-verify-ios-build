import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 提现页（对应 uni-app 的 shopWithdrawal.vue）
/// 路由：/shopWithdrawal
class ShopWithdrawalPage extends StatefulWidget {
  const ShopWithdrawalPage({super.key});

  @override
  State<ShopWithdrawalPage> createState() => _ShopWithdrawalPageState();
}

class _ShopWithdrawalPageState extends State<ShopWithdrawalPage> {
  List<Map<String, dynamic>> _recordList = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadRecords();
  }

  /// 从响应中提取提现记录数组（兼容多种数据层级）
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

  /// 拉取提现记录
  Future<void> _loadRecords() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final res = await Api.getWithdrawalList({
        'current': 1,
        'pagesSize': 20,
      });
      if (mounted) {
        setState(() => _recordList = _extractList(res));
      }
    } catch (_) {
      if (mounted) setState(() => _recordList = []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 申请提现
  void _showApplyDialog() {
    final moneyCtrl = TextEditingController();
    final accountCtrl = TextEditingController();
    int type = 0; // 0 微信, 1 支付宝, 2 银行卡
    var submitting = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('申请提现'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '请如实填写提现金额与收款账户，提交后等待审核。',
                  style: TextStyle(fontSize: 12, color: AppColors.warning),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: moneyCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: '提现金额',
                    suffixText: '元',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: accountCtrl,
                  decoration: const InputDecoration(
                    labelText: '收款账户/账号',
                    hintText: '请输入收款账号',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const SizedBox(
                      width: 90,
                      child: Text('收款方式', style: TextStyle(fontSize: 14)),
                    ),
                    Expanded(
                      child: SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 0, label: Text('微信')),
                          ButtonSegment(value: 1, label: Text('支付宝')),
                          ButtonSegment(value: 2, label: Text('银行卡')),
                        ],
                        selected: {type},
                        onSelectionChanged: (s) {
                          setDialogState(() => type = s.first);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: submitting
                  ? null
                  : () async {
                      final money =
                          double.tryParse(moneyCtrl.text.trim()) ?? 0;
                      if (money <= 0) {
                        showToast('请输入正确的提现金额');
                        return;
                      }
                      final account = accountCtrl.text.trim();
                      if (account.isEmpty) {
                        showToast('请填写收款账户');
                        return;
                      }
                      setDialogState(() => submitting = true);
                      final res = await Api.applyWithdrawal({
                        'money': money,
                        'account': account,
                        'type': type,
                      });
                      setDialogState(() => submitting = false);
                      if (res['code'] == 1) {
                        Navigator.pop(ctx);
                        showToast(res['msg']?.toString() ?? '申请成功',
                            success: true);
                        _loadRecords();
                      } else {
                        showToast(res['msg']?.toString() ?? '申请失败');
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('提交申请'),
            ),
          ],
        ),
      ),
    );
  }

  /// 提现状态展示
  String _statusText(Map<String, dynamic> record) {
    final s = (record['status'] ?? 0).toString();
    switch (s) {
      case '1':
        return '已到账';
      case '2':
        return '已驳回';
      default:
        return '审核中';
    }
  }

  Color _statusColor(Map<String, dynamic> record) {
    final s = (record['status'] ?? 0).toString();
    switch (s) {
      case '1':
        return AppColors.success;
      case '2':
        return AppColors.danger;
      default:
        return AppColors.warning;
    }
  }

  String _money(dynamic v) {
    final n = double.tryParse('$v') ?? 0;
    return n.toStringAsFixed(2);
  }

  String _typeText(Map<String, dynamic> record) {
    final t = (record['type'] ?? 0).toString();
    switch (t) {
      case '1':
        return '支付宝';
      case '2':
        return '银行卡';
      default:
        return '微信';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('提现'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _loadRecords,
            child: _loading && _recordList.isEmpty
                ? Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  )
                : _recordList.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 120),
                          Center(
                            child: Text(
                              '暂无提现记录',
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
                        itemCount: _recordList.length,
                        itemBuilder: (context, index) =>
                            _buildRecordCard(_recordList[index]),
                      ),
          ),
          // 底部申请提现按钮
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: GestureDetector(
              onTap: _showApplyDialog,
              child: Container(
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withOpacity(0.3),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Text(
                  '申请提现',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 提现记录卡片
  Widget _buildRecordCard(Map<String, dynamic> record) {
    final moneyStr = _money(record['money'] ?? 0);
    final account = (record['account'] ?? record['accountNo'] ?? '').toString();
    final createTime =
        (record['createTime'] ?? record['createDate'] ?? '').toString();

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.payments_outlined,
                  color: AppColors.primary, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '￥$moneyStr',
                        style: const TextStyle(
                          fontSize: 16,
                          color: AppColors.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        _statusText(record),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _statusColor(record),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '方式：${_typeText(record)}  ${account.isEmpty ? '' : ' 账户：$account'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSub),
                  ),
                  if (createTime.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      '申请时间：$createTime',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textLight),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}