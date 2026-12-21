import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import '../../widgets/gradient_button.dart';
import 'agent_common.dart';

/// 代理端-应用申请页（对应网页端 /agt/agent-apply）
/// 顶部「提交申请」按钮 + 申请记录列表（状态：0等待 1成功 2被拒）
class AgentApplyPage extends StatefulWidget {
  const AgentApplyPage({super.key});

  @override
  State<AgentApplyPage> createState() => _AgentApplyPageState();
}

class _AgentApplyPageState extends State<AgentApplyPage> {
  List<Map<String, dynamic>> _list = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 应用申请记录（GET /agent/app/apply）
  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Api.agentAppApplyList();
      if (res['code'] == 1 && res['data'] is List) {
        final list = (res['data'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (mounted) {
          setState(() {
            _list = list;
            _loading = false;
          });
        }
      } else {
        if (mounted) setState(() => _loading = false);
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 提交应用申请（POST /agent/app/apply）
  Future<void> _submit() async {
    final result = await _showApplyDialog();
    if (result == null || !mounted) return;
    try {
      await Api.agentAppApplySubmit({
        'reason': result['reason'],
        'agentKey': result['agentKey'],
      });
      showToast('提交成功');
      await _load();
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '提交失败');
    }
  }

  /// 提交申请弹窗：申请理由 + 上级密钥
  Future<Map<String, String>?> _showApplyDialog() async {
    final reasonCtrl = TextEditingController();
    final keyCtrl = TextEditingController();
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFF7F8FB),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('提交申请',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: reasonCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: '申请理由',
                hintText: '请输入申请理由',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: keyCtrl,
              decoration: const InputDecoration(
                labelText: '上级密钥',
                hintText: '请输入上级密钥',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              final reason = reasonCtrl.text.trim();
              final agentKey = keyCtrl.text.trim();
              if (reason.isEmpty) {
                showToast('请输入申请理由');
                return;
              }
              if (agentKey.isEmpty) {
                showToast('请输入上级密钥');
                return;
              }
              Navigator.pop(ctx, {'reason': reason, 'agentKey': agentKey});
            },
            child: const Text('提交'),
          ),
        ],
      ),
    );
    return result;
  }

  /// 申请状态：0等待 1成功 2被拒
  (String, Color) _statusOf(int status) {
    switch (status) {
      case 0:
        return ('等待', AppColors.warning);
      case 1:
        return ('成功', AppColors.success);
      case 2:
        return ('被拒', AppColors.danger);
      default:
        return ('未知', AppColors.textLight);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
            children: [
              const GlassNavBar(title: '应用申请'),
              Padding(
                padding: const EdgeInsets.all(16),
                child: GradientButton(
                  text: '提交申请',
                  onPressed: _submit,
                ),
              ),
              Expanded(child: _buildList()),
            ],
          ),
        ],
      ),
    );
  }

  /// 申请记录列表
  Widget _buildList() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_list.isEmpty) {
      return const Center(
        child: Text('暂无申请记录',
            style: TextStyle(fontSize: 13, color: AppColors.textLight)),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: _list.length,
      itemBuilder: (_, i) => _buildCard(_list[i]),
    );
  }

  /// 申请记录卡片：理由/密钥/时间/状态
  Widget _buildCard(Map<String, dynamic> item) {
    final status = int.tryParse('${item['status'] ?? 0}') ?? 0;
    final (label, color) = _statusOf(status);
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('申请理由',
                  style:
                      TextStyle(fontSize: 13, color: AppColors.textLight)),
              const Spacer(),
              StatusTag(label, color: color),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            item['reason']?.toString() ?? '-',
            style: const TextStyle(fontSize: 14, color: AppColors.textMain),
          ),
          const SizedBox(height: 10),
          _infoRow('上级密钥', item['agentKey']?.toString() ?? '-'),
          _infoRow('申请时间', item['createTime']?.toString() ?? '-'),
        ],
      ),
    );
  }

  /// 信息行
  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style:
                  const TextStyle(fontSize: 13, color: AppColors.textLight)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(value,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textMain)),
          ),
        ],
      ),
    );
  }
}
