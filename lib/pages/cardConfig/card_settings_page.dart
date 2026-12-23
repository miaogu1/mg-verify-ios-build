import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import '../../widgets/generated_cards_dialog.dart';
import '../../widgets/info_card.dart';
import '../agent_portal/agent_price_cache.dart';

/// 卡密生成设置页（对应 uni-app 的 cardSettings.vue）
class CardSettingsPage extends StatefulWidget {
  const CardSettingsPage({super.key});

  @override
  State<CardSettingsPage> createState() => _CardSettingsPageState();
}

class _CardSettingsPageState extends State<CardSettingsPage> {
  String _appId = '';
  String _appName = '未知应用';
  int _appType = 0; // 0 单码应用, 1 会员应用
  bool _isAgent = false;
  bool _agentPriceLoaded = false;
  bool _registerEnabled = true;
  List<int> _enabledRechargeTypes = List<int>.generate(9, (i) => i);
  static const List<String> _rechargePriceKeys = [
    'moneyHour',
    'moneyDay',
    'moneyWeek',
    'moneyHalfMonth',
    'moneyMonth',
    'moneyQuarter',
    'moneyHalfYear',
    'moneyYear',
    'moneyAlways',
  ];

  bool _generating = false;
  bool _showResult = false;
  String _resultValue = '';

  // 表单数据
  int _keyComposition = 0; // 生成规则
  int _keyLength = 0; // 卡密长度
  int _keyPrefixStatus = 0; // 是否自定义前缀后缀
  int _keyType = 0; // 卡密类型（时长档位）
  int _cardCategory = 0; // 卡密总分类: 0 时长卡, 1 次数卡

  final _keyUnitCtrl = TextEditingController(text: '1'); // 卡密单位（面额）
  final _keyCountCtrl = TextEditingController(text: '1');
  final _keyMarkCtrl = TextEditingController();
  final _keyPrefixCtrl = TextEditingController();
  final _keySuffixCtrl = TextEditingController();

  static const _codeRules = ['纯数字', '大小写字母', '小写字母+数字', '大写字母+数字'];
  static const _customOptions = ['否', '是'];
  List<String> get _cardCategories =>
      _appType == 1 ? const ['充值卡', '注册卡'] : const ['时长卡', '次数卡'];
  bool get _isMember => _appType == 1;
  bool get _isMemberRegister => _isMember && _cardCategory == 1;
  bool get _isMemberRecharge => _isMember && _cardCategory == 0;
  bool get _isSingleCount => !_isMember && _cardCategory == 1;
  static const _codeLengths = ['16位', '32位'];
  static const _codeTypes = [
    '小时卡',
    '天卡',
    '周卡',
    '半月卡',
    '月卡',
    '季度卡',
    '半年卡',
    '年卡',
    '永久卡',
  ];

  @override
  void initState() {
    super.initState();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _isAgent = args?['agent'] == true;
    final app = args?['app'];
    if (app is Map) {
      final map = app.cast<String, dynamic>();
      _appId = (map['id'] ?? map['appId'] ?? '').toString();
      _appName = (map['name'] ?? map['appName'] ?? '未知应用').toString();
      _appType = (map['type'] ?? map['appType'] ?? 0) is int
          ? (map['type'] ?? map['appType'] ?? 0) as int
          : int.tryParse((map['type'] ?? map['appType'] ?? 0).toString()) ?? 0;
    } else {
      _appId = (args?['appId'] ?? '').toString();
      _appName = (args?['appName'] ?? '未知应用').toString();
      _appType = (args?['appType'] ?? 0) is int
          ? (args?['appType'] ?? 0) as int
          : int.tryParse((args?['appType'] ?? 0).toString()) ?? 0;
    }
    if (_isAgent) _appType = 1;
    final category = int.tryParse('${args?['category'] ?? 0}') ?? 0;
    _cardCategory = category.clamp(0, 1);
    if (_isAgent) _loadAgentPrices();
  }

  Future<void> _loadAgentPrices() async {
    try {
      final data = await Future.wait([
        AgentPriceCache.register(_appId),
        AgentPriceCache.recharge(_appId),
      ]);
      if (!mounted) return;
      final regData = data[0] ?? <String, dynamic>{};
      final recData = data[1] ?? <String, dynamic>{};
      final regPrice = double.tryParse(
              '${regData['money'] ?? regData['register'] ?? regData['price'] ?? 0}') ??
          0;
      final enabled = <int>[];
      for (var i = 0; i < _rechargePriceKeys.length; i++) {
        final p = double.tryParse('${recData[_rechargePriceKeys[i]] ?? 0}') ?? 0;
        if (p > 0) enabled.add(i);
      }
      setState(() {
        _agentPriceLoaded = true;
        _registerEnabled = regPrice > 0;
        _enabledRechargeTypes = enabled;
        if (_cardCategory == 0 && enabled.isEmpty && _registerEnabled) {
          _cardCategory = 1;
        } else if (_cardCategory == 1 && !_registerEnabled && enabled.isNotEmpty) {
          _cardCategory = 0;
        }
        if (_isMemberRecharge &&
            enabled.isNotEmpty &&
            !enabled.contains(_keyType)) {
          _keyType = enabled.first;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _agentPriceLoaded = true);
    }
  }

  Set<int> get _disabledCategoryIndices {
    if (!_isAgent || !_agentPriceLoaded) return const {};
    final disabled = <int>{};
    if (_enabledRechargeTypes.isEmpty) disabled.add(0);
    if (!_registerEnabled) disabled.add(1);
    return disabled;
  }

  Set<int> get _disabledTypeIndices {
    if (!_isAgent || !_agentPriceLoaded || !_isMemberRecharge) return const {};
    return {
      for (var i = 0; i < _codeTypes.length; i++)
        if (!_enabledRechargeTypes.contains(i)) i,
    };
  }

  @override
  void dispose() {
    _keyUnitCtrl.dispose();
    _keyCountCtrl.dispose();
    _keyMarkCtrl.dispose();
    _keyPrefixCtrl.dispose();
    _keySuffixCtrl.dispose();
    super.dispose();
  }

  /// 生成卡密
  Future<void> _handleSubmit() async {
    if (_isAgent && _agentPriceLoaded) {
      if (_isMemberRegister && !_registerEnabled) {
        showToast('注册码已禁售，无法生成');
        return;
      }
      if (_isMemberRecharge && !_enabledRechargeTypes.contains(_keyType)) {
        showToast('当前时长档位已禁售，无法生成');
        return;
      }
    }
    final keyCount = int.tryParse(_keyCountCtrl.text) ?? 0;
    if (keyCount <= 0) {
      showToast('请输入有效的生成数量');
      return;
    }
    final keyUnit = _keyUnitCtrl.text.trim();
    if (!_isMember && keyUnit.isEmpty) {
      showToast(_isSingleCount ? '请输入单码可使用次数' : '请输入卡密单位');
      return;
    }

    final formData = <String, dynamic>{
      'appId': _isAgent ? (int.tryParse(_appId) ?? _appId) : _appId,
      'keyComposition': _keyComposition,
      'keyCount': keyCount,
      'keyLength': _keyLength,
      'keyMark': _keyMarkCtrl.text.trim(),
      'keyPrefix': _keyPrefixCtrl.text.trim(),
      'keyPrefixStatus': _keyPrefixStatus,
      'keySuffix': _keySuffixCtrl.text.trim(),
    };
    if (_isMemberRegister) {
      // 注册码接口只保存编码规则/长度/数量/前缀后缀/备注，无卡密类型与绑定设备字段
      if (_isAgent) {
        formData['keyType'] = 0;
        formData['keyUnit'] = 1;
      }
    } else if (_isMemberRecharge) {
      // 会员充值码后端只存 keyType，不保存备注和单位倍率
      formData['keyUnit'] = 1;
      formData['keyType'] = _keyType;
      formData['keyMark'] = '';
    } else {
      formData['keyUnit'] = keyUnit;
      // 单码次数卡 keyType=9；单码时长卡 0..8
      formData['keyType'] = _isSingleCount ? 9 : _keyType;
    }

    setState(() => _generating = true);
    try {
      final res = _isAgent
          ? (_isMemberRegister
              ? await Api.agentRegisterCreate(formData)
              : await Api.agentRechargeCreate(formData))
          : _isMember
              ? (_isMemberRegister
                  ? await Api.generateVipRegisters(formData)
                  : await Api.generateVipCards(formData))
              : await Api.generateCards(formData);
      if (res['code'] == 1) {
        final data = res['data'];
        if (data is List) {
          final result = data.map((e) => e.toString()).join('\n');
          setState(() {
            _showResult = true;
            _resultValue = result;
          });
          // 生成硬配制卡密后直接弹窗展示 + 一键复制，比底部卡片更直观
          showToast(res['msg']?.toString() ?? '生成成功', success: true);
          showGeneratedCardsDialog(context, data);
        } else {
          showToast(res['msg']?.toString() ?? '生成成功', success: true);
        }
      }
    } on ApiException {
      // ApiClient 已弹出服务端真实失败原因（如余额不足/未设置价格/无权限）
    } catch (_) {
      showToast('生成失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  /// 复制结果
  Future<void> _handleCopy() async {
    if (_resultValue.isEmpty) {
      showToast('暂无卡密可复制');
      return;
    }
    await Clipboard.setData(ClipboardData(text: _resultValue));
    showToast('复制成功', success: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('生成卡密'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _buildAppInfoCard(),
                const SizedBox(height: 14),
                _buildFormCard(),
                if (_showResult) ...[
                  const SizedBox(height: 14),
                  _buildResultCard(),
                ],
                const SizedBox(height: 20),
              ],
            ),
          ),
          if (_generating)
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

  /// 应用信息卡片
  Widget _buildAppInfoCard() {
    return InfoCard(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              _appName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                color: AppColors.textMain,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              gradient: _appType == 0
                  ? AppColors.primaryGradient
                  : AppColors.vipGradient,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _appType == 0 ? '单码应用' : '会员应用',
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  /// 生成表单卡片
  Widget _buildFormCard() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '生成卡密',
            style: TextStyle(
              fontSize: 16,
              color: AppColors.textMain,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 20),
          _buildFormRow(
            label: '卡密类型',
            child: _buildPicker(
              value: _cardCategories[_cardCategory],
              onTap: () => _showPickerDialog(
                '卡密类型',
                _cardCategories,
                (index) => setState(() => _cardCategory = index),
                disabled: _disabledCategoryIndices,
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildFormRow(
            label: '生成规则',
            child: _buildPicker(
              value: _codeRules[_keyComposition],
              onTap: () => _showPickerDialog(
                '生成规则',
                _codeRules,
                (index) => setState(() => _keyComposition = index),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildFormRow(
            label: '是否自定义前缀后缀',
            child: _buildPicker(
              value: _customOptions[_keyPrefixStatus],
              onTap: () => _showPickerDialog(
                '是否自定义前缀后缀',
                _customOptions,
                (index) => setState(() => _keyPrefixStatus = index),
              ),
            ),
          ),
          if (_keyPrefixStatus == 1) ...[
            const SizedBox(height: 16),
            _buildFormRow(
              label: '前缀(最多5位)',
              child: TextField(
                controller: _keyPrefixCtrl,
                maxLength: 5,
                textAlign: TextAlign.right,
                decoration: _inputDecoration('请输入前缀'),
              ),
            ),
            const SizedBox(height: 16),
            _buildFormRow(
              label: '后缀(最多5位)',
              child: TextField(
                controller: _keySuffixCtrl,
                maxLength: 5,
                textAlign: TextAlign.right,
                decoration: _inputDecoration('请输入后缀'),
              ),
            ),
          ],
          const SizedBox(height: 16),
          _buildFormRow(
            label: '卡密长度',
            child: _buildPicker(
              value: _codeLengths[_keyLength],
              onTap: () => _showPickerDialog(
                '卡密长度',
                _codeLengths,
                (index) => setState(() => _keyLength = index),
              ),
            ),
          ),
          // 会员注册卡没有时长/面额选择；会员充值卡只选时长；单码卡保留单位+时长/次数
          if (!_isMemberRegister) ...[
            const SizedBox(height: 16),
            if (_isMemberRecharge)
              _buildFormRow(
                label: '时长档位',
                child: _buildPicker(
                  value: _codeTypes[_keyType],
                  onTap: () => _showPickerDialog(
                    '时长档位',
                    _codeTypes,
                    (index) => setState(() => _keyType = index),
                    disabled: _disabledTypeIndices,
                  ),
                ),
              )
            else
              _buildFormRow(
                label: _isSingleCount ? '单码可使用次数' : '卡密单位',
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _keyUnitCtrl,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.right,
                        decoration: _inputDecoration(_isSingleCount
                            ? '请输入可使用次数'
                            : '请输入卡密单位'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_isSingleCount)
                      const Expanded(
                        flex: 2,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '次数卡',
                            style: TextStyle(
                                fontSize: 14, color: AppColors.textSub),
                          ),
                        ),
                      )
                    else
                      Expanded(
                        flex: 2,
                        child: _buildPicker(
                          value: _codeTypes[_keyType],
                          onTap: () => _showPickerDialog(
                            '时长档位',
                            _codeTypes,
                            (index) => setState(() => _keyType = index),
                            disabled: _disabledTypeIndices,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 16),
          _buildFormRow(
            label: '生成数量',
            child: TextField(
              controller: _keyCountCtrl,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.right,
              decoration: _inputDecoration('请输入生成数量'),
            ),
          ),
          if (!_isMemberRecharge) ...[
            const SizedBox(height: 16),
            _buildFormRow(
              label: '卡密备注',
              child: TextField(
                controller: _keyMarkCtrl,
                maxLength: 32,
                textAlign: TextAlign.right,
                decoration: _inputDecoration('请输入备注'),
              ),
            ),
          ],
          const SizedBox(height: 24),
          GestureDetector(
            onTap: _generating ? null : _handleSubmit,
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
              child: const Text(
                '生成卡密',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 生成结果卡片
  Widget _buildResultCard() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '生成结果',
            style: TextStyle(
              fontSize: 16,
              color: AppColors.textMain,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            height: 160,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFAFAFA),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.borderLight),
            ),
            child: SingleChildScrollView(
              child: Text(
                _resultValue,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textMain,
                  height: 1.6,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _handleCopy,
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
              child: const Text(
                '一键复制',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 表单项
  Widget _buildFormRow({
    required String label,
    required Widget child,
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
        Expanded(child: child),
      ],
    );
  }

  /// 选择器
  Widget _buildPicker({
    required String value,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 14, color: AppColors.textMain),
            ),
            const Icon(Icons.arrow_drop_down, color: AppColors.textLight),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13, color: AppColors.textLight),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      isDense: true,
    );
  }

  /// 选择对话框
  Future<void> _showPickerDialog(
    String title,
    List<String> options,
    ValueChanged<int> onSelected, {
    Set<int> disabled = const {},
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        children: [
          for (var i = 0; i < options.length; i++)
            SimpleDialogOption(
              onPressed: disabled.contains(i)
                  ? null
                  : () {
                      onSelected(i);
                      Navigator.of(ctx).pop();
                    },
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      options[i],
                      style: TextStyle(
                        color: disabled.contains(i)
                            ? AppColors.textLight
                            : AppColors.textMain,
                      ),
                    ),
                  ),
                  if (disabled.contains(i))
                    const Text('禁售',
                        style: TextStyle(
                            fontSize: 12, color: AppColors.textLight)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
