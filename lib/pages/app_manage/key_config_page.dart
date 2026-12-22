import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/info_card.dart';
import '../../widgets/glass.dart';

/// 卡密配置页（对应 uni-app 的 keyConfig.vue，安全配置）
class KeyConfigPage extends StatefulWidget {
  const KeyConfigPage({
    super.key,
    this.cardId,
    this.userId,
    this.appId,
  });
  final String? cardId;
  final int? userId;
  final String? appId;

  @override
  State<KeyConfigPage> createState() => _KeyConfigPageState();
}

class _KeyConfigPageState extends State<KeyConfigPage> {
  String _appId = '';
  int _appType = 0; // 0 单码应用, 1 会员应用

  bool _loading = false;
  bool _saving = false;

  // 选项
  static const _bindMacList = ['开', '关'];
  static const _bindIpList = ['关', '绑定省', '绑定市', 'IP完全匹配'];
  static const _unbindList = ['允许解绑', '禁止解绑'];
  static const _macMoreList = ['允许多开', '不允许多开'];
  static const _macOnlineRuleList = ['拦截当前登录', '挤掉之前的用户'];
  static const _registerList = ['开启', '关闭'];
  static const _registerModeList = ['关', '开'];
  static const _registerTimeUnitList = [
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

  // 安全配置数据
  Map<String, dynamic> _config = {
    'appId': 0,
    'unbind': 0,
    'bindMac': 0,
    'bindIp': 0,
    'unbindTime': 0,
    'unbindMac': 0,
    'unbindCount': 0,
    'macMore': 1,
    'macMoreCount': 999,
    'macOnlineRule': 0,
    'heartTime': 30,
    'heartCount': 5,
    'heartExtentTime': 5,
    'register': 0,
    'registerMode': 0,
    'registerTime': 0,
    'registerTimeUnit': 0,
  };

  // 数字输入控制器
  final _unbindTimeCtrl = TextEditingController();
  final _unbindCountCtrl = TextEditingController();
  final _macMoreCountCtrl = TextEditingController();
  final _heartTimeCtrl = TextEditingController();
  final _heartCountCtrl = TextEditingController();
  final _heartExtentTimeCtrl = TextEditingController();
  final _registerTimeCtrl = TextEditingController();

  bool _initialized = false;
  bool _loaded = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final app = args?['app'];
    if (widget.userId != null) {
      _appId = (widget.appId ?? args?['appId'] ?? '').toString();
      _appType = 1;
    } else if (app is Map) {
      final map = app.cast<String, dynamic>();
      _appId = (map['id'] ?? map['appId'] ?? '').toString();
      _appType = (map['type'] ?? map['appType'] ?? 0) is int
          ? (map['type'] ?? map['appType'] ?? 0) as int
          : int.tryParse((map['type'] ?? map['appType'] ?? 0).toString()) ?? 0;
    } else {
      _appId = (args?['appId'] ?? '').toString();
      _appType = (args?['appType'] ?? 0) is int
          ? (args?['appType'] ?? 0) as int
          : int.tryParse((args?['appType'] ?? 0).toString()) ?? 0;
    }
    _config['appId'] = _appId;
    _loadConfig();
  }

  @override
  void dispose() {
    _unbindTimeCtrl.dispose();
    _unbindCountCtrl.dispose();
    _macMoreCountCtrl.dispose();
    _heartTimeCtrl.dispose();
    _heartCountCtrl.dispose();
    _heartExtentTimeCtrl.dispose();
    _registerTimeCtrl.dispose();
    super.dispose();
  }

  /// 加载安全配置
  Future<void> _loadConfig() async {
    if (_appId.isEmpty && widget.cardId == null) return;
    setState(() {
      _loading = true;
      _loaded = false;
    });
    try {
      final res = widget.userId != null
          ? await Api.getVipUserInfo(widget.userId!)
          : widget.cardId != null
              ? await Api.getSingleCardInfo({'id': widget.cardId})
              : await Api.getSecurityConfig(_appId, _appType);
      if (!mounted) return;
      final payload = res['data'];
      final data = widget.userId != null
          ? (payload is Map ? payload['config'] : null)
          : widget.cardId != null
              ? (payload is Map ? payload['config'] : null)
              : payload;
      if (data is Map) {
        final map = data.cast<String, dynamic>();
        setState(() {
          _config = {..._config, ...map};
          _config['appId'] = _appId;
          _syncControllers();
          _loaded = true;
        });
      } else if (widget.userId != null) {
        setState(() {
          _syncControllers();
          _loaded = true;
        });
      }
    } catch (_) {
      if (mounted) showToast('配置加载失败，请返回重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 同步控制器文本
  void _syncControllers() {
    _unbindTimeCtrl.text = _config['unbindTime']?.toString() ?? '0';
    _unbindCountCtrl.text = _config['unbindCount']?.toString() ?? '0';
    _macMoreCountCtrl.text = _config['macMoreCount']?.toString() ?? '999';
    _heartTimeCtrl.text = _config['heartTime']?.toString() ?? '30';
    _heartCountCtrl.text = _config['heartCount']?.toString() ?? '5';
    _heartExtentTimeCtrl.text = _config['heartExtentTime']?.toString() ?? '5';
    _registerTimeCtrl.text = _config['registerTime']?.toString() ?? '0';
  }

  int _intVal(dynamic value, [int fallback = 0]) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  /// 保存安全配置
  Future<void> _saveConfig() async {
    if (!_loaded || _saving) return;
    if (_appId.isEmpty && widget.cardId == null) {
      showToast('应用ID不能为空');
      return;
    }
    // 收集输入框数值
    _config['unbindTime'] = int.tryParse(_unbindTimeCtrl.text) ?? 0;
    _config['unbindCount'] = int.tryParse(_unbindCountCtrl.text) ?? 0;
    _config['macMoreCount'] = int.tryParse(_macMoreCountCtrl.text) ?? 999;
    _config['heartTime'] = int.tryParse(_heartTimeCtrl.text) ?? 30;
    _config['heartCount'] = int.tryParse(_heartCountCtrl.text) ?? 5;
    _config['heartExtentTime'] = int.tryParse(_heartExtentTimeCtrl.text) ?? 5;
    _config['registerTime'] = int.tryParse(_registerTimeCtrl.text) ?? 0;

    setState(() => _saving = true);
    try {
      final res = widget.userId != null
          ? await Api.saveVipUserPrivate({
              ..._config,
              'userId': widget.userId,
            })
          : widget.cardId != null
              ? await Api.saveSingleCardConfig(
                  {..._config, 'cardId': int.parse(widget.cardId!)})
              : _appType == 1
                  ? await Api.saveVipSecurityConfig(_config)
                  : await Api.saveSingleSecurityConfig(_config);
      if (res['code'] == 1) {
        showToast('保存成功', success: true);
      }
    } catch (_) {
      showToast('保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: Text(widget.userId != null
            ? '会员安全配置'
            : widget.cardId == null
                ? '安全配置'
                : '单卡安全配置'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _buildCommonCard(),
                if (_appType == 1) ...[
                  const SizedBox(height: 14),
                  _buildVipCard(),
                ],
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

  /// 通用配置卡片（设备绑定 / 解绑 / 多开与心跳，对应网页端 /dev/single-safe）
  Widget _buildCommonCard() {
    return Column(
      children: [
        // ===== 设备绑定设置 =====
        _buildSectionTitle('设备绑定设置'),
        InfoCard(
          child: Column(
            children: [
              _buildPickerRow(
                label: '是否绑定机器码',
                value: _bindMacList[_intVal(_config['bindMac'])],
                onTap: () => _showPickerDialog(
                  '是否绑定机器码',
                  _bindMacList,
                  (index) => setState(() => _config['bindMac'] = index),
                ),
              ),
              const Divider(height: 24, color: AppColors.borderLight),
              _buildPickerRow(
                label: '是否绑定IP',
                value: _bindIpList[_intVal(_config['bindIp'])],
                onTap: () => _showPickerDialog(
                  '是否绑定IP',
                  _bindIpList,
                  (index) => setState(() => _config['bindIp'] = index),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // ===== 解绑设置 =====
        _buildSectionTitle('解绑设置'),
        InfoCard(
          child: Column(
            children: [
              _buildPickerRow(
                label: '是否开启解绑',
                value: _unbindList[_intVal(_config['unbind'])],
                onTap: () => _showPickerDialog(
                  '是否开启解绑',
                  _unbindList,
                  (index) => setState(() => _config['unbind'] = index),
                ),
              ),
              const Divider(height: 24, color: AppColors.borderLight),
              _buildInputRow(
                label: '解绑扣时',
                controller: _unbindTimeCtrl,
                hint: '请输入解绑扣时',
                trailing: _buildInlinePicker(
                  value: '小时',
                  onTap: () {},
                ),
              ),
              const Divider(height: 24, color: AppColors.borderLight),
              _buildInputRow(
                label: '解绑次数限制',
                controller: _unbindCountCtrl,
                hint: '请输入解绑次数限制',
              ),
              const Divider(height: 24, color: AppColors.borderLight),
              _buildPickerRow(
                label: '解绑设备验证',
                value: _bindMacList[_intVal(_config['unbindMac'])],
                onTap: () => _showPickerDialog(
                  '解绑设备验证',
                  _bindMacList,
                  (index) => setState(() => _config['unbindMac'] = index),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // ===== 多开与心跳设置 =====
        _buildSectionTitle('多开与心跳设置'),
        InfoCard(
          child: Column(
            children: [
              _buildPickerRow(
                label: '设备多开',
                value: _macMoreList[_intVal(_config['macMore'], 1)],
                onTap: () => _showPickerDialog(
                  '设备多开',
                  _macMoreList,
                  (index) => setState(() => _config['macMore'] = index),
                ),
              ),
              const Divider(height: 24, color: AppColors.borderLight),
              _buildInputRow(
                label: '设备多开数量',
                controller: _macMoreCountCtrl,
                hint: '请输入设备多开数量',
              ),
              const Divider(height: 24, color: AppColors.borderLight),
              _buildPickerRow(
                label: '多开下线规则',
                value: _macOnlineRuleList[_intVal(_config['macOnlineRule'])],
                onTap: () => _showPickerDialog(
                  '多开下线规则',
                  _macOnlineRuleList,
                  (index) => setState(() => _config['macOnlineRule'] = index),
                ),
              ),
              const Divider(height: 24, color: AppColors.borderLight),
              _buildInputRow(
                label: '心跳时间间隔',
                controller: _heartTimeCtrl,
                hint: '请输入心跳时间间隔',
                trailing: _buildInlinePicker(
                  value: '秒',
                  onTap: () {},
                ),
              ),
              const Divider(height: 24, color: AppColors.borderLight),
              _buildInputRow(
                label: '最大心跳失败次数',
                controller: _heartCountCtrl,
                hint: '请输入云端容许的最大心跳失败次数',
              ),
              const Divider(height: 24, color: AppColors.borderLight),
              _buildInputRow(
                label: '心跳延时恢复',
                controller: _heartExtentTimeCtrl,
                hint: '请输入最大容许心跳延时恢复(秒)',
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 分区标题
  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 16,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              color: AppColors.textMain,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  /// 会员应用专属配置卡片
  Widget _buildVipCard() {
    return InfoCard(
      child: Column(
        children: [
          _buildPickerRow(
            label: '是否允许注册',
            value: _registerList[_intVal(_config['register'])],
            onTap: () => _showPickerDialog(
              '是否允许注册',
              _registerList,
              (index) => setState(() => _config['register'] = index),
            ),
          ),
          const Divider(height: 24, color: AppColors.borderLight),
          _buildPickerRow(
            label: '注册是否需要注册码',
            value: _registerModeList[_intVal(_config['registerMode'])],
            onTap: () => _showPickerDialog(
              '注册是否需要注册码',
              _registerModeList,
              (index) => setState(() => _config['registerMode'] = index),
            ),
          ),
          const Divider(height: 24, color: AppColors.borderLight),
          _buildInputRow(
            label: '新用户注册送会员时长',
            controller: _registerTimeCtrl,
            hint: '时长',
            trailing: _buildInlinePicker(
              value:
                  _registerTimeUnitList[_intVal(_config['registerTimeUnit'])],
              onTap: () => _showPickerDialog(
                '时长单位',
                _registerTimeUnitList,
                (index) => setState(() => _config['registerTimeUnit'] = index),
              ),
            ),
          ),
        ],
      ),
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
          width: 160,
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
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w500,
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

  /// 信息行（输入）
  Widget _buildInputRow({
    required String label,
    required TextEditingController controller,
    required String hint,
    Widget? trailing,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 160,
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
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: hint,
                    hintStyle: const TextStyle(
                        fontSize: 14, color: AppColors.textLight),
                  ),
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing,
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// 内联选择器
  Widget _buildInlinePicker({
    required String value,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF8F9FA),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.borderLight),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 13, color: AppColors.textMain),
            ),
            const Icon(Icons.arrow_drop_down,
                size: 18, color: AppColors.textLight),
          ],
        ),
      ),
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
