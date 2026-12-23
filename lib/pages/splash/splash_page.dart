import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/storage/storage.dart';
import '../../providers/auth_provider.dart';
import '../../services/file_downloader.dart';
import '../../widgets/glass.dart';

/// 启动页（对应 uni-app 的 splash.vue）
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage>
    with WidgetsBindingObserver {
  bool _started = false;
  bool _waitingPermission = false;
  bool _permissionRequested = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _waitingPermission) {
      _waitingPermission = false;
      _started = false;
      _start();
    }
  }

  Future<void> _start() async {
    if (_started) return;
    _started = true;
    try {
      if (!_permissionRequested) {
        final granted = await FileDownloader.isAllFilesAccessGranted();
        if (!granted) {
          _permissionRequested = true;
          _waitingPermission = true;
          final opened = await FileDownloader.openAllFilesAccessSettings();
          if (!opened) {
            _waitingPermission = false;
            _started = false;
          }
          return;
        }
      }
      // 权限可用后读取公共目录中的卸载前加密凭据
      await Storage.restorePublicCredentialBackup();
    } catch (_) {
      // 权限或备份读取失败不阻塞启动
    }
    await Future.delayed(const Duration(milliseconds: 800));
    if (!mounted) return;
    _navigate();
  }

  void _navigate() {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    Navigator.of(context).pushNamedAndRemoveUntil(
      auth.isAuthenticated ? '/main' : '/login',
      (route) => false,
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
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GlassCard(
                  padding: const EdgeInsets.all(18),
                  radius: 30,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.asset(
                      'static_assets/images/ic_logo.png',
                      width: 84,
                      height: 84,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  AppConstants.appName,
                  style: TextStyle(
                    color: AppColors.textMain,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 60),
                const Text(
                  '加载中...',
                  style: TextStyle(
                    color: AppColors.textLight,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
