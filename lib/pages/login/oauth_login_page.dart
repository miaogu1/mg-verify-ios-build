import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../services/qq_launcher.dart';

/// QQ / 微信扫码一键登录页
///
/// 流程（与网页端一致）：
/// 1. 默认用移动 UA 加载授权地址，需要扫码时由用户主动切换；
/// 2. 用户用 QQ/微信 App 扫码并授权；
/// 3. 授权后平台回调到 /login?code=xxx&type=xxx；
/// 4. 检测到回调 URL 含 code+type 后调用 /common/qq-callback 换取 token；
/// 5. 成功后 pop 返回 {success: true, token: '...'}，由登录页接管进入主界面。
///
/// 二维码刷新修复：
/// - 监听 App 生命周期，回到前台时不重载 WebView，避免二维码刷新导致授权失效；
/// - 授权地址按 type 缓存，退出重进后复用同一 state，已授权会自动跳转完成登录。
///
/// 一键登录（QQ）：
/// - 右上角可切换「扫码登录 / 一键登录」；
/// - 一键登录用移动端 UA 加载，QQ 授权页显示「一键登录」按钮，点击直接拉起 QQ App；
/// - 授权完成后页面自动回调；若未自动跳转，切回扫码模式即可自动完成登录。
class OauthLoginPage extends StatefulWidget {
  const OauthLoginPage({super.key});

  @override
  State<OauthLoginPage> createState() => _OauthLoginPageState();
}

class _OauthLoginPageState extends State<OauthLoginPage>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('cookieweb_save');

  late final WebViewController _controller;
  String _url = '';
  bool _loading = true;
  bool _isAgent = false;
  bool _done = false;
  bool _mobileMode = true;
  int _type = 1; // 1=QQ，2=微信
  DateTime? _launchAt; // 一键登录拉起 QQ 的时间

  // 绑定模式：个人中心「绑定QQ/微信」复用本页加载授权页。
  // 绑定模式下授权完成后不换 token，直接 pop 返回 {success:true, bind:true}，
  // 由个人中心刷新用户信息展示绑定结果。
  bool _bindMode = false;
  String _bindType = 'qq'; // 绑定模式下的授权类型：qq / wx

  // 二维码图片缓存（按 type）：切后台回来时 QQ 页面可能被系统重新加载，
  // 导致二维码刷新；用缓存图覆盖可保持二维码不变。微信授权页重新加载不变，
  // 故仅 QQ 需要此缓存。
  static final Map<int, Uint8List> _cachedQrBytes = {};
  static final Map<int, int> _cachedQrAt = {};
  bool _showCachedQr = false; // 是否用缓存二维码图覆盖 WebView
  Timer? _cacheTimer; // 显示缓存二维码期间，定时重新加载检测授权

  bool _initialized = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _url = (args?['url'] ?? '').toString();
    _isAgent = args?['isAgent'] == true;
    _type = (args?['type'] as int?) ?? 1;
    _bindMode = args?['bindMode'] == true;
    _bindType = (args?['bindType'] ?? 'qq').toString();

    // 监听 QQ 一键登录授权完成后的原生回调（yzwendan://qqlogin?code=xxx）
    // 若 QQ 唤起本 App 但未带授权码（code 为空），说明授权已完成后 QQ 只
    // 唤起了 App，此时重新加载授权页（同一 state），让 WebView 检测到已授权
    // 并自动跳转完成登录。
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'qqLoginResult') {
        _reloadForCallback();
      }
    });

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (u) {
            // 显示缓存二维码期间不弹加载动画，避免盖住缓存图
            if (!_showCachedQr) setState(() => _loading = true);
            // 回调 URL 一出现就处理（重定向链可能不经过 onNavigationRequest）
            if (_isCallbackUrl(u)) _handleCallback(u);
          },
          onPageFinished: (_) async {
            if (!_showCachedQr) setState(() => _loading = false);
            // 扫码模式：加载完成后提取二维码图片缓存，
            // 供切后台回来时保持二维码不变（仅 QQ 需要，微信不变无需缓存）
            if (!_mobileMode && !_showCachedQr && _url.isNotEmpty) {
              await _cacheQrImage();
            }
          },
          onNavigationRequest: (request) {
            final u = request.url;
            // 一键登录：拦截 QQ 拉起协议（wtloginmqq/mqqapi/mqqopensdkapi），
            // 通过系统 Intent 唤起手机 QQ App，避免 WebView 直接加载报
            // ERR_UNKNOWN_URL_SCHEME。
            if (u.startsWith('wtloginmqq://') ||
                u.startsWith('mqqapi://') ||
                u.startsWith('mqqopensdkapi://')) {
              _launchExternal(u);
              return NavigationDecision.prevent;
            }
            // 授权完成后的浏览器回调协议（googlechrome:// 等）无法在 WebView
            // 处理，直接阻止，避免报错；授权结果会经 redirect_uri 回到平台。
            if (!u.startsWith('http://') && !u.startsWith('https://')) {
              return NavigationDecision.prevent;
            }
            if (_isCallbackUrl(u)) {
              _handleCallback(u);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      );

    // 手机授权默认走移动页面；扫码模式仅由用户主动选择。
    _controller.setUserAgent(AppConstants.mobileUA);

    if (_url.isNotEmpty) {
      _controller.loadRequest(Uri.parse(_url));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cacheTimer?.cancel();
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  /// 回到前台时的处理：
  /// - 扫码登录：若缓存了二维码图片，用缓存图覆盖 WebView，避免 QQ 页面被
  ///   系统重新加载导致二维码刷新；并定时重新加载授权页检测是否已授权。
  /// - 一键登录：若已拉起 QQ 且超过 5 秒（说明用户去授权了），重新加载授权页
  ///   （同一 state），让 WebView 检测到已授权并自动跳转完成登录。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_done || _url.isEmpty) return;
    if (_mobileMode) {
      if (_launchAt != null &&
          DateTime.now().difference(_launchAt!) > const Duration(seconds: 5)) {
        _reloadForCallback();
      }
      return;
    }
    // 扫码登录：切后台回来时，若缓存了二维码图片，用缓存图覆盖保持二维码不变
    if (_hasCachedQr) {
      setState(() => _showCachedQr = true);
      _startCachedQrPolling();
    }
  }

  /// 重新加载授权页（同一 state），让 WebView 检测到已授权并自动完成登录。
  void _reloadForCallback() {
    if (_done || _url.isEmpty) return;
    _controller.loadRequest(Uri.parse(_url));
  }

  /// 是否缓存了有效的二维码图片（5 分钟内）。
  bool get _hasCachedQr {
    final at = _cachedQrAt[_type];
    if (at == null) return false;
    return DateTime.now().millisecondsSinceEpoch - at < 5 * 60 * 1000;
  }

  /// 提取 QQ 授权页二维码图片并缓存。
  /// QQ 二维码图片 URL 特征为 ssl.ptlogin2.qq.com/ptqrshow，用 JS 从页面
  /// 中取出该 img 的 src，再下载字节缓存，供切后台回来时保持二维码不变。
  Future<void> _cacheQrImage() async {
    try {
      final raw = await _controller.runJavaScriptReturningResult(
        "(function(){var imgs=document.querySelectorAll('img');"
        "for(var i=0;i<imgs.length;i++){var s=imgs[i].src||'';"
        "if(s.indexOf('ptqrshow')>=0)return s;}return '';})()",
      );
      final url = raw.toString().replaceAll('"', '').replaceAll("'", '').trim();
      if (url.isEmpty || !url.startsWith('http')) return;
      final bytes = await _fetchImageBytes(url);
      if (bytes.isEmpty) return;
      _cachedQrBytes[_type] = Uint8List.fromList(bytes);
      _cachedQrAt[_type] = DateTime.now().millisecondsSinceEpoch;
    } catch (_) {
      // 提取失败静默，不影响正常扫码
    }
  }

  /// 下载图片字节（带桌面 UA，避免被反爬拦截）。
  Future<List<int>> _fetchImageBytes(String url) async {
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      try {
        final req = await client.getUrl(Uri.parse(url));
        req.headers.set(HttpHeaders.userAgentHeader, AppConstants.desktopUA);
        final resp = await req.close();
        if (resp.statusCode != 200) return const [];
        return await resp.fold<List<int>>([], (l, c) => l..addAll(c));
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return const [];
    }
  }

  /// 显示缓存二维码期间，定时重新加载授权页（同一 URL/state），
  /// 检测用户是否已扫码授权；已授权则 WebView 自动跳转回调完成登录。
  /// 最多轮询 45 次（约 3 分钟），避免无限消耗流量。
  void _startCachedQrPolling() {
    _cacheTimer?.cancel();
    var count = 0;
    _cacheTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      if (!mounted || _done) {
        _cacheTimer?.cancel();
        return;
      }
      count++;
      if (count > 45) {
        _cacheTimer?.cancel();
        return;
      }
      // 重新加载授权页（同一 state），QQ 检测到已授权会自动跳转回调
      _controller.loadRequest(Uri.parse(_url));
    });
  }

  /// 判断是否为平台授权回调：
  /// - 登录模式：平台域名（*.blyfw.cn）+ 同时携带 code 与 type 参数。
  ///   只带 code 的中间跳转（如 jhdl.blyfw.cn/return.php?code=QQCODE）不触发。
  /// - 绑定模式：平台域名 + 携带 code（绑定回调可能带 mode 而非 type）。
  bool _isCallbackUrl(String u) {
    try {
      final uri = Uri.parse(u);
      final origin = Uri.parse(ApiClient.instance.baseUrl).origin;
      if (uri.origin != origin) return false;
      final allowed = _bindMode
          ? (_isAgent ? '/agt/center' : '/dev/self-details')
          : (_isAgent ? '/agent/login' : '/login');
      if (uri.path != allowed) return false;
      final code = uri.queryParameters['code'];
      if (code == null || code.isEmpty) return false;
      if (_bindMode) return true;
      final type = uri.queryParameters['type'];
      return type != null && type.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// 处理授权回调：换取 token 后 pop 返回登录页
  Future<void> _handleCallback(String u) async {
    try {
      final uri = Uri.parse(u);
      final code = uri.queryParameters['code'] ?? '';
      final type = uri.queryParameters['type'] ?? '';
      await _handleCallbackWithCode(code, type);
    } catch (_) {
      _popFail('授权登录失败，请重试');
    }
  }

  /// 用授权码换 token：成功后 pop 返回登录页。
  /// [code]：授权码；[type]：1=QQ，2=微信。
  /// 绑定模式下不换登录 token，而是用 code 调用绑定接口完成绑定
  /// （GET /agent/common/qq-bind?code=xxx&mode=qq|wx，与网页端一致），
  /// 成功后 pop 返回 {success:true, bind:true}，由个人中心刷新用户信息。
  /// 若只 pop 不提交 code，后端不会写入 qqUid/wxUid，刷新后仍显示「未绑定」。
  Future<void> _handleCallbackWithCode(String code, String type) async {
    if (_done) return;
    _done = true;
    try {
      if (code.isEmpty) {
        _popFail('授权失败，未获取到授权码');
        return;
      }
      if (_bindMode) {
        final res =
            await Api.getOauthBindUrl(_bindType, isAgent: _isAgent, code: code);
        if (res['code'] == 1) {
          if (!mounted) return;
          Navigator.of(context).pop({'success': true, 'bind': true});
        } else {
          _done = false;
          _popFail(res['msg']?.toString() ?? '绑定失败，请重试');
        }
        return;
      }
      final data = await Api.qqCallback(code, type, isAgent: _isAgent);
      if (data == null) {
        _popFail('授权登录失败，请重试');
        return;
      }
      final tokenType = data['tokenType']?.toString() ?? '';
      final accessToken = data['accessToken']?.toString() ?? '';
      if (accessToken.isEmpty) {
        _popFail('授权登录失败，未获取到凭证');
        return;
      }
      final token =
          tokenType.isNotEmpty ? '$tokenType $accessToken' : accessToken;
      if (!mounted) return;
      Navigator.of(context).pop({'success': true, 'token': token});
    } catch (_) {
      _popFail('授权登录失败，请重试');
    }
  }

  void _popFail(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
    Navigator.of(context).pop({'success': false});
  }

  /// 拉起外部应用（QQ App）
  /// 复用 QqLauncher 的原生 Intent 通道（对 Android 11+ 包可见性更稳），
  /// 失败回退 url_launcher。
  ///
  /// 拉起前把 QQ 授权完成后的浏览器回调（schemacallback=googlechrome://）
  /// 改为本 App 的自定义 scheme（yzwendan://qqlogin），这样用户授权完成后
  /// 会直接唤起本 App 完成登录，而不是跳去打开 Chrome。
  /// 记录拉起时间，供回到前台时判断是否需要重新加载授权页完成登录。
  ///
  /// 注意：schemacallback 的值因 QQ 脚本版本不同可能是
  /// `googlechrome` / `googlechrome://` / `googlechrome%3A%2F%2F` 等，
  /// 故用正则统一替换为我们的 scheme，确保各种形式都能匹配。
  Future<void> _launchExternal(String url) async {
    _launchAt = DateTime.now();
    final fixed = url.replaceAllMapped(
      RegExp(r'schemacallback=[^&]*'),
      (_) => 'schemacallback=${Uri.encodeComponent('yzwendan://qqlogin')}',
    );
    final ok = await QqLauncher.launchLogin(fixed);
    if (!ok) showToast('未检测到QQ，请使用扫码登录');
  }

  /// 切换登录模式：扫码登录（桌面 UA）/ 一键登录（移动 UA）
  void _switchMode(bool mobile) {
    if (_mobileMode == mobile) return;
    setState(() => _mobileMode = mobile);
    _controller
        .setUserAgent(mobile ? AppConstants.mobileUA : AppConstants.desktopUA);
    if (_url.isNotEmpty) {
      _controller.loadRequest(Uri.parse(_url));
    }
  }

  /// 手动刷新二维码：退出缓存覆盖，重新加载授权页生成新二维码
  void _refresh() {
    _cacheTimer?.cancel();
    setState(() => _showCachedQr = false);
    if (_url.isNotEmpty) {
      _controller.loadRequest(Uri.parse(_url));
    }
  }

  /// 缓存二维码覆盖层：显示缓存的二维码图片 + 操作提示
  Widget _buildCachedQr() {
    final bytes = _cachedQrBytes[_type];
    if (bytes == null || bytes.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      color: Colors.white,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(
              bytes,
              width: 220,
              height: 220,
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            '二维码已保持，请用手机QQ扫码授权',
            style: TextStyle(fontSize: 13, color: AppColors.textMain),
          ),
          const SizedBox(height: 6),
          const Text(
            '授权完成后将自动检测并登录',
            style: TextStyle(fontSize: 12, color: AppColors.textLight),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('刷新二维码'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(
          _bindMode
              ? (_bindType == 'wx' ? '绑定微信' : '绑定QQ')
              : (_mobileMode ? '一键登录' : '扫码登录'),
        ),
        backgroundColor: Colors.white,
        elevation: 0.5,
        actions: [
          if (!_bindMode)
            IconButton(
              tooltip: _mobileMode ? '切换为扫码登录' : '切换为一键登录',
              icon: Icon(
                _mobileMode ? Icons.qr_code_2 : Icons.phone_android,
                color: AppColors.primary,
              ),
              onPressed: () => _switchMode(!_mobileMode),
            ),
          IconButton(
            tooltip: '刷新二维码',
            icon: Icon(Icons.refresh, color: AppColors.primary),
            onPressed: _refresh,
          ),
        ],
      ),
      body: Stack(
        children: [
          if (_url.isNotEmpty)
            WebViewWidget(controller: _controller)
          else
            const Center(
              child: Text(
                '无效的链接',
                style: TextStyle(color: AppColors.textLight),
              ),
            ),
          // 切后台回来时，用缓存的二维码图片覆盖，保持二维码不变
          if (_showCachedQr && _hasCachedQr) _buildCachedQr(),
          if (_loading)
            Center(
              child: CircularProgressIndicator(
                color: AppColors.primary,
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Text(
            _mobileMode
                ? '点击页面中的「一键登录」，将直接拉起QQ授权；若未自动跳转，可切换回扫码登录完成。'
                : '请使用手机QQ扫描二维码完成授权',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppColors.textLight),
          ),
        ),
      ),
    );
  }
}
