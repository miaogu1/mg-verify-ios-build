import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/card_time_sheet.dart';
import '../../widgets/glass.dart';
import '../../widgets/wheel_datetime_picker.dart';
import 'vip_level_page.dart';
import 'vip_sign_log_page.dart';
import 'vip_user_detail_page.dart';

/// 会员用户管理（对应 uni-app 的 vipUser.vue）
class VipUserPage extends StatefulWidget {
  const VipUserPage({super.key, this.embedded = false, this.appId});

  final bool embedded;
  final String? appId;

  @override
  State<VipUserPage> createState() => _VipUserPageState();
}

class _VipUserPageState extends State<VipUserPage> {
  String _appId = '';
  final _dialogInput = TextEditingController();
  final _passwordInput = TextEditingController();
  final _searchCtrl = TextEditingController();
  String _keyword = '';
  String _searchField = 'keyword';
  int _onlineTotal = 0;
  int _current = 1;
  static const int _pagesSize = 20;
  int _total = 0;
  final Set<int> _expanded = {};
  int _userTab = 0; // 0=用户列表, 1=签到日志, 2=等级配置
  @override
  void dispose() {
    _dialogInput.dispose();
    _passwordInput.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  final List<Map<String, dynamic>> _list = [];
  bool _isLoading = false;
  final Set<int> _selected = {};

  bool _initialized = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (widget.appId ?? args?['appId'] ?? '').toString();
    _load();
  }

  /// 防御式解析列表：data 可能是 List，也可能是 Map（data/records/list）
  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is Map) {
      if (data['data'] is List) {
        data = data['data'];
      } else if (data['records'] is List) {
        data = data['records'];
      } else if (data['list'] is List) {
        data = data['list'];
      }
    }
    if (data is List) {
      return data
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
    return [];
  }

  Future<void> _load() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final res = await Api.getVipUserList({
        'appId': _appId,
        'current': _current,
        'pagesSize': _searchField == 'online' ? 100 : _pagesSize,
        'keyword': _searchField == 'keyword' ? _keyword : '',
        // 后端 isMember/isDisable 默认 0，会过滤掉有效会员和已禁用账号；
        // 与网站默认筛选一致，3 表示全部。
        'isMember': _searchField == 'member'
            ? 1
            : (_searchField == 'nonmember' ? 0 : 3),
        'isDisable': _searchField == 'normal'
            ? 0
            : (_searchField == 'disabled' ? 1 : 3),
      });
      if (!mounted) return;
      var list = _extractList(res);
      if (_searchField == 'online') {
        list = list.where((u) => _str(u, 'online', '0') == '1').toList();
      }
      final dynamic root = res['data'] is Map ? res['data'] : res;
      final online = root is Map
          ? (int.tryParse('${root['onlineTotal'] ?? root['online_total'] ?? 0}') ??
              0)
          : 0;
      final total = _searchField == 'online'
          ? list.length
          : (root is Map ? (int.tryParse('${root['total'] ?? 0}') ?? 0) : 0);
      setState(() {
        _list
          ..clear()
          ..addAll(list);
        _onlineTotal = online;
        _total = total;
      });
      if (res['code'] != 1 && list.isEmpty) {
        // code 非 1 时 api_client 已 showToast 并抛异常，这里兜底
      }
    } catch (_) {
      // 已提示
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// 读取单个字段（防御）
  String _str(Map<String, dynamic> m, String key, [String fallback = '']) {
    final v = m[key];
    return v == null ? fallback : v.toString();
  }

  /// 用户唯一标识（userId/username 不确定时两者都尝试），生成可直接拼进请求体的字段
  Map<String, dynamic> _userIdentify(Map<String, dynamic> m) {
    final userId = _str(m, 'userId', _str(m, 'id', ''));
    final username = _str(m, 'username', _str(m, 'userName', ''));
    return {
      if (userId.isNotEmpty) 'userId': userId,
      'ids': [if (int.tryParse(userId) != null) int.parse(userId)],
      'doCondition': 2,
      if (username.isNotEmpty) 'username': username,
    };
  }

  // ===================== 新增用户 =====================

  Future<DateTime?> _pickDateTime(DateTime initial) async {
    return showWheelDateTimePicker(context, initial: initial);
  }

  String _formatDateTime(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  Future<void> _pickInto(TextEditingController ctrl) async {
    final initial =
        DateTime.tryParse(ctrl.text.trim()) ?? DateTime.now();
    final picked = await _pickDateTime(initial);
    if (picked == null || !mounted) return;
    ctrl.text = _formatDateTime(picked);
  }

  Future<void> _addUser() async {
    final nicknameCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final fromTimeCtrl = TextEditingController();
    final endTimeCtrl = TextEditingController();
    final growthCtrl = TextEditingController(text: '0');
    var isDisable = false;
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('新增会员'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: nicknameCtrl,
                decoration: const InputDecoration(labelText: '昵称'),
              ),
              TextField(
                controller: usernameCtrl,
                decoration: const InputDecoration(labelText: '登录账号'),
              ),
              TextField(
                controller: passwordCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: '初始密码'),
              ),
              TextField(
                controller: fromTimeCtrl,
                readOnly: true,
                onTap: () => _pickInto(fromTimeCtrl),
                decoration: const InputDecoration(
                    labelText: '开始时间',
                    hintText: '点击选择日期时间',
                    suffixIcon: Icon(Icons.calendar_today, size: 18)),
              ),
              TextField(
                controller: endTimeCtrl,
                readOnly: true,
                onTap: () => _pickInto(endTimeCtrl),
                decoration: const InputDecoration(
                    labelText: '到期时间',
                    hintText: '点击选择日期时间',
                    suffixIcon: Icon(Icons.calendar_today, size: 18)),
              ),
              TextField(
                controller: growthCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '账户成长值'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('禁用账号'),
                value: isDisable,
                onChanged: (v) => setDialogState(() => isDisable = v),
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
              child: const Text('创建'),
            ),
          ],
        ),
      ),
    );
    if (created != true || !mounted) return;
    if (usernameCtrl.text.trim().isEmpty || passwordCtrl.text.isEmpty) {
      showToast('请输入登录账号和初始密码');
      return;
    }
    try {
      final res = await Api.addVipUser({
        'appId': _appId,
        'nickname': nicknameCtrl.text.trim(),
        'username': usernameCtrl.text.trim(),
        'password': passwordCtrl.text,
        'isDisable': isDisable ? 1 : 0,
        'growth': int.tryParse(growthCtrl.text.trim()) ?? 0,
        'fromTime': fromTimeCtrl.text.trim(),
        'endTime': endTimeCtrl.text.trim(),
      });
      if (res['code'] == 1) {
        showToast('新增成功', success: true);
        _load();
      }
    } catch (_) {
      // 已提示
    }
  }

  // ===================== 加时 / 减时 =====================

  int? _uid(Map<String, dynamic> u) =>
      int.tryParse(_str(u, 'userId', _str(u, 'id', '')));

  List<int> get _selectedIds => _selected.toList();

  List<int> get _pageUserIds => _list.map(_uid).whereType<int>().toList();

  bool get _allPageSelected {
    final ids = _pageUserIds;
    return ids.isNotEmpty && ids.every(_selected.contains);
  }

  void _toggleSelectAllPage() {
    final ids = _pageUserIds;
    if (ids.isEmpty) return;
    setState(() {
      if (_allPageSelected) {
        _selected.removeAll(ids);
      } else {
        _selected.addAll(ids);
      }
    });
  }

  String _username(Map<String, dynamic> u) =>
      _str(u, 'username', _str(u, 'userName', '-'));

  Future<void> _submitAddTime(List<int> ids) async {
    if (ids.isEmpty) return;
    final change = await showCardTimeSheet(context, ids.length);
    if (!mounted || change == null) return;
    try {
      final res = await Api.vipUserAddTime({
        'appId': _appId,
        'ids': ids,
        'doCondition': 2,
        'doTime': change.seconds,
        'doType': change.doType,
      });
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '时间已更新', success: true);
        if (mounted) setState(_selected.clear);
        _load();
      }
    } catch (_) {
      // 接口层已提示
    }
  }

  Future<void> _batchAddTime() => _submitAddTime(_selectedIds);

  Future<void> _batchDisable(int status) async {
    final ids = _selectedIds;
    if (ids.isEmpty) return;
    final label = status == 0 ? '启用' : '禁用';
    final ok = await _confirm('$label会员', '确定要$label已选择的 ${ids.length} 位会员吗？');
    if (ok != true || !mounted) return;
    try {
      final res = await Api.vipUserDisable({
        'appId': _appId,
        'ids': ids,
        'status': status,
      });
      if (res['code'] == 1) {
        showToast('批量$label成功', success: true);
        if (mounted) setState(_selected.clear);
        _load();
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _batchUnbind() async {
    final ids = _selectedIds;
    if (ids.isEmpty) return;
    final ok = await _confirm('解绑会员', '确定要解绑已选择的 ${ids.length} 位会员吗？');
    if (ok != true || !mounted) return;
    try {
      final res = await Api.vipUserUnbind({'appId': _appId, 'ids': ids});
      if (res['code'] == 1) {
        showToast('批量解绑成功', success: true);
        if (mounted) setState(_selected.clear);
        _load();
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _batchDelete() async {
    final ids = _selectedIds;
    if (ids.isEmpty) return;
    final ok = await _confirm('删除会员', '确定要删除已选择的 ${ids.length} 位会员吗？此操作不可恢复。');
    if (ok != true || !mounted) return;
    try {
      final res = await Api.deleteVipUsers(int.parse(_appId), ids);
      if (res['code'] == 1) {
        showToast('批量删除成功', success: true);
        if (mounted) setState(_selected.clear);
        _load();
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _batchGrowth() async {
    final ids = _selectedIds;
    if (ids.isEmpty) return;
    final ctrl = TextEditingController();
    final deltaText = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('加减成长值'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType:
              const TextInputType.numberWithOptions(signed: true),
          decoration: const InputDecoration(
            labelText: '成长值变化',
            hintText: '正数增加，负数减少',
            isDense: true,
          ),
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
    final delta = int.tryParse(deltaText?.trim() ?? '');
    ctrl.dispose();
    if (deltaText == null || delta == null || delta == 0 || !mounted) {
      if (deltaText != null) showToast('请输入非零整数');
      return;
    }
    try {
      for (final id in ids) {
        final u = _list.firstWhere(
          (e) => _uid(e) == id,
          orElse: () => <String, dynamic>{},
        );
        final current = int.tryParse(_str(u, 'growth', '0')) ?? 0;
        final next = current + delta;
        final res = await Api.updateVipUser({
          'appId': int.tryParse(_appId) ?? _appId,
          'id': id,
          'nickname': _str(u, 'nickname', ''),
          'password': '',
          'growth': next < 0 ? 0 : next,
          'isDisable':
              int.tryParse(_str(u, 'isDisable', '0')) ?? 0,
          'fromTime': _str(u, 'fromTime', ''),
          'endTime': _str(u, 'endTime', ''),
        });
        if (res['code'] != 1) {
          showToast(res['msg']?.toString() ?? '成长值修改失败');
          return;
        }
      }
      if (!mounted) return;
      showToast('成长值已更新', success: true);
      setState(_selected.clear);
      _load();
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _batchLogout() async {
    final ids = _selectedIds;
    if (ids.isEmpty) return;
    final ok = await _confirm('下线会员',
        '确定要下线已选择的 ${ids.length} 位会员吗？');
    if (ok != true || !mounted) return;
    try {
      for (final id in ids) {
        await Api.vipUserLogout({'appId': _appId, 'userId': id});
      }
      if (mounted) {
        showToast('已下线所选会员', success: true);
        setState(_selected.clear);
        _load();
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<bool?> _confirm(String title, String message) {
    return showDialog<bool>(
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
  }

  Future<void> _logoutAll() async {
    final ok = await _confirm('全部下线', '确定让当前应用的全部会员下线吗？');
    if (ok != true || !mounted) return;
    try {
      final res = await Api.vipUserLogoutAll(int.parse(_appId));
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '已全部下线', success: true);
        _load();
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _editUser(Map<String, dynamic> user) async {
    final id = _uid(user);
    if (id == null) return;
    Map<String, dynamic> data = Map<String, dynamic>.from(user);
    try {
      final res = await Api.getVipUserDetail(id);
      if (res['data'] is Map) data = Map<String, dynamic>.from(res['data'] as Map);
    } catch (_) {
      // 使用列表行数据兜底
    }
    if (!mounted) return;
    final nicknameCtrl = TextEditingController(text: _str(data, 'nickname'));
    final usernameCtrl = TextEditingController(text: _username(data));
    final passwordCtrl = TextEditingController();
    final growthCtrl = TextEditingController(text: _str(data, 'growth', '0'));
    final fromTimeCtrl = TextEditingController(text: _str(data, 'fromTime'));
    final endTimeCtrl = TextEditingController(text: _str(data, 'endTime'));
    var isDisable = _str(data, 'isDisable', '0') == '1';
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('编辑会员'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: nicknameCtrl,
                decoration: const InputDecoration(labelText: '昵称'),
              ),
              TextField(
                controller: usernameCtrl,
                readOnly: true,
                decoration: const InputDecoration(labelText: '登录账号'),
              ),
              TextField(
                controller: passwordCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                    labelText: '重置密码（留空不变）'),
              ),
              TextField(
                controller: growthCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '账户成长值'),
              ),
              TextField(
                controller: fromTimeCtrl,
                readOnly: true,
                decoration: const InputDecoration(
                    labelText: '开始时间（不可修改）',
                    suffixIcon: Icon(Icons.lock_outline, size: 18)),
              ),
              TextField(
                controller: endTimeCtrl,
                readOnly: true,
                onTap: () => _pickInto(endTimeCtrl),
                decoration: const InputDecoration(
                    labelText: '到期时间',
                    hintText: '点击选择日期时间',
                    suffixIcon: Icon(Icons.calendar_today, size: 18)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('禁用账号'),
                value: isDisable,
                onChanged: (v) => setDialogState(() => isDisable = v),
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
    if (saved != true || !mounted) return;
    try {
      final res = await Api.updateVipUser({
        'appId': _appId,
        'id': id,
        'nickname': nicknameCtrl.text.trim(),
        'password': passwordCtrl.text,
        'growth': int.tryParse(growthCtrl.text.trim()) ?? 0,
        'isDisable': isDisable ? 1 : 0,
        'fromTime': fromTimeCtrl.text.trim(),
        'endTime': endTimeCtrl.text.trim(),
      });
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '保存成功', success: true);
        _load();
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _showPrivateData(Map<String, dynamic> user) async {
    final id = _uid(user);
    if (id == null) return;
    final ctrls = <String, TextEditingController>{};
    bool loading = true;
    String? error;
    List<Map<String, dynamic>> fields = [];
    bool started = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          List<Map<String, dynamic>> extractFields(Map<String, dynamic> res) {
            dynamic data = res['data'] ?? res;
            if (data is Map && data['data'] is List) {
              data = data['data'];
            }
            if (data is List) {
              return data
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList();
            }
            return [];
          }

          Future<void> load() async {
            try {
              final res =
                  await Api.getCardPrivateData(_appId, id.toString());
              fields = extractFields(res);
              for (final f in fields) {
                final fieldId = (f['fieldId'] ??
                        f['field_id'] ??
                        f['id'] ??
                        '')
                    .toString();
                if (fieldId.isNotEmpty && !ctrls.containsKey(fieldId)) {
                  ctrls[fieldId] = TextEditingController(
                    text: (f['values'] ?? f['value'] ?? '').toString(),
                  );
                }
              }
            } catch (_) {
              error = '私有数据加载失败，请关闭后重试';
            }
            if (ctx.mounted) {
              setDialogState(() => loading = false);
            }
          }

          if (!started) {
            started = true;
            load();
          }
          return AlertDialog(
            title: Text('私有数据 - ${_username(user)}'),
            content: SizedBox(
              width: double.maxFinite,
              child: loading
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : error != null
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(error!,
                              style: const TextStyle(
                                  color: AppColors.textLight)),
                        )
                      : fields.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.all(24),
                              child: Text('当前应用暂无私有数据字段',
                                  style: TextStyle(
                                      color: AppColors.textLight)),
                            )
                          : SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final f in fields) ...[
                                    Builder(builder: (context) {
                                      final fieldId = (f['fieldId'] ??
                                              f['field_id'] ??
                                              f['id'] ??
                                              '')
                                          .toString();
                                      final label = (f['field'] ??
                                              f['name'] ??
                                              '字段')
                                          .toString();
                                      final ctrl = ctrls[fieldId];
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
                                              onPressed: () async {
                                                try {
                                                  final saveRes =
                                                      await Api.saveCardPrivateData(
                                                    _appId,
                                                    id.toString(),
                                                    fieldId,
                                                    ctrl.text,
                                                  );
                                                  if (saveRes['code'] == 1) {
                                                    showToast(
                                                        saveRes['msg']
                                                                ?.toString() ??
                                                            '保存成功',
                                                        success: true);
                                                  }
                                                } catch (_) {
                                                  // 已提示
                                                }
                                              },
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
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('关闭'),
              ),
            ],
          );
        },
      ),
    );
    for (final c in ctrls.values) {
      c.dispose();
    }
  }

  Future<void> _addTime() async {
    final sel = await _showSelectUser();
    if (sel == null || !mounted) return;

    final controller = _dialogInput..clear();
    // 后端约定：0 加时，1 扣时。
    final doType = await showDialog<int?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('加时 / 减时'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            hintText: '请输入秒数',
            helperText: '请输入需要增加或扣除的秒数',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(0), // 0=加时
            child: const Text('加时'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(1), // 1=减时
            child: const Text('减时'),
          ),
        ],
      ),
    );
    final seconds = controller.text.trim();

    if (seconds.isEmpty || doType == null || !mounted) return;

    try {
      final res = await Api.vipUserAddTime({
        'appId': _appId,
        ..._userIdentify(sel),
        // 不确定字段名时的中文标注：标识符字段（userId/username），操作时长 doTime，操作类型 doType
        'doTime': seconds,
        'doType': doType,
      });
      if (res['code'] == 1) {
        showToast('操作成功', success: true);
        _load();
      } else {
        showToast(res['msg']?.toString() ?? '操作失败');
      }
    } catch (_) {
      // 已提示
    }
  }

  /// 单用户加时
  Future<void> _addTimeFor(Map<String, dynamic> user) async {
    final controller = _dialogInput..clear();
    final doType = await showDialog<int?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('加时 / 减时'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            hintText: '请输入秒数',
            helperText: '请输入需要增加或扣除的秒数',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(0),
            child: const Text('加时'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(1),
            child: const Text('减时'),
          ),
        ],
      ),
    );
    final seconds = controller.text.trim();

    if (seconds.isEmpty || doType == null || !mounted) return;

    try {
      final res = await Api.vipUserAddTime({
        'appId': _appId,
        ..._userIdentify(user),
        'doTime': seconds,
        'doType': doType,
      });
      if (res['code'] == 1) {
        showToast('操作成功', success: true);
        _load();
      } else {
        showToast(res['msg']?.toString() ?? '操作失败');
      }
    } catch (_) {
      // 已提示
    }
  }

  // ===================== 下线 / 解绑 =====================

  Future<void> _logout(Map<String, dynamic> user) async {
    try {
      final res = await Api.vipUserLogout({
        'appId': _appId,
        ..._userIdentify(user),
      });
      if (res['code'] == 1) {
        showToast('已下线', success: true);
      } else {
        showToast(res['msg']?.toString() ?? '下线失败');
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _unbind(Map<String, dynamic> user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('解绑用户'),
        content: const Text('确定要解绑该用户吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final res = await Api.vipUserUnbind({
        'appId': _appId,
        ..._userIdentify(user),
      });
      if (res['code'] == 1) {
        showToast('解绑成功', success: true);
        _load();
      } else {
        showToast(res['msg']?.toString() ?? '解绑失败');
      }
    } catch (_) {
      // 已提示
    }
  }

  /// 选择用户弹窗（供顶部加时/减时使用）
  Future<Map<String, dynamic>?> _showSelectUser() {
    if (_list.isEmpty) {
      showToast('暂无用户可选');
      return Future.value(null);
    }
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('选择用户'),
        children: [
          for (final u in _list)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(u),
              child: Text(_str(u, 'username', _str(u, 'userName', '-'))),
            ),
        ],
      ),
    );
  }

  // ===================== UI =====================

  @override
  Widget build(BuildContext context) {
    final body = Stack(
      children: [
        const GlassBackground(),
        Column(
          children: [
            _buildUserTabs(),
            Expanded(
              child: _userTab == 1
                  ? VipSignLogPage(embedded: true, appId: _appId)
                  : _userTab == 2
                      ? VipLevelPage(embedded: true, appId: _appId)
                      : _buildUserListTab(),
            ),
          ],
        ),
      ],
    );
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(title: const Text('会员用户管理')),
      body: body,
    );
  }

  Widget _buildUserTabs() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        radius: 12,
        shadow: false,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('用户列表')),
              ButtonSegment(value: 1, label: Text('签到日志')),
              ButtonSegment(value: 2, label: Text('等级配置')),
            ],
            selected: {_userTab},
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              backgroundColor: Colors.transparent,
              selectedBackgroundColor: AppColors.primary.withOpacity(0.16),
              foregroundColor: AppColors.textMain,
              selectedForegroundColor: AppColors.primary,
              side: BorderSide(color: Colors.white.withOpacity(0.65)),
              visualDensity: VisualDensity.compact,
            ),
            onSelectionChanged: (s) => setState(() => _userTab = s.first),
          ),
        ),
      ),
    );
  }

  Widget _buildUserListTab() {
    return Stack(
      children: [
        Column(
          children: [
            _buildUserSearchBar(),
            _buildOnlineRow(),
            if (_list.isNotEmpty) _buildSelectToolbar(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                      16, 8, 16, _selected.isEmpty ? 84 : 96),
                  children: [
                    if (_list.isEmpty)
                      _buildEmpty()
                    else
                      ..._list.map(_buildUserCard),
                    if (_total > 0 && _searchField != 'online')
                      _buildPagination(),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (_selected.isEmpty)
          Positioned(
            right: 16,
            bottom: 16,
            child: GestureDetector(
              onTap: _addUser,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppColors.primaryGradient,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withOpacity(0.35),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(Icons.add, color: Colors.white, size: 28),
              ),
            ),
          ),
        if (_selected.isNotEmpty)
          Positioned(
            left: 16,
            right: 16,
            bottom: 12,
            child: _buildFloatingBatchBar(),
          ),
      ],
    );
  }

  Widget _buildUserSearchBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Row(
        children: [
          Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(8),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _searchField,
                isDense: true,
                style:
                    const TextStyle(fontSize: 13, color: AppColors.textMain),
                items: const [
                  DropdownMenuItem(value: 'keyword', child: Text('昵称/账号')),
                  DropdownMenuItem(value: 'online', child: Text('在线')),
                  DropdownMenuItem(value: 'normal', child: Text('正常账户')),
                  DropdownMenuItem(value: 'disabled', child: Text('已禁用')),
                  DropdownMenuItem(value: 'member', child: Text('有效会员')),
                  DropdownMenuItem(value: 'nonmember', child: Text('非会员')),
                ],
                onChanged: (v) {
                  if (v == null || v == _searchField) return;
                  setState(() {
                    _searchField = v;
                    _current = 1;
                  });
                  _load();
                },
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _doSearch(),
              decoration: InputDecoration(
                hintText: _searchField == 'keyword'
                    ? '搜索昵称或账号'
                    : '选择左侧筛选或输入关键词',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 38,
            child: FilledButton(
              onPressed: _doSearch,
              child: const Text('搜索'),
            ),
          ),
        ],
      ),
    );
  }

  void _doSearch() {
    _current = 1;
    _keyword = _searchCtrl.text.trim();
    _load();
  }

  int get _totalPages =>
      _total <= 0 ? 1 : ((_total + _pagesSize - 1) ~/ _pagesSize);

  void _goPage(int page) {
    if (page < 1 || page > _totalPages || page == _current) return;
    setState(() => _current = page);
    _load();
  }

  Widget _buildPagination() {
    final pages = _totalPages;
    return GlassCard(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      radius: 14,
      shadow: false,
      child: Column(
        children: [
          Text('第 $_current/$pages 页 · 共 $_total 条',
              style: const TextStyle(fontSize: 12, color: AppColors.textSub)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: _current > 1 ? () => _goPage(1) : null,
                child: const Text('首页'),
              ),
              TextButton(
                onPressed: _current > 1 ? () => _goPage(_current - 1) : null,
                child: const Text('上一页'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed:
                    _current < pages ? () => _goPage(_current + 1) : null,
                child: const Text('下一页'),
              ),
              TextButton(
                onPressed: _current < pages ? () => _goPage(pages) : null,
                child: const Text('尾页'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOnlineRow() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xE6FFFFFF), Color(0xB3FFFFFF)],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.7)),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: Color(0xFF22C55E),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          const Text('当前在线',
              style: TextStyle(fontSize: 13, color: AppColors.textMain)),
          const Spacer(),
          Text('$_onlineTotal 人',
              style: const TextStyle(
                  fontSize: 15,
                  color: Color(0xFF16A34A),
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Row(
        children: [
          _buildToolBtn('新增用户', Icons.person_add, _addUser),
          _buildToolBtn('全部下线', Icons.power_settings_new, _logoutAll),
        ],
      ),
    );
  }

  Widget _buildToolBtn(String text, IconData icon, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: AppColors.primary),
            const SizedBox(height: 4),
            Text(
              text,
              style: const TextStyle(fontSize: 12, color: AppColors.textSub),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectToolbar() {
    final allChecked = _allPageSelected;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.only(left: 16, right: 16, bottom: 4),
      child: Row(
        children: [
          InkWell(
            onTap: _toggleSelectAllPage,
            child: Row(
              children: [
                Icon(
                  allChecked
                      ? Icons.check_box
                      : Icons.check_box_outline_blank,
                  size: 20,
                  color: allChecked ? AppColors.info : AppColors.textLight,
                ),
                const SizedBox(width: 6),
                Text('全选本页',
                    style: TextStyle(
                        fontSize: 13,
                        color: allChecked
                            ? AppColors.info
                            : AppColors.textMain)),
              ],
            ),
          ),
          const Spacer(),
          Text(
            _selected.isNotEmpty ? '已选 ${_selected.length} 条' : '本页共 ${_list.length} 条',
            style: const TextStyle(fontSize: 12, color: AppColors.textLight),
          ),
        ],
      ),
    );
  }

  // 顶部对全部用户操作时先选一个用户
  Future<void> _logoutForAll() async {
    final sel = await _showSelectUser();
    if (sel == null || !mounted) return;
    await _logout(sel);
  }

  Future<void> _unbindForAll() async {
    final sel = await _showSelectUser();
    if (sel == null || !mounted) return;
    await _unbind(sel);
  }

  Widget _buildUserCard(Map<String, dynamic> u) {
    final nickname = _str(u, 'nickname', '').trim();
    final username = _str(u, 'username', _str(u, 'userName', '-'));
    final displayName = nickname.isNotEmpty && nickname != '-'
        ? nickname
        : (username.isNotEmpty && username != '-' ? username : '未命名会员');
    final growth = _str(u, 'growth', '0');
    final memberLevel = _str(u, 'memberLevel', _str(u, 'member_level', '0'));
    final endTime = _str(u, 'endTime', _str(u, 'end_time', ''));
    final fromTime = _str(u, 'fromTime', _str(u, 'from_time', ''));
    final isDisable =
        _str(u, 'isDisable', _str(u, 'is_disable', '0')) == '1';
    final online = _str(u, 'online', '0') == '1';
    final mac = _str(u, 'mac', _str(u, 'mac_address', ''));
    final ip = _str(u, 'ip', _str(u, 'bind_ip', ''));
    final userId = _str(u, 'userId', _str(u, 'id', ''));
    final id = _uid(u);
    final expanded = id != null && _expanded.contains(id);
    final memberText = (int.tryParse(memberLevel) ?? 0) > 0
        ? '$memberLevel 级会员'
        : '未定级';
    final statusText = isDisable ? '已禁用' : '正常';
    final onlineText = online ? '在线' : '离线';
    void toggleExpand() {
      if (id == null) return;
      setState(() {
        if (expanded) {
          _expanded.remove(id);
        } else {
          _expanded.add(id);
        }
      });
    }

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: EdgeInsets.zero,
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (id != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    setState(() {
                      if (_selected.contains(id)) {
                        _selected.remove(id);
                      } else {
                        _selected.add(id);
                      }
                    });
                  },
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16, right: 8),
                    child: Icon(
                      _selected.contains(id)
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      size: 20,
                      color: _selected.contains(id)
                          ? AppColors.info
                          : AppColors.textLight,
                    ),
                  ),
                ),
              Expanded(
                child: InkWell(
                  onTap: toggleExpand,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor:
                              AppColors.primary.withOpacity(0.12),
                          child: Text(
                            displayName.substring(0, 1),
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                displayName,
                                style: const TextStyle(
                                  fontSize: 16,
                                  color: AppColors.textMain,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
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
                  ),
                ),
              ),
              IconButton(
                onPressed: toggleExpand,
                padding: const EdgeInsets.only(right: 8),
                constraints: const BoxConstraints(),
                icon: Icon(
                  expanded ? Icons.expand_less : Icons.expand_more,
                  color: AppColors.textLight,
                ),
              ),
            ],
          ),
          if (!expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Wrap(
                spacing: 12,
                runSpacing: 2,
                children: [
                  Text('成长值 $growth',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSub)),
                  Text(memberText,
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSub)),
                  Text(statusText,
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSub)),
                  Text(onlineText,
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSub)),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (userId.isNotEmpty) _kv('用户标识', userId),
                  _kv('成长值', growth),
                  _kv('会员等级', memberText),
                  _kv('会员有效期', endTime.isEmpty ? '未设置' : endTime),
                  _kv('注册时间', fromTime.isEmpty ? '-' : fromTime),
                  _kv('状态', statusText),
                  _kv('在线状态', onlineText),
                  _kv('机器码', mac.isEmpty ? '未绑定' : mac),
                  _kv('绑定IP', ip.isEmpty ? '未绑定' : ip),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _btn('编辑详情', AppColors.info,
                          () => _openUserDetail(u)),
                      _btn('编辑', AppColors.info, () => _editUser(u)),
                      _btn('私有数据', AppColors.purple,
                          () => _showPrivateData(u)),
                      _btn('删除', AppColors.danger,
                          () => _deleteUserAccount(u)),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _deleteUserAccount(Map<String, dynamic> u) async {
    final id = _uid(u);
    if (id == null) return;
    final ok = await _confirm('删除会员', '确定要删除该会员吗？此操作不可恢复。');
    if (ok != true || !mounted) return;
    try {
      final res = await Api.deleteVipUsers(int.parse(_appId), [id]);
      if (res['code'] == 1) {
        showToast('删除成功', success: true);
        _load();
      }
    } catch (_) {
      // 已提示
    }
  }

  Future<void> _openUserDetail(Map<String, dynamic> u) async {
    final id = _uid(u);
    if (id == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => VipUserDetailPage(userId: id, appId: _appId),
      ),
    );
    if (mounted && changed == true) {
      _load();
    }
  }

  Future<void> _showUserDetail(Map<String, dynamic> u) async {
    final id = _uid(u);
    if (id == null) return;
    bool loading = true;
    bool started = false;
    Map<String, dynamic> detail = Map<String, dynamic>.from(u);
    Map<String, dynamic> config = {};
    const configLabels = [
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
      ['register', '允许注册'],
      ['registerMode', '注册模式'],
      ['registerTime', '注册时长'],
      ['registerTimeUnit', '注册时长单位'],
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> reload() async {
            try {
              final res = await Api.getVipUserInfo(id);
              final data = res['data'];
              if (data is Map) {
                if (data['user'] is Map) {
                  detail = Map<String, dynamic>.from(data['user'] as Map);
                }
                if (data['config'] is Map) {
                  config = Map<String, dynamic>.from(data['config'] as Map);
                }
              }
            } catch (_) {
              // 保留列表行数据
            }
            if (ctx.mounted) {
              setDialogState(() => loading = false);
            }
          }

          if (!started) {
            started = true;
            reload();
          }

          Widget row(String label, String value) => Padding(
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
                        style: const TextStyle(
                            fontSize: 13, color: AppColors.textMain),
                      ),
                    ),
                  ],
                ),
              );

          Future<void> editField({
            required String title,
            required String initial,
            required Future<Map<String, dynamic>> Function(String) save,
          }) async {
            final ctrl = TextEditingController(text: initial);
            final value = await showDialog<String>(
              context: context,
              builder: (dctx) => AlertDialog(
                title: Text(title),
                content: TextField(
                  controller: ctrl,
                  autofocus: true,
                  decoration: const InputDecoration(isDense: true),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dctx).pop(),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(dctx).pop(ctrl.text),
                    child: const Text('保存'),
                  ),
                ],
              ),
            );
            ctrl.dispose();
            if (value == null) return;
            try {
              final res = await save(value.trim());
              if (res['code'] == 1) {
                showToast(res['msg']?.toString() ?? '保存成功', success: true);
                await reload();
              }
            } catch (_) {
              // 已提示
            }
          }

          Future<void> editConfig() async {
            final ctrls = <String, TextEditingController>{
              for (final f in configLabels)
                f[0]: TextEditingController(text: _str(config, f[0], '0')),
            };
            final ok = await showDialog<bool>(
              context: context,
              builder: (dctx) => AlertDialog(
                title: const Text('用户配置'),
                content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (final f in configLabels)
                      TextField(
                        controller: ctrls[f[0]]!,
                        keyboardType: TextInputType.number,
                        decoration:
                            InputDecoration(labelText: f[1], isDense: true),
                      ),
                  ]),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dctx).pop(false),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(dctx).pop(true),
                    child: const Text('保存'),
                  ),
                ],
              ),
            );
            if (ok == true) {
              final payload = <String, dynamic>{'userId': id};
              for (final f in configLabels) {
                payload[f[0]] =
                    int.tryParse(ctrls[f[0]]!.text.trim()) ?? 0;
              }
              try {
                final res = await Api.saveVipUserPrivate(payload);
                if (res['code'] == 1) {
                  showToast(res['msg']?.toString() ?? '保存成功', success: true);
                  await reload();
                }
              } catch (_) {
                // 已提示
              }
            }
            for (final c in ctrls.values) {
              c.dispose();
            }
          }

          final nickname = _str(detail, 'nickname', '').trim();
          final username = _str(detail, 'username', '-');
          final displayName =
              nickname.isNotEmpty && nickname != '-' ? nickname : username;
          final online = _str(detail, 'online', '');
          final isDisable = _str(detail, 'isDisable', '0') == '1';
          final rows = <List<String>>[
            ['ID', _str(detail, 'id', '-')],
            ['用户昵称', displayName],
            ['用户名', username],
            ['应用ID', _str(detail, 'appId', _appId)],
            ['注册时间', _str(detail, 'fromTime', '-')],
            ['到期时间', _str(detail, 'endTime', '-')],
            ['成长值', _str(detail, 'growth', '0')],
            ['会员等级', _str(detail, 'memberLevel', '0')],
            ['机器码', _str(detail, 'mac', '')],
            ['机器码数量', _str(detail, 'macCount', '0')],
            ['IP', _str(detail, 'ip', '')],
            ['是否禁用', isDisable ? '是' : '否'],
            [
              '在线',
              online == '1'
                  ? '是'
                  : (online == '0' ? '否' : '状态未返回')
            ],
          ];

          return AlertDialog(
            title: const Text('会员详情'),
            content: SizedBox(
              width: double.maxFinite,
              child: loading
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  : SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              OutlinedButton(
                                onPressed: () => editField(
                                  title: '编辑机器码',
                                  initial: _str(detail, 'mac', ''),
                                  save: (v) => Api.updateVipUserMac({
                                    'appId': _appId,
                                    'userId': id,
                                    'mac': v,
                                  }),
                                ),
                                child: const Text('编辑机器码'),
                              ),
                              OutlinedButton(
                                onPressed: () => editField(
                                  title: '编辑IP',
                                  initial: _str(detail, 'ip', ''),
                                  save: (v) => Api.updateVipUserIp({
                                    'appId': _appId,
                                    'userId': id,
                                    'ip': v,
                                  }),
                                ),
                                child: const Text('编辑IP'),
                              ),
                              OutlinedButton(
                                onPressed: () => editField(
                                  title: '修改到期时间',
                                  initial: _str(detail, 'endTime', ''),
                                  save: (v) => Api.updateVipUserEndTime({
                                    'appId': _appId,
                                    'userId': id,
                                    'endTime': v,
                                  }),
                                ),
                                child: const Text('修改到期时间'),
                              ),
                              OutlinedButton(
                                onPressed: editConfig,
                                child: const Text('编辑用户配置'),
                              ),
                              OutlinedButton(
                                onPressed: () async {
                                  final ok = await _confirm(
                                      '恢复默认配置', '确定删除当前用户的自定义配置吗？');
                                  if (ok != true) return;
                                  try {
                                    final res =
                                        await Api.deleteVipUserPrivate(id);
                                    if (res['code'] == 1) {
                                      showToast(
                                          res['msg']?.toString() ?? '已恢复',
                                          success: true);
                                      await reload();
                                    }
                                  } catch (_) {
                                    // 已提示
                                  }
                                },
                                child: const Text('恢复默认配置'),
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          for (final r in rows) row(r[0], r[1]),
                          if (config.isNotEmpty) ...[
                            const Divider(height: 20),
                            const Text('用户配置',
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textMain)),
                            const SizedBox(height: 6),
                            for (final f in configLabels)
                              row(f[1], _str(config, f[0], '0')),
                          ],
                          const Divider(height: 20),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              OutlinedButton(
                                onPressed: () async {
                                  final ok =
                                      await _confirm('解绑会员', '确定要解绑该会员吗？');
                                  if (ok != true) return;
                                  try {
                                    final res = await Api.vipUserUnbind({
                                      'appId': _appId,
                                      'ids': [id],
                                    });
                                    if (res['code'] == 1) {
                                      showToast(
                                          res['msg']?.toString() ?? '解绑成功',
                                          success: true);
                                      await reload();
                                    }
                                  } catch (_) {
                                    // 已提示
                                  }
                                },
                                child: const Text('解绑'),
                              ),
                              OutlinedButton(
                                onPressed: () async {
                                  final ok = await _confirm(
                                      '下线会员', '确定要让该会员下线吗？');
                                  if (ok != true) return;
                                  try {
                                    final res = await Api.vipUserLogout({
                                      'appId': _appId,
                                      'userId': id,
                                    });
                                    if (res['code'] == 1) {
                                      showToast(
                                          res['msg']?.toString() ?? '下线成功',
                                          success: true);
                                      await reload();
                                    }
                                  } catch (_) {
                                    // 已提示
                                  }
                                },
                                child: const Text('下线'),
                              ),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.danger),
                                onPressed: () async {
                                  final ok = await _confirm('删除会员',
                                      '确定要删除该会员吗？此操作不可恢复。');
                                  if (ok != true) return;
                                  try {
                                    final res = await Api.deleteVipUsers(
                                        int.parse(_appId), [id]);
                                    if (res['code'] == 1) {
                                      if (ctx.mounted) Navigator.of(ctx).pop();
                                      showToast('删除成功', success: true);
                                      _load();
                                    }
                                  } catch (_) {
                                    // 已提示
                                  }
                                },
                                child: const Text('删除'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('关闭'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFloatingBatchBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.86),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.12),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('已选 ${_selected.length}',
              style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 0,
            runSpacing: 4,
            children: [
              _floatBtn('设置时间', _batchAddTime),
              _floatBtn('下线', _batchLogout),
              _floatBtn('启用', () => _batchDisable(0)),
              _floatBtn('禁用', () => _batchDisable(1)),
              _floatBtn('解绑', _batchUnbind),
              _floatBtn('加减成长值', _batchGrowth),
              _floatBtn('删除', _batchDelete, danger: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _floatBtn(String text, VoidCallback onTap, {bool danger = false}) {
    final color = danger ? AppColors.danger : AppColors.primary;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.10),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text,
            style: TextStyle(
                fontSize: 12, color: color, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _kv(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style:
                    const TextStyle(fontSize: 13, color: AppColors.textLight)),
          ),
          Expanded(
            child: Text(value,
                style:
                    const TextStyle(fontSize: 13, color: AppColors.textMain)),
          ),
        ],
      ),
    );
  }

  Widget _btn(String text, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withOpacity(0.4)),
        ),
        child: Text(text, style: TextStyle(fontSize: 12, color: color)),
      ),
    );
  }

  Widget _buildEmpty() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 60),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: const Text(
        '暂无数据',
        style: TextStyle(fontSize: 14, color: AppColors.textLight),
      ),
    );
  }
}
