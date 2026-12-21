import '../../services/remote_update_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/network/api_client.dart';
import '../../providers/theme_provider.dart';
import '../../services/notification_service.dart';
import '../../widgets/menu_item.dart';
import '../../widgets/glass.dart';

/// 设置页：系统信息 + 配色方案入口 + 权限授权申请
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    // 随配色切换刷新
    context.watch<ThemeProvider>();
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: const GlassNavBar(title: '设置'),
      body: Stack(
        children: [
          const GlassBackground(),
          ListView(
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              const _SectionTitle('系统信息'),
              GlassCard(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                radius: 16,
                child: Column(
                  children: [
                    for (var i = 0; i < _infoItems.length; i++) ...[
                      if (i != 0) const Divider(height: 1, indent: 8),
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          _infoItems[i].$1,
                          style: const TextStyle(
                              fontSize: 14, color: AppColors.textSub),
                        ),
                        trailing: Text(
                          _infoItems[i].$2,
                          style: const TextStyle(
                              fontSize: 14, color: AppColors.textMain),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
          const _SectionTitle('外观'),
          MenuItem(
            title: '配色方案',
            desc: '选择一套配色，即时全局生效',
            icon: Icons.palette_outlined,
            onTap: () => Navigator.of(context).pushNamed('/palettes'),
          ),
          const SizedBox(height: 8),
          const _SectionTitle('权限授权'),
          MenuItem(
            title: '通知权限',
            desc: '接收应用消息与签到提醒',
            icon: Icons.notifications_outlined,
            onTap: () => _request(Permission.notification, '通知'),
          ),
          const _ActivityNotifySwitch(),
          MenuItem(
            title: '相机权限',
            desc: '用于拍摄 / 更换头像',
            icon: Icons.photo_camera_outlined,
            onTap: () => _request(Permission.camera, '相机'),
          ),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            const _AndroidPhotoPermissionItem()
          else MenuItem(
            title: '相册 / 存储权限',
            desc: '用于从相册选择图片',
            icon: Icons.photo_library_outlined,
            onTap: () => _request(Permission.storage, '相册/存储'),
          ),
          MenuItem(
            title: '定位权限',
            desc: '用于获取设备所在位置',
            icon: Icons.location_on_outlined,
            onTap: () =>
                _request(Permission.locationWhenInUse, '定位'),
          ),
          const SizedBox(height: 8),
          const _SectionTitle('关于'),
          MenuItem(
            title: '关于我们',
            desc: '公司信息与联系方式',
            icon: Icons.info_outline,
            onTap: () => showToast('联系方式见「关于我们」页面'),
          ),
          const SizedBox(height: 24),
            ],
          ),
        ],
      ),
    );
  }

  List<(String, String)> get _infoItems => [
    ('应用名称', AppConstants.appName),
    ('版本', RemoteUpdateService.localVersion),
  ];

  /// 申请权限并提示结果
  Future<void> _request(Permission perm, String name) async {
    try {
      final status = await perm.request();
      final granted = status.isGranted;
      showToast(
        granted ? '$name权限已授权' : '$name权限未授权（可在系统设置中开启）',
        success: granted,
      );
    } catch (_) {
      showToast('$name权限申请失败');
    }
  }
}

class _AndroidPhotoPermissionItem extends StatefulWidget {
  const _AndroidPhotoPermissionItem();

  @override
  State<_AndroidPhotoPermissionItem> createState() => _AndroidPhotoPermissionItemState();
}

class _AndroidPhotoPermissionItemState extends State<_AndroidPhotoPermissionItem>
    with WidgetsBindingObserver {
  String? _access;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    String? access;
    try {
      access = await const MethodChannel('cookieweb_save').invokeMethod<String>('getPhotoAccess');
    } on PlatformException {
      access = null;
    } on MissingPluginException {
      access = null;
    }
    if (mounted && access != _access) setState(() => _access = access);
  }

  Future<void> _openSettings() async {
    try {
      if (await openAppSettings()) return;
    } on PlatformException {
      // Some Android system settings activities are unavailable.
    }
    if (mounted) showToast('无法打开系统设置，请在系统应用信息中查看权限');
  }

  /// 点击行为：已授权只提示，不再跳系统设置；未授权才跳转
  Future<void> _handleTap() async {
    await _refresh();
    final access = _access;
    if (access == 'full' || access == 'selected') {
      showToast(
        access == 'full' ? '相册/存储权限已授权（全部照片）' : '相册/存储权限已授权（选中的照片）',
        success: true,
      );
      return;
    }
    await _openSettings();
  }

  @override
  Widget build(BuildContext context) => MenuItem(
    title: '相册 / 存储权限',
    desc: switch (_access) {
      'full' => '已允许访问全部照片',
      'selected' => '已允许访问选中的照片',
      'denied' => '未授权',
      _ => '查看系统相册权限',
    },
    icon: Icons.photo_library_outlined,
    onTap: _handleTap,
  );
}

/// 分组标题
class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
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
}

/// 信息展示卡片（已由 GlassCard 取代，保留空定义占位）

/// 「活动通知」开关：新活动上线时在系统通知栏提醒
class _ActivityNotifySwitch extends StatefulWidget {
  const _ActivityNotifySwitch();

  @override
  State<_ActivityNotifySwitch> createState() => _ActivityNotifySwitchState();
}

class _ActivityNotifySwitchState extends State<_ActivityNotifySwitch> {
  late bool _on;

  @override
  void initState() {
    super.initState();
    _on = NotificationService.enabled;
  }

  Future<void> _toggle(bool value) async {
    setState(() => _on = value);
    await NotificationService.setEnabled(value);
    if (value) {
      // 开启时先请求权限，再强制对当前进行中的活动发一条系统通知，确认功能生效
      await NotificationService.instance.requestPermission();
      await NotificationService.instance.forceNotifyCurrent();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      radius: 16,
      child: SwitchListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        secondary: const Icon(Icons.local_activity_outlined),
        title: const Text(
          '活动通知',
          style: TextStyle(fontSize: 14, color: AppColors.textMain),
        ),
        subtitle: const Text(
          '新活动上线时系统通知栏提醒',
          style: TextStyle(fontSize: 12, color: AppColors.textSub),
        ),
        value: _on,
        onChanged: _toggle,
      ),
    );
  }
}
