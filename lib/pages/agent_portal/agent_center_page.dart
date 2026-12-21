import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../providers/auth_provider.dart';
import '../../services/remote_update_service.dart';
import '../../widgets/glass.dart';
import '../../widgets/remote_dialog.dart';
import '../mine/about_page.dart';
import '../settings/settings_page.dart';
import 'agent_common.dart';

/// 代理端个人中心（对应网页端 /agt/center）
///
/// 展示用户信息（昵称/账号/邮箱/手机/余额），并提供：
///   - 修改昵称：POST /agent/common/re_info
///   - 修改密码：POST /agent/common/update-pwd
///   - QQ / 微信绑定：GET /agent/common/qq-bind → 复用扫码授权页
class AgentPortalCenterPage extends StatefulWidget {
  const AgentPortalCenterPage({super.key});

  @override
  State<AgentPortalCenterPage> createState() => _AgentPortalCenterPageState();
}

class _AgentPortalCenterPageState extends State<AgentPortalCenterPage> {
  Map<String, dynamic> _info = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 拉取用户信息（GET /agent/common/details）
  Future<void> _load() async {
    try {
      final res = await Api.agentGetUserInfo();
      if (res['code'] == 1 && res['data'] is Map && mounted) {
        setState(() {
          _info = (res['data'] as Map).cast<String, dynamic>();
        });
      }
    } catch (_) {
      // 错误提示已由请求层统一弹出
    }
  }

  /// 安全读取字符串字段（空值回退）
  String _str(String key, [String fallback = '']) {
    final v = _info[key];
    if (v != null && '$v'.isNotEmpty && '$v' != 'null') return '$v';
    return fallback;
  }

  /// 修改昵称弹窗
  Future<void> _editNickname() async {
    final ctrl = TextEditingController(text: _str('nickname'));
    final saving = ValueNotifier<bool>(false);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('修改昵称'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                maxLength: 32,
                decoration: const InputDecoration(
                  labelText: '新昵称',
                  hintText: '请输入新的昵称',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: saving,
            builder: (context, isSaving, _) => TextButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final nickname = ctrl.text.trim();
                      if (nickname.isEmpty) {
                        showToast('请输入昵称');
                        return;
                      }
                      saving.value = true;
                      try {
                        final res = await Api.agentUpdateNickname(nickname);
                        if (res['code'] == 1) {
                          showToast(res['msg']?.toString() ?? '修改成功',
                              success: true);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          _load();
                        } else {
                          showToast(res['msg']?.toString() ?? '修改失败');
                        }
                      } catch (_) {
                        // 错误提示已由请求层统一弹出
                      } finally {
                        saving.value = false;
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('确定'),
            ),
          ),
        ],
      ),
    );
  }

  /// 修改密码弹窗（原密码/新密码/确认新密码）
  Future<void> _editPassword() async {
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final saving = ValueNotifier<bool>(false);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('修改密码'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: oldCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '原密码',
                  hintText: '请输入当前密码',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: newCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '新密码',
                  hintText: '请输入新密码',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: confirmCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '确认新密码',
                  hintText: '请再次输入新密码',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: saving,
            builder: (context, isSaving, _) => TextButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final oldPwd = oldCtrl.text.trim();
                      final newPwd = newCtrl.text.trim();
                      final confirmPwd = confirmCtrl.text.trim();
                      if (oldPwd.isEmpty ||
                          newPwd.isEmpty ||
                          confirmPwd.isEmpty) {
                        showToast('请填写完整');
                        return;
                      }
                      if (newPwd != confirmPwd) {
                        showToast('两次输入的新密码不一致');
                        return;
                      }
                      saving.value = true;
                      try {
                        final res = await Api.agentUpdatePassword(
                          oldPassword: oldPwd,
                          newPassword: newPwd,
                          confirmPassword: confirmPwd,
                        );
                        if (res['code'] == 1) {
                          showToast(res['msg']?.toString() ?? '修改成功',
                              success: true);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        } else {
                          showToast(res['msg']?.toString() ?? '修改失败');
                        }
                      } catch (_) {
                        // 错误提示已由请求层统一弹出
                      } finally {
                        saving.value = false;
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('确定'),
            ),
          ),
        ],
      ),
    );
  }

  /// QQ / 微信绑定：获取授权地址后复用扫码授权页（绑定模式不换 token）
  /// [mode]：qq / wx；[type]：1=QQ，2=微信
  Future<void> _bindOauth(String mode, String title, int type) async {
    try {
      final res = await Api.getOauthBindUrl(mode, isAgent: true);
      final url = res['data']?.toString() ?? '';
      if (url.isEmpty) {
        showToast('获取绑定二维码失败');
        return;
      }
      if (!mounted) return;
      final result = await Navigator.of(context).pushNamed(
        '/oauthLogin',
        arguments: {
          'url': url,
          'isAgent': true,
          'type': type,
          // 绑定模式：授权完成后不换 token，直接返回绑定结果。
          // 若不传 bindMode，OAuth 页会按「登录」处理去换 token，
          // 绑定场景下后端会报「未绑定用户」。
          'bindMode': true,
          'bindType': mode,
        },
      );
      if (result is Map && result['success'] == true) {
        showToast('$title成功', success: true);
        _load();
      }
    } catch (_) {
      showToast('获取绑定二维码失败');
    }
  }

  /// 手机换绑（两步：解绑原手机 → 绑定新手机）
  Future<void> _bindMobile() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => const _BindContactDialog(type: 'phone', title: '换绑手机号'),
    );
    if (ok == true && mounted) _load();
  }

  /// 邮箱换绑（两步：解绑原邮箱 → 绑定新邮箱）
  Future<void> _bindEmail() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => const _BindContactDialog(type: 'email', title: '换绑邮箱'),
    );
    if (ok == true && mounted) _load();
  }

  /// 退出登录：确认后清除代理 token 并返回登录页
  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认退出'),
        content: const Text('确定要退出登录吗？'),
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
    // 按当前角色清除 token（代理清代理键，开发者清开发者键）
    await context.read<AuthProvider>().clearToken();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: const GlassNavBar(title: '个人中心'),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _buildUserCard(),
                const SizedBox(height: 14),
                _buildMenu(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 用户信息卡：昵称 / 账号 / 邮箱 / 手机 / 余额
  Widget _buildUserCard() {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.25),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.person, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _str('nickname', '代理'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '账号：${_str('username', '--')}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _whiteStat('余额(元)', fmtMoney(_info['money'])),
              ),
              _whiteDivider(),
              Expanded(
                child: _whiteStat('邮箱', _str('email', '未绑定')),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _whiteStat('手机', _str('phone', '未绑定')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _whiteStat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(color: Colors.white70, fontSize: 11)),
      ],
    );
  }

  Widget _whiteDivider() {
    return Container(
      width: 1,
      height: 30,
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: Colors.white.withOpacity(0.3),
    );
  }

  /// 菜单列表：修改昵称 / 修改密码 / 手机绑定 / 邮箱绑定 / QQ绑定 / 微信绑定
  Widget _buildMenu() {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(
        children: [
          _menuItem(
            Icons.badge_outlined,
            '修改昵称',
            _editNickname,
          ),
          _menuLine(),
          _menuItem(
            Icons.lock_outline,
            '修改密码',
            _editPassword,
          ),
          _menuLine(),
          _menuItem(
            Icons.phone_android,
            '手机绑定',
            _bindMobile,
            value: _str('phone').isEmpty ? '未绑定' : '已绑定',
          ),
          _menuLine(),
          _menuItem(
            Icons.email_outlined,
            '邮箱绑定',
            _bindEmail,
            value: _str('email').isEmpty ? '未绑定' : '已绑定',
          ),
          _menuLine(),
          _menuItem(
            Icons.chat_bubble_outline,
            'QQ绑定',
            () => _bindOauth('qq', 'QQ绑定', 1),
            value: _str('qqUid').isEmpty ? '未绑定' : '已绑定',
          ),
          _menuLine(),
          _menuItem(
            Icons.wechat,
            '微信绑定',
            () => _bindOauth('wx', '微信绑定', 2),
            value: _str('wxUid').isEmpty ? '未绑定' : '已绑定',
          ),
          _menuLine(),
          _menuItem(
            Icons.settings_outlined,
            '设置',
            () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsPage())),
          ),
          _menuLine(),
          _buildUpdateCheck(),
          _menuLine(),
          _menuItem(
            Icons.info_outline,
            '关于我们',
            () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AboutPage())),
          ),
          _menuLine(),
          _menuItem(
            Icons.logout,
            '退出登录',
            _logout,
          ),
        ],
      ),
    );
  }

  Widget _menuItem(IconData icon, String label, VoidCallback onTap,
      {String? value}) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: AppColors.primary, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                    fontSize: 15, color: AppColors.textMain),
              ),
            ),
            if (value != null && value.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Text(
                  value,
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textLight),
                ),
              ),
            const Icon(Icons.chevron_right,
                color: AppColors.textLight, size: 20),
          ],
        ),
      ),
    );
  }

  /// 检查更新入口：显示当前版本号 + 右侧「检查更新」按钮
  Widget _buildUpdateCheck() {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => RemoteCardDialog.checkForUpdate(context, manual: true),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.system_update_alt,
                color: AppColors.primary, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '检查更新',
                    style: TextStyle(
                        fontSize: 15, color: AppColors.textMain),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '当前版本 v${RemoteUpdateService.localVersion}',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textLight),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                gradient: AppColors.primaryGradient,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Text(
                '检查更新',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _menuLine() {
    return Container(
      height: 0.6,
      margin: const EdgeInsets.only(left: 42),
      color: AppColors.borderLight,
    );
  }
}

/// 手机 / 邮箱换绑对话框（两步，与网页端 change-phone / change-email 一致）：
///   第一步：图形验证码 + 原绑定验证码 → 校验通过后进入第二步
///   第二步：图形验证码 + 新手机/邮箱 + 新验证码 → 绑定成功
class _BindContactDialog extends StatefulWidget {
  final String type; // 'phone' | 'email'
  final String title;
  const _BindContactDialog({required this.type, required this.title});

  @override
  State<_BindContactDialog> createState() => _BindContactDialogState();
}

class _BindContactDialogState extends State<_BindContactDialog> {
  bool get _isPhone => widget.type == 'phone';

  int _step = 0; // 0=解绑原，1=绑定新
  String _captchaImg = ''; // 图形验证码 base64
  String _captchaAuth = ''; // 图形验证码凭证
  final _captchaCtrl = TextEditingController(); // 图形验证码输入
  final _oldCodeCtrl = TextEditingController(); // 原绑定验证码
  final _newContactCtrl = TextEditingController(); // 新手机/邮箱
  final _newCodeCtrl = TextEditingController(); // 新验证码
  int _countdown = 0; // 验证码倒计时
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadCaptcha();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _captchaCtrl.dispose();
    _oldCodeCtrl.dispose();
    _newContactCtrl.dispose();
    _newCodeCtrl.dispose();
    super.dispose();
  }

  /// 加载图形验证码（/common/captcha 返回 {auth, img}，img 为 base64）
  Future<void> _loadCaptcha() async {
    try {
      final res = await Api.getCaptchaAuth();
      if (res['code'] == 1 && res['data'] is Map) {
        final d = (res['data'] as Map).cast<String, dynamic>();
        if (mounted) {
          setState(() {
            _captchaAuth = (d['auth'] ?? '').toString();
            _captchaImg = (d['img'] ?? '').toString();
            _captchaCtrl.clear();
          });
        }
      }
    } catch (_) {
      // 失败静默，用户可点击图片重试
    }
  }

  /// 发送验证码（第一步发到原绑定，第二步发到新绑定）
  Future<void> _sendCode() async {
    if (_busy || _countdown > 0) return;
    final imgInput = _captchaCtrl.text.trim();
    if (imgInput.isEmpty) {
      showToast('请输入图形验证码');
      return;
    }
    setState(() => _busy = true);
    try {
      final Map<String, dynamic> res;
      if (_step == 0) {
        // 解绑原：发送验证码到原绑定（phone/email 由后端按当前登录账号取）
        res = _isPhone
            ? await Api.agentSendOldPhoneCode({
                'imgInput': imgInput,
                'imgAuth': _captchaAuth,
                'phone': '',
                'input': '',
                'twoInput': '',
              })
            : await Api.agentSendOldEmailCode({
                'imgInput': imgInput,
                'imgAuth': _captchaAuth,
                'email': '',
                'input': '',
                'twoInput': '',
              });
      } else {
        // 绑定新：发送验证码到新手机/邮箱
        final contact = _newContactCtrl.text.trim();
        if (contact.isEmpty) {
          showToast(_isPhone ? '请输入新手机号' : '请输入新邮箱');
          return;
        }
        res = _isPhone
            ? await Api.agentSendNewPhoneCode({
                'imgInput': imgInput,
                'imgAuth': _captchaAuth,
                'phone': contact,
                'input': '',
                'twoInput': '',
              })
            : await Api.agentSendNewEmailCode({
                'imgInput': imgInput,
                'imgAuth': _captchaAuth,
                'email': contact,
                'input': '',
                'twoInput': '',
              });
      }
      if (res['code'] == 1) {
        showToast('验证码已发送', success: true);
        _startCountdown();
      } else {
        showToast(res['msg']?.toString() ?? '发送失败');
        _loadCaptcha(); // 图形验证码失效，刷新
      }
    } catch (_) {
      showToast('发送失败');
      _loadCaptcha();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 第一步：确定解绑（校验原绑定验证码）
  Future<void> _verifyOld() async {
    if (_busy) return;
    final imgInput = _captchaCtrl.text.trim();
    final code = _oldCodeCtrl.text.trim();
    if (imgInput.isEmpty) {
      showToast('请输入图形验证码');
      return;
    }
    if (code.isEmpty) {
      showToast(_isPhone ? '请输入原手机验证码' : '请输入原邮箱验证码');
      return;
    }
    setState(() => _busy = true);
    try {
      final res = _isPhone
          ? await Api.agentVerifyOldPhone({
              'imgInput': imgInput,
              'imgAuth': _captchaAuth,
              'phone': '',
              'input': code,
              'twoInput': '',
            })
          : await Api.agentVerifyOldEmail({
              'imgInput': imgInput,
              'imgAuth': _captchaAuth,
              'email': '',
              'input': code,
              'twoInput': '',
            });
      if (res['code'] == 1) {
        showToast('解绑成功，请绑定新${_isPhone ? '手机' : '邮箱'}',
            success: true);
        if (mounted) {
          setState(() {
            _step = 1;
            _oldCodeCtrl.clear();
          });
        }
        _loadCaptcha(); // 进入第二步刷新图形验证码
      } else {
        showToast(res['msg']?.toString() ?? '验证失败');
        _loadCaptcha();
      }
    } catch (_) {
      showToast('验证失败');
      _loadCaptcha();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 第二步：确定绑定（校验新绑定验证码）
  Future<void> _verifyNew() async {
    if (_busy) return;
    final code = _newCodeCtrl.text.trim();
    if (code.isEmpty) {
      showToast(_isPhone ? '请输入新手机验证码' : '请输入新邮箱验证码');
      return;
    }
    setState(() => _busy = true);
    try {
      final res = _isPhone
          ? await Api.agentVerifyNewPhone({'input': code})
          : await Api.agentVerifyNewEmail({'input': code});
      if (res['code'] == 1) {
        showToast('绑定成功', success: true);
        if (mounted) Navigator.of(context).pop(true);
      } else {
        showToast(res['msg']?.toString() ?? '绑定失败');
      }
    } catch (_) {
      showToast('绑定失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _countdown = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_countdown <= 1) {
        t.cancel();
        setState(() => _countdown = 0);
      } else {
        setState(() => _countdown--);
      }
    });
  }

  /// 图形验证码图片（base64 → 内存图）
  Widget _buildCaptcha() {
    Uint8List? bytes;
    try {
      final b64 = _captchaImg.replaceFirst('data:image/png;base64,', '');
      if (b64.isNotEmpty) bytes = base64Decode(b64);
    } catch (_) {
      bytes = null;
    }
    return GestureDetector(
      onTap: _loadCaptcha,
      child: Container(
        width: 110,
        height: 40,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.borderLight),
        ),
        clipBehavior: Clip.antiAlias,
        child: bytes == null
            ? const Center(
                child: Text('点击刷新',
                    style: TextStyle(
                        fontSize: 11, color: AppColors.textLight)),
              )
            : Image.memory(bytes, fit: BoxFit.cover),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final label = _isPhone ? '手机' : '邮箱';
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 步骤指示
            Row(
              children: [
                _stepChip(0, '解绑原$label'),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(Icons.arrow_forward,
                      size: 14, color: AppColors.textLight),
                ),
                _stepChip(1, '绑定新$label'),
              ],
            ),
            const SizedBox(height: 16),
            if (_step == 0) ...[
              // 第一步：图形验证码 + 原绑定验证码
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _captchaCtrl,
                      decoration: const InputDecoration(
                        labelText: '图形验证码',
                        hintText: '请输入图中字符',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _buildCaptcha(),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _oldCodeCtrl,
                      decoration: InputDecoration(
                        labelText: '原$label验证码',
                        hintText: '请输入原绑定$label收到的验证码',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _codeButton('获取验证码', _sendCode),
                ],
              ),
            ] else ...[
              // 第二步：图形验证码 + 新手机/邮箱 + 新验证码
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _captchaCtrl,
                      decoration: const InputDecoration(
                        labelText: '图形验证码',
                        hintText: '请输入图中字符',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _buildCaptcha(),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _newContactCtrl,
                keyboardType: _isPhone
                    ? TextInputType.phone
                    : TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: '新$label',
                  hintText: _isPhone ? '请输入新绑定手机号' : '请输入新绑定邮箱',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _newCodeCtrl,
                      decoration: InputDecoration(
                        labelText: '新$label验证码',
                        hintText: '请输入新$label收到的验证码',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _codeButton('获取验证码', _sendCode),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
          onPressed: _busy ? null : (_step == 0 ? _verifyOld : _verifyNew),
          child: Text(_step == 0 ? '确定解绑' : '确定绑定'),
        ),
      ],
    );
  }

  Widget _stepChip(int index, String text) {
    final active = _step == index;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: active ? AppColors.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        border: active ? null : Border.all(color: AppColors.borderLight),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          color: active ? Colors.white : AppColors.textSub,
        ),
      ),
    );
  }

  /// 获取验证码按钮（带 60 秒倒计时）
  Widget _codeButton(String text, VoidCallback onTap) {
    final disabled = _busy || _countdown > 0;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: disabled ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: disabled
              ? AppColors.borderLight
              : AppColors.primary.withOpacity(0.10),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          _countdown > 0 ? '$_countdown秒' : text,
          style: TextStyle(
            fontSize: 12,
            color: disabled ? AppColors.textLight : AppColors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
