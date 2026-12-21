import 'dart:convert';
import 'dart:io';

/// 易支付二维码信息
class EpayQrInfo {
  final String qrImageUrl;
  final String orderNo;
  final String money;
  EpayQrInfo({
    required this.qrImageUrl,
    required this.orderNo,
    required this.money,
  });
}

/// 解析易支付扫码页，提取二维码图片 URL / 订单号 / 金额。
///
/// 实测生产流程（已通过浏览器与真实订单验证）：
///   1. /vip/recharge-money 返回 submit.php 链接（含 out_trade_no）
///   2. 访问 submit.php → 302 → /pay/qrcodepc/{orderNo}/ （扫码宿主页）
///   3. 宿主页 #qrcode 内嵌 iframe →/pay/submitpc/{orderNo}/ （二维码容器）
///   4. 容器页隐藏字段 #J_qrImgUrl = 支付宝/微信/QQ 二维码图片地址
class EpayScanner {
  static Future<EpayQrInfo?> resolveQr(String submitUrl,
      {int timeoutSec = 20, String? userAgent}) async {
    final client = HttpClient()
      ..connectionTimeout = Duration(seconds: timeoutSec);
    final ua = userAgent ?? _browserUA;

    try {
      // 1) 手动跟随 302 到宿主页 /pay/qrcodepc/{orderNo}/
      final hostSeek = await _followRedirects(client, submitUrl, ua: ua);
      if (hostSeek == null) return null;
      final hostBody = hostSeek.$1;
      final hostUri = hostSeek.$2;

      // 2) 提取 iframe（submitpc 容器页）
      final iframeUri = _extractIframeUri(hostBody);
      if (iframeUri != null) {
        final iframeSeek =
            await _followRedirects(client, iframeUri.toString(), ua: ua);
        if (iframeSeek != null) {
          final parsed = _parseFromHtml(iframeSeek.$1);
          if (parsed.$1 != null && parsed.$1!.isNotEmpty) {
            return EpayQrInfo(
              qrImageUrl: parsed.$1!,
              orderNo: _extractOrderNo(submitUrl, hostUri),
              money: parsed.$2 ?? '',
            );
          }
        }
      }

      // 3) 兜底：宿主页自身含 J_qrImgUrl
      final hostParsed = _parseFromHtml(hostBody);
      if (hostParsed.$1 != null && hostParsed.$1!.isNotEmpty) {
        return EpayQrInfo(
          qrImageUrl: hostParsed.$1!,
          orderNo: _extractOrderNo(submitUrl, hostUri),
          money: hostParsed.$2 ?? '',
        );
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 手动跟随重定向（含 JS location.replace 跳转），共享 cookie，返回 (最终HTML, 最终URI)
  static Future<(String, Uri)?> _followRedirects(
      HttpClient client, String url, {String? ua}) async {
    var current = url;
    final cookies = <String, String>{};
    for (int i = 0; i < 8; i++) {
      final req = await client.getUrl(Uri.parse(current));
      // 强制桌面 PC 模式：带完整桌面浏览器 UA，易支付据此返回 PC 端扫码页
      req.headers.set(HttpHeaders.userAgentHeader, ua ?? _browserUA);
      // 声明可接受 gzip/defalte，避免某些环境因缺少该头返回压缩混淆内容
      req.headers.set(HttpHeaders.acceptLanguageHeader,
          'zh-CN,zh;q=0.9,en;q=0.8');
      if (cookies.isNotEmpty) {
        req.headers.set(HttpHeaders.cookieHeader, _cookieString(cookies));
      }
      final resp = await req.close();
      final status = resp.statusCode;
      // 记录 Set-Cookie 供后续请求使用
      resp.headers.forEach((name, values) {
        if (name.toLowerCase() == HttpHeaders.setCookieHeader) {
          for (final v in values) {
            final kv = v.split(';').first;
            final idx = kv.indexOf('=');
            if (idx > 0) cookies[kv.substring(0, idx).trim()] =
                kv.substring(idx + 1).trim();
          }
        }
      });
      if (status >= 300 && status < 400) {
        final loc = resp.headers.value(HttpHeaders.locationHeader);
        await resp.drain<void>();
        if (loc == null) return null;
        // 302 跳转：同样强制 PC 路径
        current = _forcePcPath(Uri.parse(current).resolve(loc).toString());
        continue;
      }
      if (status != 200) {
        await resp.drain<void>();
        return null;
      }
      final body = await _read(resp);
      // 易支付 submit.php 返回 200 但含 JS 跳转 location.replace('/pay/qrcodepc/...')
      final jsJump = _extractJsRedirect(body, current);
      if (jsJump != null) {
        current = jsJump;
        continue;
      }
      return (body, Uri.parse(current));
    }
    return null;
  }

  static String _cookieString(Map<String, String> cookies) =>
      cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  /// 强制使用 PC 端页面路径：无论易支付跳转到手机版（qrcodem/submitm）
  /// 还是电脑版，统一改写为 PC 版（qrcodepc/submitpc），保证出电脑端二维码。
  static String _forcePcPath(String url) {
    var out = url
        .replaceAll('/pay/qrcodem/', '/pay/qrcodepc/')
        .replaceAll('/pay/submitm/', '/pay/submitpc/')
        .replaceAll('qrcodem', 'qrcodepc');
    // 兜底：把 /pay/qrcodem/{order} 规整成 /pay/qrcodepc/{order}
    out = out.replaceFirst(RegExp(r'/pay/qrcodepc//pay/qrcodepc/'), '/pay/qrcodepc/');
    return out;
  }

  /// 从「跳转支付中」中间页解析 JS 跳转地址（并强制 PC 路径）
  static String? _extractJsRedirect(String html, String base) {
    // 匹配 window.location.replace('/pay/qrcodepc/...') 或手机版 qrcodem
    final re = RegExp(r"location\.replace\('([^']+)'\)");
    final m = re.firstMatch(html);
    if (m == null) return null;
    var loc = m.group(1)!;
    if (loc.contains('/pay/') || loc.contains('.php')) {
      loc = _forcePcPath(Uri.parse(base).resolve(loc).toString());
      return loc;
    }
    return null;
  }

  /// 从 HTML 解析二维码图 URL 与金额
  static (String?, String?) _parseFromHtml(String html) {
    String? img;

    // 1) 隐藏字段：易支付 PC 页的二维码真实地址（支付宝/微信/QQ）
    final reId = RegExp(r'id="J_qrImgUrl"[^>]*value="([^"]+)"');
    final m1 = reId.firstMatch(html);
    if (m1 != null) {
      img = _cleanQr(m1.group(1)!);
    } else {
      final reName = RegExp(r'name="qrImgUrl"[^>]*value="([^"]+)"');
      final m2 = reName.firstMatch(html);
      if (m2 != null) img = _cleanQr(m2.group(1)!);
    }

    // 2) 页面内嵌 data:image 二维码（PC 页常直接内联 png）
    if (img == null || img.isEmpty) {
      final reData = RegExp(r'<img[^>]+src="(data:image/[^"]+)"');
      for (final m in reData.allMatches(html)) {
        final v = m.group(1)!;
        if (v.length > 100) {
          img = v;
          break;
        }
      }
    }

    // 3) 兜底：外链二维码图（优先 qr/二维码图床/alipay 静态码）
    if (img == null || img.isEmpty) {
      final reImg = RegExp(r'<img[^>]+src="(https?://[^"]+)"');
      List<String> normal = [];
      for (final m in reImg.allMatches(html)) {
        final c = m.group(1)!;
        if (c.contains('piwik') || c.contains('analytics')) continue;
        normal.add(c);
      }
      // 优先级：含 qrcode / alipay / qrserver / api.qrserver 的外链
      for (final c in normal) {
        if (RegExp(r'qrcode|qrserver|qr\.alipay|alipay.*\.png|\.qr\.', caseSensitive: false)
            .hasMatch(c)) {
          img = _cleanQr(c);
          break;
        }
      }
      if (img == null || img.isEmpty) {
        // 再兜底：任何含 alipay/pay 的大图
        for (final c in normal) {
          if (c.contains('alipay') || c.contains('pay') || c.contains('qrcode')) {
            img = _cleanQr(c);
            break;
          }
        }
      }
    }

    // 金额：如 ¥1.00 / ￥9.90
    String? money;
    final pm = RegExp(r'[¥￥]\s*(\d+(?:\.\d+)?)').firstMatch(html);
    if (pm != null) money = pm.group(1);
    return (img, money);
  }

  /// 清洗二维码 URL：去掉空白与引号，转义 &amp;，返回可用于下载的地址
  static String _cleanQr(String s) {
    final v = s.trim().replaceAll('&amp;', '&').replaceAll('"', '');
    return v;
  }

  /// 从宿主页提取 iframe（submitpc 容器页）完整 URL，并强制 PC 版
  static Uri? _extractIframeUri(String html) {
    final m = RegExp(r'<iframe[^>]+src="([^"]+)"').firstMatch(html);
    if (m == null) return null;
    var src = m.group(1)!;
    if (src.startsWith('http')) {
      return Uri.parse(_forcePcPath(src));
    }
    if (src.startsWith('/')) {
      return Uri.parse(_forcePcPath('https://pay.blyfw.cn$src'));
    }
    return Uri.parse(_forcePcPath('https://pay.blyfw.cn/$src'));
  }

  static String _extractOrderNo(String submitUrl, Uri hostUri) {
    final t = parseOutTradeNo(submitUrl);
    if (t.isNotEmpty) return t;
    final segs = hostUri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segs.isNotEmpty) return segs.last;
    return '';
  }

  static Future<String> _read(HttpClientResponse resp) async {
    final bytes = <int>[];
    await for (final chunk in resp) {
      bytes.addAll(chunk);
    }
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return latin1.decode(bytes, allowInvalid: true);
    }
  }
}

/// 桌面浏览器 UA（易支付对无 UA 的请求返回 404）
const String _browserUA =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

/// 从易支付 submit.php URL 解析订单号 out_trade_no
String parseOutTradeNo(String submitUrl) {
  try {
    final uri = Uri.parse(submitUrl);
    final v = uri.queryParameters['out_trade_no'];
    if (v != null && v.isNotEmpty) return v;
  } catch (_) {}
  final s = submitUrl.indexOf('out_trade_no=');
  if (s >= 0) {
    var v = submitUrl.substring(s + 'out_trade_no='.length);
    final e = v.indexOf('&');
    if (e >= 0) v = v.substring(0, e);
    if (v.isNotEmpty) return v;
  }
  return '';
}