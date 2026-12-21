import '../../widgets/user_avatar.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../core/storage/storage.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/remote_update_service.dart';
import '../../widgets/menu_item.dart';
import '../../widgets/glass.dart';
import '../../widgets/remote_dialog.dart';
import '../recharge/recharge_page.dart';
import 'about_page.dart';
import 'personal_center_page.dart';

/// 我的页（对应 uni-app 的 mine.vue）
class MinePage extends StatefulWidget {
  const MinePage({super.key});

  @override
  State<MinePage> createState() => MinePageState();
}

/// 对外暴露的状态类：供主 Tab 页切换时刷新签到状态
class MinePageState extends State<MinePage> with WidgetsBindingObserver {
  bool _signedToday = false;
  bool _didInit = false;

  /// 重新拉取首页数据（用户信息 + 今日签到状态）
  void refresh() {
    _fetchUserInfo();
    _refreshSignStatus();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fetchUserInfo();
    _refreshSignStatus();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 登录状态就绪后再补拉一次签到与用户信息（initState 可能早于 token 恢复）
    if (!_didInit) {
      _didInit = true;
      final auth = context.read<AuthProvider>();
      final hasToken =
          (Storage.getString(AppConstants.tokenKey) ?? '').isNotEmpty;
      if (auth.isAuthenticated || hasToken) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) refresh();
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 拉取今日签到状态（进入页面即自动判定，已签到则按钮置灰「今日已签到」）
  Future<void> _refreshSignStatus() async {
    // 同时以本地 token 为准判断，避免登录态恢复滞后导致进入页面时漏判
    final auth = context.read<AuthProvider>();
    final hasToken =
        (Storage.getString(AppConstants.tokenKey) ?? '').isNotEmpty;
    if (!auth.isAuthenticated && !hasToken) return;
    try {
      final signed = await Api.isSignedToday();
      if (mounted && signed != _signedToday) {
        setState(() => _signedToday = signed);
      }
    } catch (_) {
      // 获取失败（含会话失效）不阻塞页面
    }
  }

  /// 获取用户信息（GET /center/details 一次拿全：余额/额度/到期/手机/邮箱/实名）
  Future<void> _fetchUserInfo() async {
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated) return;
    try {
      final res = await Api.getUserInfo();
      if (res['code'] == 1 && res['data'] is Map) {
        auth.setUserInfo(UserInfo.fromJson(
          (res['data'] as Map).cast<String, dynamic>(),
        ));
      }
    } catch (_) {
      // 忽略获取失败
    }
  }

  /// 关于我们（独立页面，含 关于QQ/官方群/隐私协议/备案/软著）
  void _showAbout() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const AboutPage()));
  }

  /// 个人中心（合并 改昵称/改密码/绑手机/绑邮箱）
  void _showPersonalCenter() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const PersonalCenterPage()));
  }

  /// 在线充值（钱包余额充值）入口
  Future<void> _goRecharge() async {
    final balance = context.read<AuthProvider>().userInfo?.balance ?? '';
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RechargePage(
          balance: balance,
        ),
      ),
    );
    // 返回后刷新用户信息（含余额），充值/消费后余额立即更新
    _fetchUserInfo();
  }

  /// 会员中心（自助中心：查看会员/购买会员）入口
  Future<void> _goVipCenter() async {
    await Navigator.of(context).pushNamed('/vipCenter');
    // 返回后刷新（含余额）：会员中心内购买会员/充值会消耗余额
    _fetchUserInfo();
  }

  /// 订单记录入口
  void _goOrder() {
    Navigator.of(context).pushNamed('/order');
  }

  /// 顶部名字点击：修改昵称
  Future<void> _editNickname() async {
    final user = context.read<AuthProvider>().userInfo;
    final ctrl = TextEditingController(text: user?.displayName ?? '');
    final newName = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('修改昵称'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 20,
          decoration: const InputDecoration(hintText: '请输入新的昵称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (newName == null || newName.isEmpty || !mounted) return;
    try {
      final res = await Api.updateNickname(newName);
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '昵称修改成功', success: true);
        _fetchUserInfo();
      } else {
        showToast(res['msg']?.toString() ?? '修改失败');
      }
    } catch (_) {}
  }

  /// 顶部签到按钮：先查今日是否已签到，已签到直接提示；否则执行每日签到
  Future<void> _dailySign() async {
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated) {
      showToast('请先登录');
      return;
    }
    // 已签到：不重复提交，直接提示
    if (_signedToday) {
      showToast('今日已签到', success: true);
      return;
    }
    try {
      final res = await Api.dailySign();
      if (res['code'] == 1) {
        setState(() => _signedToday = true);
        showToast(res['msg']?.toString() ?? '签到成功', success: true);
      } else {
        // 后端也可能返回「今日已签到」语义，一并刷新状态
        showToast(res['msg']?.toString() ?? '签到失败');
        _refreshSignStatus();
      }
    } catch (_) {
      _refreshSignStatus();
    }
  }

  /// 更换头像：选择相机/相册，并上传到真实接口 POST /center/avatar
  Future<void> _changeAvatar() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('拍照'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('从相册选择'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    final picker = ImagePicker();
    try {
      final picked = await picker.pickImage(source: source, maxWidth: 400, maxHeight: 400, imageQuality: 90);
      if (picked == null) return;
      showToast('头像上传中...');
      final res = await Api.updateAvatar(picked.path);
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '头像更新成功', success: true);
        if (!mounted) return;
        context.read<AuthProvider>().refreshAvatar();
        await _fetchUserInfo();
      } else {
        showToast(res['msg']?.toString() ?? '头像上传失败');
      }
    } on ApiException catch (e) {
      showToast(e.message);
    } catch (_) {
      showToast('头像上传失败，请重试');
    }
  }

  /// 退出登录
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
    await context.read<AuthProvider>().clearToken();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil(
      '/login',
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.userInfo;
    // 监听配色切换，保证从此页进入的颜色立即刷新
    context.watch<ThemeProvider>();

    return Scaffold(
      backgroundColor: AppColors.pageBg,
      body: Stack(
        children: [
          const GlassBackground(),
          SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  _buildUserHeader(user, auth.isAuthenticated),
                  _buildQuotaCard(user),
                  const SizedBox(height: 20),
                  _buildProfitCenter(user),
                  const SizedBox(height: 20),
                  MenuItem(
                    title: '设置',
                    icon: Icons.settings_outlined,
                    onTap: () => Navigator.of(context).pushNamed('/settings'),
                  ),
                  _buildUpdateCheck(),
                  MenuItem(
                    title: '关于我们',
                    icon: Icons.info_outline,
                    onTap: _showAbout,
                  ),
                  MenuItem(
                    title: '退出登录',
                    icon: Icons.logout,
                    onTap: _logout,
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 账户额度卡片（余额 / APP额度 / 卡密额度 / 会员到期 / 标签）
  Widget _buildQuotaCard(UserInfo? user) {
    final items = <(String, String?)>[
      ('账户余额', user?.balance),
      ('APP额度', user?.appQuota),
      ('卡密额度', user?.cardQuota),
      ('会员到期', user?.vipExpire),
    ];
    return GlassCard(
      margin: const EdgeInsets.fromLTRB(12, 16, 12, 0),
      padding: const EdgeInsets.all(16),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '我的额度',
            style: TextStyle(
              fontSize: 15,
              color: AppColors.textMain,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              for (final (label, val) in items) _quotaItem(label, val),
            ],
          ),
          const SizedBox(height: 12),
          _labelRow(user),
        ],
      ),
    );
  }

  /// 收益中心：在线充值 / 开通会员 / 订单记录
  Widget _buildProfitCenter(UserInfo? user) {
    final vip = user?.vipExpire ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '收支中心',
            style: TextStyle(
              fontSize: 15,
              color: AppColors.textMain,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(height: 8),
        MenuItem(
          title: '在线充值',
          desc: user?.balance?.isNotEmpty == true
              ? '当前余额：${user!.balance}'
              : '为账户余额充值，快速到账',
          icon: Icons.account_balance_wallet_outlined,
          onTap: _goRecharge,
        ),
        MenuItem(
          title: '开通会员',
          desc: vip.isNotEmpty ? '当前会员：$vip' : '升级会员，畅享更多权益',
          icon: Icons.workspace_premium_outlined,
          onTap: _goVipCenter,
        ),
        MenuItem(
          title: '订单记录',
          desc: '查看充值/会员订单与状态',
          icon: Icons.receipt_long_outlined,
          onTap: _goOrder,
        ),
      ],
    );
  }

  /// 检查更新入口：显示当前版本号 + 右侧「检查更新」按钮
  Widget _buildUpdateCheck() {
    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      radius: 14,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.system_update_alt,
              color: AppColors.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '检查更新',
                  style: TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '当前版本 v${RemoteUpdateService.localVersion}',
                  style:
                      const TextStyle(fontSize: 12, color: AppColors.textLight),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => RemoteCardDialog.checkForUpdate(context, manual: true),
            child: Container(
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
          ),
        ],
      ),
    );
  }

  Widget _quotaItem(String label, String? val) {
    final show = val != null && val.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textLight),
        ),
        const SizedBox(height: 4),
        Text(
          show ? val : '—',
          style: TextStyle(
            fontSize: 16,
            color: show ? AppColors.textMain : AppColors.textLight,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _labelRow(UserInfo? user) {
    final labels = user?.labelList ?? const [];
    if (labels.isEmpty) return const SizedBox.shrink();
    return Row(
      children: [
        const Text('标签：',
            style: TextStyle(fontSize: 13, color: AppColors.textLight)),
        const SizedBox(width: 6),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final t in labels)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    t,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.primary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// 用户头部
  Widget _buildUserHeader(UserInfo? user, bool isAuthed) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.3),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // 头像：有则显示网络头像，无则占位；点击可更换
          GestureDetector(
            onTap: _changeAvatar,
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.2),
                shape: BoxShape.circle,
              ),
              child: ClipOval(child: _buildAvatar(user)),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 名字 + 右侧签到按钮
                Row(
                  children: [
                    Flexible(
                      child: GestureDetector(
                        onTap: _editNickname,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                user?.displayName ?? '未登录用户',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.edit,
                              size: 14,
                              color: Colors.white.withOpacity(0.7),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTap: _dailySign,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _signedToday
                              ? const Color(0x33FFFFFF)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          _signedToday ? '今日已签到' : '签到',
                          style: TextStyle(
                            color:
                                _signedToday ? Colors.white : AppColors.primary,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    // 个人中心：签到右侧圆形图标入口（替换原整行入口，更紧凑美观）
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _showPersonalCenter,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.22),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withOpacity(0.6),
                            width: 1,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.person_outline,
                          size: 18,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  children: [
                    // 已登录时即使 id 暂时未返回，也显示用户名而不是「未登录」
                    Text(
                      isAuthed ? '欢迎，${user?.displayName ?? ''}' : '未登录',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                    // 只展示 UID（开发者编号），与主键 ID 相同，不重复展示
                    if (user?.uid != null && user!.uid!.isNotEmpty)
                      Text(
                        'UID: ${user.uid}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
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

  /// 头像内容：支持网络 URL（含相对路径）与 base64 二进制数据，均失败时显示占位图标
  Widget _buildAvatar(UserInfo? user) => const UserAvatar(size: 64);


}
