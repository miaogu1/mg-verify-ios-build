import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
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
  final Set<int> _selected = {};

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
        _selected.clear();
      });
    } catch (_) {
      // 接口层已提示，这里保持空列表
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<int> get _pageIds =>
      _list.map(_recordId).whereType<int>().toList();

  int? _recordId(Map<String, dynamic> m) =>
      int.tryParse(_str(m, 'id', ''));

  bool get _allPageSelected {
    final ids = _pageIds;
    return ids.isNotEmpty && ids.every(_selected.contains);
  }

  void _toggleSelectAllPage() {
    final ids = _pageIds;
    if (ids.isEmpty) return;
    setState(() {
      if (_allPageSelected) {
        _selected.removeAll(ids);
      } else {
        _selected.addAll(ids);
      }
    });
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空签到档案'),
        content: Text('将永久删除本应用全部 $_total 条签到记录，无法恢复，确定继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('永久清空'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final res = await Api.deleteVipUserSigns(_appId);
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '签到档案已清空', success: true);
        setState(() {
          _selected.clear();
          _current = 1;
        });
        await _load();
      }
    } catch (_) {
      // 已提示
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
                      padding: EdgeInsets.fromLTRB(
                          16, 16, 16, _selected.isEmpty ? 16 : 90),
                      children: [
                        if (_total > 0)
                          Row(
                            children: [
                              Text('共 $_total 条签到记录',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textLight)),
                              const Spacer(),
                              TextButton.icon(
                                onPressed: _clearAll,
                                icon: const Icon(Icons.delete_outline, size: 18),
                                label: const Text('清空本应用档案',
                                    style: TextStyle(fontSize: 12)),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.danger,
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                            ],
                          ),
                        if (_list.isNotEmpty) _buildSelectToolbar(),
                        ..._list.map(_card),
                        if (_total > 0) _buildPagination(),
                      ],
                    ),
        ),
        if (_selected.isNotEmpty)
          Positioned(
            left: 16,
            right: 16,
            bottom: 12,
            child: _buildFloatingBar(),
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
                onPressed: _current > 1 ? () => _goPage(1) : null,
                child: const Text('首页'),
              ),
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
              TextButton(
                onPressed: _current < pages ? () => _goPage(pages) : null,
                child: const Text('尾页'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSelectToolbar() {
    final allChecked = _allPageSelected;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.only(left: 4, right: 4, bottom: 6),
      child: Row(
        children: [
          InkWell(
            onTap: _toggleSelectAllPage,
            child: Row(
              children: [
                Icon(
                  allChecked
                      ? Icons.check_box
                      : Icons.check_box_outline_blank,
                  size: 20,
                  color: allChecked ? AppColors.info : AppColors.textLight,
                ),
                const SizedBox(width: 6),
                Text('全选本页',
                    style: TextStyle(
                        fontSize: 13,
                        color: allChecked
                            ? AppColors.info
                            : AppColors.textMain)),
              ],
            ),
          ),
          const Spacer(),
          Text(
            _selected.isNotEmpty
                ? '已选 ${_selected.length} 条'
                : '本页共 ${_list.length} 条',
            style: const TextStyle(fontSize: 12, color: AppColors.textLight),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.88),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.12),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Text('已选 ${_selected.length}',
              style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w600)),
          const Spacer(),
          TextButton(
            onPressed: _clearAll,
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('清空本应用档案'),
          ),
          TextButton(
            onPressed: () => setState(_selected.clear),
            child: const Text('取消'),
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
    final id = _recordId(m);
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      radius: 12,
      child: Row(
        children: [
          if (id != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                setState(() {
                  if (_selected.contains(id)) {
                    _selected.remove(id);
                  } else {
                    _selected.add(id);
                  }
                });
              },
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Icon(
                  _selected.contains(id)
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: _selected.contains(id)
                      ? AppColors.info
                      : AppColors.textLight,
                ),
              ),
            ),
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
