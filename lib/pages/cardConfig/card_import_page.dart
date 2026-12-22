import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/info_card.dart';
import '../../widgets/glass.dart';
import '../../widgets/wheel_datetime_picker.dart';

/// 卡密导入页（对应网页端 /dev/single/import，密钥导入/手动导入）
/// 与「生成卡密」不同：这里批量粘贴自定义卡密，可为每条指定类型与面额。
class CardImportPage extends StatefulWidget {
  const CardImportPage({super.key});

  @override
  State<CardImportPage> createState() => _CardImportPageState();
}

class _CardImportPageState extends State<CardImportPage> {
  String _appId = '';
  String _appName = '未知应用';
  bool _isAgent = false;

  bool _submitting = false;
  String _cardQuota = '0'; // 当前卡密额度（GET /center/details → data.card）

  // 表单数据（与网页端 import.vue 保持一致）
  int _cardType = 0; // 卡密类型，0-8 时长卡，9 次数卡
  final _unitCtrl = TextEditingController(text: '1'); // 面额（时长单位/次数）
  final _cardsCtrl = TextEditingController();
  bool _doTimeOpen = false; // 是否自定义使用/到期时间
  int _cardSplit = 0;
  bool _initialized = false;
  DateTime? _cardFromTime;
  DateTime? _cardEndTime;

  static const _cardTypes = [
    '小时卡',
    '天卡',
    '周卡',
    '半月卡',
    '月卡',
    '季度卡',
    '半年卡',
    '年卡',
    '永久卡',
    '次数卡',
  ];

  // 编号与 Go 的 CardSplitField 一致。
  static const _splitOptions = {0: '分号 ;', 1: '竖线 |', 2: '一行一个', 3: '空格'};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _isAgent = args?['agent'] == true;
    final app = args?['app'];
    if (app is Map) {
      final map = app.cast<String, dynamic>();
      _appId = (map['id'] ?? map['appId'] ?? '').toString();
      _appName = (map['name'] ?? map['appName'] ?? '未知应用').toString();
      if (_isAgent) {
        _cardQuota = (map['money'] ?? map['balance'] ?? '0').toString();
      }
    } else {
      _appId = (args?['appId'] ?? '').toString();
      _appName = (args?['appName'] ?? '未知应用').toString();
    }
    if (!_isAgent) _loadQuota();
  }

  @override
  void dispose() {
    _unitCtrl.dispose();
    _cardsCtrl.dispose();
    super.dispose();
  }

  /// 获取卡密额度（对应网页端 GET /developer/center/details 的 card 字段）
  Future<void> _loadQuota() async {
    try {
      final res = await Api.getUserInfo();
      if (!mounted) return;
      final data = res['data'];
      final card = data is Map ? data['card'] : null;
      setState(() => _cardQuota = (card ?? 0).toString());
    } catch (_) {
      // 额度加载失败静默，不影响导入
    }
  }

  /// 提交导入
  Future<void> _handleSubmit() async {
    if (_submitting) return;
    final appId = int.tryParse(_appId);
    if (appId == null || appId <= 0) {
      showToast('无法获取到您要导入的应用，请重新进入该页面');
      return;
    }
    final cardsRaw = _cardsCtrl.text.trim();
    if (cardsRaw.isEmpty) {
      showToast('请输入要导入的卡密');
      return;
    }
    final unit = int.tryParse(_unitCtrl.text.trim());
    if (unit == null || unit <= 0) {
      showToast(_cardType == 9 ? '请输入有效的可使用次数' : '请输入有效的卡密面额');
      return;
    }
    if (_doTimeOpen) {
      if (_cardFromTime == null || _cardEndTime == null) {
        showToast('请选择自定义的使用/到期时间');
        return;
      }
      if (_cardEndTime!.isBefore(_cardFromTime!)) {
        showToast('到期时间需晚于使用时间');
        return;
      }
    }

    setState(() => _submitting = true);
    try {
      final data = <String, dynamic>{
        'appId': appId,
        'cardType': _cardType,
        'unit': unit,
        'cards': cardsRaw,
        'cardSplit': _cardSplit,
        'doTimeOpen': _doTimeOpen,
      };
      if (_doTimeOpen) {
        data['cardFromTime'] = _fmt(_cardFromTime!);
        data['cardEndTime'] = _fmt(_cardEndTime!);
      }
      final Map<String, dynamic> res;
      if (_isAgent) {
        final agentData = Map<String, dynamic>.from(data);
        agentData['cardFromTime'] = _doTimeOpen ? _fmt(_cardFromTime!) : '';
        agentData['cardEndTime'] = _doTimeOpen ? _fmt(_cardEndTime!) : '';
        agentData.remove('doTimeOpen');
        res = await Api.agentSingleImport(agentData);
      } else {
        res = await Api.importCards(data);
      }
      if (!mounted) return;
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '导入成功', success: true);
        _cardsCtrl.clear();
        if (!_isAgent) _loadQuota();
      } else {
        showToast(res['msg']?.toString() ?? '导入失败');
      }
    } on ApiException catch (e) {
      if (mounted) showToast(e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _fmt(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('导入卡密'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _buildQuotaCard(),
                const SizedBox(height: 14),
                _buildAppInfoCard(),
                const SizedBox(height: 14),
                _buildFormCard(),
                const SizedBox(height: 20),
              ],
            ),
          ),
          if (_submitting)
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

  /// 卡密额度提示卡片
  Widget _buildQuotaCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F9EB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFB7EB8F)),
      ),
      child: Row(
        children: [
          const Icon(Icons.savings_outlined, color: Color(0xFF52C41A), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: const TextStyle(fontSize: 12, color: Color(0xFF389E0D)),
                children: [
                  TextSpan(text: _isAgent ? '您当前应用代理余额为 ' : '您当前可用的卡密额度为 '),
                  TextSpan(
                    text: _cardQuota,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(
                    text: _isAgent
                        ? ' ，导入按卡密面额扣费，余额不足将导致导入失败，失败不扣除余额'
                        : ' ，卡密额度不足将导致导入失败，导入失败不扣除卡密额度',
                  ),
                ],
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
                fontSize: 16,
                color: AppColors.textMain,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.tagBlueBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'AppID: $_appId',
              style: const TextStyle(fontSize: 12, color: AppColors.info),
            ),
          ),
        ],
      ),
    );
  }

  /// 导入表单卡片
  Widget _buildFormCard() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Text(
                '手动导入',
                style: TextStyle(
                  fontSize: 16,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(width: 8),
              Text(
                '添加自定义卡密',
                style: TextStyle(fontSize: 12, color: AppColors.textLight),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // 密钥添加类型（卡密类型档位）+ 面额/次数输入框
          _buildFormRow(
            label: '密钥添加类型',
            child: _buildPicker(
              value: _cardTypes[_cardType],
              onTap: () => _showPickerDialog(
                '密钥添加类型',
                _cardTypes,
                (index) => setState(() => _cardType = index),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildFormRow(
            label: _cardType == 9 ? '可使用次数' : '卡密面额（时长单位）',
            child: TextField(
              controller: _unitCtrl,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.right,
              decoration: _inputDecoration(
                  _cardType == 9 ? '请输入可使用次数' : '请输入时长单位'),
            ),
          ),

          // 自定义使用/到期时间开关
          const SizedBox(height: 16),
          _buildFormRow(
            label: '自定义使用/到期时间',
            child: _buildBoolToggle(
              value: _doTimeOpen,
              onChanged: (v) => setState(() => _doTimeOpen = v),
            ),
          ),
          if (_doTimeOpen) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _buildTimeField(
                    label: '卡密使用时间',
                    value: _cardFromTime,
                    onPick: () => _pickTime(true),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text('到',
                      style: TextStyle(color: AppColors.textLight)),
                ),
                Expanded(
                  child: _buildTimeField(
                    label: '卡密到期时间',
                    value: _cardEndTime,
                    onPick: () => _pickTime(false),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '请输入自定义卡密（卡密应由字母和数字组成）',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textSub,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _cardsCtrl,
            maxLines: 6,
            maxLength: 5000,
            decoration: const InputDecoration(
              hintText: '请在此输入或粘贴卡密，每行一条或以分隔符隔开',
            ),
          ),

          // 分隔符
          const SizedBox(height: 8),
          _buildFormRow(
            label: '卡密判定分隔符',
            child: _buildPicker(
              value: _splitOptions[_cardSplit]!,
              onTap: () => _showSplitDialog(),
            ),
          ),

          const SizedBox(height: 24),
          GestureDetector(
            onTap: _submitting ? null : _handleSubmit,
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
                '确认添加',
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

  /// 单个时间选择字段
  Widget _buildTimeField({
    required String label,
    required DateTime? value,
    required VoidCallback onPick,
  }) {
    return GestureDetector(
      onTap: onPick,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(fontSize: 11, color: AppColors.textLight)),
            const SizedBox(height: 4),
            Text(
              value == null ? '请选择' : _fmt(value),
              style: TextStyle(
                fontSize: 13,
                color: value == null ? AppColors.textLight : AppColors.textMain,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickTime(bool isFrom) async {
    final now = DateTime.now();
    final picked = await showWheelDateTimePicker(
      context,
      initial: isFrom ? (_cardFromTime ?? now) : (_cardEndTime ?? now),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final dt = picked;
      if (isFrom) {
        _cardFromTime = dt;
      } else {
        _cardEndTime = dt;
      }
    });
  }

  /// 分隔符选择对话框
  void _showSplitDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('卡密判定分隔符'),
        children: [
          for (final option in _splitOptions.entries)
            SimpleDialogOption(
              onPressed: () {
                setState(() => _cardSplit = option.key);
                Navigator.of(ctx).pop();
              },
              child: Text(option.value),
            ),
        ],
      ),
    );
  }

  Widget _buildFormRow({required String label, required Widget child}) {
    return Row(
      children: [
        SizedBox(
          width: 132,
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

  Widget _buildPicker({required String value, required VoidCallback onTap}) {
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
            Text(value,
                style: const TextStyle(fontSize: 14, color: AppColors.textMain)),
            const Icon(Icons.arrow_drop_down, color: AppColors.textLight),
          ],
        ),
      ),
    );
  }

  /// 开关式选项（自定义时间 开/关）
  Widget _buildBoolToggle({
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      children: [
        Switch(value: value, onChanged: onChanged, activeColor: AppColors.primary),
        const SizedBox(width: 4),
        Text(
          value ? '一键设置到期' : '一律视为新卡',
          style: const TextStyle(fontSize: 12, color: AppColors.textSub),
        ),
      ],
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13, color: AppColors.textLight),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      isDense: true,
    );
  }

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
}
