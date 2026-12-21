import '../app_manage/key_config_page.dart';
import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// «单码卡密详情» 编辑页（对应 uni-app 的单码卡密详情）
/// 路由参数：cardId / appId（appId 也可来自 app map）
class SingleCardDetailPage extends StatefulWidget {
  const SingleCardDetailPage({super.key});

  @override
  State<SingleCardDetailPage> createState() => _SingleCardDetailPageState();
}

class _SingleCardDetailPageState extends State<SingleCardDetailPage> {
  String _appId = '';
  String _cardId = '';

  Map<String, dynamic> _card = {};
  bool _loading = true;
  int _detailRequest = 0;

  /// 详情页是否有过变更（改备注/到期/机器码/IP/解绑），返回时回传 true 供列表刷新
  bool _changed = false;

  bool _initialized = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map<String, dynamic>) {
      _appId = (args['appId'] ?? '').toString();
      _cardId = (args['cardId'] ?? args['id'] ?? '').toString();
    } else if (args is Map) {
      final map = args.cast<String, dynamic>();
      _appId = (map['appId'] ?? '').toString();
      _cardId = (map['cardId'] ?? map['id'] ?? '').toString();
    }
    // appId 兜底：从 app map 中取
    if (_appId.isEmpty && args is Map) {
      final app = args['app'];
      if (app is Map) {
        _appId = (app['appId'] ?? app['id'] ?? '').toString();
      }
    }
    _loadCardInfo();
  }

  /// 加载单码卡密详情
  Future<void> _loadCardInfo() async {
    final request = ++_detailRequest;
    if (_cardId.isEmpty) {
      if (mounted) {
        setState(() => _loading = false);
      }
      showToast('卡密ID无效');
      return;
    }
    try {
      final res = await Api.getSingleCardInfo({'appId': _appId, 'id': _cardId});
      if (!mounted || request != _detailRequest) return;
      // 真实返回结构：{ "config": {...}, "card": { id, card, mark, mac, ip, endTime, ... } }
      dynamic data = res['data'] ?? res;
      if (data is Map) {
        final cardObj = data['card'];
        final map = (cardObj is Map ? cardObj : data).cast<String, dynamic>();
        if (mounted) {
          setState(() {
            _card = map;
          });
        }
      } else {
        if (mounted) setState(() => _card = {});
      }
    } catch (_) {
      if (!mounted || request != _detailRequest) return;
      if (mounted) setState(() => _card = {});
      showToast('获取卡密详情失败');
    } finally {
      if (mounted && request == _detailRequest) setState(() => _loading = false);
    }
  }

  String _field(List<String> keys, [String fallback = '']) {
    for (final k in keys) {
      final v = _card[k];
      if (v != null && v.toString().isNotEmpty) {
        return v.toString();
      }
    }
    return fallback;
  }

  String get _cardNo => _field(['card', 'cardNo', 'cardNumber', 'key'], '无');
  String get _endTime =>
      _field(['endTime', 'expireTime', 'expire', 'expiry'], '');
  String get _mark => _field(['mark', 'remark', 'note', 'cardMark'], '');
  String get _mac => _field(['mac', 'macAddress', 'macAddr'], '');
  String get _ip => _field(['ip', 'ipAddress', 'ipAddr'], '');

  /// 通用输入弹窗并执行保存
  Future<void> _openEditDialog(
    String title,
    String initial, {
    required String hint,
    Future<void> Function(String value)? onSave,
  }) async {
    final ctrl = TextEditingController(text: initial);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () async {
              final value = ctrl.text.trim();
              Navigator.pop(ctx);
              if (value.isEmpty && title.contains('备注') == false) {
                showToast('请输入内容');
                return;
              }
              try {
                await onSave?.call(value);
                _changed = true;
                if (mounted) {
                  showToast('成功', success: true);
                  _loadCardInfo();
                }
              } catch (_) {
                if (mounted) showToast('操作失败');
              }
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  /// 修改备注
  void _editMark() {
    _openEditDialog('修改备注', _mark, hint: '请输入备注', onSave: (v) async {
      await Api.updateCardsMark({
        'appId': _appId,
        'cardIds': [_cardId],
        'mark': v
      });
    });
  }

  /// 修改到期时间
  void _editEndTime() {
    _openEditDialog('修改到期时间', _endTime, hint: '请输入新的到期时间', onSave: (v) async {
      await Api.updateCardEndTime(
          {'appId': _appId, 'cardId': _cardId, 'endTime': v});
    });
  }

  /// 修改机器码
  void _editMac() {
    _openEditDialog('修改机器码', _mac, hint: '请输入机器码/设备码', onSave: (v) async {
      await Api.updateCardMac({'appId': _appId, 'cardId': _cardId, 'mac': v});
    });
  }

  /// 修改IP
  void _editIp() {
    _openEditDialog('修改IP', _ip, hint: '请输入IP地址', onSave: (v) async {
      await Api.updateCardIp({'appId': _appId, 'cardId': _cardId, 'ip': v});
    });
  }

  /// 解绑
  Future<void> _unbind() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('解绑卡密'),
        content: const Text('确定要解绑该卡密吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定解绑'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await Api.singleUnbind({
        'appId': _appId,
        'ids': [_cardId]
      });
      _changed = true;
      if (mounted) {
        await _loadCardInfo();
        if (mounted) showToast('解绑成功', success: true);
      }
    } catch (_) {
      if (mounted) showToast('解绑失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // 拦截系统返回/手势返回，手动带变更标志返回，供列表页刷新备注等字段
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          Navigator.of(context).pop(_changed);
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.pageBg,
        appBar: AppBar(
          title: const Text('卡密详情'),
          automaticallyImplyLeading: false,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(_changed),
          ),
        ),
        body: Stack(
          children: [
            const GlassBackground(),
            _loading
                ? Center(
                    child: CircularProgressIndicator(color: AppColors.primary))
                : RefreshIndicator(
                    onRefresh: _loadCardInfo,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      children: [
                        // 卡密号提示（信息展示已在列表展开区，此处仅保留编辑操作）
                        GlassCard(
                          child: Row(
                            children: [
                              Icon(Icons.card_membership,
                                  size: 18, color: AppColors.primary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _cardNo,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    color: AppColors.textMain,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        _buildActionCard(),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  /// 操作按钮卡片
  Widget _buildActionCard() {
    final actions = <Widget>[
      _buildActionBtn('单卡安全配置', Icons.security, () async {
        await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => KeyConfigPage(cardId: _cardId)));
        if (mounted) {
          _changed = true;
          await _loadCardInfo();
        }
      }),
      _buildActionBtn('恢复应用安全配置', Icons.restore, () async {
        final confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: const Text('恢复应用安全配置'),
                    content: const Text('清除这张卡的独立配置，改为跟随应用配置？'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('取消')),
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('恢复'))
                    ]));
        if (confirmed != true) return;
        try {
          await Api.resetSingleCardConfig(_cardId);
          _changed = true;
          if (mounted) await _loadCardInfo();
        } catch (_) {}
      }),
      _buildActionBtn('修改备注', Icons.edit_note, _editMark),
      _buildActionBtn('修改到期时间', Icons.update, _editEndTime),
      _buildActionBtn('修改机器码', Icons.laptop_mac, _editMac),
      _buildActionBtn('修改IP', Icons.language, _editIp),
    ];
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('编辑操作',
              style: TextStyle(
                  fontSize: 15,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          for (var i = 0; i < actions.length; i++) ...[
            actions[i],
            if (i < actions.length - 1) const SizedBox(height: 10),
          ],
          const SizedBox(height: 4),
          // 解绑
          GestureDetector(
            onTap: _unbind,
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: AppColors.dangerGradient,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text('解绑',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionBtn(String label, IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: AppColors.tagBlueBg.withOpacity(0.4),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.borderLight),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.primary),
            const SizedBox(width: 8),
            Text(label,
                style:
                    const TextStyle(fontSize: 14, color: AppColors.textMain)),
            const Spacer(),
            const Icon(Icons.chevron_right,
                size: 18, color: AppColors.textLight),
          ],
        ),
      ),
    );
  }
}
