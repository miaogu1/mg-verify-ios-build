import 'package:flutter/material.dart';
import '../../core/constants.dart';
import 'agent_card_compositions.dart';
import 'agent_card_length.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import '../../widgets/gradient_button.dart';

class AgentCreateCardPage extends StatefulWidget {
  final String appName;
  final List<int>? enabledTypes;
  const AgentCreateCardPage({
    super.key,
    required this.appName,
    this.enabledTypes,
  });

  @override
  State<AgentCreateCardPage> createState() => _AgentCreateCardPageState();
}

class _AgentCreateCardPageState extends State<AgentCreateCardPage> {
  static const List<Map<String, dynamic>> _typeOptions = [
    {'value': 0, 'label': '小时卡'},
    {'value': 1, 'label': '天卡'},
    {'value': 2, 'label': '周卡'},
    {'value': 3, 'label': '半月卡'},
    {'value': 4, 'label': '月卡'},
    {'value': 5, 'label': '季度卡'},
    {'value': 6, 'label': '半年卡'},
    {'value': 7, 'label': '年卡'},
    {'value': 8, 'label': '永久卡'},
    {'value': 9, 'label': '次数卡'},
  ];

  bool _customAffixes = false;
  int _keyType = 0;

  List<Map<String, dynamic>> get _availableTypes => _typeOptions;

  bool _typeEnabled(int value) {
    final enabled = widget.enabledTypes;
    return enabled == null || enabled.contains(value);
  }
  final _keyUnitCtrl = TextEditingController(text: '1');
  int _keyComposition = agentCardCompositions.keys.first;
  int _keyLength = 0;
  final _keyCountCtrl = TextEditingController(text: '1');
  final _keyPrefixCtrl = TextEditingController();
  final _keyMarkCtrl = TextEditingController();
  final _keySuffixCtrl = TextEditingController();

  @override
  void dispose() {
    _keyUnitCtrl.dispose();
    _keyCountCtrl.dispose();
    _keyPrefixCtrl.dispose();
    _keyMarkCtrl.dispose();
    _keySuffixCtrl.dispose();
    super.dispose();
  }

  Widget _fieldRow(String label, Widget field) => Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
              width: 108,
              child: Text(label,
                  style:
                      const TextStyle(fontSize: 16, color: AppColors.textSub))),
          const SizedBox(width: 12),
          Expanded(child: field),
        ],
      );

  InputDecoration _decoration(String label) => InputDecoration(
        labelText: label.isEmpty ? null : label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.75),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFE2E5EA))),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFE2E5EA))),
      );

  @override
  void initState() {
    super.initState();
    final available = _availableTypes
        .where((o) => _typeEnabled(o['value'] as int))
        .toList();
    if (available.isNotEmpty &&
        !available.any((o) => o['value'] == _keyType)) {
      _keyType = available.first['value'] as int;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('生成卡密'), centerTitle: true),
      body: Stack(children: [
        const GlassBackground(),
        SafeArea(
            child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GlassCard(
                  child: Row(children: [
                Expanded(
                    child: Text(widget.appName,
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w600))),
                const SizedBox(width: 12),
                Chip(
                    label: const Text('单码应用'),
                    backgroundColor: AppColors.primary.withValues(alpha: 0.10)),
              ])),
              const SizedBox(height: 16),
              GlassCard(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    const Text('生成卡密',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 24),
                    _fieldRow(
                        '卡密类型',
                        DropdownButtonFormField<int>(
                          initialValue: _keyType,
                          menuMaxHeight: 320,
                          style: const TextStyle(
                              fontSize: 16, color: Colors.black87),
                          isExpanded: true,
                          decoration: _decoration(''),
                          items: _availableTypes.map((o) {
                            final value = o['value'] as int;
                            final enabled = _typeEnabled(value);
                            return DropdownMenuItem(
                              value: value,
                              enabled: enabled,
                              child: Text(enabled
                                  ? o['label'] as String
                                  : '${o['label']}（禁售）'),
                            );
                          }).toList(),
                          onChanged: (v) => setState(() => _keyType = v ?? 0),
                        )),
                    const SizedBox(height: 20),
                    _fieldRow(
                        '卡密面额',
                        TextField(
                          controller: _keyUnitCtrl,
                          keyboardType: TextInputType.number,
                          decoration: _decoration(''),
                        )),
                    const SizedBox(height: 20),
                    _fieldRow(
                        '生成规则',
                        DropdownButtonFormField<int>(
                          initialValue: _keyComposition,
                          menuMaxHeight: 320,
                          style: const TextStyle(
                              fontSize: 16, color: Colors.black87),
                          isExpanded: true,
                          decoration: _decoration(''),
                          items: agentCardCompositions.entries
                              .map((o) => DropdownMenuItem(
                                    value: o.key,
                                    child: Text(o.value),
                                  ))
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _keyComposition = v ?? _keyComposition),
                        )),
                    const SizedBox(height: 20),
                    _fieldRow(
                        '卡密长度',
                        DropdownButtonFormField<int>(
                          initialValue: _keyLength,
                          items: agentCardLengthOptions,
                          onChanged: (v) => setState(() => _keyLength = v ?? _keyLength),
                          decoration: _decoration(''),
                        )),
                    const SizedBox(height: 20),
                    _fieldRow(
                        '生成数量',
                        TextField(
                          controller: _keyCountCtrl,
                          keyboardType: TextInputType.number,
                          decoration: _decoration(''),
                        )),
                    const SizedBox(height: 20),
                    _fieldRow(
                        '自定义前后缀',
                        Switch.adaptive(
                            value: _customAffixes,
                            onChanged: (value) =>
                                setState(() => _customAffixes = value))),
                    const SizedBox(height: 20),
                    if (_customAffixes)
                      _fieldRow(
                          '前缀(可选)',
                          TextField(
                            controller: _keyPrefixCtrl,
                            decoration: _decoration(''),
                          )),
                    const SizedBox(height: 20),
                    _fieldRow(
                        '卡密备注',
                        TextField(
                          controller: _keyMarkCtrl,
                          decoration: _decoration(''),
                        )),
                    const SizedBox(height: 20),
                    if (_customAffixes)
                      _fieldRow(
                          '后缀(可选)',
                          TextField(
                            controller: _keySuffixCtrl,
                            decoration: _decoration(''),
                          )),
                    const SizedBox(height: 28),
                    GradientButton(
                      text: '生成卡密',
                      onPressed: () {
                        final unit =
                            int.tryParse(_keyUnitCtrl.text.trim()) ?? 0;
                        final count =
                            int.tryParse(_keyCountCtrl.text.trim()) ?? 0;
                        if (unit <= 0) {
                          showToast('面额必须大于0');
                          return;
                        }
                        if (count <= 0) {
                          showToast('生成数量必须大于0');
                          return;
                        }
                        Navigator.of(context).pop({
                          'keyType': _keyType,
                          'keyUnit': unit,
                          'keyComposition': _keyComposition,
                          'keyLength': _keyLength,
                          'keyCount': count,
                          'keyPrefix':
                              _customAffixes ? _keyPrefixCtrl.text.trim() : '',
                          'keyMark': _keyMarkCtrl.text.trim(),
                          'keySuffix':
                              _customAffixes ? _keySuffixCtrl.text.trim() : '',
                        });
                      },
                    ),
                  ])),
            ],
          ),
        )),
      ]),
    );
  }
}
