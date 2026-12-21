import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/constants.dart';
import '../core/network/api_client.dart' show showToast;
import '../core/storage/storage.dart';
import '../services/ios_ipa_downloader.dart';
import '../services/remote_update_service.dart';
import '../services/update_downloader.dart';

/// 启动时的「版本更新 / 公告」弹窗。
/// 反馈 QQ/官方群 已统一收纳到「关于我们」，此处不再重复展示。
///
/// 公告与更新完全分开（公司要求）：
///   - 更新弹窗（[needUpdate]=true）：只显示版本号 + 更新内容 + 下载按钮。
///   - 公告弹窗（[needUpdate]=false 且 [showAnnouncement]=true）：只显示公告 + 知道了。
///   - 更新内容弹窗（[needUpdate]=false 且 [showAnnouncement]=false）：
///     只显示更新内容 + 知道了（版本没变但更新内容变了时）。
///
/// 提示规则（公司要求）：
///   - 知道了：关闭弹窗并记录公告指纹，本次运行内不再重复弹。
///   - 不再提示：弹窗底部「不再提示」按钮点击后记录公告指纹，
///     之后内容不变就不再弹窗（与「知道了」效果一致）。
///   - 内容变化重置：远程公告内容一旦发生变化，
///     即使点过「知道了 / 不再提示」也会重新弹窗。
///   - 无时间定时器：不按 12 小时冷却，完全由内容指纹决定。
///
/// 下载方式（公司要求同时支持内部 + 外部）：
///   - 内部下载：应用内下载并安装（仅当「是否直链：是」时可用）。
///   - 外部下载：跳浏览器打开下载链接（网盘分享页等非直链场景）。
class RemoteCardDialog extends StatefulWidget {
  final RemoteUpdateConfig config;

  /// 是否有新版本（决定是否显示版本号 + 下载按钮）
  final bool needUpdate;

  /// 是否显示公告内容（公告弹窗专用）
  final bool showAnnouncement;

  const RemoteCardDialog({
    super.key,
    required this.config,
    required this.needUpdate,
    this.showAnnouncement = false,
  });

  /// 弹出公告/更新卡片。
  /// 返回 true=「不再提示」(记录公告指纹，以后不弹)、false=「知道了」(不记录，下次仍弹)。
  /// checkForUpdate 据此决定是否写公告指纹。
  static Future<bool> show(
    BuildContext context, {
    required RemoteUpdateConfig config,
    required bool needUpdate,
    bool showAnnouncement = false,
  }) async {
    final remember = await showDialog<bool>(
      context: context,
      // 点击遮罩（四周）永不关闭弹窗，避免下载中误触导致弹窗消失
      barrierDismissible: false,
      builder: (_) => RemoteCardDialog(
        config: config,
        needUpdate: needUpdate,
        showAnnouncement: showAnnouncement,
      ),
    );
    return remember ?? false;
  }

  /// 统一更新/公告检查入口（首页启动检查 + 「我的」页手动检查共用）。
  /// [manual] 为 true 表示用户手动点击「检查更新」：忽略内容指纹判断，
  /// 且无任何内容变化时提示「已是最新版本」。
  /// [config] 可传入已拉取的配置，避免重复请求（首页已拉取时使用）。
  /// 返回是否弹出了对话框。
  ///
  /// 弹窗优先级（公告与更新完全分开、互不阻塞）：
  ///   1. 公告内容变化 → 先弹公告弹窗（只显示公告）。
  ///   2. 有新版本 → 再弹更新弹窗（版本号 + 更新内容 + 下载）。
  ///   更新内容与版本号绑定：版本号一致（无新版本）绝不提示更新内容。
  ///   公告和更新各自独立判断，一次启动可先后都弹，互不遮挡。
  static Future<bool> checkForUpdate(
    BuildContext context, {
    bool manual = false,
    RemoteUpdateConfig? config,
  }) async {
    final cfg = config ?? await RemoteUpdateService.instance.fetchConfig();
    if (!context.mounted) return false;

    final hasNew = RemoteUpdateService.localVersion != '未知' &&
        cfg.version.isNotEmpty &&
        RemoteUpdateService.instance
                .compareVersion(cfg.version, RemoteUpdateService.localVersion) >
            0;
    // 有新版本才视为需要更新（版本相同绝不提示更新）。
    // 链接按平台取：iOS 优先「ios更新链接/ios外部更新链接」，安卓用通用字段。
    final needUpdate = hasNew && cfg.hasEffectiveUpdateUrl;

    // 公告指纹（公告内容）
    final annFp = cfg.announcement;
    final lastAnnFp =
        Storage.getString(AppConstants.announcementFingerprintKey) ?? '';
    final annChanged = annFp != lastAnnFp;

    var shown = false;

    // 1) 公告弹窗：仅「启动自动检查」时按指纹判断弹出；
    //    用户手动点「检查更新」时不弹公告，只查版本（否则点过"知道了"没记指纹，
    //    手动检查时公告又会被判定为内容变化而重复弹出）。
    //    启动检查规则不变：知道了不记指纹下次仍弹，不再提示记指纹后不再弹。
    if (!manual && annChanged && cfg.announcement.isNotEmpty) {
      final remember = await show(
        context,
        config: cfg,
        needUpdate: false,
        showAnnouncement: true,
      );
      // 区分两个按钮（用户要求）：
      //  - 点「不再提示」→ show 返回 true → 记录指纹，以后内容不变都不弹；
      //  - 点「知道了」→ show 返回 false → 不记录指纹，下次打开 App 仍会弹。
      if (remember) {
        await Storage.setString(AppConstants.announcementFingerprintKey, annFp);
      }
      shown = true;
    }

    // 2) 更新弹窗：有新版本才弹（强制/非强制都走这里，独立于公告）
    if (needUpdate) {
      await show(context, config: cfg, needUpdate: true);
      shown = true;
    }

    if (!shown && manual) {
      if (RemoteUpdateService.localVersion == '未知') {
        showToast('无法读取本机版本，请重启 APP 后重试');
      } else if (cfg.version.trim().isEmpty) {
        showToast('未获取到更新版本信息，请稍后重试');
      } else if (hasNew && !cfg.hasEffectiveUpdateUrl) {
        showToast('发现新版本，但下载地址尚未配置');
      } else {
        showToast('已是最新版本', success: true);
      }
    }
    return shown;
  }

  @override
  State<RemoteCardDialog> createState() => _RemoteCardDialogState();
}

class _RemoteCardDialogState extends State<RemoteCardDialog> {
  bool _downloading = false;
  double _progress = 0;
  String? _error;
  /// iOS 应用内下载完成后的文件路径（进入完成态，展示打开/复制按钮）
  String? _downloadedPath;

  bool get _force => widget.config.forceUpdate && widget.needUpdate;

  /// 是否为直链（内部下载可用）
  bool get _direct => widget.config.isDirectLink;

  /// 是否有更新（新版本 + 当前平台有下载链接）
  bool get _hasUpdate =>
      widget.needUpdate && widget.config.hasEffectiveUpdateUrl;

  /// 是否 iOS。iOS 不能像安卓一样在应用内安装 APK，更新只走浏览器，
  /// 且链接取公告里的 ios 专属字段。
  bool get _isIOS => widget.config.isIOSPlatform;

  /// 是否有更新日志内容
  bool get _hasChangelog => widget.config.updateContent.isNotEmpty;

  /// 是否有公告内容
  bool get _hasAnnouncement => widget.config.announcement.isNotEmpty;

  /// 应用内下载并安装（不跳浏览器）。
  /// 同时尝试「更新链接」和「外部更新链接」，第一个能下载到真实 APK 的即安装，
  /// 避免后台只更新了其中一个链接导致内部下载失败。
  Future<void> _internalDownload() async {
    final cfg = widget.config;
    final candidates = <String>[
      cfg.effectiveUpdateUrl,
      cfg.effectiveExternalUrl,
    ];
    if (candidates.every((u) => u.isEmpty)) return;
    setState(() {
      _downloading = true;
      _progress = 0;
      _error = null;
    });
    try {
      final status = await UpdateDownloader.downloadAndInstall(
        candidates,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      _handleInstallStatus(status);
    } catch (e) {
      if (mounted) {
        final msg = e.toString();
        setState(() {
          // 按错误类型区分提示：
          //  - 链接不可用（HTTP 4xx / 非 APK）→ 引导外部下载
          //  - 网络不稳定（断开/超时）→ 提示检查网络，可重新下载
          //  - 安装包不完整（灰包）→ 提示重新下载
          //  - 其它 → 通用提示
          if (msg.contains('链接不可用') || msg.contains('直链')) {
            _error = '链接不可用，请使用外部下载';
          } else if (msg.contains('网络')) {
            _error = '网络不稳定，下载中断，请检查网络后重试';
          } else if (msg.contains('不完整')) {
            _error = '安装包不完整，请重新下载';
          } else {
            _error = '下载失败，请稍后重试';
          }
          _downloading = false;
        });
      }
    }
  }

  /// 处理安装状态：
  ///   - "OK"                   已拉起系统安装器，非强制更新允许关闭弹窗
  ///   - "NEED_PERMISSION"      需要先开启「安装未知应用」权限，提示后点「继续安装」
  ///   - "NEED_STORAGE_PERMISSION" 需要先开启「所有文件访问」权限，提示后点「继续安装」
  ///   - "MANUAL_OPEN"          直接安装失败，已回退手动打开
  void _handleInstallStatus(String status) {
    if (!mounted) return;
    switch (status) {
      case 'OK':
        setState(() => _downloading = false);
        // 已拉起系统安装器；非强制更新允许关闭弹窗
        if (!_force) _close();
        break;
      case 'NEED_PERMISSION':
        setState(() {
          _downloading = false;
          _error = '需要开启「安装未知应用」权限，请开启后点击「继续安装」'
              '（若无法自动跳转，请到系统设置中手动开启）';
        });
        break;
      case 'NEED_STORAGE_PERMISSION':
        setState(() {
          _downloading = false;
          _error = '需要开启「所有文件访问」权限，请开启后点击「继续安装」'
              '（若无法自动跳转，请到系统设置中手动开启）';
        });
        break;
      case 'MANUAL_OPEN':
        setState(() {
          _downloading = false;
          _error = '直接安装失败，已尝试手动打开，请选择安装器应用';
        });
        break;
    }
  }

  /// 用户开启「安装未知应用」权限后，点击「继续安装」：
  /// 直接安装已下载好的安装包，无需重新下载。
  Future<void> _continueInstall() async {
    setState(() {
      _downloading = true;
      _error = null;
    });
    try {
      final status = await UpdateDownloader.installDownloaded();
      if (!mounted) return;
      _handleInstallStatus(status);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '安装失败：${e.toString()}';
          _downloading = false;
        });
      }
    }
  }

  /// 外部下载：跳浏览器打开下载链接。
  /// 非强制更新时跳转后自动关闭弹窗，让用户专注外部下载。
  Future<void> _externalDownload() async {
    final url = widget.config.effectiveExternalUrl.isNotEmpty
        ? widget.config.effectiveExternalUrl
        : widget.config.effectiveUpdateUrl;
    if (url.isEmpty) return;
    try {
      await launchUrl(Uri.parse(url));
      // 非强制更新：跳转浏览器后关闭弹窗（强制更新保持弹窗不可取消）
      if (mounted && !_force && !_downloading) _close();
    } catch (_) {
      if (mounted) showToast('打开外部下载失败', success: false);
    }
  }

  /// iOS 应用内下载 IPA → 存文档目录 → 弹系统分享面板（存储到文件/签名工具打开）。
  /// iOS 禁止 App 自动安装另一个 App，这是不用浏览器能做到的最直接方式。
  Future<void> _iosDownload() async {
    final cfg = widget.config;
    // 优先 ios 专属直链；没有直链时用 ios 外链（可能是分享页，会校验失败并提示走浏览器）
    final url = cfg.effectiveUpdateUrl.isNotEmpty
        ? cfg.effectiveUpdateUrl
        : cfg.effectiveExternalUrl;
    if (url.isEmpty) return;
    setState(() {
      _downloading = true;
      _progress = 0;
      _error = null;
    });
    try {
      final path = await IosIpaDownloader.download(
        url: url,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      // 下载完成 → 进入完成态：展示文件路径 + 「打开文件」「复制路径」按钮，
      // 同时弹系统分享面板，用户可选「存储到文件」或签名工具打开。
      // 完成后不自动关闭，让用户能点按钮；点底部「完成」才关（强制更新无完成按钮）。
      setState(() {
        _downloading = false;
        _downloadedPath = path;
      });
      final shared = await IosIpaDownloader.share(path);
      if (!mounted) return;
      if (!shared) {
        // 用户取消/面板失败：文件已下载到 App 文档目录，引导点「立即安装」重新拉起
        showToast('下载完成，可点「立即安装」重新打开面板', success: true);
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString();
      setState(() {
        _downloading = false;
        _error = msg.contains('链接不可用')
            ? '链接不可用，请改用「浏览器下载」'
            : msg.contains('不完整')
                ? '安装包不完整，请重新下载'
                : '下载失败，请检查网络或改用浏览器下载';
      });
    }
  }

  void _close() {
    if (_force || _downloading) return; // 强制更新或下载中不可关闭
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final needDownload = _hasUpdate;
    // 弹窗模式：更新弹窗（needDownload）/ 公告弹窗（showAnnouncement）
    final isAnnouncement = widget.showAnnouncement && !needDownload;
    final title = needDownload ? '版本更新' : '公告';

    return PopScope(
      // 下载中拦截返回键，防止误触导致弹窗消失
      canPop: !_downloading,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        // 公告弹窗：小方块样式，限制宽度并居中；
        // 更新弹窗：内容可能很长，限制最大高度为屏幕 80% 上下滚动。
        child: isAnnouncement
            ? _buildAnnouncementDialog()
            : ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.8,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.system_update_alt,
                              color: AppColors.primary),
                          const SizedBox(width: 8),
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textMain,
                            ),
                          ),
                          const Spacer(),
                          // 强制更新或下载中隐藏关闭按钮，弹窗不可取消
                          if (!_force && !_downloading)
                            InkWell(
                              onTap: _dismissForever,
                              child: const Icon(
                                Icons.close,
                                size: 20,
                                color: AppColors.textLight,
                              ),
                            ),
                        ],
                      ),
                      // 更新弹窗：版本号在最上方，一眼看到更新版本
                      if (needDownload) ...[
                        const SizedBox(height: 14),
                        Text(
                          '发现新版本 v${widget.config.version}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textMain,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '当前版本 v${RemoteUpdateService.localVersion}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textLight,
                          ),
                        ),
                      ],
                      // 更新内容弹窗：只显示更新内容，不混入公告
                      if (_hasChangelog) ...[
                        const SizedBox(height: 14),
                        _buildContentBox(widget.config.updateContent),
                      ],
                      // 更新弹窗：下载进度 / 错误提示
                      if (needDownload) ...[
                        const SizedBox(height: 16),
                        if (_downloading && _error == null)
                          _buildProgress()
                        else if (_error != null)
                          _buildError(),
                      ],
                      // iOS 下载完成态：对勾 + 路径 + 打开文件/复制路径（对齐注入结果页）
                      if (_downloadedPath != null) ...[
                        const SizedBox(height: 16),
                        _buildDownloadedCard(),
                      ],
                      // 底部操作：不再提示 + 立即更新/知道了（下载完成后改为「完成」）
                      if (!_downloading && _downloadedPath == null) ...[
                        const SizedBox(height: 16),
                        _buildBottomActions(needDownload),
                      ],
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  /// 公告弹窗：小方块样式，限制宽度、内容居中，像普通公告一样小巧。
  Widget _buildAnnouncementDialog() {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 300,
        maxHeight: MediaQuery.of(context).size.height * 0.8,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 公告图标
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.campaign,
                size: 28,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              '公告',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: AppColors.textMain,
              ),
            ),
            const SizedBox(height: 10),
            // 公告内容：居中显示，超长时内容区独立滚动（不全屏）
            if (_hasAnnouncement)
              _buildContentBox(widget.config.announcement, center: true),
            const SizedBox(height: 20),
            // 底部操作：不再提示 + 知道了
            Row(
              children: [
                TextButton(
                  onPressed: _dismissForever,
                  child: const Text('不再提示', style: TextStyle(fontSize: 14)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _primaryButton(
                    icon: Icons.check,
                    label: '知道了',
                    onPressed: _dismissOnce,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// iOS 下载完成卡片：绿色对勾 + 文件路径 + 打开文件/复制路径按钮。
  /// 与「iOS动态库注入」结果页的完成态交互保持一致。
  Widget _buildDownloadedCard() {
    // 下载完成时已通过 IosIpaDownloader.share 弹出系统分享面板，
    // 用户可直接在面板里「存储到文件」或用签名工具打开，无需再放打开文件/复制路径按钮
    // （iOS 沙盒路径对用户无意义，打开文件按钮又会重复弹同一个面板）。
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.success.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.success.withOpacity(0.4)),
      ),
      child: Column(
        children: [
          Icon(Icons.check_circle, color: AppColors.success, size: 36),
          const SizedBox(height: 6),
          const Text('下载完成',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textMain)),
          const SizedBox(height: 4),
          const Text('可点「立即安装」拉起系统面板，存储到文件后自行签名安装',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: AppColors.textLight)),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: _primaryButton(
              icon: Icons.install_mobile,
              label: '立即安装',
              onPressed: () => _reopenSharePanel(_downloadedPath ?? ''),
            ),
          ),
          if (!_force) ...[
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: _close,
                child: const Text('完成',
                    style: TextStyle(fontSize: 14)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// iOS「立即安装」= 重新拉起系统分享面板。
  /// 下载完成时会自动弹一次面板，但用户可能误点「取消」；点此按钮可再次唤起，
  /// 让用户选「存储到文件」或用签名工具打开后自行签名安装。
  Future<void> _reopenSharePanel(String path) async {
    if (path.isEmpty) return;
    await IosIpaDownloader.share(path);
  }

  /// 底部操作按钮：
  ///   - 更新弹窗：同时提供「内部下载」+「外部下载」两个选项（公司要求），
  ///     用户自行选择；非强制更新时下方还有「不再提示」。
  ///   - 公告/更新内容弹窗：「不再提示」+「知道了」。
  Widget _buildBottomActions(bool needDownload) {
    if (!needDownload) {
      return Row(
        children: [
          TextButton(
            onPressed: _dismissForever,
            child: const Text('不再提示', style: TextStyle(fontSize: 14)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _primaryButton(
              icon: Icons.check,
              label: '知道了',
              onPressed: _dismissOnce,
            ),
          ),
        ],
      );
    }

    // iOS：应用内下载 IPA 到「文件」App（不用浏览器）+ 浏览器下载兜底。
    // iOS 禁止 App 自动安装另一个 App，下载完弹系统分享面板让用户存文件/自行签名。
    if (_isIOS) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            child: _primaryButton(
              icon: Icons.download,
              label: '应用内下载',
              onPressed: _iosDownload,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            '下载后弹面板存到「文件」，再自行签名安装',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: AppColors.textLight),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: _secondaryButton(
              icon: Icons.open_in_browser,
              label: '浏览器下载',
              onPressed: _externalDownload,
            ),
          ),
          if (!_force) ...[
            const SizedBox(height: 6),
            TextButton(
              onPressed: _dismissForever,
              child: const Text('不再提示', style: TextStyle(fontSize: 14)),
            ),
          ],
        ],
      );
    }

    // 安卓更新弹窗：内部下载 + 外部下载 两个选项，不再根据「是否直链」自动决定
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: _primaryButton(
                icon: Icons.download,
                label: '内部下载',
                onPressed: _internalDownload,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _secondaryButton(
                icon: Icons.open_in_browser,
                label: '外部下载',
                onPressed: _externalDownload,
              ),
            ),
          ],
        ),
        if (!_force) ...[
          const SizedBox(height: 6),
          TextButton(
            onPressed: _dismissForever,
            child: const Text('不再提示', style: TextStyle(fontSize: 14)),
          ),
        ],
      ],
    );
  }

  /// 不再提示：关闭弹窗并返回 true（标记「记住」）。
  /// 公告弹窗：checkForUpdate 据此记录公告指纹，内容不变以后都不弹；
  /// 更新弹窗：返回 true 但 checkForUpdate 忽略，有新版本时每次都会弹（更新无法被永久忽略）。
  void _dismissForever() {
    if (_force || _downloading) return;
    Navigator.of(context).pop(true);
  }

  /// 知道了：仅关闭弹窗并返回 false（不记录指纹），下次进入公告继续弹出。
  void _dismissOnce() {
    if (_force || _downloading) return;
    Navigator.of(context).pop(false);
  }

  /// 内容框（公告/更新日志）
  /// 内容超过约 30% 屏高时仅在内容区上下滚动，标题/版本号/按钮保持固定，
  /// 避免长文本把整个弹窗撑到全屏。
  Widget _buildContentBox(String text, {bool center = false}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.pageBg2,
        borderRadius: BorderRadius.circular(10),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.3,
        ),
        child: SingleChildScrollView(
          child: SizedBox(
            width: double.infinity,
            child: Text(
              text,
              textAlign: center ? TextAlign.center : null,
              style: const TextStyle(
                fontSize: 14,
                height: 1.6,
                color: AppColors.textMain,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _primaryButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return ElevatedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Widget _secondaryButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primary,
        side: BorderSide(color: AppColors.primary.withOpacity(0.5)),
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  /// 下载进度条
  Widget _buildProgress() {
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: _progress,
            minHeight: 8,
            backgroundColor: AppColors.borderLight,
            valueColor: AlwaysStoppedAnimation(AppColors.primary),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '正在下载 ${(_progress * 100).toStringAsFixed(0)}%',
          style: const TextStyle(fontSize: 12, color: AppColors.textLight),
        ),
      ],
    );
  }

  /// 下载/安装失败：提示原因，并提供对应兜底按钮。
  /// 需要权限（安装未知应用 / 所有文件访问）→ 「继续安装」（直接安装已下载好的安装包）；
  /// 链接不可用 → 「使用外部下载」；
  /// 网络类错误 → 「重新下载」+「使用外部下载」。
  Widget _buildError() {
    final msg = _error ?? '';
    // iOS：应用内下载失败只提供「重试」+「浏览器下载」，不显示安卓的安装权限按钮
    if (_isIOS) {
      return Column(
        children: [
          Text(msg,
              style: const TextStyle(fontSize: 13, color: AppColors.danger)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _secondaryButton(
                  icon: Icons.refresh,
                  label: '重试',
                  onPressed: _iosDownload,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _primaryButton(
                  icon: Icons.open_in_browser,
                  label: '浏览器下载',
                  onPressed: _externalDownload,
                ),
              ),
            ],
          ),
        ],
      );
    }
    final isLinkIssue = msg.contains('链接不可用');
    final needPermission = msg.contains('安装未知应用') || msg.contains('所有文件访问');
    final hasExternal =
        widget.config.effectiveExternalUrl.isNotEmpty || !_direct;

    // 需要「安装未知应用」权限：提示后提供「继续安装」按钮，
    // 用户去设置开启权限返回后，点它直接安装已下载好的安装包（无需重新下载）。
    if (needPermission) {
      return Column(
        children: [
          Text(
            msg,
            style: const TextStyle(fontSize: 13, color: AppColors.danger),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: _primaryButton(
              icon: Icons.check_circle_outline,
              label: '继续安装',
              onPressed: _continueInstall,
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Text(
          msg,
          style: const TextStyle(fontSize: 13, color: AppColors.danger),
        ),
        const SizedBox(height: 10),
        if (isLinkIssue)
          // 链接本身不可用：引导外部下载
          SizedBox(
            width: double.infinity,
            child: _primaryButton(
              icon: Icons.open_in_browser,
              label: '使用外部下载',
              onPressed: _externalDownload,
            ),
          )
        else if (hasExternal)
          // 网络问题：重新下载 + 外部下载兜底
          Row(
            children: [
              Expanded(
                child: _secondaryButton(
                  icon: Icons.refresh,
                  label: '重新下载',
                  onPressed: _internalDownload,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _primaryButton(
                  icon: Icons.open_in_browser,
                  label: '外部下载',
                  onPressed: _externalDownload,
                ),
              ),
            ],
          )
        else
          SizedBox(
            width: double.infinity,
            child: _primaryButton(
              icon: Icons.refresh,
              label: '重新下载',
              onPressed: _internalDownload,
            ),
          ),
      ],
    );
  }
}
