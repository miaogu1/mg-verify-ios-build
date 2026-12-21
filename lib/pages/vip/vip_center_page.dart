import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../widgets/glass.dart';

/// 自助中心 / 会员中心页（对应 uni-app 的 vipCenter.vue）
/// 路由：/vipCenter，arguments：{'appId': xxx} 或 {'app': {...}}
class VipCenterPage extends StatefulWidget {
  const VipCenterPage({super.key});

  @override
  State<VipCenterPage> createState() => _VipCenterPageState();
}

class _VipCenterPageState extends State<VipCenterPage> {
  bool _loading = false;
  bool _buying = false;

  // 会员信息（防御式保存，字段缺失时显示兜底）
  Map<String, dynamic> _vipInfo = {};

  @override
  void initState() {
    super.initState();
    _loadVipInfo();
  }

  /// 安全读取字符串字段（空值回退）
  String _str(Map<String, dynamic> map, List<String> keys, [String fallback = '']) {
    for (final k in keys) {
      final v = map[k];
      if (v != null && '$v'.isNotEmpty && '$v' != 'null') return '$v';
    }
    return fallback;
  }

  /// 安全读取数字字段
  num _num(Map<String, dynamic> map, List<String> keys, [num fallback = 0]) {
    for (final k in keys) {
      final v = map[k];
      if (v == null) continue;
      if (v is num) return v;
      final p = num.tryParse('$v');
      if (p != null) return p;
    }
    return fallback;
  }

  /// 加载会员信息：实时余额 + 到期时间来自 GET /center/details，
  /// 会员权益/额度来自 GET /vip?type=1（裸 /vip 返回「请重试」）。
  Future<void> _loadVipInfo() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final detail = await Api.getUserInfo();
      Map<String, dynamic> info = {};
      final d = detail['data'];
      if (d is Map) {
        info = d.cast<String, dynamic>();
      }
      // 叠加上会员权益/额度（getUserInfo 可能失败时仍展示详情）
      try {
        final rights = await Api.getVipRights();
        final rd = rights['data'];
        if (rd is Map) {
          info['benefits'] = _rightsText(rd.cast<String, dynamic>());
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() => _vipInfo = info);
    } catch (_) {
      if (mounted) setState(() => _vipInfo = {});
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 把 /vip?type=1 返回的额度权益转成一段文字
  String _rightsText(Map<String, dynamic> r) {
    final lines = <String>[];
    final app = r['app'];
    if (app != null) lines.add('APP会员额度：$app');
    final card = r['card'];
    if (card != null) lines.add('卡密单价：$card 元/个');
    final vip = r['vip'];
    if (vip != null) lines.add('VIP额度：$vip');
    final free = r['free'];
    if (free != null) lines.add('免费额度：$free');
    final reduction = r['reduction'];
    if (reduction != null) lines.add('折扣：$reduction 折');
    return lines.join('\n');
  }

  /// 弹出套餐/时长选择并下单
  ///
  /// 旧实现直接打开官方 vip 网页（https://yz.blyfw.cn/dev/vip），
  /// 因 WebView 无法附带 App 的 DEV-Authorization 登录头，官方页面判定未登录
  /// 会被踢到登录页。现改为原生「开通会员」页（VipBuyPage）：
  /// 复用充值通道，带登录态原生化下单、App 内出码扫码支付，不跳登录页也不跳浏览器。
  Future<void> _showBuySheet() async {
    final opened = await Navigator.of(context).pushNamed('/vipBuy');
    if (opened == true && mounted) {
      _loadVipInfo();
    }
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4, 16, 4, 12),
      child: Text(
        text,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textMain),
      ),
    );
  }

  /// 会员概览卡片
  Widget _buildVipCard() {
    final isMember = _num(_vipInfo, ['isMember'], 0) == 1;
    final level = isMember
        ? _str(_vipInfo, ['vipLevel', 'level', 'grade', 'vip_grade'], 'VIP会员')
        : '普通会员';
    final expire = _str(
        _vipInfo,
        ['member', 'expireTime', 'vipExpireTime', 'endTime', 'expireDate', 'validityTime'],
        '');
    final benefits = _str(_vipInfo, ['benefits', 'rights', 'desc', 'description'], '');
    final money = _str(_vipInfo, ['money'], '');

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: AppColors.vipGradient,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.workspace_premium, color: Colors.white, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '当前会员等级',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        level,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: _buying ? null : _showBuySheet,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.vipEnd,
                  ),
                  icon: const Icon(Icons.local_offer, size: 18),
                  label: const Text('购买会员'),
                ),
              ],
            ),
            if (expire.isNotEmpty) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(Icons.schedule, color: Colors.white70, size: 16),
                  const SizedBox(width: 6),
                  Text(
                    '到期时间：$expire',
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ],
              ),
            ],
            if (money.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.account_balance_wallet_outlined, color: Colors.white70, size: 16),
                  const SizedBox(width: 6),
                  Text(
                    '账户余额：¥$money',
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ],
              ),
            ],
            if (benefits.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                benefits,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('自助中心'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _loadVipInfo,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                _buildVipCard(),
                _sectionTitle('会员权益'),
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _vipInfo.isEmpty
                          ? _emptyHint()
                          : _str(_vipInfo, ['benefits', 'rights', 'desc', 'description'], '暂无数据') == '暂无数据'
                              ? _emptyHint()
                              : Text(
                                  _str(_vipInfo, ['benefits', 'rights', 'desc', 'description'], '暂无数据'),
                                  style: const TextStyle(fontSize: 14, color: AppColors.textSub),
                                ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyHint() {
    return const Center(
      child: Text(
        '暂无数据',
        style: TextStyle(fontSize: 14, color: AppColors.textLight),
      ),
    );
  }
}