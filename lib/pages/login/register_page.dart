import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/gradient_button.dart';
import '../../widgets/glass.dart';

/// 注册页（对应 uni-app 的 register.vue）
/// 支持开发者注册 / 代理注册切换。可通过 arguments 传入初始身份
/// （{'isAgent': true/false}），由登录页决定默认打开哪个注册表单。
class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key, this.initialIsAgent = false});

  /// 初始身份：true=代理注册，false=开发者注册（默认）
  final bool initialIsAgent;

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _nicknameCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _emailCodeCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _twoPasswordCtrl = TextEditingController();
  final _friendCodeCtrl = TextEditingController();
  final _captchaCtrl = TextEditingController();

  bool _showPassword = false;
  bool _showTwoPassword = false;
  int _countdown = 0;
  Timer? _timer;
  String _captchaImage = '';
  String _imgAuth = '';
  bool _captchaLoading = false;
  bool _submitting = false;

  // 开发者注册 / 代理注册 切换（初始值由登录页传入，保证身份一致）
  bool _isAgent = false;

  // 注册协议勾选（必须阅读并同意后才能注册）
  bool _agreed = false;
  bool _emailRequired = false;
  bool _configReady = false;
  bool _sending = false;
  String? _registrationError;

  Future<void> _loadRegistrationConfig() async {
    final agent = _isAgent;
    setState(() {
      _configReady = false;
      _registrationError = null;
    });
    try {
      final res = await Api.getRegistrationConfig(agent);
      if (!mounted || agent != _isAgent) return;
      if (res['code'] != 1 || res['data'] is! Map) throw StateError('config');
      final cfg = res['data'] as Map;
      setState(() {
        _emailRequired = agent
            ? cfg['registerValid'] == 'email'
            : [true, 1, '1', 'true'].contains(cfg['emailVaild']);
        _registrationError = agent
            ? (!['pic', 'email'].contains(cfg['registerValid'])
                ? '当前注册方式请使用网站完成'
                : null)
            : (cfg['registerOpen'].toString() == '0' ? '注册已关闭' : null);
        _configReady = true;
      });
    } catch (_) {
      if (mounted && agent == _isAgent)
        setState(() => _registrationError = '注册配置加载失败，请重新选择注册身份');
    }
  }

  @override
  void initState() {
    super.initState();
    // 初始身份跟随登录页传入（登录页在代理 Tab 点注册 → 默认代理注册）
    _isAgent = widget.initialIsAgent;
    _loadRegistrationConfig();
    _getCaptcha();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _nicknameCtrl.dispose();
    _usernameCtrl.dispose();
    _emailCtrl.dispose();
    _emailCodeCtrl.dispose();
    _passwordCtrl.dispose();
    _twoPasswordCtrl.dispose();
    _friendCodeCtrl.dispose();
    _captchaCtrl.dispose();
    super.dispose();
  }

  Future<void> _getCaptcha() async {
    _captchaCtrl.clear();
    _imgAuth = '';
    setState(() => _captchaLoading = true);
    try {
      final res = await Api.getCaptcha();
      if (res['code'] == 1 && res['data'] is Map) {
        final data = res['data'] as Map;
        if (!mounted) return;
        setState(() {
          _captchaImage = data['img']?.toString() ?? '';
          _imgAuth = data['auth']?.toString() ?? '';
        });
      } else {
        showToast(res['msg']?.toString() ?? '验证码加载失败');
      }
    } catch (_) {
      showToast('验证码加载失败，请检查网络');
    } finally {
      if (mounted) setState(() => _captchaLoading = false);
    }
  }

  /// 发送邮箱验证码（校验图形验证码后）
  Future<void> _sendEmailCode() async {
    if (_sending ||
        _captchaLoading ||
        !_configReady ||
        !_emailRequired ||
        _countdown > 0) return;
    if (_emailCtrl.text.trim().isEmpty) {
      showToast('请先输入邮箱');
      return;
    }
    final code = _captchaCtrl.text.trim();
    if (code.isEmpty) {
      showToast('请输入图形验证码');
      return;
    }
    final requestIsAgent = _isAgent;
    try {
      _sending = true;
      final email = _emailCtrl.text.trim();
      // 代理端邮箱验证码接口要求：imgInput/imgAuth 图形验证码、email 邮箱、
      // username 账户名、mode=register。之前误传 code/mark 导致后端返回“请重试”。
      final res = _isAgent
          ? await Api.agentSendEmailCode({
              'imgInput': _captchaCtrl.text.trim(),
              'imgAuth': _imgAuth,
              'email': email,
              'username': _usernameCtrl.text.trim(),
              'mode': 'register',
            })
          : await Api.sendEmailCode(code, email, auth: _imgAuth);
      if (!mounted || requestIsAgent != _isAgent) return;
      if (res['code'] == 1) {
        showToast('验证码发送成功', success: true);
        _startCountdown();
        _refreshCaptchaAfterSend();
      } else {
        showToast(res['msg']?.toString() ?? '验证码发送失败');
        _getCaptcha();
      }
    } catch (_) {
      if (mounted && requestIsAgent == _isAgent) await _getCaptcha();
    } finally {
      _sending = false;
    }
  }

  /// 发送成功后刷新图形验证码
  void _refreshCaptchaAfterSend() {
    _captchaCtrl.clear();
    _getCaptcha();
  }

  /// 构建验证码图片（base64 解码，兼容 data-url 前缀）
  Widget _buildCaptchaImage() {
    if (_captchaLoading) {
      return const Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    try {
      var b64 = _captchaImage;
      if (b64.contains(',')) b64 = b64.split(',').last; // 去除 data:image/... 前缀
      final bytes = base64Decode(b64);
      return Image.memory(
        bytes,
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

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _countdown = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_countdown <= 1) {
        t.cancel();
        setState(() => _countdown = 0);
      } else {
        setState(() => _countdown--);
      }
    });
  }

  /// 注册
  Future<void> _register() async {
    if (_submitting) return;
    if (!_configReady || _registrationError != null) {
      showToast(_registrationError ?? '正在加载注册配置');
      return;
    }

    // 必须先阅读并勾选注册协议
    if (!_agreed) {
      showToast('请先阅读并同意《注册协议》');
      _showAgreement();
      return;
    }

    final nickname = _nicknameCtrl.text.trim();
    final username = _usernameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final emailCode = _emailCodeCtrl.text.trim();
    final password = _passwordCtrl.text;
    final twoPassword = _twoPasswordCtrl.text;

    if (nickname.isEmpty) {
      showToast('请输入昵称');
      return;
    }
    if (username.isEmpty) {
      showToast('请输入账号');
      return;
    }
    if (_emailRequired && email.isEmpty) {
      showToast('请输入邮箱');
      return;
    }
    if (_emailRequired && emailCode.isEmpty) {
      showToast('请输入邮箱验证码');
      return;
    }
    if (password.isEmpty) {
      showToast('请输入密码');
      return;
    }
    if (password != twoPassword) {
      showToast('两次输入的密码不一致');
      return;
    }

    setState(() => _submitting = true);
    try {
      final friendCode = _friendCodeCtrl.text.trim();
      // 代理端注册字段与网页端一致：nickname/username/email/emailCode/password/
      // imgInput/imgAuth，不传 confirmPassword/password2/friendCode。
      final res = _isAgent
          ? await Api.agentRegister({
              'nickname': nickname,
              'username': username,
              'email': email,
              'emailCode': emailCode,
              'password': password,
              'imgInput': _captchaCtrl.text.trim(),
              'imgAuth': _imgAuth,
            })
          : await Api.register({
              'nickname': nickname,
              'username': username,
              'email': email,
              'emailInput': emailCode,
              'password': password,
              'twoPassword': twoPassword,
              'friendCode': friendCode,
              'imgInput': _captchaCtrl.text.trim(),
              'imgAuth': _imgAuth,
            });
      if (res['code'] == 1) {
        showToast('注册成功', success: true);
        await Future.delayed(const Duration(milliseconds: 1500));
        // 回传注册的身份给登录页，登录页据此切换到对应 Tab（代理注册→代理登录）
        if (mounted) Navigator.of(context).pop({'isAgent': _isAgent});
      } else if (mounted) {
        await _getCaptcha();
      }
    } catch (_) {
      if (mounted) await _getCaptcha();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showAgreement() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('注册协议'),
        content: const SingleChildScrollView(
          child: Text(
            '欢迎使用 cookieWeb 网络验证管理系统。\n\n'
            '为使用本系统服务，请您仔细阅读并理解以下条款：\n\n'
            '1. 用户应遵守国家法律法规，不得利用本平台从事任何违法活动；\n'
            '2. 用户应保证注册信息真实、准确、合法，并对账号下的所有行为负责；\n'
            '3. 请妥善保管账号及密码，因保管不善造成的损失由用户自行承担；\n'
            '4. 用户不得利用本平台传播恶意代码、从事网络攻击或侵犯他人合法权益；\n'
            '5. 平台有权对违规账号采取警告、限制或封禁等处理措施；\n'
            '6. 用户提交的应用与卡密、会员等数据由用户自行管理并承担相应责任；\n'
            '7. 本协议自用户注册完成之日起生效，最终解释权归平台所有。\n\n'
            '请您在充分理解并同意以上条款后完成注册。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              setState(() => _agreed = true);
              Navigator.of(ctx).pop();
            },
            child: const Text('同意并阅读'),
          ),
        ],
      ),
    );
  }

  Widget _buildInput(TextEditingController ctrl, String hint,
      {bool obscure = false,
      Widget? suffix,
      TextInputType? keyboardType,
      int maxLength = 0}) {
    return TextField(
      controller: ctrl,
      obscureText: obscure,
      keyboardType: keyboardType,
      maxLength: maxLength == 0 ? null : maxLength,
      decoration: InputDecoration(
        hintText: hint,
        counterText: '',
        suffixIcon: suffix,
      ),
    );
  }

  /// 图形验证码输入框
  Widget _buildCaptchaInput() {
    return TextField(
      controller: _captchaCtrl,
      maxLength: 6,
      keyboardType: TextInputType.number,
      style: const TextStyle(fontSize: 14),
      decoration: const InputDecoration(
        hintText: '请输入图形验证码',
        counterText: '',
      ),
    );
  }

  /// 开发者 / 代理 注册切换 Tab（玻璃选中态）
  Widget _buildRoleTab(String title, bool isAgent) {
    final selected = _isAgent == isAgent;
    return GestureDetector(
      onTap: _submitting
          ? null
          : () {
              setState(() => _isAgent = isAgent);
              _emailCodeCtrl.clear();
              _loadRegistrationConfig();
              // 切换后刷新图形验证码与邮箱验证码倒计时
              _countdown = 0;
              _timer?.cancel();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      body: Stack(
        children: [
          const GlassBackground(),
          Positioned.fill(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 80, 28, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '用户注册',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textMain,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '欢迎使用cookieWeb管理系统',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSub, fontSize: 14),
                  ),
                  const SizedBox(height: 24),
                  // 开发者注册 / 代理注册 切换
                  Row(
                    children: [
                      Expanded(child: _buildRoleTab('开发者注册', false)),
                      Expanded(child: _buildRoleTab('代理注册', true)),
                    ],
                  ),
                  const SizedBox(height: 24),
                  GlassCard(
                    padding: const EdgeInsets.all(20),
                    radius: 22,
                    child: Column(
                      children: [
                        _buildInput(_nicknameCtrl, '请输入昵称'),
                        const SizedBox(height: 16),
                        _buildInput(_usernameCtrl, '请输入账号'),
                        const SizedBox(height: 16),
                        if (_emailRequired) ...[
                          _buildInput(_emailCtrl, '请输入邮箱',
                              keyboardType: TextInputType.emailAddress),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: _buildInput(_emailCodeCtrl, '请输入邮箱验证码'),
                              ),
                              const SizedBox(width: 12),
                              GestureDetector(
                                onTap: _countdown > 0 ? null : _sendEmailCode,
                                child: Container(
                                  width: 130,
                                  height: 48,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    gradient: _countdown > 0
                                        ? null
                                        : AppColors.primaryGradient,
                                    color: _countdown > 0
                                        ? AppColors.border
                                        : null,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    _countdown > 0
                                        ? '${_countdown}s后重新获取'
                                        : '获取验证码',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                        ],
                        // 图形验证码：卡片展示 + 可点击刷新
                        Row(
                          children: [
                            Expanded(child: _buildCaptchaInput()),
                            const SizedBox(width: 12),
                            GestureDetector(
                              onTap: _getCaptcha,
                              child: Container(
                                width: 130,
                                height: 48,
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(
                                  color: AppColors.pageBg2,
                                  borderRadius: BorderRadius.circular(10),
                                  border:
                                      Border.all(color: AppColors.borderLight),
                                ),
                                child: _buildCaptchaImage(),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          '点击右侧图形验证码可刷新',
                          style: TextStyle(
                              fontSize: 11, color: AppColors.textLight),
                        ),
                        const SizedBox(height: 10),
                        _buildInput(_passwordCtrl, '请输入密码',
                            obscure: !_showPassword,
                            suffix: IconButton(
                              icon: Icon(
                                _showPassword
                                    ? Icons.visibility
                                    : Icons.visibility_off,
                                color: AppColors.textLight,
                                size: 20,
                              ),
                              onPressed: () => setState(
                                  () => _showPassword = !_showPassword),
                            )),
                        const SizedBox(height: 16),
                        _buildInput(_twoPasswordCtrl, '请确认密码',
                            obscure: !_showTwoPassword,
                            suffix: IconButton(
                              icon: Icon(
                                _showTwoPassword
                                    ? Icons.visibility
                                    : Icons.visibility_off,
                                color: AppColors.textLight,
                                size: 20,
                              ),
                              onPressed: () => setState(
                                  () => _showTwoPassword = !_showTwoPassword),
                            )),
                        const SizedBox(height: 16),
                        // 邀请人代码仅开发者注册需要（网页端代理注册无此字段）
                        if (!_isAgent) ...[
                          _buildInput(_friendCodeCtrl, '请输入邀请人代码（选填）'),
                          const SizedBox(height: 24),
                        ] else
                          const SizedBox(height: 24),
                        GradientButton(
                          text: '注册',
                          loading: _submitting,
                          onPressed: _submitting ? null : _register,
                        ),
                        const SizedBox(height: 12),
                        // 注册协议：必须勾选同意后才能注册
                        InkWell(
                          onTap: () {
                            setState(() => _agreed = !_agreed);
                          },
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _agreed
                                    ? Icons.check_box
                                    : Icons.check_box_outline_blank,
                                color: _agreed
                                    ? AppColors.primary
                                    : AppColors.textLight,
                                size: 18,
                              ),
                              const SizedBox(width: 4),
                              const Text(
                                '我已阅读并同意',
                                style: TextStyle(
                                    fontSize: 12, color: AppColors.textSub),
                              ),
                              GestureDetector(
                                onTap: () => _showAgreement(),
                                child: Text(
                                  '《注册协议》',
                                  style: TextStyle(
                                      fontSize: 12, color: AppColors.primary),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Text(
                              '已有账号？',
                              style: TextStyle(
                                  fontSize: 13, color: AppColors.textSub),
                            ),
                            GestureDetector(
                              onTap: () => Navigator.of(context).pop(),
                              child: Text(
                                '立即登录',
                                style: TextStyle(
                                    fontSize: 13, color: AppColors.primary),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
