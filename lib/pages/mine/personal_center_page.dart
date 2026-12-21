import '../../widgets/user_avatar.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../core/storage/storage.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/theme_provider.dart';
import '../../widgets/bind_editor_dialog.dart';

/// 个人中心页：入口为「我的 → 个人中心」
/// 聚合：基本信息（卡密额度/APP额度/会员到期/标签/注册时间）、
///       实名认证、账号绑定（手机/邮箱）、修改昵称/密码。
class PersonalCenterPage extends StatefulWidget {
  const PersonalCenterPage({super.key});

  @override
  State<PersonalCenterPage> createState() => _PersonalCenterPageState();
}

class _PersonalCenterPageState extends State<PersonalCenterPage> {
  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().userInfo;
    context.watch<ThemeProvider>();

    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('个人中心'),
        backgroundColor: AppColors.pageBg,
        elevation: 0.5,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新资料',
            onPressed: _refreshUser,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildHeader(user),
          const SizedBox(height: 16),
          _sectionTitle('基本信息'),
          _buildInfoRow('账户余额', user?.balance ?? '—'),
          _buildInfoRow('卡密额度', user?.cardQuota ?? '—'),
          _buildInfoRow('APP额度', user?.appQuota ?? '—'),
          _buildInfoRow('会员到期', user?.vipExpire ?? '—'),
          _buildInfoRow('注册时间', user?.regTime ?? '—'),
          const SizedBox(height: 16),
          _sectionTitle('账号与安全'),
          _buildItem(
            icon: Icons.badge_outlined,
            label: '修改昵称',
            value: user?.nickname,
            hint: '请输入新的昵称',
            onCommit: (v, old, c) async => _yes(c, await Api.updateNickname(v)),
          ),
          _buildItem(
            icon: Icons.lock_outline,
            label: '修改密码',
            value: null,
            hint: '请输入新密码',
            obscure: true,
            withOldPassword: true,
            onCommit: (v, old, c) async => _yes(
              c,
              await Api.updatePassword(
                oldPassword: old ?? '',
                newPassword: v,
                confirmPassword: v,
              ),
            ),
          ),
          // 实名认证：显示状态，点击进入提交页
          _buildItem(
            icon: Icons.verified_user_outlined,
            label: '实名认证',
            value: user?.realAuth == null || user!.realAuth!.isEmpty
                ? '未认证'
                : (user.isRealAuthed ? '已认证' : user.realAuth),
            hint: '',
            disabledSubtitleColor: true,
            onTap: () => _realNameFlow(),
          ),
          const SizedBox(height: 16),
          _sectionTitle('账号绑定'),
          _buildItem(
            icon: Icons.phone_iphone,
            label: '绑定手机',
            value: (user?.phone != null && user!.phone!.isNotEmpty)
                ? '已绑定 ${user.phone}'
                : '未绑定',
            hint: '请输入手机号',
            disabledSubtitleColor: true,
            onTap: () => _openBind('phone', '绑定手机', user?.phone != null),
          ),
          _buildItem(
            icon: Icons.email_outlined,
            label: '绑定邮箱',
            value: (user?.email != null && user!.email!.isNotEmpty)
                ? '已绑定 ${user.email}'
                : '未绑定',
            hint: '请输入邮箱',
            disabledSubtitleColor: true,
            onTap: () => _openBind('email', '绑定邮箱', user?.email != null),
          ),
          _buildItem(
            icon: Icons.chat_bubble_outline,
            label: '绑定QQ',
            value: (user?.qqUid != null && user!.qqUid!.isNotEmpty)
                ? '已绑定 ${user.qqUid}'
                : '未绑定',
            hint: '',
            disabledSubtitleColor: true,
            onTap: () => _openOauthBind('qq', '绑定QQ'),
          ),
          _buildItem(
            icon: Icons.wechat,
            label: '绑定微信',
            value: (user?.wxUid != null && user!.wxUid!.isNotEmpty)
                ? '已绑定 ${user.wxUid}'
                : '未绑定',
            hint: '',
            disabledSubtitleColor: true,
            onTap: () => _openOauthBind('wx', '绑定微信'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          color: AppColors.textLight,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// 基本信息一行
  Widget _buildInfoRow(String label, String value) {
    final show = value.isNotEmpty && value != '—';
    return Container(
      margin: const EdgeInsets.only(bottom: 1),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: Colors.white,
      child: Row(
        children: [
          Text(label,
              style: const TextStyle(fontSize: 14, color: AppColors.textSub)),
          const Spacer(),
          Flexible(
            child: Text(
              show ? value : '—',
              style: TextStyle(
                fontSize: 14,
                color: show ? AppColors.textMain : AppColors.textLight,
              ),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }

  /// 打开换绑弹窗（含发送验证码流程）
  Future<void> _openBind(String mode, String title, bool hasBound) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => BindEditorDialog(
        mode: mode,
        title: title,
        hasBound: hasBound,
      ),
    );
    if (changed == true) _refreshUser();
  }

  /// 打开 QQ/微信绑定授权页（复用扫码登录页，绑定模式不换 token）
  /// [bindType]：qq / wx；授权完成后刷新用户信息展示绑定结果。
  Future<void> _openOauthBind(String bindType, String title) async {
    final isAgent = Storage.getSavedIsAgent();
    try {
      final res = await Api.getOauthBindUrl(bindType, isAgent: isAgent);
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
          'isAgent': isAgent,
          'bindMode': true,
          'bindType': bindType,
        },
      );
      if (result is Map && result['success'] == true) {
        showToast('$title成功', success: true);
        _refreshUser();
      }
    } catch (_) {
      showToast('获取绑定二维码失败');
    }
  }

  /// 实名认证流程：未认证 → 弹出填写姓名+身份证
  Future<void> _realNameFlow() async {
    final user = context.read<AuthProvider>().userInfo;
    if (user != null && user.isRealAuthed) {
      showToast('您已完成实名认证');
      return;
    }
    final nameCtrl = TextEditingController();
    final idCtrl = TextEditingController();
    final captchaCtrl = TextEditingController();
    final captcha = (await Api.getCaptcha())['data'] as Map;
    if (!mounted) return;
    final saving = ValueNotifier<bool>(false);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('实名认证'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '请填写真实姓名与身份证号码',
                style: TextStyle(fontSize: 12, color: AppColors.textLight),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: '真实姓名',
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: idCtrl,
                decoration: const InputDecoration(
                  labelText: '身份证号',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
              ),
              const SizedBox(height: 12),
              Image.memory(base64Decode('${captcha['img']}')),
              TextField(
                  controller: captchaCtrl,
                  decoration: const InputDecoration(labelText: '图形验证码')),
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
                      final name = nameCtrl.text.trim();
                      final idCard = idCtrl.text.trim();
                      if (name.isEmpty) {
                        showToast('请输入真实姓名');
                        return;
                      }
                      if (idCard.length < 15) {
                        showToast('请输入有效的身份证号');
                        return;
                      }
                      saving.value = true;
                      try {
                        final res = await Api.applyRealName(
                            realName: name,
                            idCard: idCard,
                            auth: '${captcha['auth']}',
                            input: captchaCtrl.text.trim());
                        if (res['code'] == 1) {
                          showToast(res['msg']?.toString() ?? '实名认证提交成功',
                              success: true);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          _refreshUser();
                        } else {
                          showToast(res['msg']?.toString() ?? '提交失败');
                        }
                      } catch (_) {
                        // 请求层已提示；若接口未开放此处兜底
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
                  : const Text('提交认证'),
            ),
          ),
        ],
      ),
    );
  }

  /// 统一处理接口返回：成功提示并刷新，否则提示失败原因
  void _yes(BuildContext context, Map<String, dynamic> res) {
    if (res['code'] == 1) {
      showToast(res['msg']?.toString() ?? '保存成功', success: true);
      _refreshUser();
    } else {
      showToast(res['msg']?.toString() ?? '保存失败');
    }
  }

  Future<void> _refreshUser() async {
    final auth = context.read<AuthProvider>();
    try {
      final res = await Api.getUserInfo();
      if (res['code'] == 1 && res['data'] is Map) {
        auth.setUserInfo(
          UserInfo.fromJson(
            (res['data'] as Map).cast<String, dynamic>(),
          ),
        );
      }
    } catch (_) {}
  }

  /// 资料头部（真实头像 + 名字 + UID）
  Widget _buildHeader(UserInfo? user) {
    final uid = user?.uid;
    // 只展示 UID（开发者编号），主键 ID 与之相同，不重复展示
    final idText = uid == null || uid.isEmpty ? '未登录' : 'UID: $uid';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.2),
              shape: BoxShape.circle,
            ),
            clipBehavior: Clip.antiAlias,
            child: _buildAvatar(user),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user?.displayName ?? '未登录用户',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  children: [
                    Text(
                      idText,
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatar(UserInfo? user) => const UserAvatar(size: 56);

  Widget _buildItem({
    required IconData icon,
    required String label,
    required String? value,
    required String hint,
    Future<void> Function(String v, String? old, BuildContext c)? onCommit,
    VoidCallback? onTap,
    bool obscure = false,
    bool withOldPassword = false,
    bool disabledSubtitleColor = false,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: AppColors.primary),
        title: Text(label),
        subtitle: (value != null && value.isNotEmpty)
            ? Text(
                value,
                style: disabledSubtitleColor
                    ? TextStyle(
                        color: (value.contains('未认证') || value == '未绑定')
                            ? AppColors.warning
                            : AppColors.success,
                        fontSize: 12,
                      )
                    : null,
              )
            : null,
        trailing: const Icon(Icons.chevron_right, color: AppColors.textLight),
        onTap: onTap ??
            () => _openEditor(
                  label: label,
                  hint: hint,
                  current: value,
                  obscure: obscure,
                  withOldPassword: withOldPassword,
                  onCommit: onCommit!,
                ),
      ),
    );
  }

  /// 弹出修改输入框
  Future<void> _openEditor({
    required String label,
    required String hint,
    required String? current,
    required bool obscure,
    required bool withOldPassword,
    required Future<void> Function(String v, String? old, BuildContext c)
        onCommit,
  }) async {
    final ctrl = TextEditingController(text: current ?? '');
    final oldCtrl = TextEditingController();
    final savingCtrl = ValueNotifier<bool>(false);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$label'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (withOldPassword) ...[
                TextField(
                  controller: oldCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: '当前密码',
                    hintText: '请输入当前密码',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: ctrl,
                obscureText: obscure,
                decoration: InputDecoration(
                  labelText: hint,
                  hintText: hint,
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
            valueListenable: savingCtrl,
            builder: (context, saving, _) => TextButton(
              onPressed: saving
                  ? null
                  : () async {
                      final v = ctrl.text.trim();
                      if (v.isEmpty) {
                        showToast('请输入内容');
                        return;
                      }
                      savingCtrl.value = true;
                      try {
                        await onCommit(v, oldCtrl.text.trim(), ctx);
                      } catch (_) {
                        // 错误提示已由请求层统一弹出，这里仅复位按钮状态
                      } finally {
                        savingCtrl.value = false;
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      }
                    },
              child: saving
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
}
