import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 原生「开通会员」页
///
/// 旧实现直接打开官方 vip 网页，因 WebView 无法附带 App 的
/// DEV-Authorization 登录头，官方页面判定未登录会被踢到登录页。
///
/// 本页改为原生化，所有请求走 ApiClient（自动带登录头）。
/// 下单契约已抓包核实（developer/self/vip/index.vue chunk）：
///   GET  /vip?type=0               拉取套餐（data: month/quarter/halfYear/year/always，各含 app/price/card）
///   POST /vip/buy_member           下单，入参 { goodsName: "会员", count: 天数 }
///                                  天数映射：month=30 / quarter=90 / halfYear=180 / year=360 / always=999
///       返回 { code:1, msg:"购买成功" } 即同步到账，无需易支付扫码、无 payId。
/// 「立即购买」即开通，回到会员中心刷新会员信息。
class VipBuyPage extends StatefulWidget {
  const VipBuyPage({super.key});

  @override
  State<VipBuyPage> createState() => _VipBuyPageState();
}

class _VipBuyPageState extends State<VipBuyPage> {
  bool _loadingPkgs = false;
  bool _loadFailed = false;
  bool _submitting = false;

  /// 有序展示的套餐条目
  List<_Pkg> _pkgList = [];
  String? _selectedKey;

  @override
  void initState() {
    super.initState();
    _loadPackages();
  }

  // ---------- 数据 ----------

  Future<void> _loadPackages() async {
    if (_loadingPkgs) return;
    setState(() => _loadingPkgs = true);
    try {
      final res = await Api.getVipPackages();
      if (!mounted) return;
      final data = res['data'];
      final list = <_Pkg>[];
      if (data is Map) {
        final map = data.cast<String, dynamic>();
        for (final b in _pkgOrder) {
          final v = map[b.key];
          if (v is! Map) continue;
          final item = v.cast<String, dynamic>();
          list.add(_Pkg(
            key: b.key,
            label: b.label,
            days: b.days,
            price: _priceOf(item),
            app: _strOf(item, ['app', 'appCount']),
            card: _strOf(item, ['card', 'cardCount']),
          ));
        }
      } else if (data is List) {
        // 兜底：套餐列表是数组（很少见）
        var idx = 0;
        for (final r in data) {
          if (r is! Map) continue;
          final item = r.cast<String, dynamic>();
          final def = idx < _pkgOrder.length ? _pkgOrder[idx] : null;
          list.add(_Pkg(
            key: def?.key ?? 'p$idx',
            label: def?.label ?? (item['name']?.toString() ?? '套餐$idx'),
            days: def?.days ?? 30,
            price: _priceOf(item),
            app: _strOf(item, ['app', 'appCount']),
            card: _strOf(item, ['card', 'cardCount']),
          ));
          idx++;
        }
      }
      list.removeWhere((pkg) => !pkg.price.isFinite || pkg.price <= 0);
      setState(() {
        _loadFailed = false;
        _pkgList = list;
        if (!list.any((pkg) => pkg.key == _selectedKey)) {
          _selectedKey = list.isEmpty ? null : list.first.key;
        }
      });
    } catch (_) {
      if (mounted) setState(() {
        _loadFailed = true;
        _pkgList = [];
        _selectedKey = null;
      });
    } finally {
      if (mounted) setState(() => _loadingPkgs = false);
    }
  }

  /// 套餐展示顺序与天数映射（与官方 vip 页一致）
  static const List<_PkgDef> _pkgOrder = [
    _PkgDef('month', '月会员', 30),
    _PkgDef('quarter', '季会员', 90),
    _PkgDef('halfYear', '半年会员', 180),
    _PkgDef('year', '年会员', 360),
    _PkgDef('always', '永久会员', 999),
  ];

  // ---------- 下单 ----------

  Future<void> _doBuy() async {
    final key = _selectedKey;
    if (key == null || _pkgList.isEmpty) {
      showToast('请选择套餐');
      return;
    }
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final sel = _pkgList.firstWhere((p) => p.key == key);
      // 真实契约：goodsName=会员 + count=天数，同步到账，无需 payId/扫码
      final res = await Api.buyVipMember({'goodsName': '会员', 'count': sel.days});
      if (!mounted) return;
      if (res['code'] != 1) {
        showToast(res['msg']?.toString() ?? '开通失败');
        return;
      }
      if (mounted) {
        showToast(res['msg']?.toString() ?? '购买成功', success: true);
        // 同步到账，返回会员中心并刷新
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('请重试')) {
        showToast('会员购买暂不可用，请稍后再试');
      } else {
        showToast('购买失败：$msg');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  // ---------- 工具 ----------

  String _strOf(Map<String, dynamic> m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v != null && '$v'.isNotEmpty && '$v' != 'null') return '$v';
    }
    return '';
  }

  num _priceOf(Map<String, dynamic> m) {
    final v = m['price'];
    if (v == null) return 0;
    if (v is num) return v;
    return num.tryParse('$v') ?? 0;
  }

  String _priceText(num price) {
    return '¥${price.toStringAsFixed(price % 1 == 0 ? 0 : 2)}';
  }

  String _pkgDesc(_Pkg p) {
    final parts = <String>[];
    if (p.app.isNotEmpty && p.app != '0') parts.add('App额度 ${p.app}');
    if (p.card.isNotEmpty && p.card != '0') parts.add('卡密 ${p.card}');
    return parts.isEmpty ? '开通即享会员权益' : parts.join(' · ');
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('开通会员'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _loadPackages,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                _buildPackageCard(),
                const SizedBox(height: 24),
                _buildSubmitButton(),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPackageCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('选择套餐',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textMain)),
          const SizedBox(height: 4),
          const Text('点击套餐，确认后立即开通，权益同步生效',
              style: TextStyle(fontSize: 12, color: AppColors.textLight)),
          const SizedBox(height: 12),
          if (_loadingPkgs && _pkgList.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
            )
          else if (_pkgList.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(child: Text(_loadFailed ? '套餐加载失败，请下拉重试' : '暂无可购买的会员套餐', style: const TextStyle(fontSize: 13, color: AppColors.textLight))),
            )
          else
            ..._pkgList.map((p) => _pkgRow(p)),
        ],
      ),
    );
  }

  Widget _pkgRow(_Pkg p) {
    final sel = _selectedKey == p.key;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() => _selectedKey = p.key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: sel ? AppColors.tagBlueBg : AppColors.pageBg2,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: sel ? AppColors.primary : Colors.transparent, width: 1),
        ),
        child: Row(
          children: [
            Icon(Icons.workspace_premium, color: sel ? AppColors.primary : AppColors.textLight, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textMain)),
                  if (_pkgDesc(p).isNotEmpty)
                    Text(_pkgDesc(p), style: const TextStyle(fontSize: 12, color: AppColors.textLight)),
                ],
              ),
            ),
            Text(_priceText(p.price),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: sel ? AppColors.primary : AppColors.textMain)),
            const SizedBox(width: 6),
            Icon(sel ? Icons.radio_button_checked : Icons.radio_button_off,
                color: sel ? AppColors.primary : AppColors.border, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildSubmitButton() {
    return SizedBox(
      height: 50,
      child: FilledButton(
        onPressed: _submitting || _loadingPkgs || _selectedKey == null ? null : _doBuy,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: _submitting
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Text('立即开通', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return GlassCard(
      child: child,
    );
  }
}

/// 套餐定义（展示顺序 + 天数）
class _PkgDef {
  final String key;
  final String label;
  final int days;
  const _PkgDef(this.key, this.label, this.days);
}

/// 套餐条目
class _Pkg {
  final String key;
  final String label;
  final int days;
  final num price;
  final String app;
  final String card;

  const _Pkg({
    required this.key,
    required this.label,
    required this.days,
    required this.price,
    required this.app,
    required this.card,
  });
}
