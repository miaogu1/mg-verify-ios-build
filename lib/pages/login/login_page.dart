import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../core/storage/storage.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/gradient_button.dart';
import '../../widgets/glass.dart';
import 'web_login_page.dart';
import '../../services/pending_web_login.dart';

/// 登录页（对应 uni-app 的 login.vue）
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _captchaCtrl = TextEditingController();
  final _emailCodeCtrl = TextEditingController();

  bool _showPassword = false;
  String _captchaImage = '';
  String _imgAuth = '';
  bool _submitting = false;
  bool _biometricAvailable = false;
  bool _biometricEnabled = false;
  bool _biometricBusy = false;
  final LocalAuthentication _localAuth = LocalAuthentication();

  // 开发者登录 / 代理登录 切换
  bool _isAgent = false;

  @override
  void initState() {
    super.initState();
    // 先恢复上次登录身份，再按该身份读取对应凭据（开发者/代理互不串用）
    _isAgent = Storage.getSavedIsAgent();
    _loadSavedCredentials();
    _getCaptcha();
    _checkBiometric();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _submitting) return;
      final pending = PendingWebLogin.read();
      if (pending == null) {
        PendingWebLogin.clear();
        return;
      }
      setState(() => _isAgent = pending['isAgent'] as bool);
      _oauthLogin(pending['type'] as int);
    });
  }

  /// 读取本地加密保存的账号密码，自动回填（实现下次登录自动填充）。
  /// 按当前 [_isAgent] 读取对应角色的凭据：开发者读开发者键，代理读代理键，
  /// 两个角色互不串用（切换登录类型时不会把另一角色的密码带过来）。
  Future<void> _loadSavedCredentials() async {
    // 开发者和代理允许同名，分别读取各自凭证。
    final user = Storage.getSavedUserName(isAgent: _isAgent);
    final pwd = Storage.getSavedPassword(isAgent: _isAgent);
    _usernameCtrl.text = user ?? '';
    _passwordCtrl.text = pwd ?? '';
  }

  Future<void> _checkBiometric() async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      final biometrics = supported && canCheck
          ? await _localAuth.getAvailableBiometrics()
          : <BiometricType>[];
      final enabled = Storage.getBiometricEnabled();
      if (mounted) {
        setState(() {
          // 只有设备实际录入了人脸或指纹才启用，避免无生物识别设备误触发
          _biometricAvailable = biometrics.isNotEmpty;
          _biometricEnabled = enabled && biometrics.isNotEmpty;
        });
      }
    } catch (_) {}
  }

  Future<void> _onCredentialFieldTap() async {
    if (!_biometricEnabled || !_biometricAvailable || _biometricBusy) return;
    final user = Storage.getSavedUserName(isAgent: _isAgent);
    final pwd = Storage.getSavedPassword(isAgent: _isAgent);
    if (user == null || user.isEmpty || pwd == null || pwd.isEmpty) return;
    _biometricBusy = true;
    FocusScope.of(context).unfocus();
    try {
      await _authenticateBiometric();
    } finally {
      if (mounted) _biometricBusy = false;
    }
  }

  /// 根据设备实际可用的生物识别类型选择提示与验证方式：
  /// - 仅指纹（多数 Android）→ 直接指纹；
  /// - 仅人脸（多数 iOS / 部分 Android）→ 直接人脸；
  /// - 两者都有 → 系统默认方式，提示「人脸或指纹」。
  /// 不做「先人脸失败再强制指纹」的重复弹窗。
  Future<void> _authenticateBiometric() async {
    final user = Storage.getSavedUserName(isAgent: _isAgent);
    final pwd = Storage.getSavedPassword(isAgent: _isAgent);
    if (user == null || user.isEmpty || pwd == null || pwd.isEmpty) return;
    List<BiometricType> biometrics;
    try {
      biometrics = await _localAuth.getAvailableBiometrics();
    } catch (_) {
      return;
    }
    if (biometrics.isEmpty) return;
    final hasFace = biometrics.contains(BiometricType.face);
    final hasFingerprint = biometrics.contains(BiometricType.fingerprint);
    final String reason;
    if (hasFace && hasFingerprint) {
      reason = '验证人脸或指纹以快速填入账号密码';
    } else if (hasFace) {
      reason = '验证人脸以快速填入账号密码';
    } else if (hasFingerprint) {
      reason = '验证指纹以快速填入账号密码';
    } else {
      reason = '验证生物识别以快速填入账号密码';
    }
    bool ok = false;
    try {
      ok = await _localAuth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
    } catch (_) {
      ok = false;
    }
    if (!ok || !mounted) return;
    setState(() {
      _usernameCtrl.text = user;
      _passwordCtrl.text = pwd;
    });
  }

  Future<void> _toggleBiometric() async {
    if (!_biometricEnabled) {
      final user = Storage.getSavedUserName(isAgent: _isAgent);
      final pwd = Storage.getSavedPassword(isAgent: _isAgent);
      if (user == null || user.isEmpty || pwd == null || pwd.isEmpty) {
        showToast('请先登录一次保存账号密码后再开启');
        return;
      }
      final ok = await _localAuth.authenticate(
        localizedReason: '验证指纹或人脸以开启快速登录',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
      if (!ok) return;
      await Storage.setBiometricEnabled(true);
      if (mounted) setState(() => _biometricEnabled = true);
      showToast('已开启指纹/人脸快速登录', success: true);
    } else {
      await Storage.setBiometricEnabled(false);
      if (mounted) setState(() => _biometricEnabled = false);
      showToast('已关闭指纹/人脸快速登录');
    }
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _captchaCtrl.dispose();
    _emailCodeCtrl.dispose();
    super.dispose();
  }

  /// 获取图形验证码
  Future<void> _getCaptcha() async {
    try {
      final res = await Api.getCaptcha();
      if (res['code'] == 1 && res['data'] is Map) {
        final data = res['data'] as Map;
        setState(() {
          _captchaImage = data['img']?.toString() ?? '';
          _imgAuth = data['auth']?.toString() ?? '';
        });
      } else {
        showToast(res['msg']?.toString() ?? '验证码加载失败');
      }
    } catch (_) {
      showToast('验证码加载失败，请检查网络');
    }
  }

  /// 登录/校验失败时：刷新验证码并清空验证码输入框
  /// （密码、账号输入框保留，仅清验证码，避免用户手动删除）
  Future<void> _refreshCaptcha() async {
    _captchaCtrl.clear();
    await _getCaptcha();
  }

  /// 构建验证码图片（base64 解码）
  Widget _buildCaptchaImage() {
    if (_captchaImage.isEmpty) {
      return const Center(
        child: Text(
          '点击刷新',
          style: TextStyle(fontSize: 12, color: AppColors.textLight),
        ),
      );
    }
    try {
      final bytes = base64Decode(_captchaImage);
      return Image.memory(
        bytes,
        // 用 contain 完整显示验证码，避免 cover 裁剪导致字符显示不全
        fit: BoxFit.contain,
        gaplessPlayback: true,
      );
    } catch (_) {
      return const Center(
        child: Text(
          '点击刷新',
          style: TextStyle(fontSize: 12, color: AppColors.textLight),
        ),
      );
    }
  }

  /// 登录
  Future<void> _login() async {
    final username = _usernameCtrl.text.trim();
    final password = _passwordCtrl.text;
    final captcha = _captchaCtrl.text.trim();

    if (username.isEmpty) {
      showToast('请输入用户名');
      return;
    }
    if (password.isEmpty) {
      showToast('请输入密码');
      return;
    }
    if (captcha.isEmpty) {
      showToast('请输入验证码');
      return;
    }
    if (_imgAuth.isEmpty) {
      showToast('请刷新验证码');
      return;
    }

    setState(() => _submitting = true);
    final auth = context.read<AuthProvider>();
    try {
      final res = _isAgent
          ? await Api.agentLogin({
              'username': username,
              'password': password,
              'imgInput': captcha,
              'imgAuth': _imgAuth,
            })
          : await Api.login({
              'username': username,
              'password': password,
              'imgInput': captcha,
              'imgAuth': _imgAuth,
            });

      var data = res['data'];
      if (!_isAgent && data is Map && data['needEmailVerify'] == true) {
        if (!mounted) return;
        final input = _emailCodeCtrl..clear();
        final code = await showDialog<String>(
            context: context,
            builder: (ctx) => AlertDialog(
                  title: const Text('邮箱登录验证'),
                  content: TextField(
                      controller: input,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                          labelText: '验证码',
                          helperText: '验证码已发送至 ${data['email'] ?? '绑定邮箱'}')),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消')),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, input.text.trim()),
                        child: const Text('验证'))
                  ],
                ));

        if (code == null || code.isEmpty) return;
        final verified = await Api.loginVerify(
            {'loginToken': data['loginToken'], 'emailCode': code});
        data = verified['data'];
      }
      if (data == null) {
        showToast('登录响应格式错误');
        _refreshCaptcha();
        return;
      }

      String token = '';
      if (data is Map) {
        token = data['token']?.toString() ?? '';
        if (token.isEmpty && data['accessToken'] != null) {
          token = '${data['tokenType']} ${data['accessToken']}';
        }
      } else if (data is String) {
        token = data;
      }

      if (token.isEmpty) {
        showToast('登录响应数据格式错误');
        _refreshCaptcha();
        return;
      }

      // 先保存登录凭据（加密存本地，按角色分键），再存 token：
      // 保证 setToken 能按本次登录角色写入正确的 token 键（代理/开发者互不串用）
      await Storage.saveLoginCredentials(
        username: username,
        password: password,
        isAgent: _isAgent,
      );
      await auth.setToken(token, isAgent: _isAgent);
      // 设备支持生物识别时自动开启，无需用户手动打开开关
      try {
        final supported = await _localAuth.isDeviceSupported();
        final canCheck = await _localAuth.canCheckBiometrics;
        final biometrics = supported && canCheck
            ? await _localAuth.getAvailableBiometrics()
            : <BiometricType>[];
        if (biometrics.isNotEmpty) {
          await Storage.setBiometricEnabled(true);
          if (mounted) setState(() {
            _biometricAvailable = true;
            _biometricEnabled = true;
          });
        }
      } catch (_) {}

      // 拉取用户信息用于展示；即使失败也不阻塞进入主界面，
      // 并沿用登录账号作为显示名兜底，避免「我的」页因信息缺失显示未登录。
      try {
        final userRes =
            _isAgent ? await Api.agentGetUserInfo() : await Api.getUserInfo();
        if (userRes['code'] == 1 && userRes['data'] is Map) {
          auth.setUserInfo(UserInfo.fromJson(
            (userRes['data'] as Map).cast<String, dynamic>(),
          ));
        } else {
          auth.setUserInfo(
              UserInfo.fromJson({'username': username, 'nickname': username}));
        }
      } catch (_) {
        auth.setUserInfo(
            UserInfo.fromJson({'username': username, 'nickname': username}));
      }
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil(
        '/main',
        (route) => false,
      );
    } catch (_) {
      _refreshCaptcha();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// QQ/微信通过现有网页授权，结果仅由当前 APP 的一次性任务领取。
  /// 每次点击创建独立任务，开发者与代理不复用授权会话。
  Future<void> _oauthLogin(int type) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final result = await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => WebLoginPage(isAgent: _isAgent, type: type),
      ));
      if (!mounted) return;
      if (result is Map && result['success'] == true) {
        final token = result['token']?.toString() ?? '';
        if (token.isNotEmpty) {
          final auth = context.read<AuthProvider>();
          await auth.setToken(token, isAgent: _isAgent);
      // 设备支持生物识别时自动开启，无需用户手动打开开关
      try {
        if (_biometricAvailable) await Storage.setBiometricEnabled(true);
      } catch (_) {}
          // OAuth（QQ/微信）登录也要同步当前角色标记，否则下次启动
          // getSavedIsAgent() 读到的是上次旧标记，导致按角色挂错鉴权头、
          // 后端返回 -3999「当前页面已失效」。与密码登录的 saveLoginCredentials
          // 保持一致的标记写入。
          await Storage.setString(
            Storage.kLoginIsAgent,
            _isAgent ? '1' : '0',
          );
          // 拉取用户信息用于展示；失败不阻塞进入主界面
          try {
            final userRes = _isAgent
                ? await Api.agentGetUserInfo()
                : await Api.getUserInfo();
            if (userRes['code'] == 1 && userRes['data'] is Map) {
              auth.setUserInfo(UserInfo.fromJson(
                (userRes['data'] as Map).cast<String, dynamic>(),
              ));
            }
          } catch (_) {}
          if (!mounted) return;
          Navigator.of(context).pushNamedAndRemoveUntil(
            '/main',
            (route) => false,
          );
        }
      }
    } catch (_) {
      showToast('登录失败，请重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      body: Stack(
        children: [
          const GlassBackground(),
          Positioned.fill(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 100, 28, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 30),
                  const Text(
                    '用户登录',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textMain,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '欢迎使用喵咕网络验证 APP',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSub, fontSize: 14),
                  ),
                  const SizedBox(height: 24),
                  // 开发者登录 / 代理登录 切换
                  Row(
                    children: [
                      Expanded(child: _buildRoleTab('开发者登录', false)),
                      Expanded(child: _buildRoleTab('代理登录', true)),
                    ],
                  ),
                  const SizedBox(height: 24),
                  _buildLoginCard(),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 开发者 / 代理 切换 Tab（玻璃选中态）
  Widget _buildRoleTab(String title, bool isAgent) {
    final selected = _isAgent == isAgent;
    return GestureDetector(
      onTap: _submitting
          ? null
          : () {
              setState(() => _isAgent = isAgent);
              // 切换开发者/代理时重新加载对应角色的凭据，互不串用
              _loadSavedCredentials();
              _captchaCtrl.clear();
              _getCaptcha();
            },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: selected
              ? LinearGradient(colors: [
                  AppColors.primary,
                  AppColors.primaryEnd,
                ])
              : null,
          color: selected ? null : Colors.white.withOpacity(0.35),
          borderRadius: const BorderRadius.all(Radius.circular(24)),
          border: Border.all(
            color: selected ? AppColors.primary : Colors.white.withOpacity(0.7),
          ),
        ),
        child: Text(
          title,
          style: TextStyle(
            color: selected ? Colors.white : AppColors.textMain,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  /// 登录卡片（液态玻璃质感）
  Widget _buildLoginCard() {
    return GlassCard(
      padding: const EdgeInsets.all(20),
      radius: 22,
      tint: const Color(0xE6FFFFFF),
      child: Column(
        children: [
          TextField(
            controller: _usernameCtrl,
            onTap: _onCredentialFieldTap,
            // 不设置 autofillHints（null）：禁用系统密码箱自动填充。
            // 系统 Autofill 不区分开发者/代理角色，会把代理账号串填到开发者
            // Tab（反之亦然）。账号回填完全由 App 内部按角色分键的凭据存储
            // 负责（开发者/代理互不串用）。
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              hintText: '请输入用户名/手机号',
              prefixIcon:
                  Icon(Icons.person_outline, color: AppColors.textLight),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _passwordCtrl,
            onTap: _onCredentialFieldTap,
            obscureText: !_showPassword,
            // 同上：不设置 autofillHints，禁用系统密码箱自动填充，
            // 密码回填由 App 内部按角色分键负责
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submitting ? null : _login(),
            decoration: InputDecoration(
              hintText: '请输入密码',
              prefixIcon:
                  const Icon(Icons.lock_outline, color: AppColors.textLight),
              suffixIcon: IconButton(
                icon: Icon(
                  _showPassword ? Icons.visibility : Icons.visibility_off,
                  color: AppColors.textLight,
                  size: 20,
                ),
                onPressed: () => setState(() => _showPassword = !_showPassword),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _captchaCtrl,
                  maxLength: 6,
                  decoration: const InputDecoration(
                    hintText: '请输入验证码',
                    counterText: '',
                    prefixIcon: Icon(Icons.verified_user_outlined,
                        color: AppColors.textLight),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: _getCaptcha,
                child: Container(
                  // 宽度取 160: 贴合后端 100x30 验证码的宽高比，
                  // 保证 contain 后铺满整盒、4 个字符完整清晰显示
                  width: 160,
                  height: 48,
                  decoration: BoxDecoration(
                    border: Border.all(color: AppColors.borderLight),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _buildCaptchaImage(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          GradientButton(
            text: '登录',
            loading: _submitting,
            onPressed: _submitting ? null : _login,
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GestureDetector(
                onTap: () {
                  Navigator.of(context).pushNamed('/forgetPassword');
                },
                child: Text(
                  '忘记密码?',
                  style: TextStyle(fontSize: 13, color: AppColors.primary),
                ),
              ),
              GestureDetector(
                onTap: () async {
                  // 传入当前身份：在代理 Tab 点注册 → 注册页默认代理注册；
                  // 注册成功后回传身份，登录页自动切到对应 Tab（避免“注册代理
                  // 却回到开发者登录”的错位）。
                  final result = await Navigator.of(context).pushNamed(
                    '/register',
                    arguments: {'isAgent': _isAgent},
                  );
                  if (result is Map && result['isAgent'] is bool) {
                    final regAgent = result['isAgent'] as bool;
                    if (mounted && regAgent != _isAgent) {
                      setState(() => _isAgent = regAgent);
                      _loadSavedCredentials();
                      _captchaCtrl.clear();
                      _getCaptcha();
                    }
                  }
                },
                child: Text(
                  '注册账号',
                  style: TextStyle(fontSize: 13, color: AppColors.primary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          // 其他登录方式：QQ / 微信扫码一键登录
          Row(
            children: [
              const Expanded(child: Divider(color: AppColors.borderLight)),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  '其他登录方式',
                  style: TextStyle(fontSize: 12, color: AppColors.textLight),
                ),
              ),
              const Expanded(child: Divider(color: AppColors.borderLight)),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildOauthButton(
                'QQ登录',
                const Color(0xFF12B7F5),
                () => _oauthLogin(1),
              ),
              const SizedBox(width: 56),
              _buildOauthButton(
                '微信登录',
                const Color(0xFF07C160),
                () => _oauthLogin(2),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 第三方登录按钮（圆形图标 + 文字）
  Widget _buildOauthButton(String label, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: _submitting ? null : onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              shape: BoxShape.circle,
              border: Border.all(color: color.withOpacity(0.35)),
            ),
            child: Text(
              label == 'QQ登录' ? 'Q' : '微',
              style: TextStyle(
                color: color,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppColors.textSub),
          ),
        ],
      ),
    );
  }
}
