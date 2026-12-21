import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../core/network/api_client.dart';

typedef CardTimeChange = ({int seconds, int doType});

Future<CardTimeChange?> showCardTimeSheet(BuildContext context, int count) {
  return showModalBottomSheet<CardTimeChange>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (_) => _CardTimeSheet(count: count),
  );
}

class _CardTimeSheet extends StatefulWidget {
  final int count;
  const _CardTimeSheet({required this.count});

  @override
  State<_CardTimeSheet> createState() => _CardTimeSheetState();
}

class _CardTimeSheetState extends State<_CardTimeSheet> {
  // 批量加时减时
  int _addTimeType = 0; // 0: 加时, 1: 减时
  String _timeOption = '一小时';
  final _customTimeCtrl = TextEditingController();

  static const _timeOptions = [
    {'label': '一小时', 'value': 3600},
    {'label': '一天', 'value': 86400},
    {'label': '一周', 'value': 604800},
    {'label': '半月(15天)', 'value': 1296000},
    {'label': '一月(30天)', 'value': 2592000},
    {'label': '三个月(90天)', 'value': 7776000},
    {'label': '半年(180天)', 'value': 15552000},
    {'label': '一年(365天)', 'value': 31536000},
    {'label': '自定义', 'value': 'custom'},
  ];

  @override
  void dispose() {
    _customTimeCtrl.dispose();
    super.dispose();
  }

  void _confirmAddTime() {
    int timeValue = 0;
    final selected = _timeOptions
        .firstWhere((o) => o['label'] == _timeOption, orElse: () => {});
    if (selected['value'] == 'custom') {
      final custom = int.tryParse(_customTimeCtrl.text.trim()) ?? 0;
      if (custom <= 0) {
        showToast('请输入有效的自定义时间');
        return;
      }
      timeValue = custom;
    } else {
      timeValue = (selected['value'] ?? 0) as int;
    }

    Navigator.of(context).pop((seconds: timeValue, doType: _addTimeType));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: const BoxDecoration(
                color: Color(0xFFF8F8F8),
                border:
                    Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: const Text(
                '批量增减时间',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Column(
                      children: [
                        Text(
                          '已选择 ${widget.count} 个卡密',
                          style: const TextStyle(
                              fontSize: 14, color: AppColors.textMain),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          '仅调整已使用的卡密，次数卡除外',
                          style: TextStyle(
                              fontSize: 12, color: AppColors.danger),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    '增减类型',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textMain,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _buildTypeBtn(0, '批量加时'),
                      const SizedBox(width: 12),
                      _buildTypeBtn(1, '批量减时'),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    '增减时间',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textMain,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: _timeOption,
                    isExpanded: true,
                    items: _timeOptions.map((option) {
                      final label = option['label'] as String;
                      return DropdownMenuItem(value: label, child: Text(label));
                    }).toList(),
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _timeOption = value;
                        _customTimeCtrl.clear();
                      });
                    },
                  ),
                  // 自定义时间输入
                  if (_timeOption == '自定义') ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _customTimeCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        hintText: '自定义时间(秒)',
                        hintStyle: TextStyle(
                            fontSize: 14, color: Color(0xFFC0C4CC)),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                          },
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                vertical: 14),
                            side: const BorderSide(
                                color: AppColors.border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: const Text('取消',
                              style: TextStyle(
                                  color: AppColors.textMain)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: _confirmAddTime,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.info,
                            padding: const EdgeInsets.symmetric(
                                vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: const Text('确认',
                              style: TextStyle(color: Colors.white)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 增减类型按钮
  Widget _buildTypeBtn(int type, String label) {
    final active = _addTimeType == type;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _addTimeType = type),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: active ? AppColors.info : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active ? AppColors.info : const Color(0xFFDCDFE6),
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: active ? Colors.white : AppColors.textSub,
            ),
          ),
        ),
      ),
    );
  }
}
