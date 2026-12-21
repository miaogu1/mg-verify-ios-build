import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants.dart';
import '../../core/network/api_client.dart';
import '../../services/file_downloader.dart';
import '../../widgets/glass.dart';
import '../../widgets/gradient_button.dart';
import 'docking_service.dart';
import 'template_injector.dart';

/// 对接结果页
/// 展示应用/版本/变量/加密配置/密钥，一键复制参数，跳转对接模板下载
class DockingResultPage extends StatefulWidget {
  const DockingResultPage({super.key});

  @override
  State<DockingResultPage> createState() => _DockingResultPageState();
}

class _DockingResultPageState extends State<DockingResultPage> {
  DockingResult? _result;
  bool _genLoading = false;
  String? _genPath;
  String? _genError;
  String? _genMsg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final args = ModalRoute.of(context)?.settings.arguments;
      if (args is Map && args['result'] is Map) {
        final result = DockingResult.fromSnapshot(
            (args['result'] as Map).cast<String, dynamic>());
        setState(() => _result = result);
        _generate(result);
      }
    });
  }

  /// 用本地内置模板一键生成对接文件（免去下载空模板自行对接）
  Future<void> _generate(DockingResult r) async {
    setState(() {
      _genLoading = true;
      _genError = null;
      _genPath = null;
      _genMsg = null;
    });
    try {
      final path = await TemplateInjector.generate(
        r,
        r.injectionType,
        // APK 注入为长耗时过程，回推进度到 UI
        logger: (m) {
          if (mounted && _genLoading) setState(() => _genMsg = m);
        },
      );
      if (!mounted) return;
      setState(() {
        _genPath = path;
        _genLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _genError = e.toString();
        _genLoading = false;
      });
    }
  }

  Future<void> _copy(String text, String tip) async {
    await Clipboard.setData(ClipboardData(text: text));
    showToast('$tip 已复制', success: true);
  }

  /// 组装对接参数 json
  String _buildParamsJson() {
    final r = _result;
    if (r == null) return '';
    final cfg = r.securityConfig;
    return const JsonEncoder.withIndent('  ').convert({
      'injectionType': r.injectionType,
      'serverUrl': r.serverUrl,
      'appId': r.appId,
      'appName': r.appName,
      'appKey': r.appKey,
      'version': r.version,
      'noticeVarId': r.noticeId,
      'shopVarId': r.shopId,
      'encryptType': cfg?.encryptType ?? 0,
      'encodeType': cfg?.encodeType ?? 1,
      'reqType': cfg?.reqType ?? 0,
      'resType': cfg?.resType ?? 0,
      'safeCode': cfg?.safeCode ?? 0,
      'signType': cfg?.signType ?? 0,
      'signRule': cfg?.signRule ?? 0,
      'signTimeSub': cfg?.signTimeSub ?? 0,
      'encryptKey': r.encryptKey,
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      body: Stack(
        children: [
          const GlassBackground(),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                GlassNavBar(
                  title: '对接结果',
                  automaticallyImplyLeading: true,
                ),
                Expanded(
                  child: r == null
                      ? const Center(
                          child: CircularProgressIndicator(strokeWidth: 2.5))
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                          children: [
                            _buildStatusCard(r),
                            const SizedBox(height: 14),
                            if (r.securityConfig != null)
                              _buildSecurityCard(r.securityConfig!),
                            const SizedBox(height: 14),
                            _buildGeneratedCard(r),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 自动生成的对接文件卡
  Widget _buildGeneratedCard(DockingResult r) {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '自动生成文件',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.textMain,
            ),
          ),
          const SizedBox(height: 12),
          if (_genLoading)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                ),
                if (_genMsg != null)
                  Text(
                    _genMsg!,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: AppColors.textSub,
                    ),
                  ),
              ],
            )
          else if (_genError != null)
            Text(
              _genError!,
              style: const TextStyle(fontSize: 13, color: Colors.red),
            )
          else if (_genPath != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _genPath!,
                  style: const TextStyle(
                    fontSize: 13,
                    fontFamily: 'monospace',
                    color: AppColors.textMain,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: GradientButton(
                        text: '打开文件',
                        height: 40,
                        onPressed: _genPath != null
                            ? () => _openGeneratedFile()
                            : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GradientButton(
                        text: '复制路径',
                        height: 40,
                        onPressed: _genPath != null
                            ? () => _copy(_genPath!, '文件路径')
                            : null,
                      ),
                    ),
                  ],
                ),
              ],
            )
          else
            const Text(
              '文件生成中…',
              style: TextStyle(fontSize: 13, color: AppColors.textLight),
            ),
        ],
      ),
    );
  }

  Future<void> _openGeneratedFile() async {
    final path = _genPath;
    if (path == null) return;
    final ok = await FileDownloader.openFile(path);
    if (!ok && mounted) {
      showToast('无法打开文件，已复制路径', success: false);
      await _copy(path, '文件路径');
    }
  }

  /// 顶部状态卡：真实反映「配置 + 文件生成」的结果。
  /// 只有文件生成成功才显示对勾；失败显示红叉与失败原因。
  Widget _buildStatusCard(DockingResult r) {
    final String title;
    final Color iconColor;
    final IconData? icon;
    final String subtitle;

    if (_genLoading) {
      title = '正在生成对接文件';
      icon = null;
      iconColor = AppColors.primary;
      subtitle = '请稍候，正在生成本地对接文件…';
    } else if (_genError != null) {
      title = '对接生成失败';
      icon = Icons.cancel;
      iconColor = AppColors.danger;
      subtitle = '已取得参数，但自动生成文件失败，请检查下方错误后重试';
    } else if (_genPath != null) {
      title = '一键对接完成';
      icon = Icons.check_circle;
      iconColor = AppColors.success;
      subtitle = '已自动配置完成，参数与本地文件均可直接用于对接';
    } else {
      title = '一键对接完成';
      icon = Icons.check_circle;
      iconColor = AppColors.success;
      subtitle = '已自动配置完成，参数可直接用于对接';
    }

    return GlassCard(
      padding: const EdgeInsets.all(18),
      radius: 16,
      child: Column(
        children: [
          if (icon != null)
            Icon(icon, color: iconColor, size: 52)
          else
            const SizedBox(
              width: 40,
              height: 40,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
          const SizedBox(height: 8),
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.textMain,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
                fontSize: 13,
                color:
                    _genError != null ? AppColors.danger : AppColors.textLight),
          ),
          if (_genError != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.danger.withOpacity(0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.danger.withOpacity(0.3)),
              ),
              child: Text(
                _genError!,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: AppColors.danger,
                ),
              ),
            ),
          ],
          if (_genError == null && _genPath == null && !_genLoading) ...[
            const SizedBox(height: 16),
            _row('应用', r.appName),
            _row('版本号', r.version),
            _row('公告变量ID', '${r.noticeId}'),
            if (r.needShopLink && r.shopId > 0) _row('店铺链接ID', '${r.shopId}'),
          ],
        ],
      ),
    );
  }

  /// 加密配置卡
  Widget _buildSecurityCard(SecurityConfig cfg) {
    final service = DockingService.instance;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '接口安全配置',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.textMain,
            ),
          ),
          const SizedBox(height: 12),
          _cell('加密方式', service.encryptTypeName(cfg.encryptType)),
          _cell('编码方式', cfg.encodeType == 2 ? 'Base64' : '16进制'),
          _cell('请求加密', service.reqTypeName(cfg.reqType)),
          _cell('响应加密', cfg.resType == 1 ? '全部加密' : '不加密'),
          _cell('随机数防劫持', cfg.safeCode == 1 ? '开' : '关'),
          _cell('签名方式', service.signTypeName(cfg.signType)),
          _cell('签名规则', cfg.signRule == 0 ? '方式一' : '方式二'),
          _cell('时间戳验证', cfg.signTimeSub > 0 ? '${cfg.signTimeSub}ms' : '关闭'),
          const Divider(height: 20),
          _keyCell('加密密钥', _result?.encryptKey ?? ''),
        ],
      ),
    );
  }

  /// 结果明细卡（含全部日志可阅）
  Widget _buildResultCard(DockingResult r) {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '对接记录',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMain,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => _copy(_buildParamsJson(), '对接参数'),
                child:
                    const Icon(Icons.copy, size: 18, color: AppColors.textSub),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...r.logs.map(
            (l) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                l,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: AppColors.textSub,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(label,
              style: TextStyle(fontSize: 13, color: AppColors.textLight)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textMain,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 加密密钥行：固定最大高度，超过部分上下滑动查看，缩小整体占用。
  Widget _keyCell(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(label,
                style: TextStyle(fontSize: 13, color: AppColors.textLight)),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => _copy(value, label),
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 128),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.textMain.withOpacity(0.04),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    value.isEmpty ? '（空）' : value,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: AppColors.textMain,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cell(String label, String value,
      {bool copyable = false, bool mono = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(label,
                style: TextStyle(fontSize: 13, color: AppColors.textLight)),
          ),
          Expanded(
            child: GestureDetector(
              onTap: copyable ? () => _copy(value, label) : null,
              child: Text(
                value.isEmpty ? '（空）' : value,
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textMain,
                  fontFamily: mono ? 'monospace' : null,
                  fontWeight: mono ? FontWeight.w500 : FontWeight.normal,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
