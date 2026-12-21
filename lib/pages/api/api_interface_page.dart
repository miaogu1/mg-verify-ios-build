import 'package:flutter/material.dart';
import '../../core/network/api.dart';

/// 平台 API 文档目录，只读。自定义接口在扩展接口页面配置。
class ApiInterfacePage extends StatefulWidget {
  const ApiInterfacePage({super.key});
  @override
  State<ApiInterfacePage> createState() => _ApiInterfacePageState();
}

class _ApiInterfacePageState extends State<ApiInterfacePage> {
  final List<Map<String, dynamic>> _items = [];
  int _page = 1, _total = 0;
  bool _loading = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final next = reset ? 1 : _page + 1;
      final res = await Api.getApiInterface({'current': next, 'pagesSize': 20});
      dynamic rows = res['data'];
      final total = res['total'] ?? (rows is Map ? rows['total'] : null);
      if (rows is Map) rows = rows['records'] ?? rows['data'] ?? rows['list'];
      if (rows is! List) throw Exception('接口目录返回格式错误');
      if (!mounted) return;
      if (reset) _items.clear();
      _items.addAll(
          rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
      _page = next;
      _total = int.tryParse('$total') ?? _items.length;
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('接口文档')),
        body: RefreshIndicator(
            onRefresh: () => _load(reset: true),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                const Text('平台接口目录。需要自定义业务接口时，请使用扩展接口功能。'),
                if (_error != null) Text(_error!),
                for (final item in _items)
                  Card(
                      child: ListTile(
                    title:
                        Text('${item['description'] ?? item['apiId'] ?? '接口'}'),
                    subtitle: SelectableText(
                        '${item['methods'] ?? ''}  ${item['addr'] ?? ''}'),
                  )),
                if (_loading) const Center(child: CircularProgressIndicator()),
                if (!_loading && (_items.length < _total || _error != null))
                  TextButton(
                      onPressed: () => _load(reset: _items.isEmpty),
                      child: const Text('加载更多 / 重试')),
              ],
            )),
      );
}
