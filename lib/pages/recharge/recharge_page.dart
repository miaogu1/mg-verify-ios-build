import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import 'epay_scanner_service.dart';
import 'pay_scanner_page.dart';

/// 在线充值页（对应网页端 /dev/online）
/// 三个充值类型（与官方一致）：
///   1. 余额充值   → POST /vip/recharge-money {payId, money}，返回易支付链接 → App 内出码/扫码
///   2. 应用额度充值 → POST /vip/buy {goodsName:"应用额度", count}，站内余额直接到账
///   3. 卡密额度充值 → POST /vip/buy {goodsName:"卡密额度", count}，站内余额直接到账
class RechargePage extends StatefulWidget {
  const RechargePage({super.key, this.balance});

  /// 当前账户余额（由「我的」页带入）
  final String? balance;

  @override
  State<RechargePage> createState() => _RechargePageState();
}

class _RechargePageState extends State<RechargePage>
    with SingleTickerProviderStateMixin {
  final _amountCtrl = TextEditingController();

  // 充值方式 Tab：0=余额 1=应用额度 2=卡密额度
  late TabController _tabCtrl;
  bool _submitting = false;
  bool _loadingMethods = false;

  // 支付方式列表 + （仅余额充值使用，充值用站内余额）
  List<Map<String, dynamic>> _methods = [];
  int? _selectedMethodId;

  double? get _minimumRecharge {
    for (final method in _methods) {
      if (int.tryParse('${method['id']}') == _selectedMethodId) {
        final value = double.tryParse('${method['minPayMoney']}');
        return value != null && value.isFinite && value > 0 ? value : null;
      }
    }
    return null;
  }


  // 充值赠送规则（仅余额充值展示）
  List<Map<String, dynamic>> _giftRules = [];
  bool _giftLoading = true, _giftError = false;
  int _cents(dynamic value) => ((double.tryParse('$value') ?? 0) * 100).round();
  Map<String, dynamic>? get _matchedGift {
    final rules = [..._giftRules]..sort((a, b) => _cents(b['rechargeAmount']).compareTo(_cents(a['rechargeAmount'])));
    for (final rule in rules) {
      if (_cents(_amountCtrl.text) >= _cents(rule['rechargeAmount'])) return rule;
    }
    return null;
  }
  String get _giftMoney => (_cents(_matchedGift?['giftAmount']) / 100).toStringAsFixed(2);
  String get _creditedMoney => ((_cents(_amountCtrl.text) + _cents(_matchedGift?['giftAmount'])) / 100).toStringAsFixed(2);

  String _balance = '';
  bool _loadingPrices = true;
  bool? _isMember;
  Map<String, dynamic> _prices = {};

  static const List<double> _quickAmounts = [10, 30, 50, 100, 200, 500];
  static const List<num> _quotaQuick = [100, 200, 500, 1000];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _tabCtrl.addListener(_onTabChanged);
    _loadPayMethods();
    _loadGiftRules();
    _loadQuotaPrices();
    _amountCtrl.text = '50';
    _amountCtrl.addListener(_amountChanged);
  }
  void _amountChanged() { if (mounted) setState(() {}); }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _amountCtrl.dispose();
    for (final ctrl in _quotaCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  void _onTabChanged() {
    if (!_tabCtrl.indexIsChanging) return;
    // 切到钱包余额 tab 时展示余额
    setState(() {});
  }

  /// 拉取充值支付方式（GET /vip?type=2）
  Future<void> _loadPayMethods() async {
    setState(() => _loadingMethods = true);
    try {
      final res = await Api.getPayMethods();
      if (!mounted) return;
      final list = _extractList(res);
      setState(() {
        _methods = list;
        if (_methods.isNotEmpty && _selectedMethodId == null) {
          _selectedMethodId =
              (_methods.first['id'] as num?)?.toInt() ??
                  int.tryParse('${_methods.first['id']}') ?? 1;
        }
      });
    } catch (_) {
      // 静默：保留默认，提交时后端会校验
    } finally {
      if (mounted) setState(() => _loadingMethods = false);
    }
  }

  /// 拉取充值赠送规则（GET /vip/recharge-gift-rules）
  Future<void> _loadGiftRules() async {
    setState(() { _giftLoading = true; _giftError = false; });
    try {
      final res = await Api.getRechargeGiftRules();
      if (!mounted) return;
      setState(() {
        _giftRules = _extractList(res);
      });
    } catch (_) {
      if (mounted) setState(() => _giftError = true);
    } finally {
      if (mounted) setState(() => _giftLoading = false);
    }
  }

  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is Map) {
      if (data['data'] is List) data = data['data'];
      else if (data['rows'] is List) data = data['rows'];
      else if (data['list'] is List) data = data['list'];
    }
    if (data is List) {
      return data.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    return [];
  }

  /// 提交充值
  Future<void> _recharge() async {
    if (_giftLoading || _giftError) {
      showToast('请先成功加载充值赠送规则');
      return;
    }
    final raw = _amountCtrl.text.trim();
    final money = double.tryParse(raw);
    if (money == null || money <= 0) {
      showToast('请输入正确的充值金额');
      return;
    }
    if (_selectedMethodId == null) {
      showToast('请选择支付方式');
      return;
    }
    final minimum = _minimumRecharge;
    if (minimum != null && money < minimum) {
      showToast('最低充值金额为 ¥${minimum.toStringAsFixed(2)}');
      return;
    }
    if (_submitting) return;
    // 先安全确认（对应网页端下单前弹窗）
    _showSubmitConfirm(money);
  }

  void _showSubmitConfirm(double money) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认支付'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('支付 ¥${money.toStringAsFixed(2)}，赠送 ¥$_giftMoney，预计到账 ¥$_creditedMoney'),
              const Text('您真的要提交订单吗？为保证您的支付环境安全，请检查安全项后付款。',
                  style: TextStyle(fontSize: 13, height: 1.6)),
              const SizedBox(height: 10),
              _checkItem('设备是否处于公共网络下（例如餐厅/地铁等公用网络）'),
              _checkItem('设备是否被连接 VPN'),
              _checkItem('金额一旦支付将不可退款，请考虑清楚后再付款。', isWarn: true),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('取消', style: TextStyle(color: AppColors.textLight)),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _doRecharge(money);
            },
            child: Text('确认支付', style: TextStyle(color: AppColors.primary)),
          ),
        ],
      ),
    );
  }

  Widget _checkItem(String text, {bool isWarn = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isWarn ? Icons.warning_amber_rounded : Icons.info_outline,
            size: 15,
            color: isWarn ? AppColors.warning : AppColors.textLight,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: isWarn ? AppColors.warning : AppColors.textSub,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 真正下单：POST /vip/recharge-money
  /// - 微信/QQ：内嵌 WebView 打开易支付扫码页（可拉起 App / 保存二维码）
  /// - 支付宝：易支付在手机浏览器下会拉起 App 失败，改为「强制浏览器模式」：
  ///   用桌面 UA 解析出二维码图片，原生展示 + 保存到相册，用户用支付宝扫一扫付款
  Future<void> _doRecharge(double money) async {
    setState(() => _submitting = true);
    final payId = _selectedMethodId ?? 1;
    // 支付宝：下单这一步就用桌面 UA，让易支付从源头按电脑端出单，
    // 而不是手机 UA 下单后靠后续跳转才“显示电脑端”但仍存手机版底子。
    final payType = _selectedPayType();
    final desktop = payType == 'alipay';
    try {
      final res =
          await Api.rechargeMoney(payId: payId, money: money, desktop: desktop);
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
        final payName = _methodName();

        // 支付宝：强制浏览器解析二维码 → 原生扫码页（保存 + 支付宝扫一扫）
        if (payType == 'alipay') {
          await _payByAlipayQr(payUrl, payName, money);
          return;
        }

        // 微信 / QQ：内嵌 WebView 打开易支付扫码页
        final paid = await Navigator.of(context).pushNamed('/webview', arguments: {
          'url': payUrl,
          'title': payName,
          // 标记为支付页：WebView 内拦截微信/QQ协议、保存二维码、识别支付成功
          'isPayment': true,
        });
        if (!mounted) return;
        if (paid == true) {
          showToast('充值完成，正在刷新余额');
          await _refreshBalance();
        }
      } else {
        showToast(res['msg']?.toString() ?? '下单失败');
      }
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('请重试')) {
        _showOpenChannelHint();
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 支付宝：用桌面 UA 解析易支付二维码（强制浏览器出码），原生展示并支持保存，
  /// 页面轮询订单状态，支付成功后自动回调到账并刷新余额。
  Future<void> _payByAlipayQr(
      String payUrl, String payName, double money) async {
    try {
      // 桌面 UA 解析出电脑端二维码（与下单一致，避免手机版底子）
      final info = await EpayScanner.resolveQr(
        payUrl,
        timeoutSec: 25,
        userAgent: AppConstants.desktopUA,
      );
      if (!mounted) return;
      if (info == null) {
        // 解析失败：绝不外跳系统浏览器（用户多次要求支付全程留在 App 内）。
        // 改为内嵌 WebView 打开易支付扫码页（同样强制桌面 UA，出电脑端扫码页）；
        // 仍可保存二维码手动扫码；支付完成后同样自动返回刷新余额。
        if (!mounted) return;
        final paid = await Navigator.of(context).pushNamed('/webview',
            arguments: {
              'url': payUrl,
              'title': payName,
              'isPayment': true,
              'userAgent': AppConstants.desktopUA,
            });
        if (!mounted) return;
        if (paid == true) {
          showToast('充值完成，正在刷新余额');
          await _refreshBalance();
        }
        return;
      }
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PayScannerPage(
          qrImageUrl: info.qrImageUrl,
          money: info.money,
          orderNo: info.orderNo,
          payName: payName,
          payType: 'alipay',
        ),
      ));
      // 支付页轮询到账后返回，刷新余额
      if (!mounted) return;
      await _refreshBalance();
    } catch (_) {
      if (!mounted) return;
      showToast('二维码解析失败，请重试');
    }
  }

  String _methodName() {
    for (final m in _methods) {
      final id = int.tryParse('${m['id']}');
      if (id == _selectedMethodId) {
        return (m['name'] ?? '扫码支付').toString();
      }
    }
    return '扫码支付';
  }

  /// 当前选中支付方式的类型标识（wxpay/alipay/qqpay）
  String _selectedPayType() {
    for (final m in _methods) {
      final id = int.tryParse('${m['id']}');
      if (id == _selectedMethodId) {
        return (m['payType'] ?? '').toString().toLowerCase();
      }
    }
    return '';
  }

  void _showOpenChannelHint() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('在线充值暂不可用'),
        content: const Text(
          '后端返回「请重试」，当前账户的在线充值通道可能尚未开通。\n\n'
          '请联系平台方确认 /vip/recharge-money 充值接口是否已开放。',
          style: TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了'),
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
        title: const Text('在线充值'),
        bottom: TabBar(
          controller: _tabCtrl,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSub,
          indicatorColor: AppColors.primary,
          indicatorSize: TabBarIndicatorSize.label,
          labelStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          tabs: const [
            Tab(text: '余额充值'),
            Tab(text: '应用额度充值'),
            Tab(text: '卡密额度充值'),
          ],
        ),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          TabBarView(
            controller: _tabCtrl,
            children: [
              _buildBalanceRecharge(),
              _buildQuotaRecharge('应用额度'),
              _buildQuotaRecharge('卡密额度'),
            ],
          ),
        ],
      ),
    );
  }

  /// 余额充值（原有：选择支付方式 + 金额 → 余额在线充值）
  Widget _buildBalanceRecharge() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildGiftCard(),
        const SizedBox(height: 12),
        _buildBalanceCard(),
        const SizedBox(height: 12),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildAmountField(_amountCtrl, '请输入充值金额（元）'),
              if (_minimumRecharge != null) ...[
                const SizedBox(height: 8),
                Text('最低充值 ¥${_minimumRecharge!.toStringAsFixed(2)}',
                  key: const ValueKey('minimum-recharge-hint'),
                  style: const TextStyle(fontSize: 13, color: AppColors.textSub)),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _quickAmounts.map((v) {
                  final sel = _amountCtrl.text == v.toStringAsFixed(0);
                  return ChoiceChip(
                    label: Text('¥${v.toStringAsFixed(0)}'),
                    selected: sel,
                    onSelected: (_) => setState(() => _amountCtrl.text = v.toStringAsFixed(0)),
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
        ),
        const SizedBox(height: 12),
        _buildPayMethodCard(),
        const SizedBox(height: 24),
        _buildSubmitButton(
          label: '立即充值',
          onTap: _recharge,
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Future<void> _loadQuotaPrices() async {
    setState(() => _loadingPrices = true);
    try {
      await Future.wait<void>([
        Api.getVipRights().then<void>((response) {
          if (!mounted) return;
          final data = response['data'];
          _prices = data is Map ? Map<String, dynamic>.from(data) : {};
        }),
        _refreshQuota(),
      ]);
    } on ApiException {
      _prices = {};
    } finally {
      if (mounted) setState(() => _loadingPrices = false);
    }
  }

  // 后台单价精确到分，乘以会员支付百分比后以万分之一元为单位。
  int? _unitPrice(String kind) {
    final price = double.tryParse('${_prices[kind]}');
    if (_isMember == null || price == null || !price.isFinite || price < 0) {
      return null;
    }
    final reduction = _isMember == true
        ? num.tryParse('${_prices['reduction'] ?? 0}')
        : 0;
    if (reduction == null || !reduction.isFinite || reduction < 0 || reduction > 100) {
      return null;
    }
    return (price * 100).round() * (100 - reduction.toInt());
  }

  String _quotaMoney(int value) {
    final decimals = value % 100 == 0 ? 2 : 4;
    return (value / 10000).toStringAsFixed(decimals);
  }

  /// 应用额度 / 卡密额度充值（直接站内余额到账）
  Widget _buildQuotaRecharge(String goodsName) {
    final ctrl = _quotaCtrl(goodsName);
    final isApp = goodsName == '应用额度';
    final unitPrice = _unitPrice(isApp ? 'app' : 'card');
    final count = int.tryParse(ctrl.text.trim());
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildQuotaBalanceCard(goodsName),
        const SizedBox(height: 12),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '充值数量（$goodsName）',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textMain),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                onChanged: (_) => setState(() {}),
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  hintText: '请输入要充值的 $goodsName 数量',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _quotaQuick.map((v) {
                  final sel = (ctrl.text == '$v');
                  return ChoiceChip(
                    label: Text('$v'),
                    selected: sel,
                    onSelected: (_) => setState(() => ctrl.text = '$v'),
                    selectedColor: AppColors.primary.withOpacity(0.12),
                    labelStyle: TextStyle(
                      color: sel ? AppColors.primary : AppColors.textSub,
                      fontSize: 13,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              if (_loadingPrices)
                const Text('正在读取单价…')
              else if (unitPrice == null)
                TextButton(onPressed: _loadQuotaPrices, child: const Text('价格读取失败，点击重试'))
              else ...[
                Text('${_isMember == true ? '会员单价' : '单价'}  ${_quotaMoney(unitPrice)} 元/${isApp ? '个' : '张'}'),
                const SizedBox(height: 6),
                Text(
                  '预计扣除站内余额  ${count != null && count > 0 ? '¥${_quotaMoney(unitPrice * count)}' : '—'}',
                  style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        _buildSubmitButton(
          label: '立即充值',
          onTap: _loadingPrices || unitPrice == null ? null : () => _buyQuota(ctrl, goodsName),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  // 不同 goodsName 复用各自的 controller（避免切 tab 时丢失输入）
  final Map<String, TextEditingController> _quotaCtrls = {};
  TextEditingController _quotaCtrl(String goodsName) {
    return _quotaCtrls.putIfAbsent(goodsName, () => TextEditingController(text: '100'));
  }

  /// 当前额度（应用/卡密），来自 GET /center/details
  Widget _buildQuotaBalanceCard(String goodsName) {
    final kind = goodsName == '应用额度' ? 'app' : 'card';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('当前 $goodsName',
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 4),
          Text(
            _quotaOf(kind),
            style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  // 已加载的余额/额度
  final Map<String, String> _quotaState = {};
  String _quotaOf(String kind) {
    final v = _quotaState[kind];
    if (v != null && v.isNotEmpty) return v;
    return '--';
  }

  /// 应用/卡密额度充值下单（POST /vip/buy）
  Future<void> _buyQuota(TextEditingController ctrl, String goodsName) async {
    final count = int.tryParse(ctrl.text.trim());
    if (count == null || count <= 0) {
      showToast('请输入正确的充值数量');
      return;
    }
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final res = await Api.buyQuota(goodsName: goodsName, count: count);
      if (!mounted) return;
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '充值成功', success: true);
        await _refreshQuota(); // 刷新额度
      } else {
        showToast(res['msg']?.toString() ?? '充值失败');
      }
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('请重试')) {
        showToast('额度充值暂不可用，请检查站内余额');
      } else {
        showToast('充值失败：$msg');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 刷新余额 + 应用/卡密额度（GET /center/details）
  Future<void> _refreshQuota() async {
    try {
      final res = await Api.getUserInfo();
      if (!mounted) return;
      dynamic data = res['data'];
      if (data is Map) {
        final map = data.cast<String, dynamic>();
        setState(() {
          _balance = _fmtNum(map['money']);
          _isMember = map['isMember'] == true || '${map['isMember']}' == '1';
          _quotaState['app'] = _fmtNum(map['app']);
          _quotaState['card'] = _fmtNum(map['card']);
        });
      }
    } catch (_) {}
  }

  /// 充值赠送活动
  Widget _buildGiftCard() {
    return _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('充值赠送活动', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      if (_giftLoading) const Text('正在读取赠送档位…')
      else if (_giftError) ...[
        const Text('赠送规则读取失败，请重试后充值'),
        TextButton(onPressed: _loadGiftRules, child: const Text('重新加载')),
      ] else ...[
        if (_giftRules.isEmpty) const Text('暂无充值赠送活动')
        else ...[
          Wrap(spacing: 8, runSpacing: 8, children: _giftRules.map((r) => ChoiceChip(
            label: Text('充${_num(r, ['rechargeAmount']).toStringAsFixed(2)}送${_num(r, ['giftAmount']).toStringAsFixed(2)}'),
            selected: identical(_matchedGift, r),
            onSelected: (_) => _amountCtrl.text = _num(r, ['rechargeAmount']).toStringAsFixed(2),
          )).toList()),
          const Text('达到多个档位时只享受最高档，不叠加。', style: TextStyle(fontSize: 12)),
        ],
        const Divider(),
        Text('支付金额：¥${(_cents(_amountCtrl.text) / 100).toStringAsFixed(2)}'),
        Text('赠送金额：¥$_giftMoney'),
        Text('预计到账：¥$_creditedMoney', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary)),
        const Text('实际赠送按创建订单时的活动规则计算。', style: TextStyle(fontSize: 12)),
      ],
    ]));
  }

  num _num(Map<String, dynamic> m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v is num) return v;
      final p = num.tryParse('$v');
      if (p != null) return p;
    }
    return 0;
  }

  Widget _buildBalanceCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('账户余额（元）',
              style: TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 4),
          Text(
            _balanceOf(),
            style: const TextStyle(
                color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  String _balanceOf() {
    if (_balance.isNotEmpty) return _balance;
    final b = widget.balance;
    if (b != null && b.isNotEmpty) return b;
    return '--';
  }

  /// 支付完成后刷新余额（GET /center/details）
  Future<void> _refreshBalance() async {
    try {
      final res = await Api.getUserInfo();
      if (!mounted) return;
      dynamic data = res['data'];
      if (data is Map) {
        dynamic b = data['balance'] ?? data['money'] ?? data['remaining'];
        if (b != null && b.toString().isNotEmpty) {
          setState(() => _balance = b.toString());
        }
      }
    } catch (_) {}
  }

  Widget _buildAmountField(TextEditingController ctrl, String hint) {
    return TextField(
      controller: ctrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        hintText: hint,
        prefixText: '¥ ',
        prefixStyle: const TextStyle(color: AppColors.textSub),
      ),
    );
  }

  String _fmtNum(dynamic v) {
    if (v == null) return '';
    final n = num.tryParse('$v');
    if (n == null) return '$v';
    return n % 1 == 0 ? n.toStringAsFixed(0) : n.toString();
  }

  Widget _buildPayMethodCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('支付方式',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textMain)),
          const SizedBox(height: 8),
          if (_loadingMethods && _methods.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox(
                  width: 20, height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (_methods.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('暂无可用支付方式',
                  style: TextStyle(fontSize: 13, color: AppColors.textLight)),
            )
          else
            ..._methods.map((m) => _payRow(m)).toList(),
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
      'alipay' => (Icons.account_balance_wallet_outlined, const Color(0xFF1677FF)),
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
                  style: const TextStyle(fontSize: 14, color: AppColors.textMain)),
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

  Widget _buildSubmitButton({required String label, VoidCallback? onTap}) {
    return SizedBox(
      height: 48,
      child: FilledButton(
        onPressed: _submitting ? null : onTap,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: _submitting
            ? const SizedBox(
                width: 22, height: 22,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : Text(label,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return GlassCard(
      child: child,
    );
  }
}
