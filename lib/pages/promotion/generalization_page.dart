import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// «推广中心» 页（对应 uni-app 的 generalization / 推广中心）
/// 加载 Api.getGeneralization()，返回 data 为包含推广数据的 Map，
/// 字段取值做防御式处理（常见中英文键候选）。
class GeneralizationPage extends StatefulWidget {
  const GeneralizationPage({super.key});

  @override
  State<GeneralizationPage> createState() => _GeneralizationPageState();
}

class _GeneralizationPageState extends State<GeneralizationPage> {
  String _appId = '';

  Map<String, dynamic> _data = {};
  bool _loading = true;

  /// 平台公告/广告（GET /center/adv），元素示例：
  /// {id, title, url(图片), clickUrl(跳转链接)}
  List<Map<String, dynamic>> _advList = [];

  @override
  void initState() {
    super.initState();
    // appId 从路由参数防御式解析（推广中心可无 appId，但保持规范）
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      _appId = (args['appId'] ?? '').toString();
    }
    if (_appId.isEmpty && args is Map) {
      final app = args['app'];
      if (app is Map) {
        _appId = (app['appId'] ?? app['id'] ?? '').toString();
      }
    }
    _load();
  }

  /// 加载推广数据
  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Api.getGeneralization();
      dynamic data = res['data'];
      if (data is Map) {
        final map = data.cast<String, dynamic>();
        // data 下可能还有一层 data
        if (map['data'] is Map) {
          map.addAll((map['data'] as Map).cast<String, dynamic>());
        }
        if (mounted) setState(() => _data = map);
      } else if (data == null) {
        // 兜底：直接用响应整体
        final map = res.cast<String, dynamic>();
        map.remove('code');
        map.remove('msg');
        if (mounted) setState(() => _data = map);
      } else {
        if (mounted) setState(() => _data = {});
      }
    } catch (_) {
      if (mounted) setState(() => _data = {});
      showToast('获取推广数据失败');
    } finally {
      await _loadAdv();
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 加载平台公告/广告（GET /center/adv），失败静默
  Future<void> _loadAdv() async {
    try {
      final res = await Api.getPlatformAdv();
      final data = res['data'];
      if (data is List) {
        final list = data
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
        if (mounted) setState(() => _advList = list);
      }
    } catch (_) {
      // 公告/广告获取失败不影响主数据
    }
  }

  /// 防御式取值：按候选键依次取第一个非空值
  String _value(List<String> keys, [String fallback = '']) {
    for (final k in keys) {
      final v = _data[k];
      if (v != null) {
        final s = v.toString();
        if (s.isNotEmpty && s != 'null') return s;
      }
    }
    return fallback;
  }

  /// 数字取值
  String _number(List<String> keys) {
    final v = _value(keys);
    if (v.isEmpty) return '0';
    final n = double.tryParse(v);
    return n != null ? n.toStringAsFixed(2) : v;
  }

  String get _promoCode =>
      _value(['code', 'promoCode', 'promotionCode', 'inviteCode', '推广码']);
  String get _promoLink =>
      _value(['link', 'url', 'inviteUrl', 'promotionUrl', 'promotionLink',
          'invite', '推广链接', '推广地址', '邀请链接']);
  String get _money =>
      _number(['money', 'amount', 'totalMoney', 'sumMoney', 'promotionMoney',
          '累计金额', '总金额']);
  String get _member =>
      _value(['member', 'memberCount', 'vip', 'vipCount', '会员']);
  String get _card =>
      _value(['card', 'cardCount', 'cardNum', '卡密']);
  String get _open =>
      _value(['open', 'register', 'regCount', '开放']);

  String get _promoNo => _promoCode;

  String get _linkWhenCode {
    final link = _promoLink;
    if (link.isNotEmpty) return link;
    final code = _promoCode;
    if (code.isNotEmpty) return code;
    return '';
  }

  /// 复制推广链接
  Future<void> _copyLink() async {
    final text = _linkWhenCode;
    if (text.isEmpty) {
      showToast('暂无推广链接');
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showToast('复制成功', success: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('推广中心'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          _loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      _buildOverviewCard(),
                      const SizedBox(height: 16),
                      _buildLinkCard(),
                      const SizedBox(height: 16),
                      if (_advList.isNotEmpty) ...[
                        _buildNoticeCard(),
                        const SizedBox(height: 16),
                      ],
                      _buildDetailCard(),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
        ],
      ),
    );
  }

  /// 平台文案是否来自真实接口
  String get _advText =>
      _value(['adv', 'desc', 'description', 'content', '介绍', '平台文案']);

  /// 是否开放（open 为布尔或数字）
  String get _openText {
    final raw = _data['open'];
    if (raw is bool) {
      return raw ? '已开放' : '未开放';
    }
    if (raw is num) return raw == 1 ? '已开放' : (raw == 0 ? '未开放' : '$raw');
    if (raw is String) {
      final s = raw.toLowerCase();
      if (s == 'true' || s == '1') return '已开放';
      if (s == 'false' || s == '0') return '未开放';
    }
    final v = _open;
    return v.isEmpty ? '-' : v;
  }

  /// 推广概览卡片
  Widget _buildOverviewCard() {
    final items = <_StatItem>[
      _StatItem('累计金额', '￥$_money', Icons.payments_outlined, AppColors.danger),
      _StatItem('推广码', _promoNo.isEmpty ? '暂未生成' : _promoNo,
          Icons.qr_code_2, AppColors.info),
      _StatItem('会员', _member.isEmpty ? '-' : _member,
          Icons.group_outlined, AppColors.purple),
      _StatItem('卡密', _card.isEmpty ? '-' : _card,
          Icons.confirmation_number_outlined, AppColors.success),
      _StatItem('开放/注册', _openText,
          Icons.person_add_alt_outlined, AppColors.accentGreen),
    ];
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('推广概览',
              style: TextStyle(
                  fontSize: 15,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('数据以实际结算为准',
              style: TextStyle(fontSize: 12, color: AppColors.textLight)),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 8,
            childAspectRatio: 1.3,
            children: items
                .map(
                  (e) => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(e.icon, size: 24, color: e.color),
                      const SizedBox(height: 6),
                      Text(e.label,
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.textSub),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(e.value,
                          style: TextStyle(
                              fontSize: 14,
                              color: e.color,
                              fontWeight: FontWeight.w700),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ],
                  ),
                )
                .toList(),
          ),
          // 平台文案（adv）完整展示
          if (_advText.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.tagBlueBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.campaign_outlined, size: 16),
                      const SizedBox(width: 6),
                      const Text('平台介绍',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _advText,
                    style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSub,
                        height: 1.6),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 推广链接卡片
  Widget _buildLinkCard() {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('推广链接',
              style: TextStyle(
                  fontSize: 15,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(_linkWhenCode.isEmpty ? '暂无推广链接' : _linkWhenCode,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 13, color: AppColors.textSub)),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: _copyLink,
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: AppColors.primaryGradient,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.copy, color: Colors.white, size: 18),
                  SizedBox(width: 6),
                  Text('复制推广链接',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 平台/平台活动公告卡片（来源 GET /center/adv）
  Widget _buildNoticeCard() {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('平台公告',
              style: TextStyle(
                  fontSize: 15,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ..._advList.map(
            (a) => InkWell(
              onTap: () => _openAdvUrl(a['clickUrl']?.toString() ?? ''),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        a['title']?.toString() ?? '公告',
                        style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSub,
                            height: 1.4),
                      ),
                    ),
                    if ((a['clickUrl']?.toString() ?? '').isNotEmpty)
                      const Icon(Icons.open_in_new,
                          size: 14, color: AppColors.textLight),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 打开公告/广告跳转链接
  Future<void> _openAdvUrl(String url) async {
    if (url.isEmpty) {
      showToast('该公告暂无详情');
      return;
    }
    final ok = await launchUrl(Uri.parse(url));
    if (!ok && mounted) showToast('无法打开链接');
  }

  /// 推广说明卡片：平台文案完整展示
  Widget _buildDetailCard() {
    final text = _advText;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('推广说明',
              style: TextStyle(
                  fontSize: 15,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(
            text.isNotEmpty
                ? text
                : '复制上方推广链接并分享给好友，好友通过链接注册或购买后，'
                    '收益将累计到您的账户，可前往「订单记录」查看结算明细。',
            style: const TextStyle(
                fontSize: 13, color: AppColors.textSub, height: 1.6),
          ),
        ],
      ),
    );
  }
}

/// 统计项数据
class _StatItem {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  _StatItem(this.label, this.value, this.icon, this.color);
}