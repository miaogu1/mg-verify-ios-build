import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/common.dart';
import '../../widgets/glass.dart';

/// 活动列表页（对应 uni-app 的 activityList.vue）
class ActivityListPage extends StatefulWidget {
  const ActivityListPage({super.key});

  @override
  State<ActivityListPage> createState() => _ActivityListPageState();
}

class _ActivityListPageState extends State<ActivityListPage> {
  List<Map<String, dynamic>> _activities = [];
  bool _loading = true;
  final int _page = 1;
  final int _pageSize = 10;

  /// 已参与活动 id 集合：参与成功后本地置灰，避免重复点击
  final Set<dynamic> _joinedIds = {};

  @override
  void initState() {
    super.initState();
    _loadActivities();
  }

  /// 加载活动列表
  Future<void> _loadActivities() async {
    setState(() => _loading = true);
    try {
      final res = await Api.getActivities({
        'current': _page,
        'pagesSize': _pageSize,
      });
      if (res['code'] == 1 && res['data'] != null) {
        dynamic data = res['data'];
        List<Map<String, dynamic>> list = [];
        if (data is Map && data['data'] is List) {
          list = (data['data'] as List)
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList();
        } else if (data is List) {
          list = data
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList();
        }
        if (mounted) {
          setState(() {
            // 解析 reward 字段
            _activities = list.map((activity) {
              final reward = Common.parseJsonField(activity['reward']);
              activity['reward'] = reward is Map
                  ? reward.cast<String, dynamic>()
                  : <String, dynamic>{};
              return activity;
            }).toList();
          });
        }
      } else {
        showToast(res['msg']?.toString() ?? '获取活动列表失败');
      }
    } catch (_) {
      showToast('网络请求失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 参与活动
  Future<void> _participateActivity(dynamic activityId) async {
    try {
      final res = await Api.participateInActivity(activityId.toString());
      final success = res['code'] == 1;
      // 只透传接口返回的 msg（参加成功 / 不在活动时间范围 / 已参加过 等），
      // 绝不自己追加“成功/失败”字眼覆盖它。
      final msg = res['msg']?.toString();
      if (msg != null && msg.isNotEmpty) {
        showToast(msg, success: success);
      }
      if (success && mounted) {
        setState(() => _joinedIds.add(activityId));
      }
    } catch (e) {
      // 异常时若接口带错误信息则透传，否则静默，不再弹自定义“参与活动失败”。
      final msg = e is Map ? e['msg']?.toString() : null;
      if (msg != null && msg.isNotEmpty) {
        showToast(msg, success: false);
      }
    }
  }

  /// 获取奖励 Map
  Map<String, dynamic> _rewardOf(Map<String, dynamic> activity) {
    final reward = activity['reward'];
    if (reward is Map) return reward.cast<String, dynamic>();
    return const {};
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(title: const Text('最新活动')),
      body: Stack(
        children: [
          const GlassBackground(),
          _buildBody(),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _activities.isEmpty) {
      return const Center(
        child: Text('加载中...', style: TextStyle(color: AppColors.textSub)),
      );
    }
    if (_activities.isEmpty) {
      return const Center(
        child: Text('暂无活动', style: TextStyle(color: AppColors.textLight)),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _activities.length,
      itemBuilder: (context, index) {
        final activity = _activities[index];
        return _buildActivityItem(activity);
      },
    );
  }

  /// 单个活动卡片
  Widget _buildActivityItem(Map<String, dynamic> activity) {
    final status = int.tryParse((activity['status'] ?? 0).toString()) ?? 0;
    final type = int.tryParse((activity['type'] ?? 0).toString()) ?? 0;
    final isActive = status == 0;
    final reward = _rewardOf(activity);

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 标题 + 状态
          Row(
            children: [
              Expanded(
                child: Text(
                  (activity['title'] ?? '').toString(),
                  style: const TextStyle(
                    fontSize: 16,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isActive
                      ? AppColors.tagBlueBg
                      : const Color(0xFFE8E8E8),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  isActive ? '进行中' : '已结束',
                  style: TextStyle(
                    fontSize: 12,
                    color: isActive ? AppColors.info : AppColors.textSub,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // 活动内容
          Text(
            _stripHtml((activity['content'] ?? '').toString()),
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSub,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 12),
          // 奖励类活动（type=1）显示完整信息
          if (type == 1) ...[
            if (reward.isNotEmpty) ...[
              _buildInfoSection(
                title: '活动奖励',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if ((reward['card'] ?? '').toString().isNotEmpty)
                      _buildRewardTag('卡密: ${reward['card']}'),
                    if ((reward['member'] ?? '').toString().isNotEmpty)
                      _buildRewardTag('会员: ${reward['member']}天'),
                    if ((reward['app'] ?? '').toString().isNotEmpty)
                      _buildRewardTag('应用额度: ${reward['app']}个'),
                  ],
                ),
              ),
              _buildInfoSection(
                title: '活动价格',
                child: Text(
                  (reward['price'] ?? '').toString().isNotEmpty
                      ? '¥${reward['price']}'
                      : '免费',
                  style: const TextStyle(
                    fontSize: 16,
                    color: AppColors.danger,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
          // 活动时间
          _buildInfoSection(
            title: '活动时间',
            child: Text(
              '${activity['fromTime'] ?? ''} 至 ${activity['endTime'] ?? ''}',
              style: const TextStyle(fontSize: 12, color: AppColors.textSub),
            ),
          ),
          // 参与按钮
          if (isActive && type == 1)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _joinedIds.contains(activity['id'])
                      ? null
                      : () => _participateActivity(activity['id']),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.info,
                    disabledBackgroundColor: const Color(0xFFB7C9D6),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    _joinedIds.contains(activity['id'])
                        ? '已参与'
                        : '立即参与',
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 信息区块
  Widget _buildInfoSection({
    required String title,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textMain,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }

  /// 奖励标签
  Widget _buildRewardTag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F9FF),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, color: AppColors.info),
      ),
    );
  }

  /// 去除 HTML 标签
  String _stripHtml(String html) {
    final withoutTags = html.replaceAll(RegExp(r'<[^>]*>'), '');
    return withoutTags.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
