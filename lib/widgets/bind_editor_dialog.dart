import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../core/network/api.dart';
import '../core/network/api_client.dart';

/// 绑定/换绑 手机或邮箱 弹窗（复刻后台完整交互）
/// - 已绑定：先图形验证码 -> 输入原号验证码（发送按钮+倒计时）-> 新号 -> 确认
/// - 未绑定：直接填新号 -> 确认（后端直接绑定）
class BindEditorDialog extends StatefulWidget {
  const BindEditorDialog({
    super.key,
    required this.mode, // phone | email
    required this.title,
    required this.hasBound, // 是否已绑定
  });

  final String mode;
  final String title;
  final bool hasBound;

  @override
  State<BindEditorDialog> createState() => _BindEditorDialogState();
}

class _BindEditorDialogState extends State<BindEditorDialog> {
  final _newMarkCtrl = TextEditingController();
  final _oldCodeCtrl = TextEditingController();
  final _captchaInputCtrl = TextEditingController();

  String _captchaAuth = '';
  String _captchaImg = '';
  bool _loadingCaptcha = false;
  bool _sending = false;

  int _countdown = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.hasBound) _loadCaptcha();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _newMarkCtrl.dispose();
    _oldCodeCtrl.dispose();
    _captchaInputCtrl.dispose();
    super.dispose();
  }

  String get _markLabel => widget.mode == 'phone' ? '手机号' : '邮箱';
  String get _newMarkLabel => widget.mode == 'phone' ? '手机号' : '邮箱';

  /// 加载图形验证码
  Future<void> _loadCaptcha() async {
    setState(() => _loadingCaptcha = true);
    try {
      final res = await Api.getCaptchaAuth();
      if (res['code'] == 1) {
        setState(() {
          _captchaAuth = (res['data']?['auth'] ?? '').toString();
          _captchaImg = (res['data']?['img'] ?? '').toString();
          _captchaInputCtrl.clear();
        });
      } else {
        showToast(res['msg']?.toString() ?? '验证码加载失败');
      }
    } catch (_) {
      showToast('验证码加载失败，请检查网络');
    } finally {
      if (mounted) setState(() => _loadingCaptcha = false);
    }
  }

  /// 发送原号验证码（需图形验证码通过）
  Future<void> _sendCode() async {
    if (_captchaInputCtrl.text.trim().isEmpty) {
      showToast('请输入图形验证码');
      return;
    }
    setState(() => _sending = true);
    try {
      final res = await Api.sendUpdateUserInfoCode(
        captchaAuth: _captchaAuth,
        captchaInput: _captchaInputCtrl.text.trim(),
        mode: widget.mode,
      );
      if (res['code'] == 1) {
        showToast('验证码已发送', success: true);
        setState(() => _countdown = 60);
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 1), (t) {
          if (!mounted) {
            t.cancel();
            return;
          }
          setState(() {
            _countdown--;
            if (_countdown <= 0) t.cancel();
          });
        });
      } else {
        showToast(res['msg']?.toString() ?? '发送失败');
      }
    } catch (_) {
      // 请求层已提示
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// 确认绑定
  Future<void> _submit() async {
    final newMark = _newMarkCtrl.text.trim();
    if (newMark.isEmpty) {
      showToast('请输入新的$_markLabel');
      return;
    }
    if (widget.hasBound && _oldCodeCtrl.text.trim().isEmpty) {
      showToast('请输入原$_markLabel验证码');
      return;
    }
    final bool ok;
    if (widget.mode == 'phone') {
      final res = await Api.bindPhone(newMark, inputCode: _oldCodeCtrl.text.trim());
      ok = res['code'] == 1;
      if (!ok) showToast(res['msg']?.toString() ?? '绑定失败');
    } else {
      final res = await Api.bindEmail(newMark, inputCode: _oldCodeCtrl.text.trim());
      ok = res['code'] == 1;
      if (!ok) showToast(res['msg']?.toString() ?? '绑定失败');
    }
    if (ok) {
      showToast('绑定成功', success: true);
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.hasBound) ...[
              const Text(
                '若您已绑定过原号，将先验证原号后再绑定新号',
                style: TextStyle(fontSize: 12, color: AppColors.warning),
              ),
              const SizedBox(height: 12),
              // 图形验证码
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _captchaInputCtrl,
                      decoration: const InputDecoration(
                        labelText: '图形验证码',
                        hintText: '请输入图形验证码',
                        prefixIcon: Icon(Icons.shield_outlined),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: _loadingCaptcha ? null : _loadCaptcha,
                    child: Container(
                      width: 110,
                      height: 50,
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.borderLight),
                        borderRadius: BorderRadius.circular(8),
                        color: Colors.grey.shade100,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _captchaImg.isEmpty
                          ? const Center(
                              child: Icon(Icons.refresh,
                                  color: AppColors.textLight),
                            )
                          : Image.memory(base64Decode(_captchaImg),
                              fit: BoxFit.contain),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // 原号验证码 + 发送按钮
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _oldCodeCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: '原$_markLabel验证码',
                        hintText: '请输入原$_markLabel收到的验证码',
                        prefixIcon: const Icon(Icons.sms_outlined),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 88,
                    child: OutlinedButton(
                      onPressed:
                          (_countdown > 0 || _sending) ? null : _sendCode,
                      child: Text(
                        _sending
                            ? '发送中'
                            : (_countdown > 0 ? '$_countdown s' : '发送验证码'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _newMarkCtrl,
              keyboardType: widget.mode == 'phone'
                  ? TextInputType.phone
                  : TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: '新$_newMarkLabel',
                hintText: '请输入新$_newMarkLabel',
                prefixIcon: Icon(
                  widget.mode == 'phone'
                      ? Icons.phone_iphone
                      : Icons.email_outlined,
                ),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('确定'),
        ),
      ],
    );
  }
}