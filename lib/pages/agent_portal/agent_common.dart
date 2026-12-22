import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';

/// 卡密类型编号 → 名称（与后端/网页端一致）
const Map<int, String> kCardTypeLabels = {
  0: '小时卡',
  1: '天卡',
  2: '周卡',
  3: '半月卡',
  4: '月卡',
  5: '季度卡',
  6: '半年卡',
  7: '年卡',
  8: '永久卡',
  9: '次数卡',
};

/// 卡密类型下拉选项（含「不限」）
const List<Map<String, dynamic>> kCardTypeOptions = [
  {'value': 9, 'label': '不限'},
  {'value': 0, 'label': '小时卡'},
  {'value': 1, 'label': '天卡'},
  {'value': 2, 'label': '周卡'},
  {'value': 3, 'label': '半月卡'},
  {'value': 4, 'label': '月卡'},
  {'value': 5, 'label': '季度卡'},
  {'value': 6, 'label': '半年卡'},
  {'value': 7, 'label': '年卡'},
  {'value': 8, 'label': '永久卡'},
];

/// 卡密状态下拉选项
const List<Map<String, dynamic>> kCardDisableOptions = [
  {'value': 3, 'label': '全部'},
  {'value': 0, 'label': '正常'},
  {'value': 1, 'label': '禁用中'},
];

/// 数字格式化：去掉多余小数位
String fmtNum(dynamic v) {
  if (v == null) return '0';
  if (v is num) {
    return v == v.roundToDouble() ? '${v.toInt()}' : '$v';
  }
  final s = '$v';
  final d = double.tryParse(s);
  if (d == null) return s;
  return d == d.roundToDouble() ? '${d.toInt()}' : '$d';
}

/// 金额格式化：保留两位小数
String fmtMoney(dynamic v) {
  final d = double.tryParse('$v') ?? 0;
  return d.toStringAsFixed(2);
}

/// 状态标签（彩色圆角小标签）
class StatusTag extends StatelessWidget {
  final String text;
  final Color color;
  final Color? bg;

  const StatusTag(this.text,
      {super.key, required this.color, this.bg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg ?? color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          color: color,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

/// 代理端应用选择器：从 /agent/app/{appType} 拉取应用列表，下拉选择。
/// 选中后回调 [onSelected]（appId, appName）。
class AgentAppSelector extends StatefulWidget {
  final String appType; // 0=单码 1=会员 2=全部
  final String? selectedAppId;
  final String selectedAppName;
  final void Function(String? id, String name) onSelected;

  const AgentAppSelector({
    super.key,
    required this.appType,
    this.selectedAppId,
    required this.selectedAppName,
    required this.onSelected,
  });

  @override
  State<AgentAppSelector> createState() => _AgentAppSelectorState();
}

class _AgentAppSelectorState extends State<AgentAppSelector> {
  List<Map<String, dynamic>> _apps = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AgentAppSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appType != widget.appType) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Api.agentApps(widget.appType);
      if (res['code'] == 1 && res['data'] is List) {
        final list = (res['data'] as List).whereType<Map>().map((e) {
          final m = Map<String, dynamic>.from(e);
          return m;
        }).toList();
        if (mounted) {
          setState(() {
            _apps = list;
            _loading = false;
          });
          // 默认选中第一个
          if (list.isNotEmpty &&
              (widget.selectedAppId == null ||
                  !list.any((a) => '${a['appId']}' == widget.selectedAppId))) {
            widget.onSelected('${list.first['appId']}',
                list.first['appName']?.toString() ?? '');
          }
        }
      } else {
        if (mounted) setState(() => _loading = false);
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            SizedBox(
                width: 16, height: 16,
                child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 10),
            Text('加载应用...',
                style: TextStyle(fontSize: 13, color: AppColors.textLight)),
          ],
        ),
      );
    }
    if (_apps.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text('暂无应用',
            style: TextStyle(fontSize: 13, color: AppColors.textLight)),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Text('我的应用',
                  style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textMain,
                      fontWeight: FontWeight.w600)),
              Spacer(),
              Text('点击卡片选择应用',
                  style: TextStyle(fontSize: 11, color: AppColors.textLight)),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 86,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _apps.length,
              separatorBuilder: (_, __) => const SizedBox(width: 9),
              itemBuilder: (context, index) {
                final app = _apps[index];
                final id = '${app['appId']}';
                final selected = id == widget.selectedAppId;
                final isVip =
                    int.tryParse('${app['appType'] ?? app['type'] ?? 0}') == 1;
                final name = '${app['appName'] ?? app['name'] ?? '未命名'}';
                return GestureDetector(
                  onTap: () => widget.onSelected(id, name),
                  child: Container(
                    width: 154,
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColors.primary.withOpacity(0.10)
                          : Colors.white.withOpacity(0.72),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected
                            ? AppColors.primary.withOpacity(0.55)
                            : AppColors.borderLight,
                        width: selected ? 1.4 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.apps,
                                size: 18,
                                color: selected
                                    ? AppColors.primary
                                    : AppColors.textLight),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: selected
                                        ? AppColors.primary
                                        : AppColors.textMain),
                              ),
                            ),
                            if (selected)
                              Icon(Icons.check_circle,
                                  size: 16, color: AppColors.primary),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: (isVip
                                        ? AppColors.purple
                                        : AppColors.primary)
                                    .withOpacity(0.10),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(isVip ? '会员应用' : '单码应用',
                                  style: TextStyle(
                                      fontSize: 10,
                                      color: isVip
                                          ? AppColors.purple
                                          : AppColors.primary)),
                            ),
                            const SizedBox(width: 6),
                            Text('ID ${app['appId'] ?? '-'}',
                                style: const TextStyle(
                                    fontSize: 10, color: AppColors.textLight)),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 代理端激活统计图表（数据源 /agent/app/activation-stats）
class AgentActivationChart extends StatefulWidget {
  final int appId; // 0=全部
  const AgentActivationChart({super.key, this.appId = 0});

  @override
  State<AgentActivationChart> createState() => _AgentActivationChartState();
}

class _AgentActivationChartState extends State<AgentActivationChart> {
  static const _ranges = [
    {'value': 'today', 'label': '今日'},
    {'value': 'week', 'label': '本周'},
    {'value': 'month', 'label': '本月'},
    {'value': 'total', 'label': '全部'},
  ];

  String _range = 'today';
  bool _loading = true;
  bool _empty = false;
  List<_Bar> _bars = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AgentActivationChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appId != widget.appId) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _empty = false;
    });
    try {
      final res = await Api.agentActivationStats(
          appId: widget.appId, range: _range);
      final data = res['data'];
      final Map<String, dynamic> map;
      if (data is Map) {
        map = data.cast<String, dynamic>();
      } else if (data is List) {
        map = <String, dynamic>{};
        for (final e in data.whereType<Map>()) {
          map['${e['type']}'] = e['count'] ?? e['value'] ?? 0;
        }
      } else {
        map = <String, dynamic>{};
      }
      if (mounted) {
        setState(() {
          _bars = _buildBars(map);
          _empty = _bars.every((b) => b.value <= 0);
        });
      }
    } catch (_) {
      if (mounted) setState(() => _empty = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<_Bar> _buildBars(Map<String, dynamic> map) {
    final list = <_Bar>[];
    var total = 0;
    for (var i = 0; i <= 8; i++) {
      final v = _toNum(map['$i']);
      total += v;
      list.add(_Bar(
          label: kCardTypeLabels[i] ?? '类型$i', value: v.toDouble()));
    }
    list.add(_Bar(label: '总激活', value: total.toDouble(), isTotal: true));
    return list;
  }

  int _toNum(dynamic v) {
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '卡密激活统计',
                style: TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              ..._ranges.map((r) => GestureDetector(
                    onTap: () {
                      if (_range == r['value']) return;
                      setState(() => _range = r['value'] as String);
                      _load();
                    },
                    child: Container(
                      margin: const EdgeInsets.only(left: 6),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: _range == r['value']
                            ? AppColors.primary
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        r['label'] as String,
                        style: TextStyle(
                          fontSize: 11,
                          color: _range == r['value']
                              ? Colors.white
                              : AppColors.textSub,
                        ),
                      ),
                    ),
                  )),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading)
            const SizedBox(
              height: 120,
              child: Center(
                  child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_empty)
            const SizedBox(
              height: 120,
              child: Center(
                child: Text('暂无激活数据',
                    style:
                        TextStyle(fontSize: 13, color: AppColors.textLight)),
              ),
            )
          else
            SizedBox(
              // 柱状图拉长约 3 个文字高度（原 130 → 172），避免过于扁平挤压
              height: 172,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: _bars.map((b) {
                  final maxV = _bars
                      .map((e) => e.value)
                      .reduce((a, c) => a > c ? a : c);
                  final h = maxV <= 0
                      ? 0.0
                      : (b.value / maxV) * 100;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            '${b.value.toInt()}',
                            style: const TextStyle(
                                fontSize: 9, color: AppColors.textLight),
                          ),
                          const SizedBox(height: 2),
                          Container(
                            height: h,
                            decoration: BoxDecoration(
                              gradient: b.isTotal
                                  ? AppColors.vipGradient
                                  : AppColors.primaryGradient,
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(4)),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            b.label,
                            style: const TextStyle(
                                fontSize: 9, color: AppColors.textSub),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }
}

class _Bar {
  final String label;
  final double value;
  final bool isTotal;
  _Bar({required this.label, required this.value, this.isTotal = false});
}
