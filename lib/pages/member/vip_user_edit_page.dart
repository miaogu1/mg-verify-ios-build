import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import '../../widgets/wheel_datetime_picker.dart';

/// 移动端会员编辑页（替代旧 AlertDialog）
class VipUserEditPage extends StatefulWidget {
  const VipUserEditPage({
    super.key,
    required this.appId,
    required this.userId,
    required this.initial,
  });

  final String appId;
  final int userId;
  final Map<String, dynamic> initial;

  @override
  State<VipUserEditPage> createState() => _VipUserEditPageState();
}

class _VipUserEditPageState extends State<VipUserEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _nicknameCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _growthCtrl = TextEditingController();
  final _fromTimeCtrl = TextEditingController();
  final _endTimeCtrl = TextEditingController();
  bool _isDisable = false;
  bool _loading = true;
  bool _saving = false;
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _data = Map<String, dynamic>.from(widget.initial);
    _fill();
    _loadDetail();
  }

  void _fill() {
    _nicknameCtrl.text = _str(_data, 'nickname');
    _usernameCtrl.text = _str(_data, 'username', _str(_data, 'userName'));
    _growthCtrl.text = _str(_data, 'growth', '0');
    _fromTimeCtrl.text = _str(_data, 'fromTime');
    _endTimeCtrl.text = _str(_data, 'endTime');
    _isDisable = _str(_data, 'isDisable', '0') == '1';
  }

  String _str(Map<String, dynamic> m, String key, [String fallback = '-']) {
    final v = m[key];
    return v == null ? fallback : v.toString();
  }

  Future<void> _loadDetail() async {
    try {
      final res = await Api.getVipUserDetail(widget.userId);
      if (!mounted) return;
      final d = res['data'];
      if (d is Map) {
        setState(() {
          _data = Map<String, dynamic>.from(d as Map);
          _fill();
        });
      }
    } catch (_) {
      // 使用列表行数据兜底
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _nicknameCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _growthCtrl.dispose();
    _fromTimeCtrl.dispose();
    _endTimeCtrl.dispose();
    super.dispose();
  }

  String _formatDateTime(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  Future<void> _pickEndTime() async {
    final initial =
        DateTime.tryParse(_endTimeCtrl.text.trim()) ?? DateTime.now();
    final picked = await showWheelDateTimePicker(context, initial: initial);
    if (picked == null || !mounted) return;
    setState(() => _endTimeCtrl.text = _formatDateTime(picked));
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_formKey.currentState?.validate() != true) return;
    if (_nicknameCtrl.text.trim().isEmpty) {
      showToast('请输入昵称');
      return;
    }
    setState(() => _saving = true);
    try {
      final res = await Api.updateVipUser({
        'appId': int.tryParse(widget.appId) ?? widget.appId,
        'id': widget.userId,
        'nickname': _nicknameCtrl.text.trim(),
        'password': _passwordCtrl.text,
        'growth': int.tryParse(_growthCtrl.text.trim()) ?? 0,
        'isDisable': _isDisable ? 1 : 0,
        'fromTime': _fromTimeCtrl.text.trim(),
        'endTime': _endTimeCtrl.text.trim(),
      });
      if (!mounted) return;
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '保存成功', success: true);
        Navigator.of(context).pop(true);
      } else {
        showToast(res['msg']?.toString() ?? '保存失败');
      }
    } catch (_) {
      // 已提示
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textSub)),
          ),
          Expanded(
            child: SelectableText(
              value.isEmpty || value == 'null' ? '-' : value,
              style: const TextStyle(fontSize: 13, color: AppColors.textMain),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(title: const Text('编辑会员')),
      body: Stack(
        children: [
          const GlassBackground(),
          _loading
              ? const Center(child: CircularProgressIndicator())
              : Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
                    children: [
                      GlassCard(
                        child: Column(
                          children: [
                            TextFormField(
                              controller: _nicknameCtrl,
                              decoration: const InputDecoration(
                                  labelText: '昵称',
                                  prefixIcon: Icon(Icons.person_outline)),
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _usernameCtrl,
                              readOnly: true,
                              decoration: const InputDecoration(
                                  labelText: '登录账号（不可修改）',
                                  prefixIcon: Icon(Icons.account_circle_outlined)),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _passwordCtrl,
                              obscureText: true,
                              decoration: const InputDecoration(
                                  labelText: '重置密码（留空不变）',
                                  prefixIcon: Icon(Icons.lock_outline)),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _growthCtrl,
                              keyboardType: const TextInputType.numberWithOptions(
                                  signed: true),
                              decoration: const InputDecoration(
                                  labelText: '账户成长值',
                                  prefixIcon: Icon(Icons.trending_up)),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _fromTimeCtrl,
                              readOnly: true,
                              decoration: const InputDecoration(
                                  labelText: '开始时间（不可修改）',
                                  prefixIcon: Icon(Icons.event_available),
                                  suffixIcon: Icon(Icons.lock_outline)),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _endTimeCtrl,
                              readOnly: true,
                              onTap: _pickEndTime,
                              decoration: const InputDecoration(
                                  labelText: '到期时间',
                                  prefixIcon: Icon(Icons.event),
                                  suffixIcon: Icon(Icons.calendar_month)),
                            ),
                            const SizedBox(height: 6),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('禁用账号'),
                              value: _isDisable,
                              onChanged: (v) => setState(() => _isDisable = v),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      GlassCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('会员信息',
                                style: TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            _infoRow('用户ID', _str(_data, 'id')),
                            _infoRow('应用ID', _str(_data, 'appId', widget.appId)),
                            _infoRow('会员等级', _str(_data, 'memberLevel', '0')),
                            _infoRow('注册时间', _str(_data, 'fromTime')),
                            _infoRow('当前到期', _str(_data, 'endTime')),
                            _infoRow('机器码', _str(_data, 'mac', '')),
                            _infoRow('绑定IP', _str(_data, 'ip', '')),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: _saving || _loading ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Text('保存修改',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ),
    );
  }
}
