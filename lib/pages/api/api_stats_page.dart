import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../widgets/glass.dart';

/// 接口统计页（对应后端 web 后台 /dev/api_count）
/// 展示调用量总览、调用趋势（近14天）、应用调用排行（Top10）、最近调用明细。
/// 数据源：GET /api-invoke-record 与 /api-invoke-record/options
class ApiStatsPage extends StatefulWidget {
  const ApiStatsPage({super.key});

  @override
  State<ApiStatsPage> createState() => _ApiStatsPageState();
}

class _ApiStatsPageState extends State<ApiStatsPage> {
  bool _loading = true;
  bool _empty = false;

  // 筛选
  final List<Map<String, dynamic>> _apps = []; // {id,name}
  final List<Map<String, dynamic>> _apis = []; // {bizKey,label}
  int _appId = 0;
  String _bizKey = '';

  // 数据
  List<Map<String, dynamic>> _records = []; // 接口调用明细
  List<_TrendPoint> _trend = []; // 近14天趋势
  List<_RankItem> _rank = []; // 应用调用排行
  int _total = 0;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    setState(() => _loading = true);
    // 加载筛选项与数据
    try {
      final op = await Api.getApiInvokeRecordOptions();
      final od = op['data'];
      if (od is Map<String, dynamic>) {
        final apps = od['apps'];
        if (apps is List) {
          _apps
            ..clear()
            ..addAll(apps.whereType<Map>().map((e) {
              final m = e.cast<String, dynamic>();
              return {'id': m['id'], 'name': m['name']?.toString() ?? ''};
            }));
        }
        final apis = od['apis'];
        if (apis is List) {
          _apis
            ..clear()
            ..addAll(apis.whereType<Map>().map((e) {
              final m = e.cast<String, dynamic>();
              return {
                'bizKey': m['bizKey']?.toString() ?? '',
                'label': m['label']?.toString() ?? '',
              };
            }));
        }
      }
    } catch (_) {
      // 选项加载失败不影响主流程
    }
    await _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    _empty = false;
    final params = <String, dynamic>{
      'current': 1,
      'pagesSize': 500,
      'appId': _appId,
    };
    if (_bizKey.isNotEmpty) params['bizKey'] = _bizKey;
    try {
      final res = await Api.getApiInvokeRecords(params);
      final data = res['data'];
      final List<Map<String, dynamic>> list;
      final total = data is Map ? (data['total'] ?? 0) : 0;
      final rows = data is Map ? data['data'] : null;
      if (rows is List) {
        list = rows.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      } else {
        list = [];
      }
      if (mounted) {
        setState(() {
          _records = list;
          _total = total is num ? total.toInt() : list.length;
          _buildTrend(list);
          _buildRank(list);
          _empty = list.isEmpty;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _empty = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _str(dynamic v) => v?.toString() ?? '';

  /// 按最近14天聚合 createTime 得到调用趋势
  void _buildTrend(List<Map<String, dynamic>> list) {
    final days = <_TrendPoint>[];
    final now = DateTime.now();
    for (var i = 13; i >= 0; i--) {
      final d = DateTime(now.year, now.month, now.day - i);
      days.add(_TrendPoint(
        label: '${_p2(d.month)}-${_p2(d.day)}',
        key: '${d.year}-${_p2(d.month)}-${_p2(d.day)}',
        count: 0,
      ));
    }
    final map = {for (final p in days) p.key: p};
    for (final e in list) {
      final t = _str(e['createTime']);
      final dt = DateTime.tryParse(t);
      if (dt != null) {
        final key = '${dt.year}-${_p2(dt.month)}-${_p2(dt.day)}';
        if (map[key] != null) map[key]!.count += 1;
      }
    }
    _trend = days;
  }

  /// 按应用名聚合调用次数，取 Top10
  void _buildRank(List<Map<String, dynamic>> list) {
    final m = <String, int>{};
    for (final e in list) {
      final name = _str(e['appName']);
      if (name.isEmpty) continue;
      m[name] = (m[name] ?? 0) + 1;
    }
    final entries = m.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    _rank = entries.take(10).map((e) => _RankItem(e.key, e.value)).toList();
  }

  String _p2(int v) => v.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('接口统计'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.textSub),
            onPressed: _load,
            tooltip: '刷新',
          ),
        ],
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
            children: [
              _buildFilterBar(),
              Expanded(
                child: _loading && _records.isEmpty
                    ? Center(
                        child: CircularProgressIndicator(
                            color: AppColors.primary))
                    : _empty && _records.isEmpty
                        ? const Center(
                            child: Text('暂无调用数据',
                                style: TextStyle(
                                    fontSize: 14, color: AppColors.textLight)))
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(12),
                              children: [
                                _buildStatCards(),
                                const SizedBox(height: 12),
                                _buildTrendCard(),
                                const SizedBox(height: 12),
                                _buildRankCard(),
                                const SizedBox(height: 12),
                                _buildDetailCard(),
                              ],
                            ),
                          ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      color: Colors.white.withOpacity(0.5),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<int>(
              initialValue: _appId,
              isDense: true,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                border: OutlineInputBorder(),
                labelText: '应用',
              ),
              items: [
                const DropdownMenuItem(value: 0, child: Text('全部应用')),
                for (final a in _apps)
                  DropdownMenuItem(
                    value: (a['id'] ?? 0) as int,
                    child: Text(_str(a['name']),
                        overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) {
                setState(() => _appId = v ?? 0);
                _load();
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _bizKey,
              isDense: true,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                border: OutlineInputBorder(),
                labelText: '接口',
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('全部接口')),
                for (final a in _apis)
                  DropdownMenuItem(
                    value: _str(a['bizKey']),
                    child: Text(_str(a['label']),
                        overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) {
                setState(() => _bizKey = v ?? '');
                _load();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCards() {
    final appCount = _rank.length;
    return Row(
      children: [
        Expanded(
          child: _statCard('总调用量', '$_total', '所有接口调用统计',
              AppColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _statCard('活跃应用数', '$appCount', '产生调用的应用',
              AppColors.accentGreen),
        ),
      ],
    );
  }

  Widget _statCard(String label, String value, String footer, Color color) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style:
                  const TextStyle(fontSize: 12, color: AppColors.textLight)),
          const SizedBox(height: 6),
          Text(value,
              style: TextStyle(
                  fontSize: 22, fontWeight: FontWeight.bold, color: color)),
          const SizedBox(height: 4),
          Text(footer,
              style:
                  const TextStyle(fontSize: 11, color: AppColors.textLight)),
        ],
      ),
    );
  }

  Widget _buildTrendCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('调用趋势分析（近14天）',
              style: TextStyle(
                  fontSize: 15,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          if (_trend.every((t) => t.count == 0))
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text('近14天暂无调用',
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textLight)),
              ),
            )
          else
            SizedBox(height: 180, child: TrendLineChart(points: _trend)),
        ],
      ),
    );
  }

  Widget _buildRankCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('应用调用排行（Top 10）',
              style: TextStyle(
                  fontSize: 15,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          if (_rank.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text('暂无排行数据',
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textLight)),
              ),
            )
          else
            RankBarChart(items: _rank),
        ],
      ),
    );
  }

  Widget _buildDetailCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('最近调用明细',
              style: TextStyle(
                  fontSize: 15,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          if (_records.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 30),
              child: Center(
                child: Text('暂无明细',
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textLight)),
              ),
            )
          else
            for (final r in _records.take(30))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_str(r['apiLabel']),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 13, color: AppColors.textMain)),
                          const SizedBox(height: 2),
                          Text(
                            '${_str(r['appName'])} · ${_str(r['createTime'])}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: AppColors.textLight),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _TrendPoint {
  final String label;
  final String key;
  int count;
  _TrendPoint({required this.label, required this.key, required this.count});
}

class _RankItem {
  final String name;
  final int count;
  _RankItem(this.name, this.count);
}

/// 调用趋势折线图（CustomPainter 自绘，带渐变填充）
class TrendLineChart extends StatelessWidget {
  final List<_TrendPoint> points;
  const TrendLineChart({super.key, required this.points});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      return CustomPaint(
        size: Size(c.maxWidth, c.maxHeight),
        painter: _TrendPainter(points),
      );
    });
  }
}

class _TrendPainter extends CustomPainter {
  final List<_TrendPoint> points;
  _TrendPainter(this.points);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    const padL = 30.0, padR = 10.0, padT = 10.0, padB = 22.0;
    final w = size.width - padL - padR;
    final h = size.height - padT - padB;
    if (w <= 0 || h <= 0) return;

    final maxV = points.fold<int>(0, (m, p) => p.count > m ? p.count : m);
    final maxY = maxV < 1 ? 1 : maxV.toDouble();

    // 网格虚线
    final grid = Paint()
      ..color = const Color(0xFFEFF3F7)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = padT + h - (h * i / 4);
      canvas.drawLine(Offset(padL, y), Offset(size.width - padR, y), grid);
    }

    final stepX = w / (points.length - 1);
    final pts = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final x = padL + stepX * i;
      final y = padT + h - (points[i].count / maxY * h);
      pts.add(Offset(x, y));
    }

    if (points.any((p) => p.count > 0)) {
      final linePaint = Paint()
        ..color = const Color(0xFF1890FF)
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, linePaint);

      // 渐变填充
      final fillPath = Path.from(path)
        ..lineTo(pts.last.dx, padT + h)
        ..lineTo(pts.first.dx, padT + h)
        ..close();
      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF1890FF).withOpacity(0.30),
            const Color(0xFF1890FF).withOpacity(0.02),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
      canvas.drawPath(fillPath, fillPaint);

      // 数据点
      final dot = Paint()..color = const Color(0xFF1890FF);
      for (final p in pts) {
        canvas.drawCircle(p, 3, dot);
      }
    }

    // X 轴标签（每 2 个显示一个，避免拥挤）
    final labelStyle = TextStyle(fontSize: 9, color: AppColors.textLight);
    for (var i = 0; i < points.length; i++) {
      final show = points.length <= 8 || i % 2 == 0 || i == points.length - 1;
      if (!show) continue;
      final tp = TextPainter(
        text: TextSpan(text: points[i].label, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = (pts[i].dx - tp.width / 2).clamp(padL, size.width - padR - tp.width);
      tp.paint(canvas, Offset(x, padT + h + 8));
    }

    // Y 轴最大值标注（顶部）
    final tp = TextPainter(
      text: TextSpan(
          text: '$maxV',
          style: TextStyle(fontSize: 9, color: AppColors.textLight)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(padL - 6 - tp.width, padT));
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) => old.points != points;
}

/// 应用调用排行横向条形图（CustomPainter 自绘）
class RankBarChart extends StatelessWidget {
  final List<_RankItem> items;
  const RankBarChart({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    final maxCount = items.fold<int>(1, (m, i) => i.count > m ? i.count : m);
    return Column(
      children: [
        for (final it in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Text('${items.indexOf(it) + 1}',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: items.indexOf(it) < 3
                              ? AppColors.warning
                              : AppColors.textLight)),
                ),
                SizedBox(
                  width: 34,
                  child: Text(
                    '${it.count}',
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textSub, decoration: TextDecoration.none),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 34,
                    child: LayoutBuilder(builder: (context, c) {
                      final barW = c.maxWidth * (it.count / maxCount);
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          width: barW,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                const Color(0xFF36CFC9),
                                const Color(0xFF13C2C2),
                              ],
                            ),
                            borderRadius: const BorderRadius.only(
                              topRight: Radius.circular(4),
                              bottomRight: Radius.circular(4),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                it.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 11, color: Color(0xFF07504E)),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}