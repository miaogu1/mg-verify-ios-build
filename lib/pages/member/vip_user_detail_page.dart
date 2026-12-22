import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import '../app_manage/key_config_page.dart';

/// 会员用户详情页（对齐单码卡密详情页风格，包含用户配置和私有数据）
class VipUserDetailPage extends StatefulWidget {
  const VipUserDetailPage({
    super.key,
    required this.userId,
    required this.appId,
  });

  final int userId;
  final String appId;

  @override
  State<VipUserDetailPage> createState() => _VipUserDetailPageState();
}

class _VipUserDetailPageState extends State<VipUserDetailPage> {
  Map<String, dynamic> _user = {};
  Map<String, dynamic> _config = {};
  bool _loading = true;
  bool _changed = false;
  bool _privateLoading = true;
  String? _privateError;
  List<Map<String, dynamic>> _privateFields = [];
  final Map<String, TextEditingController> _privateCtrls = {};

  static const _configLabels = [
    ['bindMac', '是否绑定机器码'],
    ['bindIp', '是否绑定IP'],
    ['unbind', '是否开启解绑'],
    ['unbindTime', '解绑扣时'],
    ['unbindMac', '解绑设备验证'],
    ['unbindCount', '解绑次数限制'],
    ['macMore', '设备多开'],
    ['macMoreCount', '设备多开数量'],
    ['macOnlineRule', '多开下线规则'],
    ['heartTime', '心跳时间间隔'],
    ['heartCount', '最大心跳失败次数'],
    ['heartExtentTime', '最大心跳延时恢复'],
  ];
  static const _hiddenConfigKeys = [
    'register',
    'registerMode',
    'registerTime',
    'registerTimeUnit',
  ];
  static const _configOptions = <String, Map<int, String>>{
    'bindMac': {0: '开', 1: '关'},
    'bindIp': {0: '关', 1: '绑定省', 2: '绑定市', 3: 'IP完全匹配'},
    'unbind': {0: '允许解绑', 1: '禁止解绑'},
    'unbindMac': {0: '开', 1: '关'},
    'macMore': {0: '允许多开', 1: '不允许多开'},
    'macOnlineRule': {0: '拦截当前登录', 1: '挤掉之前的用户'},
  };

  String _configDisplay(String key) {
    final value = int.tryParse(_str(_config, key, '0')) ?? 0;
    final options = _configOptions[key];
    return options?[value] ?? value.toString();
  }

  @override
  void initState() {
    super.initState();
    _load();
    _loadPrivate();
  }

  @override
  void dispose() {
    for (final c in _privateCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _str(Map<String, dynamic> m, String key, [String fallback = '-']) {
    final v = m[key];
    return v == null ? fallback : v.toString();
  }

  Future<void> _load() async {
    try {
      final res = await Api.getVipUserInfo(widget.userId);
      final data = res['data'];
      if (data is Map) {
        setState(() {
          if (data['user'] is Map) {
            _user = Map<String, dynamic>.from(data['user'] as Map);
          }
          if (data['config'] is Map) {
            _config = Map<String, dynamic>.from(data['config'] as Map);
          }
        });
      }
    } catch (_) {
      // 已提示
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> _extractFields(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is Map && data['data'] is List) data = data['data'];
    if (data is List) {
      return data
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  Future<void> _loadPrivate() async {
    try {
      final res =
          await Api.getCardPrivateData(widget.appId, widget.userId.toString());
      final fields = _extractFields(res);
      for (final c in _privateCtrls.values) {
        c.dispose();
      }
      _privateCtrls.clear();
      for (final f in fields) {
        final fieldId =
            (f['fieldId'] ?? f['field_id'] ?? f['id'] ?? '').toString();
        if (fieldId.isNotEmpty) {
          _privateCtrls[fieldId] = TextEditingController(
            text: (f['values'] ?? f['value'] ?? '').toString(),
          );
        }
      }
      if (mounted) {
        setState(() {
          _privateFields = fields;
          _privateError = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _privateError = '私有数据加载失败');
    } finally {
      if (mounted) setState(() => _privateLoading = false);
    }
  }

  Future<void> _savePrivate(String fieldId, String value) async {
    try {
      final res = await Api.saveCardPrivateData(
        widget.appId,
        widget.userId.toString(),
        fieldId,
        value,
      );
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '保存成功', success: true);
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _editField(
    String title,
    String initial,
    Future<Map<String, dynamic>> Function(String value) save,
  ) async {
    final ctrl = TextEditingController(text: initial);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(isDense: true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    final text = value?.trim() ?? '';
    ctrl.dispose();
    if (value == null || !mounted) return;
    try {
      final res = await save(text);
      if (res['code'] == 1) {
        _changed = true;
        showToast(res['msg']?.toString() ?? '保存成功', success: true);
        await _load();
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _editConfig() async {
    final ctrls = <String, TextEditingController>{
      for (final f in _configLabels)
        if (!_configOptions.containsKey(f[0]))
          f[0]: TextEditingController(text: _str(_config, f[0], '0')),
    };
    final selections = <String, int>{
      for (final f in _configLabels)
        if (_configOptions.containsKey(f[0]))
          f[0]: int.tryParse(_str(_config, f[0], '0')) ?? 0,
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('编辑用户配置'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final f in _configLabels)
                if (_configOptions.containsKey(f[0]))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: DropdownButtonFormField<int>(
                      initialValue: selections[f[0]] ?? 0,
                      decoration:
                          InputDecoration(labelText: f[1], isDense: true),
                      items: _configOptions[f[0]]!.entries
                          .map((e) => DropdownMenuItem(
                                value: e.key,
                                child: Text(e.value),
                              ))
                          .toList(),
                      onChanged: (v) => setDialogState(
                          () => selections[f[0]] = v ?? 0),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      controller: ctrls[f[0]]!,
                      keyboardType: const TextInputType.numberWithOptions(
                          signed: true),
                      decoration:
                          InputDecoration(labelText: f[1], isDense: true),
                    ),
                  ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      final payload = <String, dynamic>{'userId': widget.userId};
      for (final f in _configLabels) {
        if (_configOptions.containsKey(f[0])) {
          payload[f[0]] = selections[f[0]] ?? 0;
        } else {
          payload[f[0]] = int.tryParse(ctrls[f[0]]!.text.trim()) ?? 0;
        }
      }
      for (final key in _hiddenConfigKeys) {
        payload[key] = int.tryParse(_str(_config, key, '0')) ?? 0;
      }
      try {
        final res = await Api.saveVipUserPrivate(payload);
        if (res['code'] == 1) {
          _changed = true;
          showToast(res['msg']?.toString() ?? '保存成功', success: true);
          await _load();
        }
      } catch (_) {
        // 已提示
      }
    }
    for (final c in ctrls.values) {
      c.dispose();
    }
  }

  Future<bool?> _confirm(String title, String message) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('确定'),
            ),
          ],
        ),
      );

  Future<void> _unbind() async {
    final ok = await _confirm('解绑会员', '确定要解绑该会员吗？');
    if (ok != true || !mounted) return;
    try {
      final res = await Api.vipUserUnbind({
        'appId': widget.appId,
        'ids': [widget.userId],
      });
      if (res['code'] == 1) {
        _changed = true;
        showToast(res['msg']?.toString() ?? '解绑成功', success: true);
        await _load();
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _logout() async {
    final ok = await _confirm('下线会员', '确定要让该会员下线吗？');
    if (ok != true || !mounted) return;
    try {
      final res = await Api.vipUserLogout({
        'appId': widget.appId,
        'userId': widget.userId,
      });
      if (res['code'] == 1) {
        _changed = true;
        showToast(res['msg']?.toString() ?? '下线成功', success: true);
        await _load();
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _delete() async {
    final ok = await _confirm('删除会员', '确定要删除该会员吗？此操作不可恢复。');
    if (ok != true || !mounted) return;
    try {
      final res = await Api.deleteVipUsers(
          int.parse(widget.appId), [widget.userId]);
      if (res['code'] == 1 && mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (_) {
      // 已提示
    }
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 104,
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

  Widget _actionBtn(String label, IconData icon, VoidCallback onTap,
      {bool danger = false}) {
    final color = danger ? AppColors.danger : AppColors.primary;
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
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Text(label,
                style: TextStyle(fontSize: 14, color: color)),
            const Spacer(),
            const Icon(Icons.chevron_right,
                size: 18, color: AppColors.textLight),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nickname = _str(_user, 'nickname', '').trim();
    final username = _str(_user, 'username', '');
    final displayName = nickname.isNotEmpty && nickname != '-'
        ? nickname
        : (username.isNotEmpty ? username : '会员详情');
    final online = _str(_user, 'online', '');
    final isDisable = _str(_user, 'isDisable', '0') == '1';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        backgroundColor: AppColors.pageBg,
        appBar: AppBar(
          title: const Text('会员详情'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(_changed),
          ),
        ),
        body: Stack(
          children: [
            const GlassBackground(),
            _loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        GlassCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 20,
                                    backgroundColor:
                                        AppColors.primary.withOpacity(0.12),
                                    child: Text(
                                      displayName.substring(0, 1),
                                      style: TextStyle(
                                          color: AppColors.primary,
                                          fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(displayName,
                                            style: const TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.w600)),
                                        const SizedBox(height: 2),
                                        Text('@$username',
                                            style: const TextStyle(
                                                fontSize: 12,
                                                color: AppColors.textLight)),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(height: 20),
                              _row('ID', _str(_user, 'id', '-')),
                              _row('用户昵称', nickname.isEmpty ? '-' : nickname),
                              _row('用户名', username.isEmpty ? '-' : username),
                              _row('应用ID', _str(_user, 'appId', widget.appId)),
                              _row('注册时间', _str(_user, 'fromTime', '-')),
                              _row('到期时间', _str(_user, 'endTime', '-')),
                              _row('成长值', _str(_user, 'growth', '0')),
                              _row('会员等级', _str(_user, 'memberLevel', '0')),
                              _row('机器码', _str(_user, 'mac', '')),
                              _row('机器码数量', _str(_user, 'macCount', '0')),
                              _row('IP', _str(_user, 'ip', '')),
                              _row('是否禁用', isDisable ? '是' : '否'),
                              _row(
                                '在线',
                                online == '1'
                                    ? '是'
                                    : (online == '0' ? '否' : '状态未返回'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (_config.isNotEmpty) ...[
                          GlassCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('用户配置',
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),
                                for (final f in _configLabels)
                                  _row(f[1], _configDisplay(f[0])),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        GlassCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('编辑操作',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 12),
                              _actionBtn('会员安全配置', Icons.security,
                                  () async {
                                await Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => KeyConfigPage(
                                      userId: widget.userId,
                                      appId: widget.appId,
                                    ),
                                  ),
                                );
                                if (!mounted) return;
                                _changed = true;
                                await _load();
                              }),
                              const SizedBox(height: 10),
                              _actionBtn('恢复应用安全配置', Icons.restore,
                                  () async {
                                final ok = await _confirm(
                                    '恢复应用安全配置', '确定删除当前用户的自定义配置吗？');
                                if (ok != true) return;
                                try {
                                  final res = await Api.deleteVipUserPrivate(
                                      widget.userId);
                                  if (res['code'] == 1) {
                                    _changed = true;
                                    showToast(
                                        res['msg']?.toString() ?? '已恢复',
                                        success: true);
                                    await _load();
                                  }
                                } catch (_) {
                                  // 已提示
                                }
                              }),
                              const SizedBox(height: 10),
                              _actionBtn('修改到期时间', Icons.update, () {
                                _editField(
                                  '修改到期时间',
                                  _str(_user, 'endTime', ''),
                                  (v) => Api.updateVipUserEndTime({
                                    'appId': widget.appId,
                                    'userId': widget.userId,
                                    'endTime': v,
                                  }),
                                );
                              }),
                              const SizedBox(height: 10),
                              _actionBtn('修改机器码', Icons.laptop_mac, () {
                                _editField(
                                  '修改机器码',
                                  _str(_user, 'mac', ''),
                                  (v) => Api.updateVipUserMac({
                                    'appId': widget.appId,
                                    'userId': widget.userId,
                                    'mac': v,
                                  }),
                                );
                              }),
                              const SizedBox(height: 10),
                              _actionBtn('修改IP', Icons.language, () {
                                _editField(
                                  '修改IP',
                                  _str(_user, 'ip', ''),
                                  (v) => Api.updateVipUserIp({
                                    'appId': widget.appId,
                                    'userId': widget.userId,
                                    'ip': v,
                                  }),
                                );
                              }),
                              const SizedBox(height: 4),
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
                        ),
                        const SizedBox(height: 14),
                        GlassCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('私有数据',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 10),
                              if (_privateLoading)
                                const Center(
                                    child: Padding(
                                  padding: EdgeInsets.all(16),
                                  child: CircularProgressIndicator(),
                                ))
                              else if (_privateError != null)
                                Text(_privateError!,
                                    style: const TextStyle(
                                        color: AppColors.textLight))
                              else if (_privateFields.isEmpty)
                                const Text('当前应用暂无私有数据字段',
                                    style: TextStyle(
                                        color: AppColors.textLight))
                              else
                                for (final f in _privateFields) ...[
                                  Builder(builder: (context) {
                                    final fieldId = (f['fieldId'] ??
                                            f['field_id'] ??
                                            f['id'] ??
                                            '')
                                        .toString();
                                    final label = (f['field'] ?? f['name'] ?? '字段')
                                        .toString();
                                    final ctrl = _privateCtrls[fieldId];
                                    if (ctrl == null) {
                                      return const SizedBox.shrink();
                                    }
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(label,
                                            style: const TextStyle(
                                                fontSize: 13,
                                                color: AppColors.textSub)),
                                        const SizedBox(height: 6),
                                        TextField(
                                          controller: ctrl,
                                          decoration: const InputDecoration(
                                              isDense: true),
                                        ),
                                        const SizedBox(height: 6),
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: FilledButton(
                                            onPressed: () =>
                                                _savePrivate(fieldId, ctrl.text),
                                            child: const Text('保存'),
                                          ),
                                        ),
                                        const Divider(height: 20),
                                      ],
                                    );
                                  }),
                                ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}
