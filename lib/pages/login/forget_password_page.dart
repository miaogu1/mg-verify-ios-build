import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/gradient_button.dart';
import '../../widgets/glass.dart';

/// 找回密码页（对应网页端登录页「找回密码」弹窗）
/// 发送验证码：GET /center/find-user
/// 确定重置：POST /center/find-user
class ForgetPasswordPage extends StatefulWidget {
  const ForgetPasswordPage({super.key});

  @override
  State<ForgetPasswordPage> createState() => _ForgetPasswordPageState();
}

class _ForgetPasswordPageState extends State<ForgetPasswordPage> {
  final _usernameCtrl = TextEditingController();
  final _captchaCtrl = TextEditingController();
  final _markCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();

  bool _captchaLoading = false;
  String _captchaImage = '';
  String _imgAuth = '';
  bool _sending = false;
  bool _submitting = false;
  int _countdown = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _getCaptcha();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _usernameCtrl.dispose();
    _captchaCtrl.dispose();
    _markCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  /// 获取图形验证码
  Future<void> _getCaptcha() async {
    setState(() => _captchaLoading = true);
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
    } finally {
      if (mounted) setState(() => _captchaLoading = false);
    }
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

  /// 发送验证码（校验图形验证码后）
  Future<void> _sendCode() async {
    final username = _usernameCtrl.text.trim();
    final captcha = _captchaCtrl.text.trim();
    final mark = _markCtrl.text.trim();

    if (username.isEmpty) {
      showToast('请输入要找回的账户名');
      return;
    }
    if (captcha.isEmpty) {
      showToast('请输入图形验证码');
      return;
    }
    if (mark.isEmpty) {
      showToast('请输入绑定的邮箱或手机号');
      return;
    }
    if (_imgAuth.isEmpty) {
      showToast('请刷新图形验证码');
      return;
    }

    setState(() => _sending = true);
    try {
      final res = await Api.findUserSend(
        imgInput: captcha,
        imgAuth: _imgAuth,
        mark: mark,
        username: username,
      );
      if (res['code'] == 1) {
        showToast('验证码发送成功', success: true);
        _startCountdown();
        // 发送成功后刷新图形验证码并清空输入
        _captchaCtrl.clear();
        _getCaptcha();
      }
    } catch (_) {
      _getCaptcha();
    } finally {
      if (mounted) setState(() => _sending = false);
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

  /// 确定重置
  Future<void> _reset() async {
    if (_submitting) return;

    final username = _usernameCtrl.text.trim();
    final mark = _markCtrl.text.trim();
    final code = _codeCtrl.text.trim();

    if (username.isEmpty) {
      showToast('请输入要找回的账户名');
      return;
    }
    if (mark.isEmpty) {
      showToast('请输入绑定的邮箱或手机号');
      return;
    }
    if (code.isEmpty) {
      showToast('请输入验证码');
      return;
    }

    setState(() => _submitting = true);
    try {
      final res = await Api.findUserReset(
        username: username,
        mark: mark,
        code: code,
      );
      if (res['code'] == 1) {
        showToast('密码重置成功，初始密码为123456', success: true);
        await Future.delayed(const Duration(milliseconds: 1500));
        if (mounted) Navigator.of(context).pop();
      }
    } catch (_) {
      // 错误提示由 ApiClient 统一弹出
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
              padding: const EdgeInsets.fromLTRB(28, 80, 28, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '找回密码',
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
                    style: TextStyle(
                        color: AppColors.textSub, fontSize: 14),
                  ),
                  const SizedBox(height: 24),
                  GlassCard(
                    padding: const EdgeInsets.all(20),
                    radius: 22,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 提示文案
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0F7FF),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: const Color(0xFFD6E8FF)),
                          ),
                          child: const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '请保证您的账户绑定了邮箱或手机号，否则请联系管理员找回',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSub,
                                    height: 1.5),
                              ),
                              SizedBox(height: 4),
                              Text(
                                '重置后您的初始密码为123456，请进入系统后立刻修改密码',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.warning,
                                    height: 1.5),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        _buildInput(_usernameCtrl, '请输入要找回的账户名'),
                        const SizedBox(height: 16),
                        // 图形验证码
                        Row(
                          children: [
                            Expanded(
                              child: _buildInput(_captchaCtrl, '请输入图形验证码'),
                            ),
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
                                  border: Border.all(
                                      color: AppColors.borderLight),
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
                        const SizedBox(height: 16),
                        // 绑定的邮箱或手机号 + 发送按钮
                        Row(
                          children: [
                            Expanded(
                              child: _buildInput(
                                  _markCtrl, '绑定的邮箱或手机号'),
                            ),
                            const SizedBox(width: 12),
                            GestureDetector(
                              onTap: _sending || _countdown > 0
                                  ? null
                                  : _sendCode,
                              child: Container(
                                width: 130,
                                height: 48,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  gradient:
                                      _sending || _countdown > 0
                                          ? null
                                          : AppColors.primaryGradient,
                                  color: _sending || _countdown > 0
                                      ? AppColors.border
                                      : null,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  _sending
                                      ? '发送中...'
                                      : _countdown > 0
                                          ? '${_countdown}s后重新获取'
                                          : '发送',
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
                        _buildInput(_codeCtrl, '验证码'),
                        const SizedBox(height: 24),
                        GradientButton(
                          text: '确定重置',
                          loading: _submitting,
                          onPressed: _submitting ? null : _reset,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Text(
                              '想起密码了？',
                              style: TextStyle(
                                  fontSize: 13, color: AppColors.textSub),
                            ),
                            GestureDetector(
                              onTap: () => Navigator.of(context).pop(),
                              child: Text(
                                '返回登录',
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
}
