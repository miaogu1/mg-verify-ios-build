import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/network/api_client.dart' show showToast;

/// 反馈/客服跳转：拉起 QQ 联系人或 QQ 群（加群 / 加好友）。
///
/// 多级回退（适配公司提供的原生 joinQQGroup 策略，重点解决鸿蒙手机拉起失败）：
///   1. 优先走原生 `cookieweb_save` 通道的 `launchScheme`：
///      直接发系统 Intent(ACTION_VIEW)，对 Android 11+ 包可见性更稳。
///   2. 失败回退 url_launcher 的 LaunchMode.externalApplication。
///   3. 群/QQ 仍拉起不了（尤其鸿蒙不识别 mqqapi scheme），改用浏览器打开
///      `https://qm.qq.com/q/{号码/KEY}` 加群/加好友页面 —— 跨端最稳，鸿蒙也能用。
///   4. 最后才复制号码到剪贴板，提示去 QQ 搜索添加。
/// 普通个人 QQ 已不支持 wpa 临时会话下发消息（对方收不到），所以个人 QQ 也只
/// 跳到资料页/加好友页，由用户点击添加。
class QqLauncher {
  QqLauncher._();

  static const _channel = MethodChannel('cookieweb_save');

  /// 拿起跳转到该 QQ 的资料页（加好友入口）。
  static Future<void> openChat(String uin) async {
    final val = _cleanValue(uin);
    if (val.isEmpty) return;
    final num = _digits(val);

    // 优先 QQ 资料卡协议（走原生 Intent）
    final profile = Uri.parse(
      'mqqapi://card/show_pslcard?src_type=internal&version=1'
      '&uin=$num&card_type=person&source=sharecard',
    );
    if (await _launchScheme(profile)) return;
    // 新版资料卡协议兜底
    final profile2 = Uri.parse(
      'mqqwpa://im/chat?chat_type=person&uin=$num&version=1&'
      'src_type=internal&url_type=1&card_type=person',
    );
    if (await _launchScheme(profile2)) return;

    // 浏览器打开加好友页 —— 跨端最稳（含鸿蒙）
    final web = Uri.parse('https://qm.qq.com/q/$num');
    if (await _launchWeb(web)) return;

    // 全部失败：复制号码自己去搜
    _copyAndToast(num, 'QQ号');
  }

  /// 拉起 QQ 一键登录/授权协议（如 wtloginmqq://ptlogin/qlogin）。
  /// 复用原生 cookieweb_save/launchScheme 通道（直接发系统 Intent，
  /// 对 Android 11+ 包可见性更稳），失败回退 url_launcher。
  static Future<bool> launchLogin(String url) async {
    try {
      final uri = Uri.parse(url);
      if (['wtloginmqq', 'mqqapi', 'mqqopensdkapi'].contains(uri.scheme)) {
        return await _channel
                .invokeMethod<bool>('launchQQLogin', {'url': url}) ??
            false;
      }
      return await _launchScheme(uri);
    } catch (_) {
      return false;
    }
  }

  /// 拿起跳转到该 QQ 群的资料页 / 加群页。
  static Future<void> openGroup(String value) async {
    final val = _cleanValue(value);
    if (val.isEmpty) return;
    if (RegExp(r'^\d+$').hasMatch(val)) {
      // 纯数字 = 群号，先走 mqq 群名片/群资料，失败回退浏览器加群页
      final card = Uri.parse(
        'mqqapi://card/show_pslcard?src_type=internal&version=1'
        '&uin=$val&card_type=group&source=qrcode',
      );
      if (await _launchScheme(card)) return;

      final ginfo = Uri.parse(
        'mqq://qun.qq.com/cgi-bin/qun_info?gc=$val',
      );
      if (await _launchScheme(ginfo)) return;

      // 浏览器打开加群页（qm.qq.com/q/群号），跨端最稳
      final web = Uri.parse('https://qm.qq.com/q/$val');
      if (await _launchWeb(web)) return;

      // mqq 群搜索页兜底
      final search = Uri.parse(
        'mqqapi://card/show_pslcard?src_type=internal&version=1'
        '&uin=$val&card_type=group&source=android&btn_track_id=qqchat',
      );
      if (await _launchScheme(search)) return;

      _copyAndToast(val, 'QQ群号');
    } else {
      // 非纯数字 = 群 KEY（或加群链接里的 key），优先浏览器加群页
      final web = Uri.parse('https://qm.qq.com/q/$val');
      if (await _launchWeb(web)) return;

      // mqqopensdkapi 协议兜底
      final sdk = Uri.parse(
        'mqqopensdkapi://bizAgent/qm/qr?url='
        '${Uri.encodeComponent('https://qm.qq.com/q/$val')}'
        '&from=where&ts=&sig=',
      );
      if (await _launchScheme(sdk)) return;

      _copyAndToast(val, 'QQ群KEY');
    }
  }

  /// 优先走原生 cookieweb_save/launchScheme 通道；失败再走 url_launcher。
  static Future<bool> _launchScheme(Uri uri) async {
    final url = uri.toString();
    // 1) 原生通道（直接发系统 Intent，对 Android 11+/鸿蒙兼容性更好）
    try {
      final launched = await _channel.invokeMethod<bool>('launchScheme', {
        'url': url,
      });
      if (launched == true) return true;
    } catch (_) {}
    // 2) url_launcher 回退
    try {
      return await launchUrl(uri);
    } catch (_) {
      return false;
    }
  }

  /// 用浏览器打开 HTTP(S) 加群/加好友页（跨端最稳，含鸿蒙）。
  static Future<bool> _launchWeb(Uri uri) async {
    try {
      return await launchUrl(uri);
    } catch (_) {
      return false;
    }
  }

  /// 复制号码到剪贴板并提示。
  static void _copyAndToast(String num, String label) {
    try {
      Clipboard.setData(ClipboardData(text: num));
    } catch (_) {}
    showToast('$label $num 已复制，请到QQ搜索添加');
  }

  /// 清洗输入：去 HTML 实体、标签、空白。
  static String _cleanValue(String s) {
    return s
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll(RegExp(r'\s+'), '')
        .trim();
  }

  /// 提取纯数字串。
  static String _digits(String s) {
    final m = RegExp(r'\d{4,}').firstMatch(s.trim());
    return m?.group(0) ?? '';
  }
}
