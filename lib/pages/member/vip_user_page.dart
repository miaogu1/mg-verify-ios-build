import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/card_time_sheet.dart';
import '../../widgets/glass.dart';
import 'vip_level_page.dart';
import 'vip_sign_log_page.dart';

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
  int _onlineTotal = 0;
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
        'current': 1,
        'pagesSize': 20,
        'keyword': _keyword,
        // 后端 isMember/isDisable 默认 0，会过滤掉有效会员和已禁用账号；
        // 与网站默认筛选一致，3 表示全部。
        'isMember': 3,
        'isDisable': 3,
      });
      if (!mounted) return;
      final list = _extractList(res);
      final dynamic root = res['data'] is Map ? res['data'] : res;
      final online = root is Map
          ? (int.tryParse('${root['onlineTotal'] ?? root['online_total'] ?? 0}') ??
              0)
          : 0;
      setState(() {
        _list
          ..clear()
          ..addAll(list);
        _onlineTotal = online;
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
                decoration: const InputDecoration(
                    labelText: '开始时间', hintText: 'YYYY-MM-DD HH:mm:ss'),
              ),
              TextField(
                controller: endTimeCtrl,
                decoration: const InputDecoration(
                    labelText: '到期时间', hintText: 'YYYY-MM-DD HH:mm:ss'),
              ),
              TextField(
                controller: growthCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '成长值'),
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
                decoration: const InputDecoration(labelText: '成长值'),
              ),
              TextField(
                controller: fromTimeCtrl,
                decoration: const InputDecoration(
                    labelText: '开始时间', hintText: 'YYYY-MM-DD HH:mm:ss'),
              ),
              TextField(
                controller: endTimeCtrl,
                decoration: const InputDecoration(
                    labelText: '到期时间', hintText: 'YYYY-MM-DD HH:mm:ss'),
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

  static const _privateFields = [
    ['bindIp', '绑定IP'],
    ['bindMac', '绑定机器码'],
    ['unbind', '允许解绑'],
    ['unbindTime', '解绑扣时'],
    ['unbindMac', '解绑机器码'],
    ['unbindCount', '解绑次数'],
    ['macMore', '多设备登录'],
    ['macMoreCount', '多设备数量'],
    ['macOnlineRule', '多设备在线规则'],
    ['heartTime', '心跳时间'],
    ['heartCount', '心跳次数'],
    ['heartExtentTime', '心跳延长'],
    ['register', '允许注册'],
    ['registerMode', '注册模式'],
    ['registerTime', '注册时长'],
    ['registerTimeUnit', '注册时长单位'],
  ];

  Future<void> _showPrivateData(Map<String, dynamic> user) async {
    final id = _uid(user);
    if (id == null) return;
    Map<String, dynamic> config = {};
    try {
      final res = await Api.getVipUserPrivate(id);
      final data = res['data'];
      if (data is Map && data['config'] is Map) {
        config = Map<String, dynamic>.from(data['config'] as Map);
      } else if (data is Map) {
        config = Map<String, dynamic>.from(data);
      }
    } catch (_) {
      // 无配置时使用空表单
    }
    if (!mounted) return;
    final ctrls = <String, TextEditingController>{
      for (final f in _privateFields)
        f[0]!: TextEditingController(text: _str(config, f[0]!, '0')),
    };
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('私有数据 - ${_username(user)}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final f in _privateFields)
              TextField(
                controller: ctrls[f[0]!],
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                    labelText: f[1]!, isDense: true),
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
    );
    if (saved != true || !mounted) return;
    try {
      final payload = <String, dynamic>{'appId': _appId, 'userId': id};
      for (final f in _privateFields) {
        payload[f[0]!] = int.tryParse(ctrls[f[0]!]!.text.trim()) ?? 0;
      }
      final res = await Api.saveVipUserPrivate(payload);
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '保存成功', success: true);
      }
    } catch (_) {
      // 已提示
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
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _doSearch(),
              decoration: const InputDecoration(
                hintText: '搜索昵称或账号',
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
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
    _keyword = _searchCtrl.text.trim();
    _load();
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

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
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
                    padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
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
              CircleAvatar(
                radius: 18,
                backgroundColor: AppColors.primary.withOpacity(0.12),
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
                            fontSize: 12, color: AppColors.textLight)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (userId.isNotEmpty) _kv('用户标识', userId),
          _kv('成长值', growth),
          _kv(
              '会员等级',
              (int.tryParse(memberLevel) ?? 0) > 0
                  ? '$memberLevel 级会员'
                  : '未定级'),
          _kv('会员有效期', endTime.isEmpty ? '未设置' : endTime),
          _kv('注册时间', fromTime.isEmpty ? '-' : fromTime),
          _kv('状态', isDisable ? '已禁用' : '正常'),
          _kv('在线状态', online ? '在线' : '离线'),
          _kv('机器码', mac.isEmpty ? '未绑定' : mac),
          _kv('绑定IP', ip.isEmpty ? '未绑定' : ip),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _btn('编辑', AppColors.info, () => _editUser(u)),
              _btn('私有数据', AppColors.purple, () => _showPrivateData(u)),
              _btn('加时/减时', AppColors.primary, () {
                final uid = _uid(u);
                if (uid != null) _submitAddTime([uid]);
              }),
              _btn('下线', AppColors.warning, () => _logout(u)),
              _btn('解绑', AppColors.danger, () => _unbind(u)),
            ],
          ),
        ],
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
      child: Row(
        children: [
          Text('已选 ${_selected.length}',
              style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w600)),
          const SizedBox(width: 6),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _floatBtn('设置时间', _batchAddTime),
                  _floatBtn('下线', _batchLogout),
                  _floatBtn('启用', () => _batchDisable(0)),
                  _floatBtn('禁用', () => _batchDisable(1)),
                  _floatBtn('解绑', _batchUnbind),
                  _floatBtn('删除', _batchDelete, danger: true),
                  _floatBtn('取消', () => setState(_selected.clear)),
                ],
              ),
            ),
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
            width: 72,
            child: Text(label,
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
