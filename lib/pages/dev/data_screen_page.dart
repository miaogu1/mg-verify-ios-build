import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';

/// 开发者数据大屏（原生实现，对应网站 /dev/developer-home?screen=1）
class DataScreenPage extends StatefulWidget {
  const DataScreenPage({super.key});

  @override
  State<DataScreenPage> createState() => _DataScreenPageState();
}

class _DataScreenPageState extends State<DataScreenPage> {
  int _appId = 0;
  String _range = 'today';
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _data = {};
  List<Map<String, dynamic>> _apps = [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load(clear: true);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && !_loading) _load();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool clear = false}) async {
    setState(() {
      _loading = true;
      if (clear) {
        _error = null;
        _data = {};
      }
    });
    try {
      final res = await Api.getCardBigScreen({
        'appId': _appId,
        'range': _range,
      });
      if (!mounted) return;
      if (res['code'] == 1 && res['data'] is Map) {
        final map = Map<String, dynamic>.from(res['data'] as Map);
        setState(() {
          _data = map;
          _apps = (map['apps'] is List ? map['apps'] as List : [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _error = null;
        });
      } else {
        setState(() =>
            _error = res['msg']?.toString() ?? '统计数据暂不可用');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is ApiException ? e.message : '统计数据暂不可用');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic> get _requests =>
      (_data['requests'] is Map)
          ? Map<String, dynamic>.from(_data['requests'] as Map)
          : <String, dynamic>{};
  Map<String, dynamic> get _inventory =>
      (_data['inventory'] is Map)
          ? Map<String, dynamic>.from(_data['inventory'] as Map)
          : <String, dynamic>{};

  String _num(dynamic v) {
    final n = num.tryParse('${v ?? 0}') ?? 0;
    return n.toStringAsFixed(0);
  }

  String get _rangeLabel => _range == 'today' ? '今日' : '近 7 天';

  List<Map<String, dynamic>> _trend(String key) {
    final raw = _requests[key];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  List<Map<String, dynamic>> _activation() {
    final raw = _data['activation'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  List<Map<String, dynamic>> _regions() {
    final raw = _requests['regions'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  List<Map<String, dynamic>> _recent() {
    final raw = _requests['recent'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  @override
  Widget build(BuildContext context) {
    final appCount = _appId > 0
        ? 1
        : (_apps.isNotEmpty ? _apps.length : (_data['appCount'] ?? 0));

    return Scaffold(
      backgroundColor: const Color(0xFF071426),
      appBar: AppBar(
        backgroundColor: const Color(0xFF071426),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('数据大屏'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : () => _load(clear: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(clear: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 30),
          children: [
            _header(),
            const SizedBox(height: 12),
            if (_error != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: Colors.red.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  const Icon(Icons.warning_amber, color: Colors.orangeAccent),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(_error!,
                          style: const TextStyle(color: Colors.white70))),
                  TextButton(
                      onPressed: () => _load(clear: true),
                      child: const Text('重新加载')),
                ]),
              ),
            if (_loading && _data.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              _kpiGrid(appCount),
              const SizedBox(height: 12),
              _panel(
                '卡密激活趋势',
                _barChart(
                  _activation().map((e) {
                    return MapEntry(
                        '${e['label'] ?? ''}', num.tryParse('${e['value'] ?? 0}') ?? 0);
                  }).toList(),
                  color: const Color(0xFF3DDC97),
                ),
                subtitle: '$_rangeLabel · 张',
              ),
              const SizedBox(height: 12),
              _inventoryPanel(),
              const SizedBox(height: 12),
              _regionMapPanel(),
              const SizedBox(height: 12),
              _requestTrendPanel(),
              const SizedBox(height: 12),
              _regionPanel(),
              const SizedBox(height: 12),
              _recentPanel(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('开发者数据中心',
            style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        const Text('DEVELOPER DATA CENTER',
            style: TextStyle(
                color: Color(0xFF7890B0),
                fontSize: 10,
                letterSpacing: 1.6)),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF10243D),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: _appId,
                    dropdownColor: const Color(0xFF10243D),
                    isExpanded: true,
                    icon: const Icon(Icons.expand_more,
                        color: Colors.white54),
                    style: const TextStyle(
                        color: Colors.white, fontSize: 12),
                    items: [
                      const DropdownMenuItem<int>(
                          value: 0, child: Text('全部单码应用')),
                      for (final a in _apps)
                        DropdownMenuItem<int>(
                          value: int.tryParse(
                                  '${a['id'] ?? a['appId'] ?? 0}') ??
                              0,
                          child: Text('${a['name'] ?? a['appName'] ?? '应用'}',
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null || v == _appId) return;
                      setState(() => _appId = v);
                      _load(clear: true);
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              decoration: BoxDecoration(
                  color: const Color(0xFF10243D),
                  borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                _rangeBtn('今日', 'today'),
                _rangeBtn('近7天', 'week'),
              ]),
            ),
          ],
        ),
      ],
    );
  }

  Widget _rangeBtn(String label, String value) {
    final active = _range == value;
    return GestureDetector(
      onTap: () {
        if (_range == value) return;
        setState(() => _range = value);
        _load(clear: true);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF1D7EF0) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(label,
            style: TextStyle(
                color: active ? Colors.white : Colors.white60,
                fontSize: 12,
                fontWeight: active ? FontWeight.bold : FontWeight.normal)),
      ),
    );
  }

  Widget _kpiGrid(dynamic appCount) {
    final total = _requests['total'];
    final success = _requests['success'];
    final rate = (num.tryParse('${total ?? 0}') ?? 0) > 0
        ? '${((num.tryParse('${success ?? 0}') ?? 0) * 100 / (num.tryParse('$total') ?? 1)).toStringAsFixed(1)}%'
        : '—';
    final items = [
      ['单码应用', _num(appCount), '当前应用范围', Icons.apps,
          const Color(0xFF4DA3FF)],
      ['独立 IP 估算', _num(_requests['uniqueIPs']), '$_rangeLabel · 去重估算',
          Icons.location_on, const Color(0xFF3DDC97)],
      ['今日激活', _num(_inventory['activatedToday']), '首次激活 · 张', Icons.trending_up,
          const Color(0xFFFFB020)],
      ['使用中卡密', _num(_inventory['active']), '已激活、未到期、未禁用', Icons.vpn_key,
          const Color(0xFFB18CFF)],
      ['卡密请求次数', _num(total), '$_rangeLabel · 包含重复请求', Icons.bar_chart,
          const Color(0xFF4DA3FF)],
      ['请求成功率', rate, '$_rangeLabel · 成功 / 全部', Icons.check_circle,
          const Color(0xFF3DDC97)],
    ];
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final item in items)
          SizedBox(
            width: (MediaQuery.of(context).size.width - 14 * 2 - 10) / 2,
            child: _kpiCard(
              '${item[0]}',
              '${item[1]}',
              '${item[2]}',
              item[3] as IconData,
              item[4] as Color,
            ),
          ),
      ],
    );
  }

  Widget _kpiCard(
      String label, String value, String note, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFF0D2037),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF1D3652)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
            Expanded(
                child: Text(label,
                    style: const TextStyle(
                        color: Colors.white60, fontSize: 11))),
          ]),
          const SizedBox(height: 7),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Color(0xFF57708D), fontSize: 9)),
        ],
      ),
    );
  }

  Widget _panel(String title, Widget child, {String? subtitle}) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFF0D2037),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF1D3652)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
                width: 3,
                height: 14,
                decoration: BoxDecoration(
                    color: const Color(0xFF4DA3FF),
                    borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 7),
            Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600)),
            if (subtitle != null) ...[
              const Spacer(),
              Text(subtitle,
                  style: const TextStyle(
                      color: Colors.white38, fontSize: 10)),
            ],
          ]),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _barChart(List<MapEntry<String, num>> items,
      {Color color = const Color(0xFF4DA3FF)}) {
    if (items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
            child: Text('统计数据待接入',
                style: TextStyle(color: Colors.white38, fontSize: 12))),
      );
    }
    final maxValue = items.fold<num>(
        0, (prev, e) => e.value > prev ? e.value : prev);
    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final item in items.take(24))
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: FractionallySizedBox(
                          heightFactor: maxValue <= 0
                              ? 0
                              : (item.value / maxValue).toDouble().clamp(0.0, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                                color: color.withOpacity(0.75),
                                borderRadius: BorderRadius.circular(2)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text('${item.key}',
                        maxLines: 1,
                        style: const TextStyle(
                            color: Colors.white30, fontSize: 7)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _inventoryPanel() {
    final entries = <MapEntry<String, String>>[
      if (_inventory['active'] != null)
        MapEntry('使用中卡密', _num(_inventory['active'])),
      if (_inventory['unused'] != null)
        MapEntry('未激活卡密', _num(_inventory['unused'])),
      if (_inventory['expired'] != null)
        MapEntry('已过期', _num(_inventory['expired'])),
      if (_inventory['disabled'] != null)
        MapEntry('已禁用', _num(_inventory['disabled'])),
      if (_inventory['activatedToday'] != null)
        MapEntry('今日激活', _num(_inventory['activatedToday'])),
    ];
    if (entries.isEmpty) {
      entries.addAll(_inventory.entries
          .where((e) => e.value is num)
          .map((e) => MapEntry(e.key.toString(), _num(e.value))));
    }
    return _panel(
      '授权状态分布',
      entries.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                  child: Text('暂无库存数据',
                      style: TextStyle(color: Colors.white38, fontSize: 12))))
          : Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final e in entries)
                  Container(
                    width: (MediaQuery.of(context).size.width - 14 * 2 - 26 - 10) / 2,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10243D),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                            child: Text(e.key,
                                style: const TextStyle(
                                    color: Colors.white60, fontSize: 11))),
                        Text(e.value,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
              ],
            ),
      subtitle: '当前库存',
    );
  }

  Widget _requestTrendPanel() {
    final trend = _trend('trend');
    return _panel(
      '卡密请求趋势',
      Column(
        children: [
          _barChart(
            [
              for (final t in trend)
                MapEntry('${t['label'] ?? ''}',
                    num.tryParse('${t['success'] ?? 0}') ?? 0),
            ],
            color: const Color(0xFF3DDC97),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('成功请求 ${_num(_requests['success'])}',
                  style: const TextStyle(
                      color: Color(0xFF3DDC97), fontSize: 11)),
              const SizedBox(width: 16),
              Text('失败请求 ${_num(_requests['failed'])}',
                  style: const TextStyle(
                      color: Color(0xFFFF6B6B), fontSize: 11)),
              const Spacer(),
              Text(_rangeLabel,
                  style: const TextStyle(
                      color: Colors.white38, fontSize: 10)),
            ],
          ),
        ],
      ),
      subtitle: '$_rangeLabel · 次',
    );
  }

  Widget _regionMapPanel() {
    final regions = _regions();
    final maxValue = regions.fold<num>(
        0, (p, e) => (num.tryParse('${e['value'] ?? 0}') ?? 0) > p
            ? (num.tryParse('${e['value'] ?? 0}') ?? 0)
            : p);
    return _panel(
      '卡密请求地域分布',
      Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF0A192C),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF17324F)),
            ),
            child: regions.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 26),
                    child: Center(
                      child: Text('暂无可定位请求，收到请求后点亮对应地区',
                          style: TextStyle(
                              color: Colors.white38, fontSize: 12)),
                    ),
                  )
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final r in regions.take(12))
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF4DA3FF).withOpacity(
                                0.10 +
                                    (maxValue <= 0
                                            ? 0
                                            : (num.tryParse('${r['value'] ?? 0}') ??
                                                    0) /
                                                maxValue *
                                                0.35)
                                        .clamp(0.0, 0.45)),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                                color: const Color(0xFF4DA3FF)
                                    .withOpacity(0.25)),
                          ),
                          child: Text(
                            '${r['name'] ?? '-'} ${_num(r['value'])}',
                            style: const TextStyle(
                                color: Color(0xFFB9DCFF), fontSize: 11),
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _miniSummary('独立 IP', _num(_requests['uniqueIPs'])),
              _miniSummary('境外', _num(_requests['overseas'])),
              _miniSummary('未知', _num(_requests['unknown'])),
            ],
          ),
        ],
      ),
      subtitle: '$_rangeLabel · 按请求 IP 归属地聚合',
    );
  }

  Widget _miniSummary(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(label,
              style: const TextStyle(color: Colors.white38, fontSize: 10)),
          const SizedBox(height: 2),
          Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _regionPanel() {
    final regions = _regions();
    final maxValue = regions.fold<num>(
        0, (p, e) => (num.tryParse('${e['value'] ?? 0}') ?? 0) > p
            ? (num.tryParse('${e['value'] ?? 0}') ?? 0)
            : p);
    return _panel(
      '请求地域排行',
      regions.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                  child: Text('暂无地域请求数据',
                      style: TextStyle(color: Colors.white38, fontSize: 12))))
          : Column(
              children: [
                for (var i = 0; i < regions.length && i < 8; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        SizedBox(
                            width: 18,
                            child: Text('${i + 1}',
                                style: TextStyle(
                                    color: i < 3
                                        ? const Color(0xFFFFB020)
                                        : Colors.white38,
                                    fontSize: 12))),
                        SizedBox(
                          width: 56,
                          child: Text('${regions[i]['name'] ?? '-'}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 11)),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: maxValue <= 0
                                  ? 0
                                  : (num.tryParse(
                                              '${regions[i]['value'] ?? 0}') ??
                                          0) /
                                      maxValue,
                              minHeight: 6,
                              backgroundColor: const Color(0xFF152C46),
                              valueColor: const AlwaysStoppedAnimation(
                                  Color(0xFF4DA3FF)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                            width: 42,
                            child: Text(_num(regions[i]['value']),
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 11))),
                      ],
                    ),
                  ),
              ],
            ),
      subtitle: '$_rangeLabel · 次',
    );
  }

  Widget _recentPanel() {
    final recent = _recent();
    return _panel(
      '最近卡密请求',
      recent.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                  child: Text('暂无卡密请求记录',
                      style: TextStyle(color: Colors.white38, fontSize: 12))))
          : Column(
              children: [
                for (final e in recent.take(8))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 64,
                          child: Text(_timeOf('${e['time'] ?? ''}'),
                              style: const TextStyle(
                                  color: Colors.white38, fontSize: 10)),
                        ),
                        SizedBox(
                          width: 72,
                          child: Text('${e['region'] ?? '-'}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white60, fontSize: 10)),
                        ),
                        Expanded(
                          child: Text(
                            '${e['action'] ?? ''}${e['success'] == true || e['success'] == 1 ? '成功' : '失败'}',
                            style: TextStyle(
                                color: e['success'] == true ||
                                        e['success'] == 1
                                    ? const Color(0xFF3DDC97)
                                    : const Color(0xFFFF6B6B),
                                fontSize: 10),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
      subtitle: '最新 ${recent.length > 6 ? 6 : recent.length} 条',
    );
  }

  String _timeOf(String raw) {
    final d = DateTime.tryParse(raw) ?? DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(raw) ?? 0);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }
}
