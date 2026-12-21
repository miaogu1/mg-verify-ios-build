import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';

/// 在线充值内嵌扫码支付页
/// 下单后展示易支付生成的二维码 + 金额 + 订单号，用户扫码后平台自动回调到账，
/// 页面轮询订单状态直至支付成功。不再跳转外部浏览器。
/// 支持「保存二维码」：把二维码图片存到相册，供微信/支付宝 App 扫一扫。
class PayScannerPage extends StatefulWidget {
  const PayScannerPage({
    super.key,
    required this.qrImageUrl,
    required this.money,
    required this.orderNo,
    this.payName = '扫码支付',
    this.payType,
  });

  /// 易支付二维码图片 URL（支付宝/微信/QQ 支付码）
  final String qrImageUrl;

  /// 支付金额（元）
  final String money;

  /// 商户订单号 out_trade_no
  final String orderNo;

  /// 支付方式名：支付宝 / 微信 / QQ
  final String payName;

  /// 支付方式标识（alipay / wxpay / qqpay），用于图标配色
  final String? payType;

  @override
  State<PayScannerPage> createState() => _PayScannerPageState();
}

class _PayScannerPageState extends State<PayScannerPage> {
  Timer? _timer;
  int _elapsed = 0;

  @override
  void initState() {
    super.initState();
    _startPolling();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// 轮询订单状态，支付完成（status=1）后停留提示
  void _startPolling() {
    _timer = Timer.periodic(const Duration(seconds: 6), (_) async {
      if (!mounted) return;
      _elapsed++;
      final paid = await _checkPaid();
      if (!mounted) return;
      if (paid) {
        _timer?.cancel();
        _onPaid();
      } else if (_elapsed >= 30) {
        _timer?.cancel();
        // 20 分钟仍未支付，仅提示，仍保留在页面供刷新
      }
    });
  }

  /// 查询订单是否已支付（命中当前订单号且 status==1/2）
  Future<bool> _checkPaid() async {
    try {
      final res = await Api.getVipOrders({'current': 1, 'pagesSize': 20});
      final list = _extractOrderList(res);
      for (final o in list) {
        final no = _str(o, ['orderNum', 'tradeOrderNum', 'order_no'])
            .trim();
        if (no.isEmpty || no != widget.orderNo) continue;
        final st = o['status'];
        if (st == 1 || st == 2 || '$st' == '1' || '$st' == '2') return true;
      }
    } catch (_) {
      // 轮询失败静默，下次再试
    }
    return false;
  }

  List<Map<String, dynamic>> _extractOrderList(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is Map) {
      if (data['data'] is List) data = data['data'];
      else if (data['records'] is List) data = data['records'];
      else if (data['list'] is List) data = data['list'];
      else if (data['rows'] is List) data = data['rows'];
    }
    if (data is List) {
      return data.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    return [];
  }

  String _str(Map<String, dynamic> m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v != null && '$v'.isNotEmpty && '$v' != 'null') return '$v';
    }
    return '';
  }

  void _onPaid() {
    if (!mounted) return;
    showToast('支付成功，余额已到账', success: true);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('支付成功'),
        content: const Text('金额已为您充值到账。若5分钟内钱包余额没有增加，请联系客服。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).popUntil((r) => r.isFirst),
            child: const Text('返回'),
          ),
        ],
      ),
    );
  }

  Color get _accent {
    final t = (widget.payType ?? '').toLowerCase();
    if (t == 'wxpay') return const Color(0xFF07C160);
    if (t == 'alipay') return const Color(0xFF1677FF);
    if (t == 'qqpay') return const Color(0xFF12B7F5);
    return AppColors.primary;
  }

  /// 原生保存图片通道（MainActivity 中实现，把 base64 写入系统相册）
  static const _saveChannel = MethodChannel('cookieweb_save');

  bool _saving = false;

  /// 下载二维码图片并保存到相册，供支付宝/微信 App 扫一扫。
  Future<void> _saveQr() async {
    if (_saving) return;
    final url = widget.qrImageUrl;
    if (url.isEmpty) {
      showToast('二维码不存在，无法保存');
      return;
    }
    setState(() => _saving = true);
    try {
      final bytes = await _fetchImageBytes(url);
      if (bytes.isEmpty) {
        showToast('二维码下载失败');
        return;
      }
      final b64 = base64Encode(bytes);
      await _saveChannel.invokeMethod<String>('saveImage', {
        'data': b64,
        'name': 'qrcode_${DateTime.now().millisecondsSinceEpoch}.png',
      });
      if (!mounted) return;
      showToast('二维码已保存到相册', success: true);
    } catch (_) {
      showToast('二维码保存失败');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 下载二维码图片字节。若 url 是 data:image 内联，则直接解码返回。
  Future<List<int>> _fetchImageBytes(String url) async {
    // data:image/png;base64,...
    if (url.startsWith('data:image')) {
      final comma = url.indexOf(',');
      if (comma < 0) return const [];
      final b64 = url.substring(comma + 1);
      try {
        return base64Decode(b64);
      } catch (_) {
        return const [];
      }
    }
    final uri = Uri.tryParse(url);
    if (uri == null) return const [];
    final finalUri = uri.hasScheme ? uri : (Uri.parse('https://pay.blyfw.cn').resolve(url));
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      try {
        final req = await client.getUrl(finalUri);
        req.headers.set(
          HttpHeaders.userAgentHeader,
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36',
        );
        req.headers.set(HttpHeaders.acceptHeader, 'image/*');
        final resp = await req.close();
        if (resp.statusCode != 200) return const [];
        final b = await resp.fold<List<int>>([], (list, chunk) => list..addAll(chunk));
        return b;
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg2,
      appBar: AppBar(
        title: Text('${widget.payName}扫码支付'),
        backgroundColor: Colors.white,
        elevation: 0.5,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withOpacity(0.06),
                        blurRadius: 16, offset: const Offset(0, 4)),
                  ],
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _payIcon(),
                          color: _accent,
                          size: 20,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${widget.payName}扫码支付',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      widget.money.startsWith('¥')
                          ? widget.money
                          : '¥${widget.money}',
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.bold,
                        color: _accent,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text('请用手机扫码完成支付',
                        style: TextStyle(
                            fontSize: 13, color: AppColors.textLight)),
                    const SizedBox(height: 20),
                    // 二维码
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.border),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: _buildQr(),
                    ),
                    const SizedBox(height: 14),
                    // 保存二维码（存入相册，供支付宝/微信 App 扫一扫）
                    SizedBox(
                      width: 200,
                      height: 40,
                      child: OutlinedButton.icon(
                        onPressed: _saving ? null : _saveQr,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _accent,
                          side: BorderSide(color: _accent),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                        icon: _saving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.download, size: 18),
                        label: Text(_saving ? '保存中…' : '保存二维码'),
                      ),
                    ),
                    const SizedBox(height: 18),
                    // 订单号
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.pageBg2,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Text('订单号：',
                              style: TextStyle(
                                  fontSize: 12, color: AppColors.textLight)),
                          Expanded(
                            child: Text(
                              widget.orderNo,
                              style: const TextStyle(
                                  fontSize: 12, color: AppColors.textMain),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '支付成功后平台将自动到账，无需重复操作。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12, color: AppColors.warning, height: 1.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const Text('正在检测支付结果…',
                  style: TextStyle(fontSize: 13, color: AppColors.textLight)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQr() {
    if (widget.qrImageUrl.isEmpty) {
      return Container(
        width: 220,
        height: 220,
        alignment: Alignment.center,
        child: const Text('二维码加载失败',
            style: TextStyle(color: AppColors.textLight, fontSize: 13)),
      );
    }
    final url = widget.qrImageUrl;
    // data:image 内联二维码：直接用 Image.memory
    if (url.startsWith('data:image')) {
      final comma = url.indexOf(',');
      Uint8List? mem;
      if (comma > 0) {
        try {
          mem = base64Decode(url.substring(comma + 1));
        } catch (_) {}
      }
      if (mem == null || mem.isEmpty) {
        return Container(
          width: 220,
          height: 220,
          alignment: Alignment.center,
          child: const Text('二维码加载失败',
              style: TextStyle(color: AppColors.textLight, fontSize: 13)),
        );
      }
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.memory(mem, width: 220, height: 220, fit: BoxFit.contain),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        url,
        width: 220,
        height: 220,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        loadingBuilder: (c, child, p) {
          if (p == null) return child;
          return Container(
            width: 220,
            height: 220,
            alignment: Alignment.center,
            child: const CircularProgressIndicator(strokeWidth: 2),
          );
        },
        errorBuilder: (c, e, s) => Container(
          width: 220,
          height: 220,
          alignment: Alignment.center,
          child: const Text('二维码加载失败',
              style: TextStyle(color: AppColors.textLight, fontSize: 13)),
        ),
      ),
    );
  }

  IconData _payIcon() {
    final t = (widget.payType ?? '').toLowerCase();
    if (t == 'wxpay') return Icons.wechat;
    if (t == 'alipay') return Icons.account_balance_wallet_outlined;
    return Icons.qr_code;
  }
}

/// 从易支付 submit.php 返回 URL 解析订单号 out_trade_no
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

/// 实际支付跳转目标域名（易支付），与 AppConstants 无关
const String epayBase = 'https://pay.blyfw.cn';