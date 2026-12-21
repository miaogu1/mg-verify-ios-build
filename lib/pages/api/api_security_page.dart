import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/system.dart';
import '../../widgets/glass.dart';
import '../../widgets/info_card.dart';

/// 接口安全配置页（路由 '/apiSecurity'，arguments {'appId': ...}）
/// 展示当前应用的加密配置，并提供 DH / SM2 密钥生成能力，
/// 生成结果（公钥/私钥等）在此展示。
class ApiSecurityPage extends StatefulWidget {
  const ApiSecurityPage({super.key});

  @override
  State<ApiSecurityPage> createState() => _ApiSecurityPageState();
}

class _ApiSecurityPageState extends State<ApiSecurityPage> {
  String _appId = '';
  bool _didInit = false;

  bool _loading = false;
  bool _generatingDh = false;
  bool _generatingSm2 = false;

  // 当前加密配置
  Map<String, dynamic> _config = {};
  // 生成的密钥结果
  Map<String, dynamic> _dhKey = {};
  Map<String, dynamic> _sm2Key = {};

  // 加密方式字典（与 security_config_page 保持一致）
  static const _encryptTypes = <Map<String, dynamic>>[
    {'v': 0, 't': '不加密'},
    {'v': 1, 't': 'AES对称加密'},
    {'v': 2, 't': 'DES对称加密'},
    {'v': 3, 't': 'RC4对称加密'},
    {'v': 4, 't': 'RSA非对称加密'},
    {'v': 5, 't': 'SM4对称加密'},
    {'v': 7, 't': 'DH密钥交换加密'},
    {'v': 8, 't': '自定义加密'},
  ];

  String _encryptLabel(dynamic v) {
    final value = int.tryParse(v?.toString() ?? '0') ?? 0;
    for (final e in _encryptTypes) {
      if (e['v'] == value) return e['t'] as String;
    }
    return '不加密';
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInit) return;
    _didInit = true;
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final app = args?['app'];
    if (app is Map) {
      final map = app.cast<String, dynamic>();
      _appId = (map['id'] ?? map['appId'] ?? '').toString();
    } else {
      _appId = (args?['appId'] ?? '').toString();
    }
    _loadConfig();
  }

  String _str(dynamic v) => v?.toString() ?? '';

  /// 加载当前加密配置
  Future<void> _loadConfig() async {
    if (_appId.isEmpty) return;
    setState(() => _loading = true);
    try {
      final res = await Api.getEncryptionConfig(_appId);
      final data = res['data'];
      if (data is Map) {
        setState(() {
          _config = data.cast<String, dynamic>();
        });
      }
    } catch (_) {
      // 加载失败保留空配置
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 生成 DH 密钥对
  Future<void> _genDh() async {
    if (_generatingDh) return;
    setState(() => _generatingDh = true);
    try {
      final res = await Api.genDhKey();
      final data = res['data'];
      if (data is Map) {
        setState(() {
          _dhKey = data.cast<String, dynamic>();
        });
        showToast('DH密钥对生成成功', success: true);
      } else {
        showToast(res['msg']?.toString() ?? 'DH密钥生成失败');
      }
    } catch (_) {
      showToast('DH密钥生成失败，请重试');
    } finally {
      if (mounted) setState(() => _generatingDh = false);
    }
  }

  /// 生成 SM2 密钥对
  Future<void> _genSm2() async {
    if (_generatingSm2) return;
    setState(() => _generatingSm2 = true);
    try {
      final res = await Api.genSm2Key();
      final data = res['data'];
      if (data is Map) {
        setState(() {
          _sm2Key = data.cast<String, dynamic>();
        });
        showToast('SM2密钥对生成成功', success: true);
      } else {
        showToast(res['msg']?.toString() ?? 'SM2密钥生成失败');
      }
    } catch (_) {
      showToast('SM2密钥生成失败，请重试');
    } finally {
      if (mounted) setState(() => _generatingSm2 = false);
    }
  }

  Future<void> _copy(String text) async {
    if (text.isEmpty) return;
    await System.copyToClipboard(text);
    showToast('已复制', success: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('接口安全配置'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _buildConfigCard(),
                const SizedBox(height: 14),
                _buildKeyGenerateCard(),
                const SizedBox(height: 14),
                _buildSecurityNote(),
                const SizedBox(height: 20),
              ],
            ),
          ),
          if (_loading)
            Positioned.fill(
              child: ColoredBox(
                color: const Color(0x33000000),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 当前加密配置卡片
  Widget _buildConfigCard() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Center(
            child: Text(
              '当前加密配置',
              style: TextStyle(
                fontSize: 15,
                color: AppColors.textMain,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 16),
          _configRow('应用ID', _appId),
          _configRow('加密方式', _encryptLabel(_config['encryptType'])),
          _configRow('签名方式', _signLabel(_config['signType'])),
          _configRow('请求加密', _reqLabel(_config['reqType'])),
          _configRow('响应加密', _resLabel(_config['resType'])),
          _configRow('加密编码', _encodeLabel(_config['encodeType'])),
          _configRow('随机数防劫持', _safeLabel(_config['safeCode'])),
          if (_config.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                '当前暂无加密配置数据',
                style: TextStyle(fontSize: 13, color: AppColors.textLight),
              ),
            ),
        ],
      ),
    );
  }

  /// 密钥生成卡片
  Widget _buildKeyGenerateCard() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '密钥生成',
            style: TextStyle(
              fontSize: 15,
              color: AppColors.textMain,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            '生成 DH / SM2 密钥对，结果将在此展示，可一键复制',
            style: TextStyle(fontSize: 12, color: AppColors.textLight),
          ),
          const SizedBox(height: 14),
          // DH
          Row(
            children: [
              Expanded(
                child: _genButton(
                  text: _generatingDh ? '生成中...' : '生成DH密钥',
                  onTap: _genDh,
                  enabled: !_generatingDh,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _genButton(
                  text: _generatingSm2 ? '生成中...' : '生成SM2密钥',
                  onTap: _genSm2,
                  enabled: !_generatingSm2,
                  secondary: true,
                ),
              ),
            ],
          ),
          if (_dhKey.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('DH密钥对',
                style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSub,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            _keyResult('DH公钥', _keyField(_dhKey, 'publicKey', 'public')),
            _keyResult('DH私钥', _keyField(_dhKey, 'privateKey', 'private')),
            if (_modeValue(_dhKey).isNotEmpty)
              _keyResult('加密模式', _modeValue(_dhKey), noCopy: true),
          ],
          if (_sm2Key.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('SM2密钥对',
                style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSub,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            _keyResult('SM2公钥', _keyField(_sm2Key, 'publicKey', 'public')),
            _keyResult('SM2私钥', _keyField(_sm2Key, 'privateKey', 'private')),
          ],
          if (_dhKey.isEmpty && _sm2Key.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                '尚未生成密钥，点击上方按钮生成',
                style: TextStyle(fontSize: 12, color: AppColors.textLight),
              ),
            ),
        ],
      ),
    );
  }

  /// 接口安全说明卡片
  Widget _buildSecurityNote() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '接口安全说明',
            style: TextStyle(
              fontSize: 15,
              color: AppColors.textMain,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          _noteLine('1. DH 密钥交换：客户端与服务端通过 DH 算法在不安全的通道上协商出共享密钥，用于后续对称加密通信。'),
          _noteLine('2. SM2 非对称加密：国密算法，公钥加密、私钥解密，私钥由服务端保管，安全性更高。'),
          _noteLine('3. 生成的密钥对请妥善保存，服务器端密钥请勿泄露，建议定期更换。'),
          _noteLine('4. 启用加密后，调用接口需按对应加密方式对请求参数进行加密处理。'),
          _noteLine('5. 签名方式用于防止请求参数被篡改，签名字段会附带在请求中校验。'),
        ],
      ),
    );
  }

  // ==================== 辅助 ====================

  String _keyField(Map<String, dynamic> map, String key, String alt) {
    final v = _str(map[key]);
    if (v.isNotEmpty) return v;
    for (final k in map.keys) {
      final lower = k.toLowerCase();
      if (lower.contains(key.toLowerCase()) || lower.contains(alt)) {
        return _str(map[k]);
      }
    }
    return '';
  }

  String _modeValue(Map<String, dynamic> map) {
    final mode = map['mode'];
    if (mode is Map) return _str(mode['type'] ?? mode['algorithm']);
    return _str(mode);
  }

  String _signLabel(dynamic v) {
    const list = ['不签名', 'MD5', 'SHA1', 'SHA256'];
    final value = int.tryParse(v?.toString() ?? '0') ?? 0;
    if (value >= 0 && value < list.length) return list[value];
    return '不签名';
  }

  String _reqLabel(dynamic v) {
    const list = ['不加密', '仅加密参数值', '全部加密'];
    final value = int.tryParse(v?.toString() ?? '0') ?? 0;
    if (value >= 0 && value < list.length) return list[value];
    return '不加密';
  }

  String _resLabel(dynamic v) {
    const list = ['不加密', '全部加密'];
    final value = int.tryParse(v?.toString() ?? '0') ?? 0;
    if (value >= 0 && value < list.length) return list[value];
    return '不加密';
  }

  String _encodeLabel(dynamic v) {
    final value = int.tryParse(v?.toString() ?? '1') ?? 1;
    return value == 1 ? '16进制编码' : 'Base64编码';
  }

  String _safeLabel(dynamic v) {
    final value = int.tryParse(v?.toString() ?? '0') ?? 0;
    return value == 1 ? '开' : '关';
  }

  Widget _configRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.textSub,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.textMain,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _genButton({
    required String text,
    required VoidCallback onTap,
    required bool enabled,
    bool secondary = false,
  }) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: secondary
              ? AppColors.vipGradient
              : AppColors.primaryGradient,
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: (secondary ? AppColors.vipStart : AppColors.primary)
                  .withOpacity(0.3),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _keyResult(String label, String value, {bool noCopy = false}) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(label,
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textLight)),
              if (!noCopy)
                TextButton.icon(
                  onPressed: () => _copy(value),
                  icon: const Icon(Icons.copy, size: 14),
                  label: const Text('复制',
                      style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ],
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8F9FA),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.borderLight),
            ),
            child: SelectableText(
              value,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSub,
                fontFamily: 'monospace',
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _noteLine(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          color: AppColors.textSub,
          height: 1.5,
        ),
      ),
    );
  }
}