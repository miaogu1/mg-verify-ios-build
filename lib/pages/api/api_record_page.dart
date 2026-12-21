import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// API调用记录页（路由 '/apiRecord'，arguments {'appId': ...}）
/// 对应 uni-app 的 apiRecord.vue：展示应用 API 接口的调用记录。
class ApiRecordPage extends StatefulWidget {
  const ApiRecordPage({super.key});

  @override
  State<ApiRecordPage> createState() => _ApiRecordPageState();
}

class _ApiRecordPageState extends State<ApiRecordPage> {
  String _appId = '';
  bool _didInit = false;

  List<Map<String, dynamic>> _list = [];
  int _current = 1;
  bool _loading = false;
  bool _hasMore = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInit) return;
    _didInit = true;
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final app = args?['app'];
    if (app is Map) {
      final map = app.cast<String, dynamic>();
      _appId = (map['id'] ?? map['appId'] ?? '').toString();
    } else {
      _appId = (args?['appId'] ?? '').toString();
    }
    _load(1);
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
      return data.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    return [];
  }

  Future<void> _load(int page) async {
    if (_loading) return;
    if (_appId.isEmpty) return;
    setState(() => _loading = true);
    try {
      final res = await Api.getApiInvokeRecords({
        'appId': _appId,
        'current': page,
        'pagesSize': 20,
      });
      final list = _extractList(res);
      final data = res['data'];
      var total = 0;
      if (data is Map) {
        total = int.tryParse((data['total'] ?? 0).toString()) ?? 0;
      }
      if (mounted) {
        setState(() {
          if (page == 1) {
            _list = list;
          } else {
            _list = [..._list, ...list];
          }
          _current = page;
          _hasMore = total > _list.length || list.length >= 20;
        });
      }
    } catch (_) {
      showToast('调用记录加载失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _loadMore() {
    if (!_hasMore || _loading) return;
    _load(_current + 1);
  }

  String _str(dynamic v) => v?.toString() ?? '';

  /// 调用结果状态（0=成功，其他=失败）
  bool _isSuccess(Map<String, dynamic> e) {
    final v = int.tryParse((e['status'] ?? e['code'] ?? 0).toString()) ?? 0;
    return v == 0 || v == 1;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('API调用记录'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: () => _load(1),
            child: _loading && _list.isEmpty
                ? Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  )
                : _list.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 120),
                          Center(
                            child: Text(
                              '暂无调用记录',
                              style: TextStyle(
                                  fontSize: 14, color: AppColors.textLight),
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(12),
                        itemCount: _list.length + (_hasMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= _list.length) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Center(
                                child: GestureDetector(
                                  onTap: _loadMore,
                                  child: const Text(
                                    '加载更多...',
                                    style: TextStyle(
                                        fontSize: 13, color: AppColors.textLight),
                                  ),
                                ),
                              ),
                            );
                          }
                          return _buildRecordCard(_list[index]);
                        },
                      ),
          ),
        ],
      ),
    );
  }

  /// 调用记录卡片
  Widget _buildRecordCard(Map<String, dynamic> item) {
    final success = _isSuccess(item);
    // 接口调用状态字段（兼容 code / status / success）
    final statusText = _successText(item);
    final invokeTime = _str(item['invokeTime']).isNotEmpty
        ? _str(item['invokeTime'])
        : (_str(item['createTime']).isNotEmpty
            ? _str(item['createTime'])
            : _str(item['time']));

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: (success
                          ? AppColors.success
                          : AppColors.danger)
                      .withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  success ? Icons.check_circle : Icons.cancel,
                  color: success ? AppColors.success : AppColors.danger,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _str(item['interfaceName']).isNotEmpty
                          ? _str(item['interfaceName'])
                          : (_str(item['name']).isNotEmpty
                              ? _str(item['name'])
                              : '调用接口'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.textMain,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '调用状态：$statusText',
                      style: TextStyle(
                        fontSize: 12,
                        color: success ? AppColors.success : AppColors.danger,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _infoRow('接口URI',
              _str(item['uri']).isNotEmpty ? _str(item['uri']) : _str(item['url']),
              monospace: true),
          _infoRow('请求IP', _str(item['ip'] ?? item['ipAddress'])),
          _infoRow('请求方式', _str(item['method'])),
          if (_str(item['params']).isNotEmpty)
            _infoRow('请求参数', _str(item['params']), multiline: true),
          if (_str(item['result']).isNotEmpty ||
              _str(item['response']).isNotEmpty ||
              _str(item['msg']).isNotEmpty)
            _infoRow(
              '返回内容',
              _str(item['result']).isNotEmpty
                  ? _str(item['result'])
                  : (_str(item['response']).isNotEmpty
                      ? _str(item['response'])
                      : _str(item['msg'])),
              multiline: true,
            ),
          if (_str(item['useTime']).isNotEmpty ||
              _str(item['duration']).isNotEmpty || _str(item['timeConsuming']).isNotEmpty)
            _infoRow(
              '耗时',
              _str(item['useTime']).isNotEmpty
                  ? '${_str(item['useTime'])} ms'
                  : (_str(item['duration']).isNotEmpty
                      ? '${_str(item['duration'])} ms'
                      : '${_str(item['timeConsuming'])} ms'),
            ),
          if (invokeTime.isNotEmpty)
            _infoRow('调用时间', invokeTime),
        ],
      ),
    );
  }

  /// 计算调用状态文案
  String _successText(Map<String, dynamic> item) {
    if (item['success'] != null) {
      final v = (item['success'] ?? false).toString();
      return v == 'true' || v == '1' ? '成功' : '失败';
    }
    return _isSuccess(item) ? '成功' : '失败';
  }

  Widget _infoRow(String label, String value,
      {bool monospace = false, bool multiline = false}) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label：',
              style:
                  const TextStyle(fontSize: 12, color: AppColors.textLight)),
          Expanded(
            child: multiline
                ? Text(
                    value,
                    style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSub,
                        height: 1.4),
                  )
                : Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSub,
                      fontFamily: monospace ? 'monospace' : null,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}