import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';

/// 代理端导出卡密弹窗：布局与开发者端一致，数据通过代理端列表接口获取。
Future<void> showAgentExportDialog(
  BuildContext context, {
  required String appId,
  required String appName,
  required bool isMember,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _AgentExportDialog(
      appId: appId,
      appName: appName,
      isMember: isMember,
    ),
  );
}

class _AgentExportDialog extends StatefulWidget {
  const _AgentExportDialog({
    required this.appId,
    required this.appName,
    required this.isMember,
  });

  final String appId;
  final String appName;
  final bool isMember;

  @override
  State<_AgentExportDialog> createState() => _AgentExportDialogState();
}

class _AgentExportDialogState extends State<_AgentExportDialog> {
  int _condition = 0;
  int _type = 0;

  static const _cardTypes = [
    '小时卡',
    '天卡',
    '周卡',
    '半月卡',
    '月卡',
    '季度卡',
    '半年卡',
    '年卡',
    '永久卡',
    '次数卡',
  ];
  static const _conditions = ['仅导出最近100条未使用', '仅导出最近100条'];

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('导出卡密', style: TextStyle(fontSize: 18)),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDF6EC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFF8E5C2)),
                ),
                child: const Text(
                  '提示：由于数据量较大，导出上限为 100 条；请勿重复导出，导出的内容一致。',
                  style: TextStyle(fontSize: 12, color: Color(0xFFB76E00)),
                ),
              ),
              const SizedBox(height: 16),
              const Text('导出条件',
                  style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSub,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              for (var i = 0; i < _conditions.length; i++)
                InkWell(
                  onTap: () => setState(() => _condition = i),
                  child: Row(
                    children: [
                      Icon(
                        _condition == i
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        size: 18,
                        color: _condition == i
                            ? AppColors.primary
                            : AppColors.textLight,
                      ),
                      const SizedBox(width: 6),
                      Text(_conditions[i],
                          style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              const Text('导出类型',
                  style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSub,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < _cardTypes.length; i++)
                    GestureDetector(
                      onTap: () => setState(() => _type = i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: _type == i
                              ? AppColors.primary.withOpacity(0.1)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: _type == i
                                  ? AppColors.primary
                                  : AppColors.border),
                        ),
                        child: Text(_cardTypes[i],
                            style: TextStyle(
                                fontSize: 13,
                                color: _type == i
                                    ? AppColors.primary
                                    : AppColors.textSub,
                                fontWeight: _type == i
                                    ? FontWeight.w600
                                    : FontWeight.w400)),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消', style: TextStyle(color: AppColors.textSub)),
        ),
        ElevatedButton(
          onPressed: _doExport,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
          child: const Text('提交', style: TextStyle(color: Colors.white)),
        ),
      ],
    );
  }

  Future<void> _doExport() async {
    final appId = widget.appId;
    final isMember = widget.isMember;
    final condition = _condition;
    final type = _type;
    Navigator.of(context).pop();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AgentExportResultDialog(
        appId: appId,
        isMember: isMember,
        condition: condition,
        type: type,
      ),
    );
  }
}

class _AgentExportResultDialog extends StatefulWidget {
  const _AgentExportResultDialog({
    required this.appId,
    required this.isMember,
    required this.condition,
    required this.type,
  });

  final String appId;
  final bool isMember;
  final int condition;
  final int type;

  @override
  State<_AgentExportResultDialog> createState() =>
      _AgentExportResultDialogState();
}

class _AgentExportResultDialogState extends State<_AgentExportResultDialog> {
  List<String> _cards = [];
  bool _loading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _loadCards();
  }

  Future<void> _loadCards() async {
    try {
      final data = <String, dynamic>{
        'appId': int.tryParse(widget.appId) ?? widget.appId,
        'current': 1,
        'pagesSize': 100,
        'card': '',
        'cardType': widget.type,
        'cardDisable': 3,
      };
      Map<String, dynamic> res;
      if (widget.isMember) {
        data['cardTypeMode'] = 'exact';
        res = await Api.agentRechargeList(data);
      } else {
        data['cardTypeMode'] = 'exact';
        res = await Api.agentSingleList(data);
      }
      dynamic raw = res['data'] ?? res;
      List list = [];
      if (raw is Map) {
        for (final k in ['data', 'records', 'list', 'rows']) {
          if (raw[k] is List) {
            list = raw[k] as List;
            break;
          }
        }
      } else if (raw is List) {
        list = raw;
      }
      final cards = <String>[];
      for (final item in list.whereType<Map>()) {
        final m = item.cast<String, dynamic>();
        if (widget.condition == 0) {
          if (widget.isMember) {
            if ((m['isUsed'] ?? 0).toString() == '1') continue;
          } else {
            final from = (m['fromTime'] ?? m['useTime'] ?? '').toString();
            if (from.isNotEmpty) continue;
          }
        }
        final card = (m['card'] ??
                m['cardNo'] ??
                m['cardNumber'] ??
                m['key'] ??
                m['code'] ??
                '')
            .toString();
        if (card.isNotEmpty) cards.add(card);
      }
      if (!mounted) return;
      setState(() {
        _cards = cards;
        _loading = false;
        if (cards.isEmpty) _error = '暂无符合条件的卡密数据';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '导出失败，请重试';
      });
    }
  }

  Future<void> _copyAll() async {
    if (_cards.isEmpty) {
      showToast('无可复制的卡密');
      return;
    }
    await Clipboard.setData(ClipboardData(text: _cards.join('\n')));
    showToast('已复制 ${_cards.length} 个卡密', success: true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          const Text('导出结果', style: TextStyle(fontSize: 18)),
          const Spacer(),
          Text('共 ${_cards.length} 个',
              style: const TextStyle(
                  fontSize: 13, color: AppColors.textLight)),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        height: 300,
        child: _loading
            ? Center(
                child: CircularProgressIndicator(color: AppColors.primary))
            : _error.isNotEmpty
                ? Center(
                    child: Text(_error,
                        style: const TextStyle(color: AppColors.textSub)))
                : Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8F9FA),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        _cards.join('\n'),
                        style: const TextStyle(
                            fontSize: 13,
                            fontFamily: 'monospace',
                            height: 1.6,
                            color: Color(0xFF303133)),
                      ),
                    ),
                  ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭', style: TextStyle(color: AppColors.textSub)),
        ),
        ElevatedButton(
          onPressed: _loading ? null : _copyAll,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
          child: const Text('复制全部', style: TextStyle(color: Colors.white)),
        ),
      ],
    );
  }
}
