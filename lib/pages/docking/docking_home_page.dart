import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/network/api_client.dart';
import '../../core/storage/storage.dart';
import '../../providers/auth_provider.dart';
import '../../services/file_downloader.dart';
import '../../widgets/glass.dart';
import '../../widgets/gradient_button.dart';
import 'docking_service.dart';

/// 一键对接首页（列表）
/// 整页竖向滚动列表：①账号卡片 ②语言选择 ③应用列表 ④变量设置 ⑤开始按钮
class DockingHomePage extends StatefulWidget {
  const DockingHomePage({super.key});

  @override
  State<DockingHomePage> createState() => _DockingHomePageState();
}

class _DockingHomePageState extends State<DockingHomePage> {
  bool _loading = false;
  List<Map<String, dynamic>> _apps = [];
  String? _selectedLang; // 初始不默认选中，由用户点选对接语言
  int? _selectedAppId;
  bool _needShopLink = true;
  bool _showLangDesc = false;

  // 变量管理：自动 / 手动 两模式，一进页面即可见（不再等下一步后弹窗）
  String _varMode = 'auto'; // 'auto' | 'manual'
  List<Map<String, dynamic>> _vars = [];
  bool _varsLoading = false;
  // 手动模式下的决定：-2 未选择；-1 新建；0 不用；>0 用该变量
  int _manualNoticeId = -2;
  int _manualShopId = -2;

  // 用户业务代码文件（H5 之外需要选择）
  String _userCode = '';
  String _userCodeName = '';
  String _userCodePath = '';
  bool _userCodeIsZip = false;
  // APK：目标安装包路径（二进制较大，只保留路径，不读内容进内存）
  String _apkPath = '';
  String _iconPath = '';
  String _iconName = '';
  // H5：登录后跳转 URL（无需选文件）
  TextEditingController _h5UrlCtrl = TextEditingController();
  // iOS动态库注入：防剥离保护开关（用户可自行开关）
  bool _antiTamper = false;

  bool _isAgent = false;

  @override
  void initState() {
    super.initState();
    _isAgent = Storage.getSavedIsAgent();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isAgent) _loadApps();
    });
  }

  Future<void> _loadApps() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final list = await DockingService.instance.fetchAppList();
      if (mounted) {
        setState(() => _apps = list);
        // 默认选中第一个启用的单码应用
        if (_selectedAppId == null || _selectedAppId == 0) {
          for (final a in list) {
            if (_toInt(a['isDisable']) == 0 &&
                _toInt(a['isDelete']) == 0 &&
                _toInt(a['type']) == 0) {
              _selectedAppId = _toInt(a['id']);
              break;
            }
          }
        }
      }
    } catch (_) {
      showToast('应用列表加载失败');
      if (mounted) setState(() => _apps = []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int _toInt(dynamic v) => v is int ? v : int.tryParse(v?.toString() ?? '') ?? 0;

  String _s(dynamic v) => v?.toString() ?? '';

  /// 校验角色：仅开发者可用
  bool _roleValid() {
    if (!_isAgent) return true;
    showToast('一键对接为开发者功能，请切换为开发者账号');
    return false;
  }

  /// 各语言允许的扩展名（与原工程 pickFile 后缀校验一致）
  List<String> _allowedExts(String type) {
    switch (type) {
      case 'lua':
      case 'andlua':
        return ['lua', 'zip', 'alp'];
      case 'python':
        return ['py', 'zip'];
      case 'shell_dh':
      case 'shell_rc4':
        return ['sh', 'shell', 'zip'];
      case 'cpp_dh':
      case 'cpp_aide':
        return ['cpp', 'zip'];
      case 'java_aide':
      case 'java':
        return ['java', 'zip'];
      case 'apk':
        return ['apk'];
      default:
        return const [];
    }
  }

  /// 选择源代码/压缩包前申请文件权限。
  /// 公司要求：必须在“选择文件”时申请，而不是进软件后才申请。
  /// Android 11+ 需“所有文件访问”，Android 10 及以下申请存储权限。
  /// 返回 true 表示用户已有权限、可直接进入系统选择器；返回 false 表示已引导用户去授权。
  Future<bool> _ensureFilePermission() async {
    // Android 11+（MANAGE_EXTERNAL_STORAGE）：用系统原生 API 精确判断，
    // 不再靠解析系统描述(Permission.manageExternalStorage)去猜——那会误报“没权限”。
    // 没有权限时直接拉起系统「所有文件访问」设置页，让用户一键开启，而不是只弹 toast。
    final granted = await FileDownloader.isAllFilesAccessGranted();
    if (granted) return true;
    await FileDownloader.openAllFilesAccessSettings();
    return false;
  }

  Future<void> _pickUserCode() async {
    final type = _selectedLang;
    if (type == null) {
      showToast('请先选择对接语言');
      return;
    }
    // H5 不需要选文件
    if (type == 'h5') {
      showToast('H5 无需选择代码文件，改填登录后跳转 URL');
      return;
    }
    // iOS 动态库：无需选择任何文件，选好应用直接一键生成配置好的 dylib
    if (type == 'ios_dylib') {
      showToast('iOS 动态库无需选择文件，选择应用后直接一键生成');
      return;
    }
    // APK：选择目标安装包（二进制，只保留路径，不读内容进内存）
    if (type == 'apk') {
      await _pickApk();
      return;
    }
    // iOS动态库注入：只选 IPA（无需证书，产出未签名包由用户自行重签）
    if (type == 'ipa_sign') {
      await _pickIpa();
      return;
    }
    final exts = _allowedExts(type);
    // 公司要求：选文件前必须申请权限，未授权则直接拉起系统设置页引导开启
    if (!await _ensureFilePermission()) {
      showToast('请授予“所有文件访问”权限后返回再选择源代码');
      return;
    }
    try {
      // 单文件优先用路径读取，不起 withData 才足够灵敏，避免把整个文件塞进内存导致“点了没反应”。
      // 系统选择器需等待用户操作，不设 30 秒超时，避免选择较慢时丢失返回结果。
      // 用 FileType.any：Android 的 FileType.custom 会把 .lua/.py/.sh 等非标准 MIME
      // 后缀过滤掉导致"找不到对应文件"，改用全文件可见 + 下方后缀硬校验兜底。
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowedExtensions: null,
        allowMultiple: false,
        withData: false,
      );
      if (result == null || result.files.isEmpty) return;
      final f = result.files.single;
      final name = f.name ?? '未命名文件';
      mdebug('选中用户代码: $name path=${f.path} bytesN=${f.bytes?.length ?? 0}');

      // 后缀硬校验：即使部分机型绕过了系统选择器，也强制拦截不合法后缀
      if (exts.isNotEmpty) {
        final dot = name.lastIndexOf('.');
        final fileExt = dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
        if (!exts.contains(fileExt)) {
          showToast('当前语言仅支持 ${exts.map((e) => '.$e').join('/')} 格式，已拒绝：$name');
          return;
        }
      }

      final fp = f.path;
      var fb = f.bytes;
      // .alp 是 AndLua/想法Lua 导出的项目源码，本质也是 zip 压缩包，按压缩包处理
      final isZip = name.toLowerCase().endsWith('.zip') ||
          name.toLowerCase().endsWith('.alp');
      // zip 压缩包：保留原始字节到临时文件，供注入时解压重打包（不再当文本）
      if (isZip) {
        var rawBytes = fp != null && fp.isNotEmpty
            ? (await File(fp).readAsBytes())
            : (fb ?? null);
        if (rawBytes == null || rawBytes.isEmpty) {
          // 首轮未拿到路径/字节，走 withData 二次选择读取原始字节。
          final retry = await FilePicker.platform
              .pickFiles(
            type: FileType.any,
            allowedExtensions: null,
            allowMultiple: false,
            withData: true,
          );
          if (retry == null || retry.files.isEmpty) {
            if (!mounted) return;
            showToast('未能读取压缩包，请重新选择');
            return;
          }
          rawBytes = retry.files.single.bytes;
          if (rawBytes == null || rawBytes.isEmpty) {
            if (!mounted) return;
            showToast('未能读取压缩包，请重新选择');
            return;
          }
        }
        final tmp = Directory.systemTemp;
        final tmpPath = '${tmp.path}/user_src_${DateTime.now().millisecondsSinceEpoch}_$name';
        await File(tmpPath).writeAsBytes(rawBytes, flush: true);
        if (!mounted) return;
        // ★ 前置校验：在选择压缩包时就检查内部主入口/文件是否满足该注入类型，
        //   而不是到对接完成阶段才报错（对齐 template_injector 各 _gen*Zip 的检测逻辑）。
        final preErr = _preValidateZip(type, rawBytes);
        if (preErr != null) {
          setState(() {
            _userCode = '';
            _userCodeName = '';
            _userCodePath = '';
            _userCodeIsZip = false;
          });
          showToast('压缩包不满足要求：$preErr');
          return;
        }
        setState(() {
          _userCode = '';
          _userCodeName = name;
          _userCodePath = tmpPath;
          _userCodeIsZip = true;
        });
        return;
      }

      // 单文件：读取内容（优先路径，路径无效则走 withData 二次选择兜底），全程不裸用 !。
      if (fb == null && (fp == null || fp.isEmpty)) {
        // 个别机型第一次只给名字不给路径，重新走一次 withData 读到字节再解析。
        final retry = await FilePicker.platform
            .pickFiles(
          type: FileType.any,
          allowedExtensions: null,
          allowMultiple: false,
          withData: true,
        );
        if (retry == null || retry.files.isEmpty) {
          if (!mounted) return;
          showToast('未能读取文件，请重新选择');
          return;
        }
        final rf = retry.files.single;
        fb = rf.bytes;
        if (fb == null || fb.isEmpty) {
          if (!mounted) return;
          showToast('未能读取文件，请重新选择');
          return;
        }
        if (!mounted) return;
        setState(() {
          _userCode = String.fromCharCodes(fb!);
          _userCodeName = rf.name ?? name;
          _userCodePath = '';
          _userCodeIsZip = false;
        });
        return;
      }
      String content;
      if (fp != null && fp.isNotEmpty) {
        try {
          content = await File(fp).readAsString();
        } catch (_) {
          if (fb != null) {
            content = String.fromCharCodes(fb);
          } else {
            throw Exception('无法读取文件内容，请重新选择');
          }
        }
      } else if (fb != null) {
        content = String.fromCharCodes(fb);
      } else {
        throw Exception('无法读取文件内容，请重新选择');
      }
      if (!mounted) return;
      setState(() {
        _userCode = content;
        _userCodeName = name;
        _userCodePath = '';
        _userCodeIsZip = false;
      });
    } catch (e) {
      if (!mounted) return;
      showToast('选择文件失败: ${e.toString()}');
    }
  }

  void mdebug(String m) { debugPrint(m); }

  /// 选择目标 APK 安装包。二进制较大、绝不可读进内存，只保留文件路径。
  /// 与原 pickFile 一致：选文件前先申请权限，且强制校验 .apk 后缀。
  Future<void> _pickApk() async {
    if (!await _ensureFilePermission()) {
      showToast('请授予“所有文件访问”权限后返回再选择 APK');
      return;
    }
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowedExtensions: null,
        allowMultiple: false,
        withData: false,
      );
      if (result == null || result.files.isEmpty) return;
      final f = result.files.single;
      final name = f.name ?? '未命名.apk';
      // 后缀校验：支持 .apk，也支持包含 APK 的 .zip 压缩包
      final dot = name.lastIndexOf('.');
      final fileExt = dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
      if (fileExt != 'apk' && fileExt != 'zip') {
        showToast('请选择 .apk 或包含 APK 的 .zip 文件，已拒绝：$name');
        return;
      }
      final fp = f.path;
      if (fp == null || fp.isEmpty) {
        showToast('无法获取文件路径，请重新选择');
        return;
      }
      if (fileExt == 'zip') {
        try {
          final bytes = await File(fp).readAsBytes();
          final archive = ZipDecoder().decodeBytes(bytes);
          ArchiveFile? target;
          for (final item in archive) {
            if (item.isFile && item.name.toLowerCase().endsWith('.apk')) {
              target = item;
              break;
            }
          }
          if (target == null) {
            showToast('压缩包内未找到 APK 文件');
            return;
          }
          final out = File(
              '${Directory.systemTemp.path}/inject_target_${DateTime.now().millisecondsSinceEpoch}.apk');
          await out.writeAsBytes(target.content as List<int>, flush: true);
          if (!mounted) return;
          setState(() {
            _apkPath = out.path;
            _userCodeName = target!.name;
          });
          mdebug('已从 ZIP 提取目标 APK: ${target.name} path=${out.path}');
          return;
        } catch (e) {
          showToast('无法读取 ZIP 内的 APK: $e');
          return;
        }
      }
      mdebug('选中目标 APK: $name path=$fp');
      if (!mounted) return;
      setState(() {
        _apkPath = fp;
        _userCodeName = name;
      });
    } catch (e) {
      if (!mounted) return;
      showToast('选择 APK 失败: ${e.toString()}');
    }
  }

  /// 选择自定义应用图标：拍照或从相册选择，APK 注入时替换 launcher 图标。
  Future<void> _pickIcon() async {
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
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 95,
      );
      if (picked == null || !mounted) return;
      final path = picked.path;
      if (path.isEmpty) {
        showToast('无法读取图片，请重新选择');
        return;
      }
      if (!await File(path).exists()) {
        showToast('图片文件不存在，请重新选择');
        return;
      }
      final name = path.split('/').last;
      setState(() {
        _iconPath = path;
        _iconName = name;
      });
    } catch (e) {
      showToast('选择图标失败：$e');
    }
  }

  Widget _buildIconPicker() {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: InkWell(
        onTap: _pickIcon,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.6),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: _iconPath.isEmpty
                    ? AppColors.border
                    : AppColors.primary.withOpacity(0.5)),
          ),
          child: Row(
            children: [
              Icon(
                _iconPath.isEmpty ? Icons.image_outlined : Icons.check_circle,
                color: _iconPath.isEmpty
                    ? AppColors.textLight
                    : AppColors.primary,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _iconPath.isEmpty ? '自定义应用图标（可选）' : _iconName,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: _iconPath.isEmpty
                            ? FontWeight.normal
                            : FontWeight.w600,
                        color: _iconPath.isEmpty
                            ? AppColors.textSub
                            : AppColors.textMain,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text('点击后可选拍照或从相册选择，注入时替换桌面图标',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.textLight)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right,
                  size: 20, color: AppColors.textLight),
            ],
          ),
        ),
      ),
    );
  }

  /// 选择目标 IPA（用户打包好的 App）。二进制较大，只保留路径不读进内存。
  /// 强制校验 .ipa 后缀；路径复用 _apkPath 字段承载。
  Future<void> _pickIpa() async {
    if (!await _ensureFilePermission()) {
      showToast('请授予“所有文件访问”权限后返回再选择 IPA');
      return;
    }
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowedExtensions: null,
        allowMultiple: false,
        withData: false,
      ).timeout(const Duration(seconds: 30), onTimeout: () {
        showToast('文件选择超时，请重试');
        return FilePickerResult([]);
      });
      if (result == null || result.files.isEmpty) return;
      final f = result.files.single;
      final name = f.name ?? '未命名.ipa';
      final dot = name.lastIndexOf('.');
      final fileExt = dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
      if (fileExt != 'ipa') {
        showToast('请选择 .ipa 安装包，已拒绝：$name');
        return;
      }
      final fp = f.path;
      if (fp == null || fp.isEmpty) {
        showToast('无法获取 IPA 文件路径，请重新选择');
        return;
      }
      mdebug('选中目标 IPA: $name path=$fp');
      if (!mounted) return;
      setState(() {
        _apkPath = fp;
        _userCodeName = name;
      });
    } catch (e) {
      if (!mounted) return;
      showToast('选择 IPA 失败: ${e.toString()}');
    }
  }

  /// 前置校验压缩包内容是否满足注入类型所需的主入口/文件。
  /// 返回 null 表示通过，否则返回错误描述（在选择阶段即拦截，避免对接完成才报错）。
  String? _preValidateZip(String type, Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final names = archive
          .where((f) => f.isFile)
          .map((f) => f.name)
          .toList();
      bool has(String ext) =>
          names.any((n) => n.toLowerCase().endsWith(ext));
      final luaSrc = names.any((n) {
        final low = n.toLowerCase();
        return low.endsWith('.lua') &&
            !low.endsWith('.luac') &&
            !low.endsWith('.bak') &&
            !low.endsWith('init.lua');
      });
      switch (type) {
        case 'lua':
        case 'andlua':
          if (!luaSrc) return '压缩包内未找到有效的 .lua 主入口文件';
          if (!has('.aly') && !luaSrc) return '缺少必要文件';
          return null;
        case 'shell':
          if (!has('.sh')) return '压缩包内未找到 .sh 主入口脚本';
          return null;
        case 'python':
          if (!has('.py')) return '压缩包内未找到 .py 源码文件';
          return null;
        case 'cpp_dh':
        case 'cpp_rsa_new':
          if (!has('.cpp')) return '压缩包内未找到 .cpp 源码文件';
          return null;
        case 'java_aide':
        case 'java':
          if (!has('.java')) return '压缩包内未找到 .java 源码文件';
          return null;
        default:
          return null;
      }
    } catch (_) {
      return '无法解析该压缩包，请确认是有效的 zip 文件';
    }
  }

  Future<void> _startDock() async {
    if (!_roleValid()) return;
    if (_selectedLang == null) {
      showToast('请选择对接语言');
      return;
    }
    // 公司要求：生成的文件要写入公共「喵咕网络验证/一键对接」目录，
    // 无论哪种类型（尤其 H5 不选文件、最容易漏掉申请）都必须先有“所有文件访问”权限，
    // 否则就成了“没权限却写入我们的目录”。未授权时拉起系统设置页引导，返回后再次点开始。
    if (!await _ensureFilePermission()) {
      showToast('请授予“所有文件访问”权限后返回，再点击开始对接');
      return;
    }
    // Java 有完整模板（java-DH-aes-androidstudio），可直接对接，无需拦截
    if (_selectedAppId == null || _selectedAppId == 0) {
      showToast('请选择要对接的应用');
      return;
    }
    // ★ 手动模式：必须在进入对接流程前把该选的变量都锁定好，
    //   否则流程里还会再弹窗问变量，导致重复选择。
    //   规则：开启店铺链接 → 公告+购卡都需选定；关闭店铺链接 → 只要求公告。
    if (_varMode == 'manual') {
      if (!_needShopLink) {
        // 关闭店铺链接：只需公告变量（可不用/可用已有/可新建）
        if (_manualNoticeId <= -2) {
          showToast('手动模式请先选择公告变量');
          return;
        }
      } else {
        if (_manualNoticeId <= -2 || _manualShopId <= -2) {
          showToast('手动模式请完整选择公告变量与购卡变量后再开始');
          return;
        }
      }
    }
    // H5：填跳转 URL，无需选文件；其它语言：必须选业务代码文件
    if (_selectedLang == 'h5') {
      final url = _h5UrlCtrl.text.trim();
      if (url.isEmpty) {
        showToast('请填写登录后跳转 URL');
        return;
      }
      _pushDock(h5RedirectUrl: url);
      return;
    }
    // iOS 动态库：无需上传文件，选好应用（含公告/店铺变量）后直接进入注入流程
    if (_selectedLang == 'ios_dylib') {
      _pushDock();
      return;
    }
    // iOS动态库注入：只需已选 IPA，产出未签名包（用户自行重签）。无需证书。
    if (_selectedLang == 'ipa_sign') {
      if (_apkPath.trim().isEmpty) {
        showToast('请先选择目标 IPA');
        return;
      }
      _pushDock(apkPath: _apkPath, antiTamper: _antiTamper);
      return;
    }
    // APK：必须已选目标安装包路径，直接带路径进入注入流程
    if (_selectedLang == 'apk') {
      if (_apkPath.trim().isEmpty) {
        showToast('请先选择要注入的目标 APK 安装包');
        return;
      }
      _pushDock(apkPath: _apkPath, iconPath: _iconPath);
      return;
    }
    // Java 类型（含 Java AIDE / Java AndroidStudio）均支持压缩包：
    // 压缩包为完整工程时走整项目注入（保留用户代码 + 并入验证 SDK），
    // 否则按模板工程生成并把用户主入口代码写入。不再限制为单个 .java。
    // 压缩包类：已选 zip 时带原始路径，供注入解压重打包
    if (_userCodeIsZip) {
      _pushDock(
        userCode: _userCode,
        userCodeName: _userCodeName,
        userCodePath: _userCodePath,
        userCodeIsZip: true,
      );
      return;
    }
    // 单文件类：必须已选源码文件
    if (_userCode.trim().isEmpty) {
      showToast('请先选择你的业务代码文件');
      return;
    }
    _pushDock(userCode: _userCode, userCodeName: _userCodeName);
  }

  void _pushDock(
      {String userCode = '',
      String userCodeName = '',
      String userCodePath = '',
      bool userCodeIsZip = false,
      String h5RedirectUrl = '',
      String apkPath = '',
      String iconPath = '',
      String dylibPaths = '',
      String p12Path = '',
      String p12Password = '',
      String provPath = '',
      bool antiTamper = false}) {
    // 手动模式下带上已锁定的变量决定，注入流程不再重复弹窗问
    final noticeCode = _varMode == 'manual' ? _manualNoticeId : -2;
    final shopCode = _varMode == 'manual' ? _manualShopId : -2;
    Navigator.of(context).pushNamed(
      '/dockingFlow',
      arguments: {
        'injectionType': _selectedLang,
        'appId': _selectedAppId,
        'needShopLink': _needShopLink,
        'userCode': userCode,
        'userCodeName': userCodeName,
        'userCodePath': userCodePath,
        'userCodeIsZip': userCodeIsZip,
        'h5RedirectUrl': h5RedirectUrl,
        'apkPath': apkPath,
        'iconPath': iconPath,
        'dylibPaths': dylibPaths,
        'p12Path': p12Path,
        'p12Password': p12Password,
        'provPath': provPath,
        'antiTamper': antiTamper,
        'preferNoticeId': noticeCode,
        'preferShopId': shopCode,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AuthProvider>();
    final userInfo = context.watch<AuthProvider>().userInfo;
    final displayName = userInfo?.displayName ?? '未登录';
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      body: Stack(
        children: [
          const GlassBackground(),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                // 使用统一玻璃导航栏
                GlassNavBar(
                  title: '一键对接',
                  leading: BackButton(
                    color: AppColors.textMain,
                    onPressed: () => Navigator.maybePop(context),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context)
                          .pushNamed('/dockingTemplates'),
                      child: const Text('模板',
                          style: TextStyle(
                              color: AppColors.textSub,
                              fontSize: 14,
                              fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      _buildLangSection(),
                      const SizedBox(height: 14),
                      _buildAppSection(),
                      const SizedBox(height: 14),
                      _buildCodeSection(),
                      const SizedBox(height: 20),
                      GradientButton(
                        text: '开始一键对接',
                        onPressed: (_loading || _apps.isEmpty) ? null : _startDock,
                        height: 52,
                      ),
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

  /// ① 账号卡片
  Widget _buildAccountCard(String? userInfo) {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      radius: 16,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: AppColors.primaryGradient,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.person, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '当前开发者',
                  style: TextStyle(fontSize: 12, color: AppColors.textLight),
                ),
                const SizedBox(height: 2),
                Text(
                  userInfo == null || userInfo.isEmpty ? '未登录/未知账号' : userInfo,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMain,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.success.withOpacity(0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              '开发者',
              style: TextStyle(fontSize: 12, color: AppColors.success),
            ),
          ),
        ],
      ),
    );
  }

  /// ② 语言选择
  Widget _buildLangSection() {
    final lang = _selectedLang;
    final cfg = lang == null ? null : DockingTypes.get(lang);
    final title = cfg?.title ?? '请选择对接语言';
    return GlassCard(
      padding: const EdgeInsets.all(16),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '选择对接语言',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMain,
                ),
              ),
              const Spacer(),
              const Text('Android / 其它',
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textLight)),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            '点击选择对接语言，加密配置后台会自动配置',
            style: TextStyle(fontSize: 12, color: AppColors.textLight),
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: _showLangBottomSheet,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.primary.withOpacity(0.10),
                    AppColors.primary.withOpacity(0.04),
                  ],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.primary.withOpacity(0.5),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.language,
                        color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textMain,
                          ),
                        ),
                        if (cfg != null)
                          Text(
                            cfg.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.textLight),
                          ),
                      ],
                    ),
                  ),
                  const Icon(Icons.expand_more,
                      size: 22, color: AppColors.textLight),
                ],
              ),
            ),
          ),
          if (_showLangDesc && cfg != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.06),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                cfg.description,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textSub, height: 1.5),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 从底部弹出对接语言列表选择
  Future<void> _showLangBottomSheet() async {
    if (!mounted) return;
    // iOS 相关旧入口（动态库导入/签名/注入等）已统一合并为「iOS动态库注入」一个入口，
    // 过滤掉历史遗留的 ios_dylib，避免语言列表里出现两个 iOS 选项。
    final langTypes =
        DockingTypes.all.where((c) => c.type != 'ios_dylib').toList();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            decoration: const BoxDecoration(
              color: AppColors.pageBg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(
                  child: Icon(Icons.drag_handle,
                      color: AppColors.textLight, size: 22),
                ),
                const SizedBox(height: 10),
                const Text('对接语言',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textMain)),
                const SizedBox(height: 4),
                const Text('选择对接语言类型',
                    style:
                        TextStyle(fontSize: 12, color: AppColors.textLight)),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: langTypes.length,
                    itemBuilder: (context, index) {
                      final c = langTypes[index];
                      final selected = c.type == _selectedLang;
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedLang = c.type;
                            _showLangDesc = true;
                          });
                          Navigator.of(sheetContext).pop();
                        },
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 12),
                          decoration: BoxDecoration(
                            gradient: selected
                                ? LinearGradient(
                                    colors: [
                                      AppColors.primary.withOpacity(0.14),
                                      AppColors.primary.withOpacity(0.05),
                                    ],
                                  )
                                : LinearGradient(
                                    colors: [
                                      Colors.white.withOpacity(0.5),
                                      Colors.white.withOpacity(0.2),
                                    ],
                                  ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected
                                  ? AppColors.primary.withOpacity(0.5)
                                  : AppColors.borderLight,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: selected
                                        ? AppColors.primary
                                        : AppColors.border,
                                    width: 2,
                                  ),
                                  color: selected
                                      ? AppColors.primary
                                      : Colors.transparent,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.title,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textMain,
                                      ),
                                    ),
                                    if (c.description.isNotEmpty)
                                      Text(
                                        c.description,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.textLight),
                                      ),
                                  ],
                                ),
                              ),
                                                          ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// ③ 应用选择（点击卡片从底部弹出应用列表）
  Widget _buildAppSection() {
    Map<String, dynamic>? selected;
    for (final a in _apps) {
      if (_toInt(a['id']) == _selectedAppId) {
        selected = a;
        break;
      }
    }
    final appName = selected == null ? '请选择应用' : _s(selected['name']);
    return GlassCard(
      padding: const EdgeInsets.all(16),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '对接应用',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMain,
                ),
              ),
              const Spacer(),
              const Text('单码 / 会员',
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textLight)),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            '点击选择要对接的应用，默认取第一个启用的单码应用',
            style: TextStyle(fontSize: 12, color: AppColors.textLight),
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: _showAppBottomSheet,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.primary.withOpacity(0.10),
                    AppColors.primary.withOpacity(0.04),
                  ],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected == null
                      ? AppColors.border
                      : AppColors.primary.withOpacity(0.5),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.apps,
                        color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          appName,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: selected == null
                                ? AppColors.textSub
                                : AppColors.textMain,
                          ),
                        ),
                        if (selected != null)
                          Text(
                            '${_toInt(selected['type']) == 1 ? '会员应用' : '单码应用'} · appKey:${_s(selected['appKey'])}'.trim(),
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.textLight),
                          ),
                      ],
                    ),
                  ),
                  const Icon(Icons.expand_more,
                      size: 22, color: AppColors.textLight),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 从底部弹出应用列表选择
  Future<void> _showAppBottomSheet() async {
    // 本地没有时先拉取
    if (_apps.isEmpty) await _loadApps();
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return SafeArea(
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.7,
            ),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            decoration: const BoxDecoration(
              color: AppColors.pageBg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const Text(
                  '选择应用',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMain,
                  ),
                ),
                const SizedBox(height: 4),
                const Text('单码应用可直接对接，会员应用自动走会员模式',
                    style:
                        TextStyle(fontSize: 12, color: AppColors.textLight)),
                const SizedBox(height: 12),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                  )
                else if (_apps.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Column(
                        children: [
                          const Icon(Icons.apps_outlined,
                              size: 40, color: AppColors.textLight),
                          const SizedBox(height: 8),
                          const Text('暂无可用应用',
                              style: TextStyle(
                                  color: AppColors.textLight, fontSize: 13)),
                          const SizedBox(height: 8),
                          GestureDetector(
                            onTap: () {
                              Navigator.of(sheetContext).pop();
                              Navigator.of(context)
                                  .pushNamed('/appList');
                            },
                            child: Text(
                              '去应用管理创建',
                              style: TextStyle(
                                  color: AppColors.primary, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _apps.length,
                      itemBuilder: (context, index) {
                        final a = _apps[index];
                        final id = _toInt(a['id']);
                        final isActive = _toInt(a['isDisable']) == 0;
                        final type = _toInt(a['type']);
                        final selected = id == _selectedAppId;
                        return GestureDetector(
                          onTap: () {
                            if (!isActive) return;
                            // 会员应用不支持一键对接，仅单码应用可对接
                            if (type == 1) {
                              showToast('暂不支持会员应用一键对接，请使用单码应用');
                              return;
                            }
                            final changed = id != _selectedAppId;
                            setState(() {
                              _selectedAppId = id;
                              // 切换应用后清空手工变量选择与缓存
                              if (changed) {
                                _manualNoticeId = -2;
                                _manualShopId = -2;
                                _vars = const [];
                              }
                            });
                            Navigator.of(sheetContext).pop();
                            if (changed && _varMode == 'manual' && mounted) {
                              _loadVars();
                            }
                          },
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 12),
                            decoration: BoxDecoration(
                              gradient: selected
                                  ? LinearGradient(
                                      colors: [
                                        AppColors.primary.withOpacity(0.14),
                                        AppColors.primary.withOpacity(0.05),
                                      ],
                                    )
                                  : LinearGradient(
                                      colors: [
                                        Colors.white.withOpacity(0.5),
                                        Colors.white.withOpacity(0.2),
                                      ],
                                    ),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: selected
                                    ? AppColors.primary.withOpacity(0.5)
                                    : AppColors.borderLight,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: selected
                                          ? AppColors.primary
                                          : AppColors.border,
                                      width: 2,
                                    ),
                                    color: selected
                                        ? AppColors.primary
                                        : Colors.transparent,
                                  ),
                                  child: selected
                                      ? const Icon(Icons.check,
                                          color: Colors.white, size: 14)
                                      : null,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _s(a['name']),
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textMain,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${type == 1 ? '会员应用' : '单码应用'} · ${a['appKey']?.toString() ?? ''}'.trim(),
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.textLight),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!isActive)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppColors.warning.withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      '停用',
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: AppColors.warning),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// ④ 变量设置（自动 / 手动，一进页面即可见）
  Widget _buildVariableSection() {
    final noticeLocked = _manualNoticeId > -2;
    final shopLocked = _manualShopId > -2;
    // 手动模式下购卡（店铺）必须先选完公告才能选（顺序锁定）
    final shopActive = !shopLocked && noticeLocked;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '公告 / 店铺变量',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.textMain,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            '自动匹配或创建，或手动指定；手动模式下选择一个后即锁定（变灰不可改），依次选完即锁定',
            style: TextStyle(fontSize: 12, color: AppColors.textLight),
          ),
          const SizedBox(height: 12),
          // 自动 / 手动 切换
          Row(
            children: [
              _modeChip('自动', 'auto'),
              const SizedBox(width: 8),
              _modeChip('手动', 'manual'),
              const Spacer(),
              Text('配置店铺链接',
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textSub)),
              const SizedBox(width: 4),
              Switch(
                value: _needShopLink,
                onChanged: (v) => setState(() => _needShopLink = v),
                activeColor: AppColors.primary,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_varMode == 'auto') _buildAutoVarBlock()
          else _buildManualVarBlock(noticeLocked, shopLocked, shopActive),
        ],
      ),
    );
  }

  Widget _modeChip(String label, String mode) {
    final active = _varMode == mode;
    return GestureDetector(
      onTap: () {
        setState(() => _varMode = mode);
        if (mode == 'manual') _loadVars();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? AppColors.primary.withOpacity(0.14)
              : Colors.white.withOpacity(0.5),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active
                ? AppColors.primary.withOpacity(0.5)
                : AppColors.borderLight,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: active ? AppColors.primary : AppColors.textSub,
          ),
        ),
      ),
    );
  }

  Widget _buildAutoVarBlock() {
    return Row(
      children: [
        const Text('自动匹配或自动创建公告与店铺链接变量',
            style: TextStyle(fontSize: 13, color: AppColors.textSub)),
        const Spacer(),
        const Text('已开启',
            style: TextStyle(
                fontSize: 12,
                color: AppColors.success,
                fontWeight: FontWeight.w600)),
      ],
    );
  }

  Widget _buildManualVarBlock(
      bool noticeLocked, bool shopLocked, bool shopActive) {
    final shopHidden = !_needShopLink;
    final bothLocked = noticeLocked && (shopHidden || shopLocked);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('一选一锁：先选公告，公告锁定后再选店铺，选完即锁定不可改',
            style: TextStyle(fontSize: 12, color: AppColors.textSub)),
        const SizedBox(height: 12),
        _buildManualSlot('公告变量',
            isNotice: true,
            locked: noticeLocked,
            active: !noticeLocked),
        if (!shopHidden) ...[
          const SizedBox(height: 12),
          _buildManualSlot('购卡（店铺）变量',
              isNotice: false,
              locked: shopLocked,
              // 必须公告选完才可选购卡
              active: shopActive,
              waitingTitle: '请先完成公告变量'),
        ],
        if (_varsLoading)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Center(
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
        if (!_varsLoading && bothLocked)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Center(
              child: GestureDetector(
                onTap: () => setState(() {
                  _manualNoticeId = -2;
                  _manualShopId = -2;
                }),
                child: const Text('重新选择',
                    style: TextStyle(
                        color: AppColors.textSub,
                        fontSize: 12,
                        decoration: TextDecoration.underline)),
              ),
            ),
          ),
      ],
    );
  }

  /// 手动模式的单槽位选择器：锁定（灰）或可选（高亮）
  Widget _buildManualSlot(
    String title, {
    required bool isNotice,
    required bool locked,
    required bool active,
    String? waitingTitle,
  }) {
    final value = isNotice ? _manualNoticeId : _manualShopId;
    String label = '';
    if (value == -2) {
      label = waitingTitle ?? '(点击选择)';
    } else if (value == -1) {
      label = '新建「${isNotice ? '公告' : '店铺'}」变量';
    } else {
      for (final v in _vars) {
        if (_toInt(v['id']) == value) {
          final n = _s(v['name']);
          label = n.isEmpty ? '(未命名变量 #$value)' : n;
          break;
        }
      }
      if (label.isEmpty) label = '(未命名变量 #$value)';
    }
    final canTap = !locked && active;
    return GestureDetector(
      onTap: canTap ? () => _pickManualSlot(isNotice) : null,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: locked
              ? Colors.grey.withOpacity(0.12)
              : (active
                  ? Colors.white.withOpacity(0.6)
                  : Colors.black.withOpacity(0.03)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: locked
                ? AppColors.border
                : (active
                    ? AppColors.primary.withOpacity(0.4)
                    : AppColors.borderLight),
          ),
        ),
        child: Row(
          children: [
            Icon(
              locked
                  ? Icons.lock_outline
                  : (active ? Icons.arrow_drop_down : Icons.chevron_right),
              size: 20,
              color: locked
                  ? AppColors.textLight
                  : (active ? AppColors.primary : AppColors.textLight),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSub)),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: locked
                          ? AppColors.textLight
                          : (active ? AppColors.textMain : AppColors.textLight),
                    ),
                  ),
                ],
              ),
            ),
            if (locked)
              const Text('已锁定',
                  style: TextStyle(
                      fontSize: 12, color: AppColors.textLight)),
          ],
        ),
      ),
    );
  }

  /// 弹出变量选择（手动模式）。返回选中的变量ID，或 -1=新建；取消返回 null。
  /// [excludeIds]：不可再选的变量ID（另一个槽位已选用的），避免公告与购卡重复用同一个变量。
  Future<int?> _showManualVarSheet(bool isNotice, Set<int> excludeIds) async {
    if (!mounted) return null;
    final title = isNotice ? '公告变量' : '购卡（店铺）变量';
    final newLabel = isNotice ? '新建公告变量' : '新建购卡变量';
    int? picked;
    await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.7,
          ),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          decoration: const BoxDecoration(
            color: AppColors.pageBg,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(
                child: Icon(Icons.drag_handle,
                    color: AppColors.textLight, size: 22),
              ),
              const SizedBox(height: 10),
              Text('选择$title',
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textMain)),
              const SizedBox(height: 4),
              const Text('选择后即锁定，依次选完公告再选购卡',
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textLight)),
              const SizedBox(height: 12),
              if (_vars.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('该应用暂无已有变量，可选择下方「新建」',
                      style: TextStyle(
                          fontSize: 13, color: AppColors.textSub)),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _vars.length,
                    itemBuilder: (c, i) {
                      final id = _toInt(_vars[i]['id']);
                      final name = _s(_vars[i]['name']);
                      final excluded = excludeIds.contains(id);
                      return GestureDetector(
                        onTap: excluded
                            ? null
                            : () => Navigator.of(c).pop(id),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 13),
                          decoration: BoxDecoration(
                            color: excluded
                                ? Colors.grey.withOpacity(0.10)
                                : Colors.white.withOpacity(0.6),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: excluded
                                    ? AppColors.borderLight
                                    : AppColors.borderLight),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                excluded ? Icons.lock_outline : Icons.tag,
                                size: 16,
                                color: excluded
                                    ? AppColors.textLight
                                    : AppColors.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  name.isEmpty
                                      ? '(未命名变量 #$id)'
                                      : name,
                                  style: TextStyle(
                                      fontSize: 14,
                                      color: excluded
                                          ? AppColors.textLight
                                          : AppColors.textMain),
                                ),
                              ),
                              if (excluded)
                                const Text('已选用',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textLight))
                              else
                                const Icon(Icons.chevron_right,
                                    size: 16,
                                    color: AppColors.textLight),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () => Navigator.of(ctx).pop(-1),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        AppColors.primary.withOpacity(0.12),
                        AppColors.primary.withOpacity(0.04),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: AppColors.primary.withOpacity(0.5)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.add, size: 16, color: AppColors.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          newLabel,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ).then((v) => picked = v);
    return picked;
  }

  Future<void> _pickManualSlot(bool isNotice) async {
    if (_varsLoading) return;
    if (_vars.isEmpty) await _loadVars();
    if (!mounted) return;
    // 已选用的变量不可再被另一个槽位重复选择（公告/购卡不能是同一个变量）
    final excludeIds = <int>{
      if (isNotice) ...(_manualShopId > 0 ? {_manualShopId} : {}),
      if (!isNotice) ...(_manualNoticeId > 0 ? {_manualNoticeId} : {}),
    };
    final picked = await _showManualVarSheet(isNotice, excludeIds);
    if (picked == null || !mounted) return;
    setState(() {
      if (isNotice) {
        _manualNoticeId = picked;
      } else {
        _manualShopId = picked;
      }
    });
  }

  /// 拉取当前应用的变量列表（手动模式选择用）
  Future<void> _loadVars() async {
    final id = _selectedAppId;
    if (id == null || id == 0) return;
    if (_varsLoading) return;
    setState(() => _varsLoading = true);
    try {
      final list = await DockingService.instance.fetchVariableList(id);
      if (!mounted) return;
      setState(() => _vars = list);
    } catch (_) {
      if (!mounted) return;
      setState(() => _vars = const []);
    } finally {
      if (mounted) setState(() => _varsLoading = false);
    }
  }

  /// IPA 工具专用上传卡片（动态库导入 / 自定义签名）。
  /// 所有证书/私钥/dylib 均在本地处理，不上传服务器。
  Widget _buildIpaToolCard() {
    Widget fileRow({
      required String title,
      required String subtitle,
      required String pickedName,
      required IconData icon,
      required VoidCallback onTap,
    }) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(
                pickedName.isNotEmpty ? 0.08 : 0.03),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: pickedName.isNotEmpty
                  ? AppColors.primary.withOpacity(0.5)
                  : AppColors.border,
            ),
          ),
          child: Row(
            children: [
              Icon(icon,
                  size: 24,
                  color: pickedName.isNotEmpty
                      ? AppColors.primary
                      : AppColors.textLight),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textMain)),
                    const SizedBox(height: 2),
                    Text(
                      pickedName.isEmpty ? subtitle : pickedName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12,
                          color: pickedName.isEmpty
                              ? AppColors.textLight
                              : AppColors.success),
                    ),
                  ],
                ),
              ),
              Icon(pickedName.isEmpty ? Icons.upload_file : Icons.check_circle,
                  size: 18,
                  color: pickedName.isEmpty
                      ? AppColors.textLight
                      : AppColors.success),
            ],
          ),
        ),
      );
    }

    return GlassCard(
      padding: const EdgeInsets.all(16),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('iOS动态库注入',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMain)),
          const SizedBox(height: 4),
          const Text(
            '选择打包好的 IPA，一键注入验证动态库。产出为未签名 IPA，请用你自己的证书重签后安装。',
            style: TextStyle(fontSize: 12, color: AppColors.textSub),
          ),
          const SizedBox(height: 12),
          fileRow(
            title: '目标 IPA',
            subtitle: '点击选择打包好的 .ipa',
            pickedName: _userCodeName,
            icon: Icons.apple,
            onTap: _pickIpa,
          ),
          const SizedBox(height: 10),
          // 防剥离保护开关：开启后验证库被篡改/调试/注入框架时 App 闪退
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.04),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _antiTamper,
              onChanged: (v) {
                if (!mounted) return;
                setState(() => _antiTamper = v);
              },
              title: const Text('防剥离保护',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textMain)),
              subtitle: const Text(
                '开启后，仅当验证库被删除或改成 weak（剥离验证）时 App 才闪退；越狱机、调试环境正常使用不受影响',
                style: TextStyle(fontSize: 11, color: AppColors.textLight),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.04),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Icon(Icons.info_outline, size: 16, color: AppColors.textLight),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '产出文件将保存到公共「一键对接」目录。仅支持 64 位 arm64 IPA；'
                    '注入在本地完成，产出未签名包，需自行重签后安装。',
                    style: TextStyle(fontSize: 11, color: AppColors.textLight),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// ⑤ 业务代码（H5 之外的模式必须选择用户代码文件）
  Widget _buildCodeSection() {
    final type = _selectedLang;
    // iOS动态库注入：专用上传卡片，本地处理不上传服务器
    if (type == 'ipa_sign') {
      return _buildIpaToolCard();
    }
    final isH5 = type == 'h5';
    final isApk = type == 'apk';
    final isIosDylib = type == 'ios_dylib';
    final isIpa = type == 'ios_ipa';
    // APK / IPA：以已选安装包路径 + 文件名为选中态
    final apkSelected = _apkPath.isNotEmpty;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isIosDylib
                ? 'iOS 动态库'
                : (isIpa ? '目标 IPA' : (isApk ? '目标 APK' : '业务代码')),
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.textMain,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isIosDylib
                ? '无需上传文件，选择应用后自动把加密配置写入内置动态库，生成到「一键对接」目录'
                : (isIpa
                    ? '请选择打包好的 IPA，注入验证动态库后返还（未签名，需自行重签）'
                    : (isH5
                        ? 'H5 模式无需代码文件，填写登录后跳转 URL 即可'
                        : (isApk
                            ? '请选择要注入验证的目标 APK 安装包（支持含 APK 的 ZIP）'
                            : '请选择自己的源代码文件或压缩包'))),
            style: const TextStyle(fontSize: 12, color: AppColors.textLight),
          ),
          const SizedBox(height: 12),
          if (isIosDylib)
            Container(
              width: double.infinity,
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.primary.withOpacity(0.10),
                    AppColors.primary.withOpacity(0.04),
                  ],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primary.withOpacity(0.35)),
              ),
              child: Row(
                children: [
                  Icon(Icons.apple, size: 30, color: AppColors.primary),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('HuantyAuth_v20_COMPAT.dylib',
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textMain)),
                        SizedBox(height: 3),
                        Text('两全兼容版 · DH+AES · 选应用即自动配置',
                            style: TextStyle(
                                fontSize: 11, color: AppColors.textLight)),
                      ],
                    ),
                  ),
                  Icon(Icons.check_circle,
                      size: 20, color: AppColors.success),
                ],
              ),
            )
          else if (isH5)
            TextField(
              controller: _h5UrlCtrl,
              keyboardType: TextInputType.url,
              style: const TextStyle(fontSize: 14),
              decoration: InputDecoration(
                hintText: '例如 https://你的站点/after_login.html',
                hintStyle:
                    const TextStyle(fontSize: 13, color: AppColors.textLight),
                prefixIcon: const Icon(Icons.link, size: 18),
                filled: true,
                fillColor: Colors.white.withOpacity(0.5),
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            )
          else
            GestureDetector(
              onTap: isApk ? _pickApk : (isIpa ? _pickIpa : _pickUserCode),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.primary.withOpacity(0.10),
                      AppColors.primary.withOpacity(0.04),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: ((isApk || isIpa) ? apkSelected : _userCode.isNotEmpty)
                        ? AppColors.primary.withOpacity(0.5)
                        : AppColors.border,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      ((isApk || isIpa) ? apkSelected : _userCode.isNotEmpty)
                          ? (isIpa ? Icons.apple : Icons.android)
                          : Icons.upload_file,
                      color: ((isApk || isIpa) ? apkSelected : _userCode.isNotEmpty)
                          ? AppColors.primary
                          : AppColors.textLight,
                      size: 26,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _userCodeName.isEmpty
                                ? (isIpa
                                    ? '请选择打包好的目标 IPA'
                                    : (isApk
                                        ? '请选择要注入验证的目标 APK（支持 ZIP）'
                                        : '请选择自己的源代码文件或压缩包'))
                                : _userCodeName,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: _userCodeName.isEmpty
                                  ? FontWeight.normal
                                  : FontWeight.w600,
                              color: _userCodeName.isEmpty
                                  ? AppColors.textSub
                                  : AppColors.textMain,
                            ),
                          ),
                          if (_userCodeName.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            const Text('点击可重新选择',
                                style: TextStyle(
                                    fontSize: 11, color: AppColors.textLight)),
                          ],
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right,
                        size: 20, color: AppColors.textLight),
                  ],
                ),
              ),
            ),
            if (isApk) _buildIconPicker(),
        ],
      ),
    );
  }
}