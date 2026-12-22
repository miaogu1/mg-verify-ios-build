import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../widgets/glass.dart';

/// 会员应用-签到日志（独立页面，不再放进等级页的多个 Tab）
class VipSignLogPage extends StatefulWidget {
  const VipSignLogPage({super.key, this.embedded = false, this.appId});

  final bool embedded;
  final String? appId;

  @override
  State<VipSignLogPage> createState() => _VipSignLogPageState();
}

class _VipSignLogPageState extends State<VipSignLogPage> {
  String _appId = '';
  final List<Map<String, dynamic>> _list = [];
  bool _loading = false;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (widget.appId ?? args?['appId'] ?? '').toString();
    _load();
  }

  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is Map) {
      if (data['data'] is List) {
        data = data['data'];
      } else if (data['records'] is List) {
        data = data['records'];
      } else if (data['list'] is List) {
        data = data['list'];
      }
    }
    if (data is List) {
      return data
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
    return [];
  }

  String _str(Map<String, dynamic> m, String key, [String fallback = '-']) {
    final v = m[key];
    return v == null ? fallback : v.toString();
  }

  Future<void> _load() async {
    if (_appId.isEmpty) return;
    setState(() => _loading = true);
    try {
      final res = await Api.getVipUserSigns({
        'appId': _appId,
        'current': 1,
        'pagesSize': 50,
      });
      if (!mounted) return;
      setState(() {
        _list
          ..clear()
          ..addAll(_extractList(res));
      });
    } catch (_) {
      // 接口层已提示，这里保持空列表
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = Stack(
      children: [
        const GlassBackground(),
        RefreshIndicator(
          onRefresh: _load,
          child: _loading && _list.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _list.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 180),
                        Center(
                          child: Text('暂无签到记录',
                              style: TextStyle(color: AppColors.textLight)),
                        ),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: _list.map(_card).toList(),
                    ),
        ),
      ],
    );
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(title: const Text('会员签到日志')),
      body: body,
    );
  }

  Widget _card(Map<String, dynamic> m) {
    final username = _str(m, 'username', _str(m, 'userName', '-'));
    final signTime =
        _str(m, 'signTime', _str(m, 'createTime', _str(m, 'time', '-')));
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      radius: 12,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(username,
                    style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.textMain,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('签到时间：$signTime',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textLight)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
