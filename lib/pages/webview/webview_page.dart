import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/constants.dart';

/// WebView 页面（对应 uni-app 的 webview.vue）
///
/// 除普通网页外，还承担在线充值的易支付扫码页：
/// - 拦截 weixin:// 与 alipays:// 自定义协议，改用系统 Intent 拉起微信/支付宝；
/// - 拦截「保存二维码」：不进入全屏图片，而是把二维码图片保存到相册并提示；
/// - 识别「支付成功」后自动返回充值页，避免落到平台登录页。
class WebviewPage extends StatefulWidget {
  const WebviewPage({super.key});

  @override
  State<WebviewPage> createState() => _WebviewPageState();
}

class _WebviewPageState extends State<WebviewPage> {
  late final WebViewController _controller;
  String _url = '';
  String _title = '';
  bool _loading = true;
  bool _isPayment = false;
  String _payHost = '';
  String _devToken = '';
  bool _authInjected = false;
  String _bootstrapUrl = '';

  static const _channel = MethodChannel('cookieweb_save');

  /// 需要改用系统 Intent 拉起的自定义 scheme（支付宝/微信/手Q）
  static const _externalSchemes = [
    // 支付宝全系列
    'alipays://',
    'alipay://',
    'alipayqr://',
    'alipaysdk://',
    'alipayasynccallback://',
    'alipaysecure://',
    // 微信
    'weixin://',
    'weixin20://webchat',
    'mqqapi://',
    'mqqwpa://',
  ];

  /// 注入到易支付扫码页的 JS：
  /// 1) 拦截 a/onclick/window.open 里的支付协议 → 交给 PayBridge
  /// 2) 拦截「保存二维码」/ 二维码图片跳转 → 交给 PayBridge（type=saveQr）
  /// 3) 轮询页面文本识别是否为已支付
  static String get _payPageJs => r'''
(function () {
  if (window.__cwPayBridge) return; window.__cwPayBridge = true;
  var schemes = ['alipays://', 'alipay://', 'alipayqr://', 'alipaysdk://', 'alipayasynccallback://', 'alipaysecure://', 'weixin://', 'mqqapi://', 'mqqwpa://'];
  function isPay(u) {
    if (!u || typeof u !== 'string') return false;
    for (var i = 0; i < schemes.length; i++) { if (u.indexOf(schemes[i]) === 0) return true; }
    return false;
  }
  function post(obj) { try { window.PayBridge && PayBridge.postMessage(JSON.stringify(obj)); } catch (e) {} }
  // 易支付隐藏的二维码真实地址
  function qrSourceUrl() {
    var v = document.querySelector('#J_qrImgUrl');
    if (v && v.value) return v.value;
    return '';
  }
  // 截取页面里已渲染好的二维码，输出 dataURL（canvas 优先，再 data: URI，再同源 http img）
  function captureQrData() {
    var cs = document.querySelectorAll('canvas');
    if (cs.length) { try { return cs[cs.length - 1].toDataURL('image/png'); } catch (e) {} }
    var imgs = document.querySelectorAll('img');
    for (var i = 0; i < imgs.length; i++) {
      var s = imgs[i].src || '';
      if (s.indexOf('data:image') === 0 && (imgs[i].naturalWidth || 0) > 60) {
        try { var c = document.createElement('canvas'); c.width = imgs[i].naturalWidth; c.height = imgs[i].naturalHeight; c.getContext('2d').drawImage(imgs[i], 0, 0); return c.toDataURL('image/png'); } catch (e) {}
      }
    }
    for (var j = 0; j < imgs.length; j++) {
      var s2 = imgs[j].src || '';
      if (/^https?:/.test(s2) && (imgs[j].naturalWidth || 0) > 60) {
        try { var c2 = document.createElement('canvas'); c2.width = imgs[j].naturalWidth; c2.height = imgs[j].naturalHeight; c2.getContext('2d').drawImage(imgs[j], 0, 0); return c2.toDataURL('image/png'); } catch (e) {}
      }
    }
    return '';
  }
  // 点击拦截：支付协议 / 保存二维码 / 二维码图片跳转
  document.addEventListener('click', function (e) {
    var el = e.target;
    var a = (el && el.closest) ? el.closest('a[href]') : null;
    if (a && a.href) {
      var text = (a.textContent || '').trim();
      if (isPay(a.href)) { e.preventDefault(); e.stopPropagation(); post({ type: 'external', url: a.href }); return false; }
      if (/保存/.test(text) || /\.(png|jpe?g|gif|webp)([?#]|$)/i.test(a.href) || /save|download/i.test(a.href)) {
        e.preventDefault(); e.stopPropagation();
        post({ type: 'saveQr', data: captureQrData(), url: qrSourceUrl() || a.href });
        return false;
      }
    }
    for (var n = 0; n < 5 && el; n++, el = el.parentElement) {
      var oc = el.getAttribute && el.getAttribute('onclick');
      if (oc) {
        var m = oc.match(/(alipays?:\/\/[^'"]+|weixin:\/\/[^'"]+)/i);
        if (m && isPay(m[1])) { post({ type: 'external', url: m[1] }); e.preventDefault(); e.stopPropagation(); return false; }
        var m2 = oc.match(/save|download|\u4fdd\u5b58/i);
        if (m2) {
          e.preventDefault();
          post({ type: 'saveQr', data: captureQrData(), url: qrSourceUrl() });
          return false;
        }
      }
    }
    var img = el;
    if (img && img.tagName === 'IMG' && /^(https?:|data:image)/.test(img.src || '')) {
      var u = img.src;
      e.preventDefault();
      if (u.indexOf('data:image') === 0) {
        post({ type: 'saveQr', data: u, url: '' });
      } else {
        try {
          var cc = document.createElement('canvas');
          cc.width = img.naturalWidth || 300; cc.height = img.naturalHeight || 300;
          cc.getContext('2d').drawImage(img, 0, 0);
          post({ type: 'saveQr', data: cc.toDataURL('image/png'), url: u });
        } catch (e) { post({ type: 'saveQr', data: '', url: u }); }
      }
    }
    return true;
  }, true);
  // window.open 里的支付协议（支付宝常走第二次跳转打开 App）
  var _open = window.open;
  window.open = function (u) {
    if (isPay(String(u))) { post({ type: 'external', url: String(u) }); return null; }
    return _open.apply(window, arguments);
  };
  // 兜底：location 赋值支付宝协议
  try {
    var loc = window.location;
    Object.defineProperty(loc, 'href', {
      set: function (u) { if (isPay(String(u))) { post({ type: 'external', url: String(u) }); return; } loc.assign(u); }
    });
  } catch (e) {}
  // 轮询识别已支付 → 通知 Flutter 自动返回
  var tried = 0;
  function checkPaid() {
    tried++;
    var t = document.body ? (document.body.innerText || '') : '';
    var ok = /\u652f\u4ed8\u6210\u529f|\u5145\u503c\u6210\u529f|\u8ba2\u5355\u5df2\u652f\u4ed8/.test(t);
    if (ok) { post({ type: 'paid' }); return; }
    if (tried < 60) setTimeout(checkPaid, 2000);
  }
  setTimeout(checkPaid, 3000);
})();
''';

  @override
  void initState() {
    super.initState();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _url = (args?['url'] ?? '').toString();
    _title = (args?['title'] ?? '').toString();
    _isPayment = args?['isPayment'] == true;
    _devToken = (args?['devToken'] ?? '').toString();
    _payHost = _hostOf(_url);
    if (_devToken.isNotEmpty) {
      final uri = Uri.tryParse(_url);
      if (uri != null) _bootstrapUrl = '${uri.scheme}://${uri.authority}/';
    }
    // 优先使用调用方传入的自定义 UA；支付页未指定时强制桌面 UA，
    // 杜绝易支付在手机 UA 下渲染「拉起 App」的手机版、出不了电脑端二维码。
    final customUA = (args?['userAgent'] as String?)?.trim() ?? '';

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      // 支付页统一用桌面 UA（优先调用方指定），保证出电脑端扫码页；
      // 普通页面（如广告）不覆盖 UA，保持系统默认。桌面 UA 在 initState 末尾显式设置。
      ..addJavaScriptChannel(
        'PayBridge',
        onMessageReceived: (msg) {
          try {
            final m = jsonDecode(msg.message);
            final type = (m['type'] ?? '').toString();
            final u = (m['url'] ?? '').toString();
            if (type == 'external' && u.isNotEmpty) {
              _launchExternal(u);
            } else if (type == 'saveQr') {
              _saveQr(u, data: (m['data'] ?? '').toString());
            } else if (type == 'paid' && _isPayment) {
              _returnToRecharge(true);
            }
          } catch (_) {}
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) => setState(() => _loading = true),
          onPageFinished: (_) {
            setState(() => _loading = false);
            if (_devToken.isNotEmpty && !_authInjected) {
              _authInjected = true;
              final escaped = jsonEncode(_devToken);
              _controller
                  .runJavaScript('try { localStorage.setItem(\'devAccessToken\', $escaped); localStorage.setItem(\'token\', $escaped); } catch (e) {}')
                  .then((_) {
                if (mounted && _url.isNotEmpty) {
                  _controller.loadRequest(Uri.parse(_url));
                }
              });
            }
            if (_isPayment) {
              _controller.runJavaScript(_payPageJs);
            }
          },
          onNavigationRequest: (request) {
            final u = request.url;
            // 支付页：拦截支付宝/微信/QQ协议，改用系统 Intent
            if (_isPayment && _isExternalScheme(u)) {
              _launchExternal(u);
              return NavigationDecision.prevent;
            }
            // 支付页：易支付扫码页保存二维码，拦截全屏图片改为保存相册
            if (_isPayment && _looksLikeQrImage(u)) {
              _saveQr(u);
              return NavigationDecision.prevent;
            }
            // 支付页：支付回调跳到平台域名/登录页 → 视为已支付，返回充值页
            if (_isPayment &&
                _hostOf(u) != _payHost &&
                _looksLikePlatformRedirect(u)) {
              _returnToRecharge(true);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      );

    // 支付页或显式指定了 UA 时才覆盖，保证易支付出电脑端扫码页；
    // 普通页面（如广告）保持系统默认，避免改变渲染。
    if (_isPayment || customUA.isNotEmpty) {
      _controller.setUserAgent(
        customUA.isNotEmpty ? customUA : AppConstants.desktopUA,
      );
    }

    if (_url.isNotEmpty) {
      _controller.loadRequest(
          Uri.parse(_bootstrapUrl.isNotEmpty ? _bootstrapUrl : _url));
    }
  }

  bool _isExternalScheme(String u) {
    for (final s in _externalSchemes) {
      if (u.startsWith(s)) return true;
    }
    return false;
  }

  bool _looksLikeQrImage(String u) {
    final path = Uri.tryParse(u)?.path ?? u;
    return RegExp(r'\.(png|jpe?g|gif|webp)([?#]|$)').hasMatch(path);
  }

  /// 支付后回调落地：只要跳回平台域名（或其登录页）即视为支付完成
  bool _looksLikePlatformRedirect(String u) {
    final low = u.toLowerCase();
    if (low.contains('blyfw') || low.contains('vip')) return true;
    if (low.contains('login') || u.contains('登录')) return true;
    return false;
  }

  String _hostOf(String u) {
    try {
      return Uri.parse(u).host.toLowerCase();
    } catch (_) {
      return '';
    }
  }

  /// 支付成功后返回充值页：pop 时把结果带回去，让充值页刷新余额并提示
  void _returnToRecharge(bool paid) {
    if (!mounted) return;
    Navigator.of(context).pop(paid);
  }

  /// 用系统 Intent 拉起微信/支付宝：
  /// 1) 优先走原生 launchScheme 通道（直接发系统 Intent，对 Android 11+ 包可见性更稳）
  /// 2) 失败回退 url_launcher
  Future<void> _launchExternal(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      final launched = await _channel.invokeMethod<bool>('launchScheme', {
        'url': url,
      });
      if (launched == true) return;
    } catch (_) {}
    // 原生通道不可用或未拉起：回退 url_launcher
    try {
      final ok = await launchUrl(uri);
      if (ok) return;
    } catch (_) {}
    _toastNotInstalled(url);
  }

  void _toastNotInstalled(String url) {
    if (!mounted) return;
    final isWx = url.startsWith('weixin://');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(isWx ? '未检测到微信，请先安装微信' : '未检测到支付宝，请先安装支付宝'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// 保存二维码到相册：
  /// 优先使用 JS 截取页面里已渲染的二维码（data 为 dataURL），避免下载到黑图；
  /// 若无 data 则回退为下载图片地址。
  Future<void> _saveQr(String url, {String data = ''}) async {
    List<int> bytes;
    final stripped = _stripDataPrefix(data);
    if (stripped.isNotEmpty) {
      bytes = stripped;
    } else {
      if (url.isEmpty) {
        _toast('未获取到二维码');
        return;
      }
      final b = await _fetchBytes(url);
      if (b.isEmpty) {
        _toast('二维码保存失败');
        return;
      }
      bytes = b;
    }
    final b64 = base64Encode(bytes);
    final name = 'qrcode_${DateTime.now().millisecondsSinceEpoch}.png';
    try {
      await _channel.invokeMethod<String>('saveImage', {
        'data': b64,
        'name': name,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('二维码已保存到相册'), duration: Duration(seconds: 2)),
        );
      }
    } catch (_) {
      _toast('二维码保存失败');
    }
  }

  /// 若为 dataURL，去掉前缀并解码，返回图片字节；非 dataURL 返回空。
  List<int> _stripDataPrefix(String data) {
    if (data.startsWith('data:')) {
      final comma = data.indexOf(',');
      if (comma > 0) {
        try {
          return base64Decode(data.substring(comma + 1));
        } catch (_) {
          return const [];
        }
      }
    }
    return const [];
  }

  /// 拉取图片字节（带桌面浏览器 UA，易支付对无 UA 请求返回 404）
  Future<List<int>> _fetchBytes(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return const [];
    // 补全相对地址
    final finalUri = uri.hasScheme ? uri : Uri.base.resolve(url);
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      try {
        final req = await client.getUrl(finalUri);
        req.headers.set(HttpHeaders.userAgentHeader,
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36');
        req.headers.set(HttpHeaders.acceptHeader, 'image/*');
        final resp = await req.close();
        if (resp.statusCode != 200) return const [];
        final b = await resp.fold<List<int>>(
            [], (list, chunk) => list..addAll(chunk));
        return b;
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return const [];
    }
  }

  void _toast(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(s),
      duration: const Duration(seconds: 2),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(_title.isNotEmpty ? _title : '加载中...'),
        backgroundColor: Colors.white,
        elevation: 0.5,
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
          if (_loading)
            Center(
              child: CircularProgressIndicator(
                color: AppColors.primary,
              ),
            ),
        ],
      ),
    );
  }
}