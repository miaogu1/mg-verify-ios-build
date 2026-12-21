import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../core/network/api.dart';

/// 卡密激活可视化（首页底部真实统计图表）
/// 数据源 GET /app/activation-stats，range=today|week|month|total，
/// 返回 data 为 {类型0..8: 数量} 的统计对象。
class ActivationChart extends StatefulWidget {
  const ActivationChart({super.key});

  @override
  State<ActivationChart> createState() => _ActivationChartState();
}

class _ActivationChartState extends State<ActivationChart> {
  static const _ranges = [
    {'value': 'today', 'label': '今日激活'},
    {'value': 'week', 'label': '本周激活'},
    {'value': 'month', 'label': '本月激活'},
    {'value': 'total', 'label': '总激活'},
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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _empty = false;
    });
    try {
      final res = await Api.getActivationStats(appId: 0, range: _range);
      final data = res['data'];
      final Map<String, dynamic> map;
      if (data is Map) {
        map = data.cast<String, dynamic>();
      } else if (data is List) {
        // 兼容数组形式 {type,count}：转为 map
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
    // 键 0..8 对应卡密类型档位名称（与后端/后台「开发首页」一致）
    const names = {
      0: '小时卡',
      1: '天卡',
      2: '周卡',
      3: '半月卡',
      4: '月卡',
      5: '季度卡',
      6: '半年卡',
      7: '年卡',
      8: '永久卡',
    };
    final list = <_Bar>[];
    var total = 0;
    for (var i = 0; i <= 8; i++) {
      final v = _toNum(map['$i']);
      total += v;
      list.add(_Bar(label: names[i] ?? '类型$i', value: v.toDouble()));
    }
    list.add(_Bar(
        label: '总激活数量', value: total.toDouble(), isTotal: true));
    return list;
  }

  int _toNum(dynamic v) {
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '卡密激活可视化',
                style: TextStyle(
                  fontSize: 16,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              // 时间档位横向可滚动，4 档都露出可选全（窄屏也能滑出「本月/总激活」）
              SizedBox(
                width: 168,
                height: 30,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  children: [
                    // 首尾留白，避免被裁切
                    const SizedBox(width: 0),
                    for (final r in _ranges)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _rangeBtn(
                            r['value'] ?? '', r['label'] ?? r['value']!),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 60),
              child: Center(
                child: CircularProgressIndicator(
                    color: AppColors.primary, strokeWidth: 2),
              ),
            )
          else if (_empty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Center(
                child: Text(
                  '暂无激活数据',
                  style:
                      TextStyle(fontSize: 13, color: AppColors.textLight),
                ),
              ),
            )
          else
            _ChartBody(bars: _bars),
        ],
      ),
    );
  }

  Widget _rangeBtn(String value, String label) {
    final active = _range == value;
    return GestureDetector(
      onTap: () {
        if (active) return;
        setState(() => _range = value);
        _load();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : const Color(0xFFF5F6F8),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: active ? Colors.white : AppColors.textSub,
          ),
        ),
      ),
    );
  }
}

class _Bar {
  _Bar({required this.label, required this.value, this.isTotal = false});
  final String label;
  final double value;
  final bool isTotal;
}

class _ChartBody extends StatelessWidget {
  const _ChartBody({required this.bars});

  final List<_Bar> bars;

  @override
  Widget build(BuildContext context) {
    final maxValue = bars.fold<double>(1, (m, b) => b.value > m ? b.value : m);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final bar in bars) _singleBar(bar, maxValue),
        ],
      ),
    );
  }

  Widget _singleBar(_Bar bar, double maxValue) {
    final ratio = maxValue <= 0 ? 0.0 : bar.value / maxValue;
    final h = 8 + (ratio * 120);
    final color = bar.isTotal ? AppColors.warning : AppColors.primary;
    return SizedBox(
      width: 58,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${bar.value.toInt()}',
            style: TextStyle(
              fontSize: 11,
              color: bar.isTotal ? AppColors.warning : AppColors.textSub,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            height: h,
            width: 26,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  color.withOpacity(0.85),
                  color.withOpacity(0.45),
                ],
              ),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            bar.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              color: bar.isTotal ? AppColors.warning : AppColors.textLight,
            ),
          ),
        ],
      ),
    );
  }
}