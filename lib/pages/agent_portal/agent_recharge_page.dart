import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import '../../widgets/gradient_button.dart';
import '../recharge/epay_scanner_service.dart';
import '../recharge/pay_scanner_page.dart';

/// 代理端余额充值（对应网页端 /agt/center 充值）
///
/// 支付方式：GET /agent/vip?type=2，返回 data 数组（id / name / payType）
/// 快捷金额：[50, 100, 200, 500, 1000]，支持自定义输入
/// 充值下单：POST /agent/vip/recharge-money {payId, money}，
/// 返回 data 为易支付跳转链接，解析二维码后打开扫码支付页（PayScannerPage）。
class AgentRechargePage extends StatefulWidget {
  const AgentRechargePage({super.key});

  @override
  State<AgentRechargePage> createState() => _AgentRechargePageState();
}

class _AgentRechargePageState extends State<AgentRechargePage> {
  final _amountCtrl = TextEditingController(text: '50');
  List<Map<String, dynamic>> _methods = [];
  int? _selectedMethodId;
  bool _loadingMethods = false;
  bool _submitting = false;

  static const List<num> _quickAmounts = [50, 100, 200, 500, 1000];

  @override
  void initState() {
    super.initState();
    _loadPayMethods();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  /// 拉取支付方式（GET /agent/vip?type=2）
  Future<void> _loadPayMethods() async {
    setState(() => _loadingMethods = true);
    try {
      final res = await Api.agentPayMethods();
      if (!mounted) return;
      final data = res['data'];
      if (data is List) {
        final list = data
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
        setState(() {
          _methods = list;
          if (_methods.isNotEmpty && _selectedMethodId == null) {
            _selectedMethodId = int.tryParse('${_methods.first['id']}') ?? 1;
          }
        });
      }
    } catch (_) {
      // 静默：保留默认，提交时后端会校验
    } finally {
      if (mounted) setState(() => _loadingMethods = false);
    }
  }

  /// 提交充值：POST /agent/vip/recharge-money → 解析易支付二维码 → 打开扫码支付页
  Future<void> _recharge() async {
    final money = double.tryParse(_amountCtrl.text.trim());
    if (money == null || money <= 0) {
      showToast('请输入正确的充值金额');
      return;
    }
    if (_selectedMethodId == null) {
      showToast('请选择支付方式');
      return;
    }
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final res = await Api.agentRechargeMoney(
          payId: _selectedMethodId!, money: money);
      if (!mounted) return;
      if (res['code'] == 1) {
        final data = res['data'];
        String payUrl = '';
        if (data is String) {
          payUrl = data;
        } else if (data is Map) {
          payUrl = data['url']?.toString() ?? data['payUrl']?.toString() ?? '';
        }
        if (payUrl.isEmpty) {
          showToast('后端未返回支付链接');
          return;
        }
        // 与开发者端一致：解析易支付二维码（桌面 UA 强制出码），
        // 成功则内嵌展示二维码并轮询到账；失败则用 WebView 打开扫码页。
        final payName = _methodName();
        final info = await EpayScanner.resolveQr(
          payUrl,
          timeoutSec: 25,
          userAgent: AppConstants.desktopUA,
        );
        if (!mounted) return;
        if (info == null) {
          final paid = await Navigator.of(context).pushNamed('/webview',
              arguments: {
                'url': payUrl,
                'title': payName,
                'isPayment': true,
                'userAgent': AppConstants.desktopUA,
              });
          if (!mounted) return;
          if (paid == true) {
            showToast('充值完成，正在刷新余额', success: true);
          }
          return;
        }
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => PayScannerPage(
            qrImageUrl: info.qrImageUrl,
            money: info.money,
            orderNo: info.orderNo,
            payName: payName,
            payType: _payTypeName(),
          ),
        ));
      } else {
        showToast(res['msg']?.toString() ?? '下单失败');
      }
    } catch (_) {
      // 错误提示已由请求层统一弹出
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 当前选中支付方式名
  String _methodName() {
    for (final m in _methods) {
      final id = int.tryParse('${m['id']}');
      if (id == _selectedMethodId) {
        return (m['name'] ?? '扫码支付').toString();
      }
    }
    return '扫码支付';
  }

  /// 当前选中支付方式标识（alipay / wxpay / qqpay）
  String? _payTypeName() {
    for (final m in _methods) {
      final id = int.tryParse('${m['id']}');
      if (id == _selectedMethodId) {
        final t = (m['payType'] ?? '').toString().toLowerCase();
        return t.isEmpty ? null : t;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: const GlassNavBar(title: '余额充值'),
      body: Stack(
        children: [
          const GlassBackground(),
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _buildAmountCard(),
              const SizedBox(height: 12),
              _buildPayMethodCard(),
              const SizedBox(height: 24),
              GradientButton(
                text: '立即充值',
                loading: _submitting,
                onPressed: _recharge,
              ),
              const SizedBox(height: 16),
            ],
          ),
        ],
      ),
    );
  }

  /// 金额卡片：快捷金额 + 自定义输入
  Widget _buildAmountCard() {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '充值金额',
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: AppColors.textMain),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amountCtrl,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              hintText: '请输入充值金额（元）',
              prefixText: '¥ ',
              prefixStyle: TextStyle(color: AppColors.textSub),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _quickAmounts.map((v) {
              final sel = _amountCtrl.text == '$v';
              return ChoiceChip(
                label: Text('¥$v'),
                selected: sel,
                onSelected: (_) =>
                    setState(() => _amountCtrl.text = '$v'),
                selectedColor: AppColors.primary.withOpacity(0.12),
                labelStyle: TextStyle(
                  color: sel ? AppColors.primary : AppColors.textSub,
                  fontSize: 13,
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  /// 支付方式卡片：单选卡片
  Widget _buildPayMethodCard() {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '支付方式',
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: AppColors.textMain),
          ),
          const SizedBox(height: 8),
          if (_loadingMethods && _methods.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (_methods.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('暂无可用支付方式',
                  style: TextStyle(
                      fontSize: 13, color: AppColors.textLight)),
            )
          else
            ..._methods.map((m) => _payRow(m)),
        ],
      ),
    );
  }

  Widget _payRow(Map<String, dynamic> m) {
    final id = int.tryParse('${m['id']}') ?? 0;
    final selected = _selectedMethodId == id;
    final payType = (m['payType'] ?? '').toString().toLowerCase();
    final name = (m['name'] ?? '扫码').toString();
    final (IconData icon, Color color) = switch (payType) {
      'wxpay' => (Icons.wechat, const Color(0xFF07C160)),
      'alipay' =>
        (Icons.account_balance_wallet_outlined, const Color(0xFF1677FF)),
      'qqpay' => (Icons.qr_code, const Color(0xFF12B7F5)),
      _ => (Icons.payment, AppColors.primary),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() => _selectedMethodId = id),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.tagBlueBg : AppColors.pageBg2,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.primary : Colors.transparent,
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(name,
                  style: const TextStyle(
                      fontSize: 14, color: AppColors.textMain)),
            ),
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected ? AppColors.primary : AppColors.border,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}
