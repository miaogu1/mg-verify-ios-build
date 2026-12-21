import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 开发者端站内信（对应网页端 /dev/message）
///
/// 消息列表：GET /message/list/{type}，入参 current / pagesSize / type，
/// 返回 data.total + data.data，消息元素含：
///   id / title / messageType / readStatus(0未读 1已读) /
///   senderAdminName / messageCreateTime / readTime。
///
/// 点击消息：标记已读（GET /message/read/{id}）并拉取详情
/// （GET /message/details?messageUserId=）弹窗展示内容。
class DeveloperMessagePage extends StatefulWidget {
  const DeveloperMessagePage({super.key});

  @override
  State<DeveloperMessagePage> createState() => _DeveloperMessagePageState();
}

class _DeveloperMessagePageState extends State<DeveloperMessagePage> {
  final ScrollController _scrollController = ScrollController();
  final List<Map<String, dynamic>> _messages = [];
  int _current = 1;
  static const int _pageSize = 10;
  bool _loading = false;
  bool _hasMore = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// 触底加载更多
  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      _loadMore();
    }
  }

  /// 首次加载 / 下拉刷新
  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final res = await Api.developerMessageList('1',
          {'current': 1, 'pagesSize': _pageSize, 'title': '', 'type': 1});
      if (!mounted) return;
      final list = _extractList(res);
      setState(() {
        _messages
          ..clear()
          ..addAll(list);
        _current = 1;
        _hasMore = list.length >= _pageSize;
      });
    } catch (_) {
      if (mounted) setState(() => _hasMore = false);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 触底分页加载（current 递增）
  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    setState(() => _loading = true);
    try {
      final next = _current + 1;
      final res = await Api.developerMessageList('1',
          {'current': next, 'pagesSize': _pageSize, 'title': '', 'type': 1});
      if (!mounted) return;
      final list = _extractList(res);
      setState(() {
        _messages.addAll(list);
        _current = next;
        _hasMore = list.length >= _pageSize;
      });
    } catch (_) {
      if (mounted) setState(() => _hasMore = false);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 从响应中提取 data.data 消息数组
  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    final data = res['data'];
    if (data is Map && data['data'] is List) {
      return (data['data'] as List)
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
    return [];
  }

  /// 全部标记已读
  Future<void> _readAll() async {
    try {
      final res = await Api.developerMessageReadAll();
      if (!mounted) return;
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '已全部标记已读', success: true);
        _load();
      } else {
        showToast(res['msg']?.toString() ?? '操作失败');
      }
    } catch (_) {
      // 错误提示已由请求层统一弹出
    }
  }

  /// 点击消息：标记已读 + 拉取详情弹窗
  Future<void> _openMessage(Map<String, dynamic> msg) async {
    final id = '${msg['id']}';
    // 未读则先标记已读（本地同步更新红点）
    if ((msg['readStatus'] ?? 0).toString() == '0') {
      try {
        await Api.developerMessageRead(id);
      } catch (_) {}
      if (mounted) {
        setState(() {
          msg['readStatus'] = 1;
        });
      }
    }
    // 拉取详情内容
    String content = '';
    try {
      final res = await Api.developerMessageDetail(id);
      final data = res['data'];
      if (data is Map) {
        final map = data.cast<String, dynamic>();
        content = (map['content'] ??
                map['messageContent'] ??
                map['message'] ??
                '')
            .toString();
      } else if (data != null) {
        content = '$data';
      }
    } catch (_) {
      // 详情拉取失败仍展示列表已有信息
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(msg['title']?.toString() ?? '消息详情'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                content.isEmpty ? '暂无内容' : content,
                style: const TextStyle(fontSize: 14, height: 1.6),
              ),
              const SizedBox(height: 14),

              Text(
                '时间：${msg['messageCreateTime'] ?? ''}',
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textLight),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: GlassNavBar(
        title: '站内信',
        actions: [
          TextButton(
            onPressed: _readAll,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(0, 40),
            ),
            child: Text(
              '全部已读',
              style: TextStyle(color: AppColors.primary, fontSize: 13),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _load,
            child: _messages.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 160),
                      if (_loading)
                        Center(
                          child: CircularProgressIndicator(
                              color: AppColors.primary),
                        )
                      else
                        const Column(
                          children: [
                            Icon(Icons.notifications_none,
                                size: 56, color: AppColors.textLight),
                            SizedBox(height: 12),
                            Text('暂无消息',
                                style: TextStyle(
                                    fontSize: 14,
                                    color: AppColors.textLight)),
                          ],
                        ),
                    ],
                  )
                : ListView.builder(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    itemCount: _messages.length + (_hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index >= _messages.length) {
                        return Padding(
                          padding: const EdgeInsets.all(12),
                          child: Center(
                            child: _loading
                                ? SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.primary),
                                  )
                                : const Text('没有更多了',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textLight)),
                          ),
                        );
                      }
                      return _buildMessageCard(_messages[index]);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  /// 消息卡片：标题 / 发送人 / 时间 / 未读红点
  Widget _buildMessageCard(Map<String, dynamic> msg) {
    final unread = (msg['readStatus'] ?? 0).toString() == '0';
    final title = msg['title']?.toString() ?? '';
    final time = msg['messageCreateTime']?.toString() ?? '';
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      radius: 14,
      onTap: () => _openMessage(msg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // 未读红点
              if (unread) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: AppColors.danger,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  title.isEmpty ? '未命名消息' : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: unread ? FontWeight.bold : FontWeight.w500,
                    color: AppColors.textMain,
                  ),
                ),
              ),
              if (unread)
                const Text(
                  '未读',
                  style: TextStyle(fontSize: 11, color: AppColors.danger),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [

              if (time.isNotEmpty)
                Text(
                  time,
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textLight),
                ),
            ],
          ),
        ],
      ),
    );
  }
}