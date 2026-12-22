import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../models/app_model.dart';
import '../../widgets/glass.dart';

/// 卡密管理页（对应 uni-app 的 cardConfig.vue）
class CardConfigPage extends StatefulWidget {
  const CardConfigPage({super.key});

  @override
  State<CardConfigPage> createState() => _CardConfigPageState();
}

class _CardConfigPageState extends State<CardConfigPage> {
  List<AppModel> _appList = [];
  bool _loading = false;

  // 顶部搜索 + 类型筛选（本地过滤，保证单码/会员切换与搜索稳定可用）
  final _searchCtrl = TextEditingController();
  int _typeFilter = 0; // 0 全部, 1 单码应用, 2 会员应用
  List<AppModel> _filteredList = [];
  int _current = 1;
  static const int _pagesSize = 10;

  List<AppModel> get _visibleList {
    final start = (_current - 1) * _pagesSize;
    if (start >= _filteredList.length) return [];
    return _filteredList.sublist(
        start, (_current * _pagesSize).clamp(0, _filteredList.length));
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_applyFilter);
    _loadAppList();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 本地筛选：按关键词 + 应用类型过滤
  void _applyFilter() {
    final kw = _searchCtrl.text.trim().toLowerCase();
    setState(() {
      _current = 1;
      _filteredList = _appList.where((a) {
        final matchType = _typeFilter == 0 ||
            (_typeFilter == 1 && a.type == 0) ||
            (_typeFilter == 2 && a.type == 1);
        final matchKw =
            kw.isEmpty || a.displayName.toLowerCase().contains(kw);
        return matchType && matchKw;
      }).toList();
    });
  }

  /// 加载应用列表
  Future<void> _loadAppList() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final res = await Api.getAppList({
        'current': 1,
        'pagesSize': 100,
        'appName': '',
        'appId': 0,
        'appType': 3,
      });
      final list = _extractList(res);
      if (mounted) {
        setState(() {
          _appList = list.map((e) => AppModel.fromJson(e)).toList();
        });
        _applyFilter();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _appList = []);
        _applyFilter();
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 从响应中提取应用列表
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

  /// 跳转卡密设置
  void _goToSettings(AppModel app) {
    Navigator.of(context).pushNamed(
      '/cardSettings',
      arguments: {'app': app.raw},
    );
  }

  /// 跳转卡密列表
  void _goToCardList(AppModel app) {
    Navigator.of(context).pushNamed(
      '/cardList',
      arguments: {'app': app.raw},
    );
  }

  void _goToCardListTab(AppModel app, int tab) {
    Navigator.of(context).pushNamed(
      '/cardList',
      arguments: {'app': app.raw, 'tab': tab},
    );
  }

  /// 跳转卡密导入（手动导入自定义卡密）
  void _goToCardImport(AppModel app) {
    Navigator.of(context).pushNamed(
      '/cardImport',
      arguments: {'app': app.raw},
    );
  }

  /// 导出卡密（真实功能：拉取该应用全部卡密并展示可复制）
  Future<void> _exportCard(AppModel app) async {
    final appId = app.displayId;
    if (appId.isEmpty) {
      showToast('应用ID无效');
      return;
    }
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _ExportCardDialog(app: app),
    );
  }

  /// 一键下线
  Future<void> _offlineCard(AppModel app) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认下线'),
        content: const Text('确定要下线该应用的所有卡密吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await Api.logoutCard(app.displayId, '0');
      showToast('卡密下线成功', success: true);
    } catch (_) {
      showToast('卡密下线失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('卡密管理'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
        children: [
          _buildToolbar(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadAppList,
              child: _loading && _appList.isEmpty
                  ? Center(
                      child: CircularProgressIndicator(color: AppColors.primary),
                    )
                  : _filteredList.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: const [
                            SizedBox(height: 120),
                            Center(
                              child: Text(
                                '暂无匹配的应用',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textLight,
                                ),
                              ),
                            ),
                          ],
                        )
                      : ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(12),
                          itemCount: _visibleList.length + 1,
                          itemBuilder: (context, index) {
                            if (index == _visibleList.length) {
                              return _buildPagination();
                            }
                            return _buildAppCard(_visibleList[index]);
                          },
                        ),
            ),
          ),
        ],
      ),
        ],
      ),
    );
  }

  /// 顶部搜索 + 类型切换工具栏
  Widget _buildToolbar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        children: [
          TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: '搜索应用名称',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear, color: AppColors.textLight),
                      onPressed: () => _searchCtrl.clear(),
                    ),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('全部')),
                ButtonSegment(value: 1, label: Text('单码应用')),
                ButtonSegment(value: 2, label: Text('会员应用')),
              ],
              selected: {_typeFilter},
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              onSelectionChanged: (s) {
                setState(() => _typeFilter = s.first);
                _applyFilter();
              },
            ),
          ),
        ],
      ),
    );
  }

  /// 应用卡片
  Widget _buildPagination() {
    final total = _filteredList.length;
    final pages = total <= 0 ? 1 : ((total + _pagesSize - 1) ~/ _pagesSize);
    return GlassCard(
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      radius: 14,
      shadow: false,
      child: Column(
        children: [
          Text('第 $_current/$pages 页 · 共 $total 条',
              style: const TextStyle(fontSize: 12, color: AppColors.textSub)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: _current > 1
                    ? () => setState(() => _current = 1)
                    : null,
                child: const Text('首页'),
              ),
              TextButton(
                onPressed: _current > 1
                    ? () => setState(() => _current = _current - 1)
                    : null,
                child: const Text('上一页'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: _current < pages
                    ? () => setState(() => _current = _current + 1)
                    : null,
                child: const Text('下一页'),
              ),
              TextButton(
                onPressed: _current < pages
                    ? () => setState(() => _current = pages)
                    : null,
                child: const Text('尾页'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAppCard(AppModel app) {
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: EdgeInsets.zero,
      radius: 14,
      child: Column(
        children: [
          // 上半部分：应用信息
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.card_membership,
                    color: AppColors.primary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        app.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          color: AppColors.textMain,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _buildTag(app.typeText,
                              bg: AppColors.tagBlueBg,
                              fg: AppColors.info,
                              border: AppColors.tagBlueBorder),
                          _buildTag(app.modeText,
                              bg: AppColors.tagPurpleBg,
                              fg: AppColors.purple,
                              border: AppColors.tagPurpleBorder),
                          _buildTag(
                            app.statusText,
                            bg: app.isActive
                                ? AppColors.tagGreenBg
                                : AppColors.tagOrangeBg,
                            fg: app.isActive
                                ? AppColors.success
                                : AppColors.warning,
                            border: app.isActive
                                ? AppColors.tagGreenBorder
                                : AppColors.tagOrangeBorder,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => _goToSettings(app),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withOpacity(0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Text(
                      '生成卡密',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.borderLight),
          // 下半部分：功能按钮
          Padding(
            padding: const EdgeInsets.all(14),
            child: app.type == 1
                ? Row(
                    children: [
                      _buildActionBtn(
                          '注册码', () => _goToCardListTab(app, 0)),
                      const SizedBox(width: 8),
                      _buildActionBtn(
                          '充值码', () => _goToCardListTab(app, 1)),
                      const SizedBox(width: 8),
                      _buildActionBtn(
                          '用户列表', () => _goToCardListTab(app, 2)),
                    ],
                  )
                : Column(
                    children: [
                      Row(
                        children: [
                          _buildActionBtn(
                              '卡密列表', () => _goToCardList(app)),
                          const SizedBox(width: 8),
                          _buildActionBtn(
                              '导出卡密', () => _exportCard(app)),
                          const SizedBox(width: 8),
                          _buildActionBtn(
                              '一键下线', () => _offlineCard(app)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      GestureDetector(
                        onTap: () => _goToCardImport(app),
                        child: Container(
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            gradient: AppColors.primaryGradient,
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primary.withOpacity(0.25),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: const Text(
                            '导入卡密',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// 标签
  Widget _buildTag(String text,
      {required Color bg, required Color fg, required Color border}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, color: fg),
      ),
    );
  }

  /// 操作按钮
  Widget _buildActionBtn(String text, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFF8F9FA),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFDCDFE6)),
          ),
          child: Text(
            text,
            style: const TextStyle(fontSize: 12, color: Color(0xFF595959)),
          ),
        ),
      ),
    );
  }
}

/// 导出卡密对话框：选择「导出条件 + 卡密类型」，从真实卡密列表筛选出
/// 符合条件的卡密，展示并支持一键复制。对应网页端「全量功能 → 导出卡密」。
class _ExportCardDialog extends StatefulWidget {
  const _ExportCardDialog({required this.app});

  final AppModel app;

  @override
  State<_ExportCardDialog> createState() => _ExportCardDialogState();
}

class _ExportCardDialogState extends State<_ExportCardDialog> {
  // 导出条件：0=仅导出最近100条未使用, 1=仅导出最近100条（与网页端一致）
  int _condition = 0;
  // 导出类型：卡密档位 0-8。null=不区分（网页端 AncCardExport 是必选，默认小时卡）
  int _type = 0;

  static const List<String> _cardTypes = [
    '小时卡',
    '天卡',
    '周卡',
    '半月卡',
    '月卡',
    '季度卡',
    '半年卡',
    '年卡',
    '永久卡',
    '次数卡',
  ];
  static const List<String> _conditions = [
    '仅导出最近100条未使用',
    '仅导出最近100条',
  ];

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('导出卡密', style: TextStyle(fontSize: 18)),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 注意提示
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFDF6EC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFF8E5C2)),
              ),
              child: const Text(
                '提示：由于数据量较大，导出上限为 100 条；请勿重复导出，导出的内容一致。',
                style: TextStyle(fontSize: 12, color: Color(0xFFB76E00)),
              ),
            ),
            const SizedBox(height: 16),
            _label('导出条件'),
            const SizedBox(height: 8),
            _radioOption(0, _conditions[0]),
            _radioOption(1, _conditions[1]),
            const SizedBox(height: 16),
            _label('导出类型'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _cardTypes.length; i++)
                  _typeChip(i, _cardTypes[i]),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消', style: TextStyle(color: AppColors.textSub)),
        ),
        ElevatedButton(
          onPressed: _doExport,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
          child: const Text('提交', style: TextStyle(color: Colors.white)),
        ),
      ],
    );
  }

  Widget _label(String text) => Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          color: AppColors.textSub,
          fontWeight: FontWeight.w600,
        ),
      );

  Widget _radioOption(int value, String text) {
    return InkWell(
      onTap: () => setState(() => _condition = value),
      child: Row(
        children: [
          Icon(
            value == _condition
                ? Icons.radio_button_checked
                : Icons.radio_button_off,
            size: 18,
            color: value == _condition ? AppColors.primary : AppColors.textLight,
          ),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontSize: 13)),
        ],
      ),
    );
  }

  Widget _typeChip(int value, String text) {
    final sel = _type == value;
    return GestureDetector(
      onTap: () => setState(() => _type = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: sel ? AppColors.primary.withOpacity(0.1) : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: sel ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            color: sel ? AppColors.primary : AppColors.textSub,
            fontWeight: sel ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  Future<void> _doExport() async {
    // 关闭筛选弹窗，进入结果展示弹窗
    final app = widget.app;
    Navigator.of(context).pop();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ExportResultDialog(
        app: app,
        condition: _condition,
        type: _type,
      ),
    );
  }
}

/// 按筛选条件拉取并展示卡密，支持一键复制
class _ExportResultDialog extends StatefulWidget {
  const _ExportResultDialog({
    required this.app,
    required this.condition,
    required this.type,
  });

  final AppModel app;
  final int condition;
  final int type;

  @override
  State<_ExportResultDialog> createState() => _ExportResultDialogState();
}

class _ExportResultDialogState extends State<_ExportResultDialog> {
  List<String> _cards = [];
  bool _loading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _loadCards();
  }

  /// 按筛选条件拉取卡密（导出上限 100 条）
  Future<void> _loadCards() async {
    final app = widget.app;
    final appId = app.displayId;
    if (appId.isEmpty) {
      setState(() {
        _loading = false;
        _error = '应用ID无效';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final data = <String, dynamic>{
        'current': 1,
        'pagesSize': 100,
        'appId': appId,
        'card': '',
        'agentName': '',
        'expireStatus': 'all',
        'cardType': widget.type,
        'cardMark': '',
      };
      Map<String, dynamic> res;
      if (app.type == 1) {
        // 会员应用（网页端导出 uid 差异不大，复用列表提取）
        data['isUsed'] = 3;
        data['isDisable'] = 3;
        res = await Api.getVipCardList(data);
      } else {
        // 单码应用
        data['cardDisable'] = 3;
        data['cardIsUsed'] = widget.condition == 0 ? 1 : 3; // 0=未使用, 1=全部
        data['cardOnline'] = 3;
        res = await Api.getCardList(data);
      }

      dynamic raw = res['data'] ?? res;
      List<dynamic> list = [];
      if (raw is Map) {
        for (final k in ['data', 'records', 'list', 'rows']) {
          if (raw[k] is List) {
            list = raw[k] as List;
            break;
          }
        }
      } else if (raw is List) {
        list = raw;
      }

      final cards = <String>[];
      for (final item in list) {
        if (item is Map) {
          final m = item.cast<String, dynamic>();
          final card = (m['card'] ??
                  m['cardNo'] ??
                  m['cardNumber'] ??
                  m['key'] ??
                  m['code'] ??
                  '')
              .toString();
          if (card.isNotEmpty) cards.add(card);
        }
      }
      if (mounted) {
        setState(() {
          _cards = cards;
          _loading = false;
          if (cards.isEmpty) _error = '暂无符合条件的卡密数据';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '导出失败，请重试';
        });
      }
    }
  }

  /// 复制全部卡号到剪贴板
  Future<void> _copyAll() async {
    if (_cards.isEmpty) {
      showToast('无可复制的卡密');
      return;
    }
    await Clipboard.setData(ClipboardData(text: _cards.join('\n')));
    showToast('已复制 ${_cards.length} 个卡密', success: true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          const Text('导出结果', style: TextStyle(fontSize: 18)),
          const Spacer(),
          Text('共 ${_cards.length} 个',
              style: const TextStyle(
                  fontSize: 13, color: AppColors.textLight)),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        height: 300,
        child: _loading
            ? Center(
                child: CircularProgressIndicator(color: AppColors.primary))
            : _error.isNotEmpty
                ? Center(
                    child: Text(_error,
                        style: const TextStyle(color: AppColors.textSub)))
                : _cards.isEmpty
                    ? const Center(
                        child: Text('暂无卡密',
                            style: TextStyle(color: AppColors.textSub)))
                    : Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8F9FA),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SingleChildScrollView(
                          child: Text(
                            _cards.join('\n'),
                            style: const TextStyle(
                                fontSize: 13,
                                fontFamily: 'monospace',
                                height: 1.6,
                                color: Color(0xFF303133)),
                          ),
                        ),
                      ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭', style: TextStyle(color: AppColors.textSub)),
        ),
        ElevatedButton(
          onPressed: _loading ? null : _copyAll,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
          child: const Text('复制全部', style: TextStyle(color: Colors.white)),
        ),
      ],
    );
  }
}
