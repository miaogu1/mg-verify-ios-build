import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/info_card.dart';
import '../../widgets/glass.dart';

/// 接口安全页（对应 uni-app 的 securityConfig.vue，加密配置）
class SecurityConfigPage extends StatefulWidget {
  const SecurityConfigPage({super.key});

  @override
  State<SecurityConfigPage> createState() => _SecurityConfigPageState();
}

class _SecurityConfigPageState extends State<SecurityConfigPage> {
  String _appId = '';

  bool _loading = false;
  bool _saving = false;

  // 加密方式（后端 /interface/config 真实值：0-5、7 DH、8 自定义；6=SM2 已按需求移除）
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

  /// 按后端值取加密方式文案，未知值回退「不加密」
  String _encryptLabel(int value) {
    for (final e in _encryptTypes) {
      if (e['v'] == value) return e['t'] as String;
    }
    return '不加密';
  }
  static const _encodeTypeList = ['16进制编码', 'Base64编码'];
  static const _requestTypeList = ['不加密', '仅加密参数值', '全部加密'];
  static const _responseTypeList = ['不加密', '全部加密'];
  static const _signTypeList = ['不签名', 'MD5', 'SHA1', 'SHA256'];
  static const _signCalcTypeList = ['方式一', '方式二'];
  static const _randomProtectList = ['关', '开'];
  static const _aesModeList = [
    'AES/ECB/PKCS5Padding',
    'AES/CTS/PKCS5Padding',
    'AES/CBC/PKCS5Padding',
    'AES/CBC/ZeroPadding',
  ];

  // 自定义加密脚本类型（后端 custom.type：js/java/php/python/go 等均可，默认 js）
  static const _customTypeList = [
    'js',
    'javascript',
    'java',
    'php',
    'python',
    'go',
    'lua',
    'c#',
    'groovy',
  ];

  // 加密配置数据
  Map<String, dynamic> _config = {
    'appId': 0,
    'encryptType': 0,
    'encodeType': 1,
    'reqType': 0,
    'resType': 0,
    'safeCode': 0,
    'signType': 0,
    'signTimeSub': 0,
    'signRule': 0,
    'encryptKey': '',
  };

  // 密钥数据
  Map<String, dynamic> _cryptKey = {
    'aes': '',
    'aesMode': {'mode': 0, 'iv': ''},
    'rc4': '',
    'des': '',
    'sm4': '',
    'rsa': {'publicKey': '', 'privateKey': ''},
    'sm2': {'publicKey': '', 'privateKey': ''},
    'dh': {'publicKey': '', 'privateKey': '', 'mode': 'AES'},
    'custom': {'type': 'js', 'encrypt': '', 'decrypt': ''},
  };

  // 文本控制器
  final _aesCtrl = TextEditingController();
  final _aesIvCtrl = TextEditingController();
  final _desCtrl = TextEditingController();
  final _rc4Ctrl = TextEditingController();
  final _sm4Ctrl = TextEditingController();
  final _rsaPublicCtrl = TextEditingController();
  final _rsaPrivateCtrl = TextEditingController();
  final _dhPublicCtrl = TextEditingController();
  final _dhPrivateCtrl = TextEditingController();
  final _customEncryptCtrl = TextEditingController();
  final _customDecryptCtrl = TextEditingController();
  final _signTimeSubCtrl = TextEditingController();

  /// 自定义加密脚本类型（默认 js）
  String _customType = 'js';

  bool _didInit = false;

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 首次依赖就绪再解析路由参数并加载：initState 中调用 ModalRoute.of
    // 依赖外部 InheritedWidget，时序不安全，易在部分应用/场景下崩溃黑屏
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
    _config['appId'] = _appId;
    _loadConfig();
  }

  @override
  void dispose() {
    _aesCtrl.dispose();
    _aesIvCtrl.dispose();
    _desCtrl.dispose();
    _rc4Ctrl.dispose();
    _sm4Ctrl.dispose();
    _rsaPublicCtrl.dispose();
    _rsaPrivateCtrl.dispose();
    _dhPublicCtrl.dispose();
    _dhPrivateCtrl.dispose();
    _customEncryptCtrl.dispose();
    _customDecryptCtrl.dispose();
    _signTimeSubCtrl.dispose();
    super.dispose();
  }

  int _intVal(dynamic value, [int fallback = 0]) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  String _strVal(dynamic value) => value?.toString() ?? '';

  /// 安全取列表下标：后端返回的配置值可能越界，夹取到合法范围，
  /// 避免数组越界 [RangeError] 导致页面崩溃黑屏
  int _safeIdx(int index, int length) {
    if (length <= 0) return 0;
    return index.clamp(0, length - 1).toInt();
  }

  /// 加载加密配置
  Future<void> _loadConfig() async {
    if (_appId.isEmpty) return;
    setState(() => _loading = true);
    try {
      final res = await Api.getEncryptionConfig(_appId);
      final data = res['data'];
      if (data is Map) {
        final map = data.cast<String, dynamic>();
        setState(() {
          _config = {..._config, ...map};
          _config['appId'] = _appId;
          // 解析密钥
          final encryptKey = _strVal(map['encryptKey']);
          if (encryptKey.isNotEmpty) {
            try {
              final parsed = _decodeJson(encryptKey);
              if (parsed is Map) {
                final pk = parsed.cast<String, dynamic>();
                _cryptKey = {
                  ..._cryptKey,
                  ...pk,
                  'aesMode': {
                    ...(_cryptKey['aesMode'] as Map),
                    ...((pk['aesMode'] as Map?) ?? {}),
                  },
                  'rsa': {
                    ...(_cryptKey['rsa'] as Map),
                    ...((pk['rsa'] as Map?) ?? {}),
                  },
                  'sm2': {
                    ...(_cryptKey['sm2'] as Map),
                    ...((pk['sm2'] as Map?) ?? {}),
                  },
                  'dh': {
                    ...(_cryptKey['dh'] as Map),
                    ...((pk['dh'] as Map?) ?? {}),
                  },
                  'custom': {
                    ...((_cryptKey['custom'] is Map)
                        ? (_cryptKey['custom'] as Map)
                        : const <String, dynamic>{}),
                    ...((pk['custom'] is Map)
                        ? (pk['custom'] as Map)
                        : const <String, dynamic>{}),
                  },
                };
              }
            } catch (_) {}
          }
          _syncControllers();
        });
      }
    } catch (_) {
      // 加载失败使用默认值
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ==================== DH 密钥本地生成 ====================
  // 后端没有 DH 密钥生成接口（已实测仅有 /interface/rsa-key），
  // 此处按后端存储所需的 SPKI/PKCS8 DER 格式在本地生成并随机化。
  // 参数采用 RFC 3526 2048 位 MODP 群（generator=2），与后端当前 DH 配置同源。
  static final BigInt _dhG = BigInt.two;
  static final BigInt _dhP = BigInt.parse(
    'ffffffffffffffffc90fdaa22168c234c4c6628b80dc1cd129024e088a67cc74020bbea63b139b22514a0'
    '8798e3404ddef9519b3cd3a431b302b0a6df25f14374fe1356d6d51c245e485b576625e7ec6f44c42e9a6'
    '37ed6b0bff5cb6f406b7edee386bfb5a899fa5ae9f24117c4b1fe649286651ece45b3dc2007cb8a163bf0'
    '598da48361c55d39a69163fa8fd24cf5f83655d23dca3ad961c62f356208552bb9ed529077096966d670c3'
    '54e4abc9804f1746c08ca18217c32905e462e36ce3be39e772c180e86039b2783a2ec07a28fb5c55df06f'
    '4c52c9de2bcbf6955817183995497cea956ae515d2261898fa051015728e5a8aacaa68ffffffffffffffff',
    radix: 16,
  );

  // OID 1.2.840.113549.1.3.1 (dhKeyAgreement) 的 DER 编码
  static const List<int> _dhOid = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x03, 0x01];

  List<int> _derLength(int n) {
    if (n < 128) return [n];
    final b = <int>[];
    while (n > 0) {
      b.insert(0, n & 0xff);
      n >>= 8;
    }
    return [0x80 | b.length, ...b];
  }

  List<int> _derTlv(int tag, List<int> content) =>
      [tag, ..._derLength(content.length), ...content];

  List<int> _bigIntToMinimalBytes(BigInt v) {
    var hex = v.toRadixString(16);
    if (hex.length.isOdd) hex = '0$hex';
    final bytes = <int>[];
    for (var i = 0; i < hex.length; i += 2) {
      bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    return bytes;
  }

  List<int> _intDer(BigInt v) {
    if (v == BigInt.zero) return [0x02, 0x01, 0x00];
    var bl = _bigIntToMinimalBytes(v);
    if (bl.first & 0x80 != 0) bl = [0, ...bl];
    return _derTlv(0x02, bl);
  }

  String _bytesToHex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  /// DH 算法标识：OID + DH 参数（p, g）
  List<int> _dhAlgId() {
    final oid = _derTlv(0x06, _dhOid);
    final params = _derTlv(0x30, [..._intDer(_dhP), ..._intDer(_dhG)]);
    return _derTlv(0x30, [...oid, ...params]);
  }

  /// 本地生成 DH 密钥对，返回 { public, private }（SPKI / PKCS8 ASN.1 DER 十六进制）
  Map<String, String> _generateLocalDhPair() {
    final rng = Random.secure();
    final bytes = List<int>.generate(64, (_) => rng.nextInt(256));
    var x = BigInt.zero;
    for (final b in bytes) {
      x = (x << 8) | BigInt.from(b);
    }
    // 私钥 x 需在 [1, p-2] 内，非零
    x = (x & (_dhP - BigInt.one));
    if (x == BigInt.zero || x >= _dhP - BigInt.one) x = BigInt.one;
    final y = _dhG.modPow(x, _dhP);

    final algId = _dhAlgId();
    // 公钥 SPKI：SEQUENCE{ SEQUENCE{OID, params}, BITSTRING(INTEGER y) }
    final bitString = _derTlv(0x03, [0, ..._intDer(y)]);
    final publicDer = _derTlv(0x30, [...algId, ...bitString]);
    // 私钥 PKCS8：SEQUENCE{ INTEGER 0, SEQUENCE{OID, params}, OCTETSTRING(INTEGER x) }
    final ver = _intDer(BigInt.zero);
    final octet = _derTlv(0x04, _intDer(x));
    final privateDer = _derTlv(0x30, [...ver, ...algId, ...octet]);

    return {'public': _bytesToHex(publicDer), 'private': _bytesToHex(privateDer)};
  }

  bool _buildingDh = false;

  /// 生成 DH 密钥对
  void _generateDhKeys() {
    if (_buildingDh) return;
    setState(() => _buildingDh = true);
    try {
      final pair = _generateLocalDhPair();
      setState(() {
        _cryptKey['dh'] = {
          'publicKey': pair['public']!,
          'privateKey': pair['private']!,
          'mode': 'AES',
        };
        _dhPublicCtrl.text = pair['public']!;
        _dhPrivateCtrl.text = pair['private']!;
      });
      showToast('DH密钥对生成成功', success: true);
    } catch (_) {
      showToast('生成失败，请重试');
    } finally {
      if (mounted) setState(() => _buildingDh = false);
    }
  }

  dynamic _decodeJson(String source) {
    // 优先使用标准 JSON 解析（健壮、支持转义/嵌套/长串），
    // 非标准格式时回退到手写解析器，保证不抛异常
    try {
      return jsonDecode(source);
    } catch (_) {}
    try {
      return _jsonDecode(source);
    } catch (_) {
      return null;
    }
  }

  dynamic _jsonDecode(String source) {
    // 简单 JSON 解码（避免额外依赖）
    final s = source.trim();
    if (s.startsWith('{')) {
      final map = <String, dynamic>{};
      final inner = s.substring(1, s.length - 1);
      final parts = _splitJson(inner);
      for (final part in parts) {
        final idx = part.indexOf(':');
        if (idx <= 0) continue;
        final key = part.substring(0, idx).trim().replaceAll('"', '');
        final value = part.substring(idx + 1).trim();
        map[key] = _parseJsonValue(value);
      }
      return map;
    }
    if (s.startsWith('[')) {
      final inner = s.substring(1, s.length - 1);
      return _splitJson(inner)
          .map((e) => _parseJsonValue(e.trim()))
          .toList();
    }
    return _parseJsonValue(s);
  }

  List<String> _splitJson(String source) {
    final result = <String>[];
    var depth = 0;
    var inString = false;
    var current = StringBuffer();
    for (var i = 0; i < source.length; i++) {
      final c = source[i];
      if (c == '"' && (i == 0 || source[i - 1] != '\\')) {
        inString = !inString;
      }
      if (!inString) {
        if (c == '{' || c == '[') depth++;
        if (c == '}' || c == ']') depth--;
        if (c == ',' && depth == 0) {
          result.add(current.toString());
          current = StringBuffer();
          continue;
        }
      }
      current.write(c);
    }
    if (current.isNotEmpty) result.add(current.toString());
    return result;
  }

  dynamic _parseJsonValue(String value) {
    final v = value.trim();
    if (v == 'null') return null;
    if (v == 'true') return true;
    if (v == 'false') return false;
    if (v.startsWith('"')) return v.substring(1, v.length - 1);
    if (v.startsWith('{')) return _jsonDecode(v);
    if (v.startsWith('[')) return _jsonDecode(v);
    return int.tryParse(v) ?? double.tryParse(v) ?? v;
  }

  /// 同步控制器
  void _syncControllers() {
    final aesMode = (_cryptKey['aesMode'] as Map?) ?? {};
    final rsa = (_cryptKey['rsa'] as Map?) ?? {};
    final dh = (_cryptKey['dh'] as Map?) ?? {};
    final custom = (_cryptKey['custom'] is Map)
        ? (_cryptKey['custom'] as Map)
        : const <String, dynamic>{};
    _aesCtrl.text = _strVal(_cryptKey['aes']);
    _aesIvCtrl.text = _strVal(aesMode['iv']);
    _desCtrl.text = _strVal(_cryptKey['des']);
    _rc4Ctrl.text = _strVal(_cryptKey['rc4']);
    _sm4Ctrl.text = _strVal(_cryptKey['sm4']);
    _rsaPublicCtrl.text = _strVal(rsa['publicKey']);
    _rsaPrivateCtrl.text = _strVal(rsa['privateKey']);
    _dhPublicCtrl.text = _strVal(dh['publicKey']);
    _dhPrivateCtrl.text = _strVal(dh['privateKey']);
    _customType = _strVal(custom['type']).isEmpty ? 'js' : _strVal(custom['type']);
    _customEncryptCtrl.text = _strVal(custom['encrypt']);
    _customDecryptCtrl.text = _strVal(custom['decrypt']);
    _signTimeSubCtrl.text = _config['signTimeSub']?.toString() ?? '0';
  }

  /// 生成随机字符串
  String _randomString(int length) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final rng = Random();
    return List.generate(length, (_) => chars[rng.nextInt(chars.length)])
        .join();
  }

  /// 生成 RSA 密钥对
  Future<void> _generateRsaKeys() async {
    setState(() => _loading = true);
    try {
      final res = await Api.generateRsaKeys();
      final data = res['data'];
      if (data is Map) {
        final map = data.cast<String, dynamic>();
        String? privateKey;
        String? publicKey;
        // 兼容多种字段名
        privateKey = _strVal(map['private'] ?? map['privateKey'] ?? map['PrivateKey'] ?? map['priv']);
        publicKey = _strVal(map['public'] ?? map['publicKey'] ?? map['PublicKey'] ?? map['pub']);
        if (privateKey.isEmpty && publicKey.isEmpty) {
          for (final key in map.keys) {
            final lower = key.toLowerCase();
            if (lower.contains('private') || lower.contains('priv')) {
              privateKey = _strVal(map[key]);
            } else if (lower.contains('public') || lower.contains('pub')) {
              publicKey = _strVal(map[key]);
            }
          }
        }
        setState(() {
          _cryptKey['rsa'] = {
            'publicKey': publicKey ?? '',
            'privateKey': privateKey ?? '',
          };
          _rsaPublicCtrl.text = publicKey ?? '';
          _rsaPrivateCtrl.text = privateKey ?? '';
        });
        showToast('RSA密钥对生成成功', success: true);
      }
    } catch (_) {
      showToast('生成失败，请重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 保存加密配置
  Future<void> _saveConfig() async {
    if (_appId.isEmpty) {
      showToast('应用ID不能为空');
      return;
    }
    // 收集密钥
    final aesMode = Map<String, dynamic>.from(
        (_cryptKey['aesMode'] as Map?) ?? {});
    aesMode['iv'] = _aesIvCtrl.text;
    _cryptKey['aes'] = _aesCtrl.text;
    _cryptKey['des'] = _desCtrl.text;
    _cryptKey['rc4'] = _rc4Ctrl.text;
    _cryptKey['sm4'] = _sm4Ctrl.text;
    _cryptKey['aesMode'] = aesMode;
    _cryptKey['rsa'] = {
      'publicKey': _rsaPublicCtrl.text,
      'privateKey': _rsaPrivateCtrl.text,
    };
    _cryptKey['dh'] = {
      'publicKey': _dhPublicCtrl.text,
      'privateKey': _dhPrivateCtrl.text,
      'mode': _strVal(((_cryptKey['dh'] is Map) ? (_cryptKey['dh'] as Map) : const <String, dynamic>{})['mode']).isEmpty
          ? 'AES'
          : _strVal(((_cryptKey['dh'] is Map) ? (_cryptKey['dh'] as Map) : const <String, dynamic>{})['mode']),
    };
    _cryptKey['custom'] = {
      'type': _customType,
      'encrypt': _customEncryptCtrl.text,
      'decrypt': _customDecryptCtrl.text,
    };
    _config['signTimeSub'] = int.tryParse(_signTimeSubCtrl.text) ?? 0;
    _config['encryptKey'] = _encodeJson(_cryptKey);

    setState(() => _saving = true);
    try {
      final res = await Api.saveEncryptionConfig(_config);
      if (res['code'] == 1) {
        showToast('保存成功', success: true);
      }
    } catch (_) {
      showToast('保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _encodeJson(Map<String, dynamic> map) {
    final buffer = StringBuffer('{');
    var first = true;
    map.forEach((key, value) {
      if (!first) buffer.write(',');
      first = false;
      buffer.write('"$key":${_encodeValue(value)}');
    });
    buffer.write('}');
    return buffer.toString();
  }

  String _encodeValue(dynamic value) {
    if (value is Map) return _encodeJson(value.cast<String, dynamic>());
    if (value is String) return '"$value"';
    if (value is bool) return value ? 'true' : 'false';
    if (value == null) return 'null';
    return value.toString();
  }

  bool get _showEncryptType => _intVal(_config['encryptType']) != 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('接口安全'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _buildEncryptCard(),
                if (_showEncryptType) ...[
                  const SizedBox(height: 14),
                  _buildKeyCard(),
                ],
                const SizedBox(height: 14),
                _buildSignCard(),
                const SizedBox(height: 24),
                _buildActionButton(
                  text: '保存配置',
                  onTap: _saveConfig,
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
          if (_loading || _saving)
            Positioned.fill(
              child: ColoredBox(
                color: Color(0x33000000),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 加密算法配置卡片
  Widget _buildEncryptCard() {
    final encryptType = _intVal(_config['encryptType']);
    return InfoCard(
      child: Column(
        children: [
          _buildPickerRow(
            label: '加密方式',
            value: _encryptLabel(encryptType),
            onTap: () => _showPickerDialog(
              '加密方式',
              _encryptTypes.map((e) => e['t'] as String).toList(),
              (index) =>
                  setState(() => _config['encryptType'] = _encryptTypes[index]['v']),
            ),
          ),
          if (_showEncryptType) ...[
            const Divider(height: 24, color: AppColors.borderLight),
            _buildPickerRow(
              label: '加密编码方式',
              value: _encodeTypeList[_safeIdx(
                  _intVal(_config['encodeType'], 1) - 1,
                  _encodeTypeList.length)],
              onTap: () => _showPickerDialog(
                '加密编码方式',
                _encodeTypeList,
                (index) => setState(() => _config['encodeType'] = index + 1),
              ),
            ),
            const Divider(height: 24, color: AppColors.borderLight),
            _buildPickerRow(
              label: '请求加密方式',
              value: _requestTypeList[
                  _safeIdx(_intVal(_config['reqType']), _requestTypeList.length)],
              onTap: () => _showPickerDialog(
                '请求加密方式',
                _requestTypeList,
                (index) => setState(() => _config['reqType'] = index),
              ),
            ),
            const Divider(height: 24, color: AppColors.borderLight),
            _buildPickerRow(
              label: '响应加密方式',
              value: _responseTypeList[_safeIdx(
                  _intVal(_config['resType']), _responseTypeList.length)],
              onTap: () => _showPickerDialog(
                '响应加密方式',
                _responseTypeList,
                (index) => setState(() => _config['resType'] = index),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 加密秘钥配置卡片
  Widget _buildKeyCard() {
    final encryptType = _intVal(_config['encryptType']);
    final aesMode = (_cryptKey['aesMode'] as Map?) ?? {};
    final aesModeIndex = _intVal(aesMode['mode']);
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              '加密秘钥配置 - ${_encryptLabel(encryptType)}',
              style: const TextStyle(
                fontSize: 15,
                color: AppColors.textMain,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (encryptType == 1) ...[
            _buildPickerRow(
              label: '加密模式',
              value: _aesModeList[_safeIdx(aesModeIndex, _aesModeList.length)],
              onTap: () => _showPickerDialog(
                '加密模式',
                _aesModeList,
                (index) => setState(() {
                  (_cryptKey['aesMode'] as Map)['mode'] = index;
                }),
              ),
            ),
            const SizedBox(height: 14),
            _buildKeyInput(
              label: 'AES密钥',
              controller: _aesCtrl,
              hint: '请输入AES对称加密密钥',
              onRandom: () => setState(() {
                _aesCtrl.text = _randomString(32);
              }),
            ),
            if (aesModeIndex != 0) ...[
              const SizedBox(height: 14),
              _buildKeyInput(
                label: '密钥偏移',
                controller: _aesIvCtrl,
                hint: '请输入加密密钥偏移',
              ),
            ],
          ],
          if (encryptType == 2) ...[
            _buildKeyInput(
              label: 'DES密钥',
              controller: _desCtrl,
              hint: '请输入DES对称加密密钥',
              onRandom: () => setState(() {
                _desCtrl.text = _randomString(8);
              }),
            ),
          ],
          if (encryptType == 3) ...[
            _buildKeyInput(
              label: 'RC4密钥',
              controller: _rc4Ctrl,
              hint: '请输入RC4对称加密密钥',
              onRandom: () => setState(() {
                _rc4Ctrl.text = _randomString(32);
              }),
            ),
          ],
          if (encryptType == 4) ...[
            _buildActionButton(
              text: '随机生成RSA密钥对',
              onTap: _generateRsaKeys,
            ),
            const SizedBox(height: 14),
            _buildKeyInput(
              label: '公钥',
              controller: _rsaPublicCtrl,
              hint: '请输入公钥',
            ),
            const SizedBox(height: 14),
            _buildKeyInput(
              label: '私钥',
              controller: _rsaPrivateCtrl,
              hint: '请输入私钥',
            ),
          ],
          if (encryptType == 5) ...[
            _buildKeyInput(
              label: 'SM4密钥',
              controller: _sm4Ctrl,
              hint: '请输入SM4对称加密密钥',
              onRandom: () => setState(() {
                _sm4Ctrl.text = _randomString(16);
              }),
            ),
          ],
          if (encryptType == 7) ...[
            _buildActionButton(
              text: _buildingDh ? '生成中...' : '随机生成DH密钥对',
              onTap: _generateDhKeys,
            ),
            const SizedBox(height: 14),
            _buildKeyInput(
              label: 'DH公钥',
              controller: _dhPublicCtrl,
              hint: '请输入DH公钥（密钥交换参数）',
            ),
            const SizedBox(height: 14),
            _buildKeyInput(
              label: 'DH私钥',
              controller: _dhPrivateCtrl,
              hint: '请输入DH私钥',
            ),
          ],
          if (encryptType == 8) ...[
            _buildPickerRow(
              label: '脚本类型',
              value: _customType,
              onTap: () => _showPickerDialog(
                '脚本类型',
                _customTypeList,
                (index) => setState(() => _customType = _customTypeList[index]),
              ),
            ),
            const SizedBox(height: 14),
            _buildScriptInput(
              label: '加密脚本',
              controller: _customEncryptCtrl,
              hint: '请输入自定义加密脚本，如：function encrypt(data, key){ ... return data; }',
            ),
            const SizedBox(height: 14),
            _buildScriptInput(
              label: '解密脚本',
              controller: _customDecryptCtrl,
              hint: '请输入自定义解密脚本，如：function decrypt(data, key){ ... return data; }',
            ),
          ],
        ],
      ),
    );
  }

  /// 签名算法配置卡片
  Widget _buildSignCard() {
    final signType = _intVal(_config['signType']);
    return InfoCard(
      child: Column(
        children: [
          _buildPickerRow(
            label: '签名方式',
            value: _signTypeList[_safeIdx(signType, _signTypeList.length)],
            onTap: () => _showPickerDialog(
              '签名方式',
              _signTypeList,
              (index) => setState(() => _config['signType'] = index),
            ),
          ),
          if (signType != 0) ...[
            const Divider(height: 24, color: AppColors.borderLight),
            _buildPickerRow(
              label: '签名计算规则',
              value: _signCalcTypeList[
                  _safeIdx(_intVal(_config['signRule']), _signCalcTypeList.length)],
              onTap: () => _showPickerDialog(
                '签名计算规则',
                _signCalcTypeList,
                (index) => setState(() => _config['signRule'] = index),
              ),
            ),
          ],
          const Divider(height: 24, color: AppColors.borderLight),
          Row(
            children: [
              const SizedBox(
                width: 160,
                child: Text(
                  '时间戳验证',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSub,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _signTimeSubCtrl,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: '请输入时间戳验证值',
                    hintStyle:
                        TextStyle(fontSize: 14, color: AppColors.textLight),
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 24, color: AppColors.borderLight),
          _buildPickerRow(
            label: '随机数防劫持',
            value: _randomProtectList[
                _safeIdx(_intVal(_config['safeCode']), _randomProtectList.length)],
            onTap: () => _showPickerDialog(
              '随机数防劫持',
              _randomProtectList,
              (index) => setState(() => _config['safeCode'] = index),
            ),
          ),
        ],
      ),
    );
  }

  /// 密钥输入框
  Widget _buildKeyInput({
    required String label,
    required TextEditingController controller,
    required String hint,
    VoidCallback? onRandom,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            color: AppColors.textSub,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                style: const TextStyle(
                    fontSize: 14, color: AppColors.textMain),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: const TextStyle(
                      fontSize: 13, color: AppColors.textLight),
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 12),
                ),
              ),
            ),
            if (onRandom != null) ...[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: onRandom,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.refresh,
                      color: Colors.white, size: 18),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  /// 自定义脚本多行编辑器（加密/解密脚本）
  Widget _buildScriptInput({
    required String label,
    required TextEditingController controller,
    required String hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            color: AppColors.textSub,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          maxLines: 6,
          minLines: 4,
          keyboardType: TextInputType.multiline,
          style: const TextStyle(
            fontSize: 13,
            color: AppColors.textMain,
            fontFamily: 'monospace',
            height: 1.4,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(
                fontSize: 12, color: AppColors.textLight),
            alignLabelWithHint: true,
            contentPadding: const EdgeInsets.symmetric(
                horizontal: 12, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.borderLight),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide:
                  const BorderSide(color: AppColors.borderLight),
            ),
          ),
        ),
      ],
    );
  }

  /// 信息行（选择）
  Widget _buildPickerRow({
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 130,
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
          child: GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.textMain,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right,
                    size: 20, color: AppColors.textLight),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 选择对话框
  Future<void> _showPickerDialog(
    String title,
    List<String> options,
    ValueChanged<int> onSelected,
  ) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        children: [
          for (var i = 0; i < options.length; i++)
            SimpleDialogOption(
              onPressed: () {
                onSelected(i);
                Navigator.of(ctx).pop();
              },
              child: Text(options[i]),
            ),
        ],
      ),
    );
  }

  /// 操作按钮
  Widget _buildActionButton({
    required String text,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: _saving ? null : onTap,
      child: Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: AppColors.primaryGradient,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withOpacity(0.3),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
