import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import '../../widgets/gradient_button.dart';
import 'agent_common.dart';

/// 代理端-下级代理页（对应网页端 /agt/agent-level）
/// 双 Tab：下级代理（列表/充值/删除/权限开关）+ 代理审批（通过/驳回）
class AgentLevelPage extends StatefulWidget {
  const AgentLevelPage({super.key});

  @override
  State<AgentLevelPage> createState() => _AgentLevelPageState();
}

class _AgentLevelPageState extends State<AgentLevelPage> {
  String? _appId;
  String _appName = '';

  // 下级代理
  List<Map<String, dynamic>> _subList = [];
  Map<String, dynamic> _self = {};
  bool _loadingSub = true;

  // 代理审批
  List<Map<String, dynamic>> _applyList = [];
  bool _loadingApply = true;
  Timer? _applyTimer;

  @override
  void initState() {
    super.initState();
    // 代理审批列表自动刷新，避免新申请必须手动下拉才出现。
    _applyTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted && _appId != null && _appId!.isNotEmpty) {
        _loadApply(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _applyTimer?.cancel();
    super.dispose();
  }

  /// 切换应用后同时刷新两个 Tab
  void _onAppSelected(String? id, String name) {
    if (id == null || id.isEmpty) return;
    setState(() {
      _appId = id;
      _appName = name;
    });
    _loadSub();
    _loadApply();
  }

  /// 下级代理列表（GET /agent/common/list/{appId}）
  Future<void> _loadSub() async {
    final appId = _appId;
    if (appId == null || appId.isEmpty) return;
    setState(() => _loadingSub = true);
    try {
      final res = await Api.agentSubList(appId);
      if (res['code'] == 1 && res['data'] is Map) {
        final data = (res['data'] as Map).cast<String, dynamic>();
        final list = (data['data'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (mounted) {
          setState(() {
            _subList = list;
            _self = data['self'] is Map
                ? Map<String, dynamic>.from(data['self'] as Map)
                : {};
            _loadingSub = false;
          });
        }
      } else {
        if (mounted) setState(() => _loadingSub = false);
      }
    } catch (_) {
      if (mounted) setState(() => _loadingSub = false);
    }
  }

  /// 代理审批列表（GET /agent/common/apply/list/{appId}）
  Future<void> _loadApply({bool silent = false}) async {
    final appId = _appId;
    if (appId == null || appId.isEmpty) return;
    if (silent && _loadingApply) return;
    if (!silent) setState(() => _loadingApply = true);
    try {
      final res = await Api.agentApplyList(appId);
      if (res['code'] == 1 && res['data'] is List) {
        final list = (res['data'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (mounted) {
          setState(() {
            _applyList = list;
            _loadingApply = false;
          });
        }
      } else {
        if (mounted) setState(() => _loadingApply = false);
      }
    } catch (_) {
      if (mounted && !silent) setState(() => _loadingApply = false);
    }
  }

  /// 给下级代理充值（POST /agent/common/recharge）
  Future<void> _recharge(Map<String, dynamic> item) async {
    final appId = _appId;
    if (appId == null || appId.isEmpty) return;
    final agentId = item['agentId'];
    final amount = await _showAmountDialog('给下级代理充值', '充值金额');
    if (amount == null || !mounted) return;
    try {
      await Api.agentSubRecharge({
        'money': amount,
        'appId': appId,
        'agentId': agentId,
      });
      showToast('充值成功');
      await _loadSub();
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '充值失败');
    }
  }

  /// 删除代理（DELETE /agent/common/delete，二次确认）
  Future<void> _deleteSub(Map<String, dynamic> item) async {
    final appId = _appId;
    if (appId == null || appId.isEmpty) return;
    final agentId = item['agentId'];
    final nickname = item['nickname']?.toString() ?? '该代理';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFF7F8FB),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('删除代理',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        content: Text('确定要删除「$nickname」吗？删除后无法恢复。',
            style: const TextStyle(fontSize: 14, color: AppColors.textSub)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await Api.agentSubDelete({'agentId': agentId, 'appId': appId});
      showToast('删除成功');
      await _loadSub();
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '删除失败');
    }
  }

  /// 权限开关（GET /agent/common/auth）
  /// [field] 为列表字段（hasUnbind/hasDisable/hasChildren/isDisable），
  /// [authName] 为接口参数（has_unbind/has_disable/has_children/is_disable），
  /// [val] 为开关目标状态：true=有权限(0)，false=无权限(1)。
  Future<void> _toggleAuth(
      Map<String, dynamic> item, String field, String authName, bool val) async {
    final appId = _appId;
    if (appId == null || appId.isEmpty) return;
    final agentId = item['agentId'];
    final status = val ? 0 : 1; // 0有权限 1无权限
    try {
      await Api.agentSubAuth({
        'appId': appId,
        'authName': authName,
        'agentId': agentId,
        'status': status,
      });
      showToast(val ? '已开启权限' : '已关闭权限');
      await _loadSub();
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '操作失败');
    }
  }

  /// 审核代理申请（POST /agent/common/handle，status:1通过 2驳回）
  Future<void> _handleApply(Map<String, dynamic> item, int status) async {
    final appId = _appId;
    if (appId == null || appId.isEmpty) return;
    try {
      await Api.agentApplyHandle({
        'key': item['agentKey'],
        'status': status,
        'id': item['id'],
        'appId': appId,
      });
      showToast(status == 1 ? '已通过' : '已驳回');
      await _loadApply();
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '操作失败');
    }
  }

  /// 金额输入弹窗
  Future<double?> _showAmountDialog(String title, String label) async {
    final ctrl = TextEditingController();
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFF7F8FB),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: ctrl,
          keyboardType:
              const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: label,
            hintText: '请输入金额',
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(ctrl.text.trim());
              if (v == null || v <= 0) {
                showToast('请输入有效金额');
                return;
              }
              Navigator.pop(ctx, v);
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
    return value;
  }

  /// 角色标签：agentRole 0总代理 1一级 2二级
  (String, Color) _roleOf(int role) {
    switch (role) {
      case 0:
        return ('总代理', AppColors.purple);
      case 1:
        return ('一级代理', AppColors.info);
      case 2:
        return ('二级代理', AppColors.success);
      default:
        return ('代理', AppColors.textLight);
    }
  }

  /// 申请状态：0等待 1成功 2被拒
  (String, Color) _applyStatus(int status) {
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
          DefaultTabController(
            length: 2,
            child: Column(
              children: [
                const GlassNavBar(title: '下级代理'),
                AgentAppSelector(
                  appType: '2',
                  selectedAppId: _appId,
                  selectedAppName: _appName,
                  onSelected: _onAppSelected,
                ),
                TabBar(
                  labelColor: AppColors.primary,
                  unselectedLabelColor: AppColors.textSub,
                  indicatorColor: AppColors.primary,
                  indicatorSize: TabBarIndicatorSize.label,
                  labelStyle:
                      const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  tabs: const [
                    Tab(text: '下级代理'),
                    Tab(text: '代理审批'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _buildSubList(),
                      _buildApplyList(),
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

  /// 下级代理列表（顶部展示自身信息卡片）
  Widget _buildSubList() {
    if (_loadingSub) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_subList.isEmpty && _self.isEmpty) {
      return const Center(
        child: Text('暂无下级代理',
            style: TextStyle(fontSize: 13, color: AppColors.textLight)),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _subList.length + (_self.isEmpty ? 0 : 1),
      itemBuilder: (_, i) {
        if (_self.isNotEmpty && i == 0) return _buildSelfCard();
        final idx = _self.isNotEmpty ? i - 1 : i;
        return _buildSubCard(_subList[idx]);
      },
    );
  }

  /// 代理审批列表
  Widget _buildApplyList() {
    if (_loadingApply) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_applyList.isEmpty) {
      return const Center(
        child: Text('暂无代理申请',
            style: TextStyle(fontSize: 13, color: AppColors.textLight)),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _applyList.length,
      itemBuilder: (_, i) => _buildApplyCard(_applyList[i]),
    );
  }

  /// 自身信息卡片（data.self：余额/对接密钥）
  Widget _buildSelfCard() {
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('我的信息',
              style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          _infoRow('余额', fmtMoney(_self['money'])),
          _infoRow('对接密钥', _self['agentKey']?.toString() ?? '-'),
        ],
      ),
    );
  }

  /// 下级代理卡片：昵称/账号/余额/密钥/角色 + 权限开关 + 充值/删除
  Widget _buildSubCard(Map<String, dynamic> item) {
    final role = int.tryParse('${item['agentRole'] ?? 0}') ?? 0;
    final (roleLabel, roleColor) = _roleOf(role);
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item['nickname']?.toString() ?? '未命名',
                  style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.textMain,
                      fontWeight: FontWeight.w600),
                ),
              ),
              StatusTag(roleLabel, color: roleColor),
            ],
          ),
          const SizedBox(height: 8),
          _infoRow('账号', item['username']?.toString() ?? '-'),
          _infoRow('余额', fmtMoney(item['money'])),
          _infoRow('对接密钥', item['agentKey']?.toString() ?? '-'),
          const SizedBox(height: 6),
          _buildAuthSwitch(item, 'hasUnbind', 'has_unbind', '解绑'),
          _buildAuthSwitch(item, 'hasDisable', 'has_disable', '禁用'),
          _buildAuthSwitch(item, 'hasChildren', 'has_children', '下级代理'),
          _buildAuthSwitch(item, 'isDisable', 'is_disable', '禁用代理'),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: GradientButton(
                  text: '充值',
                  height: 36,
                  fontSize: 14,
                  onPressed: () => _recharge(item),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GradientButton(
                  text: '删除',
                  height: 36,
                  fontSize: 14,
                  gradient: AppColors.dangerGradient,
                  onPressed: () => _deleteSub(item),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 代理审批卡片：申请人/理由/密钥/时间/状态 + 通过/驳回
  Widget _buildApplyCard(Map<String, dynamic> item) {
    final status = int.tryParse('${item['status'] ?? 0}') ?? 0;
    final (label, color) = _applyStatus(status);
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item['nickname']?.toString() ?? '申请人',
                  style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.textMain,
                      fontWeight: FontWeight.w600),
                ),
              ),
              StatusTag(label, color: color),
            ],
          ),
          const SizedBox(height: 8),
          _infoRow('理由', item['reason']?.toString() ?? '-'),
          _infoRow('密钥', item['agentKey']?.toString() ?? '-'),
          _infoRow('时间', item['createTime']?.toString() ?? '-'),
          if (status == 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: GradientButton(
                    text: '通过',
                    height: 36,
                    fontSize: 14,
                    onPressed: () => _handleApply(item, 1),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GradientButton(
                    text: '驳回',
                    height: 36,
                    fontSize: 14,
                    gradient: AppColors.dangerGradient,
                    onPressed: () => _handleApply(item, 2),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// 权限开关行
  Widget _buildAuthSwitch(
      Map<String, dynamic> item, String field, String authName, String label) {
    final cur = int.tryParse('${item[field] ?? 0}') ?? 0;
    return Row(
      children: [
        Expanded(
          child: Text(label,
              style:
                  const TextStyle(fontSize: 13, color: AppColors.textSub)),
        ),
        Switch(
          value: cur == 0,
          activeTrackColor: AppColors.primary,
          onChanged: (val) => _toggleAuth(item, field, authName, val),
        ),
      ],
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
