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
  int _total = 0;
  int _current = 1;
  static const int _pagesSize = 20;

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
        'current': _current,
        'pagesSize': _pagesSize,
      });
      if (!mounted) return;
      final list = _extractList(res);
      list.sort((a, b) => _str(
              b,
              'signTime',
              _str(b, 'createTime',
                  _str(b, 'sign_time', _str(b, 'time', ''))))
          .compareTo(_str(
              a,
              'signTime',
              _str(a, 'createTime',
                  _str(a, 'sign_time', _str(a, 'time', ''))))));
      final data = res['data'];
      final total = data is Map
          ? (int.tryParse('${data['total'] ?? 0}') ?? 0)
          : 0;
      setState(() {
        _list
          ..clear()
          ..addAll(list);
        _total = total;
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
                      children: [
                        if (_total > 0)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text('共 $_total 条签到记录',
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textLight)),
                          ),
                        ..._list.map(_card),
                        if (_total > 0) _buildPagination(),
                      ],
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

  int get _totalPages =>
      _total <= 0 ? 1 : ((_total + _pagesSize - 1) ~/ _pagesSize);

  void _goPage(int page) {
    if (page < 1 || page > _totalPages || page == _current) return;
    setState(() => _current = page);
    _load();
  }

  Widget _buildPagination() {
    final pages = _totalPages;
    return GlassCard(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      radius: 14,
      shadow: false,
      child: Column(
        children: [
          Text('第 $_current/$pages 页 · 共 $_total 条',
              style: const TextStyle(fontSize: 12, color: AppColors.textSub)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: _current > 1 ? () => _goPage(_current - 1) : null,
                child: const Text('上一页'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed:
                    _current < pages ? () => _goPage(_current + 1) : null,
                child: const Text('下一页'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> m) {
    final nickname = _str(m, 'nickname', '').trim();
    final username = _str(m, 'username', _str(m, 'userName', '-'));
    final displayName = nickname.isNotEmpty && nickname != '-'
        ? nickname
        : (username.isNotEmpty && username != '-' ? username : '未设置昵称');
    final userId = _str(m, 'userId', _str(m, 'user_id', '-'));
    final recordId = _str(m, 'id', '-');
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
                Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: AppColors.primary.withOpacity(0.12),
                      child: Text(
                        displayName.substring(0, 1),
                        style: TextStyle(
                            fontSize: 14,
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(displayName,
                              style: const TextStyle(
                                  fontSize: 15,
                                  color: AppColors.textMain,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text('@$username',
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textLight)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text('会员编号：#$userId',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSub)),
                const SizedBox(height: 4),
                Text('签到时间：$signTime',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textLight)),
                if (recordId.isNotEmpty && recordId != '-') ...[
                  const SizedBox(height: 4),
                  Text('记录编号：$recordId',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textLight)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
