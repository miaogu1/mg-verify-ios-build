import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 会员用户管理（对应 uni-app 的 vipUser.vue）
class VipUserPage extends StatefulWidget {
  const VipUserPage({super.key});

  @override
  State<VipUserPage> createState() => _VipUserPageState();
}

class _VipUserPageState extends State<VipUserPage> {
  String _appId = '';
  final _dialogInput = TextEditingController();
  final _passwordInput = TextEditingController();
  @override
  void dispose() {
    _dialogInput.dispose();
    _passwordInput.dispose();
    super.dispose();
  }

  final List<Map<String, dynamic>> _list = [];
  bool _isLoading = false;

  bool _initialized = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (args?['appId'] ?? '').toString();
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
      });
      if (!mounted) return;
      final list = _extractList(res);
      setState(() {
        _list
          ..clear()
          ..addAll(list);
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
    final controller = _dialogInput..clear();
    final passwordController = _passwordInput..clear();
    final name = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新增用户'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(labelText: '用户名')),
          TextField(
              controller: passwordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '初始密码')),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    final password = passwordController.text;

    if (name == null || name.isEmpty || !mounted) return;

    try {
      if (password.isEmpty) {
        showToast('请输入初始密码');
        return;
      }
      final res = await Api.addVipUser(
          {'appId': _appId, 'username': name, 'password': password});
      if (res['code'] == 1) {
        showToast('新增成功', success: true);
        _load();
      } else {
        showToast(res['msg']?.toString() ?? '新增失败');
      }
    } catch (_) {
      // 已提示
    }
  }

  // ===================== 加时 / 减时 =====================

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
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(title: const Text('会员用户管理')),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildToolbar(),
                const SizedBox(height: 14),
                if (_list.isEmpty)
                  _buildEmpty()
                else
                  ..._list.map(_buildUserCard),
                const SizedBox(height: 8),
              ],
            ),
          ),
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
          _buildToolBtn('加时/减时', Icons.timer, _addTime),
          _buildToolBtn('下线', Icons.power_settings_new, () => _logoutForAll()),
          _buildToolBtn('解绑', Icons.link_off, () => _unbindForAll()),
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
    final username = _str(u, 'username', _str(u, 'userName', '-'));
    final endTime = _str(u, 'endTime', _str(u, 'end_time', '-'));
    final status = _str(u, 'status', '');
    final userId = _str(u, 'userId', _str(u, 'id', ''));

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  username,
                  style: const TextStyle(
                    fontSize: 16,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (status.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.tagBlueBg,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.tagBlueBorder),
                  ),
                  child: Text(status,
                      style: TextStyle(fontSize: 11, color: AppColors.primary)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (userId.isNotEmpty) _kv('用户标识', userId),
          _kv('到期时间', endTime),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _btn('加时/减时', AppColors.primary, () => _addTimeFor(u)),
              const SizedBox(width: 8),
              _btn('下线', AppColors.warning, () => _logout(u)),
              const SizedBox(width: 8),
              _btn('解绑', AppColors.danger, () => _unbind(u)),
            ],
          ),
        ],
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
