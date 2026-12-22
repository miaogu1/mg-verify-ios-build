import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/card_time_sheet.dart';
import '../../widgets/glass.dart';
import '../single/single_card_detail_page.dart';

/// 卡密列表页（对应 uni-app 的 cardList.vue）
class CardListPage extends StatefulWidget {
  const CardListPage({super.key});

  @override
  State<CardListPage> createState() => _CardListPageState();
}

class _CardListPageState extends State<CardListPage> {
  String _appId = '';
  String _appName = '未知应用';
  int _appType = 0; // 0: 单码应用, 1: 会员应用
  int _memberCardType = 0; // 会员应用: 0=注册码, 1=充值码

  List<Map<String, dynamic>> _cardList = [];
  bool _loading = false;
  int _listRequest = 0;
  final List<dynamic> _expandedCards = []; // 展开的卡密ID
  int _total = 0;
  int _totalPages = 0;
  int _onlineCount = 0; // 卡密当前在线人数（后台 onlineCount）

  // 搜索/分页参数
  int _current = 1;
  final int _pagesSize = 20;

  // 搜索
  final _searchCtrl = TextEditingController();
  String _searchField = 'card'; // card|remark|agent|online
  String _searchKeyword = '';

  // 批量操作
  final List<dynamic> _selectedCardIds = [];

  static const _cardTypeMap = {
    0: '小时卡',
    1: '天卡',
    2: '周卡',
    3: '半月卡',
    4: '月卡',
    5: '季度卡',
    6: '半年卡',
    7: '年卡',
    8: '永久卡',
  };

  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final app = args?['app'] as Map<String, dynamic>? ?? {};
    _appId = (app['appId'] ?? app['id'] ?? '').toString();
    _appName = (app['appName'] ?? app['name'] ?? '未知应用').toString();
    _appType = int.tryParse((app['type'] ?? app['appType'] ?? 0).toString()) ??
        0;
    _loadCardList();
    _loadAgentAccountMap();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 代理列表映射: 代理ID → {name: 昵称, username: 账号}
  /// （创建人名称/账号显示用, 应用切换时刷新）
  Map<String, Map<String, String>> _agentMap = {};

  /// 当前登录开发者的账号（开发者本人卡的「创建人账号」用）
  String get _myUsername {
    try {
      return context.read<AuthProvider>().userInfo?.username ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> _loadAgentAccountMap() async {
    if (_appId.isEmpty) return;
    try {
      final res = await Api.getAgentList({
        'current': 1,
        'pagesSize': 1000,
        'appId': _appId,
        'agentId': 0,
      });
      if (res['code'] != 1) return;
      final data = res['data'] is Map ? res['data'] as Map : {};
      final list = data['data'] is List ? data['data'] as List : [];
      final map = <String, Map<String, String>>{};
      for (final e in list.whereType<Map>()) {
        final id = (e['agentId'] ?? e['id'] ?? '').toString();
        // /agent/{appId} 联查 anc_agent: agent_name=昵称, agent_username=登录账号
        final name = (e['agentName'] ?? e['agent_name'] ?? '').toString().trim();
        final username =
            (e['agentUsername'] ?? e['agent_username'] ?? '').toString().trim();
        if (id.isNotEmpty && (name.isNotEmpty || username.isNotEmpty)) {
          map[id] = {'name': name, 'username': username};
        }
      }
      if (mounted) setState(() => _agentMap = map);
    } catch (_) {}
  }

  /// 全选/取消全选本页
  void _toggleSelectAllPage() {
    final allChecked =
        _cardList.isNotEmpty && _cardList.every((c) => c['checked'] == true);
    setState(() {
      for (final card in _cardList) {
        card['checked'] = !allChecked;
      }
      _updateSelectedCardIds();
    });
  }

  /// 触发搜索（回第 1 页）
  void _doSearch() {
    _searchKeyword = _searchCtrl.text.trim();
    _current = 1;
    _loadCardList();
  }

  /// 显示层二次过滤：只用当前页返回数据自带的字段轻量过滤，
  /// 不做跨页拉取（服务端每张卡都查一次 redis，拉全量会拖垮服务端）
  List<Map<String, dynamic>> _localFilterPage(
      List<Map<String, dynamic>> src) {
    switch (_searchField) {
      case 'agent':
        return src.where(_isAgentCard).toList();
      case 'remark':
        return src
            .where((c) => (c['mark'] ?? '').toString().trim().isNotEmpty)
            .toList();
      case 'online':
        // 服务端已按 cardOnline=0 过滤；这里用本页数据自带 online 字段
        // (0=在线/1=离线) 再兜底一次，字段缺失时不过滤防误空
        return src
            .where((c) => c['online'] == null ||
                c['online'].toString() == '0')
            .toList();
    }
    return src;
  }

  /// 代理生成的卡密（单码应用、未输关键词）：
  /// 服务端列表的 agentName 筛选用 create_id 联查代理表（开发者 ID 会撞代理 ID,
  /// 开发者卡被误标代理名一起返回），无法精确筛「代理生成的」。
  /// 改走导出接口 role=other（服务端按 create_role=1 精确筛选, 无 redis 在线查询压力）,
  /// 一次拉全后本地分页。导出无 fromTime/endTime/lastLoginTime, 展开详情时再按卡补齐。
  Future<void> _loadAgentCards(int request) async {
    final res = await Api.getSingleExport({
      'appId': _appId,
      'count': 50000,
      'role': 'other',
      'sort': 'desc',
      'isUsed': '',
      'status': '',
      'type': '',
      'unit': '',
    });
    if (!mounted || request != _listRequest) return;
    dynamic data = res['data'] ?? res;
    List<Map<String, dynamic>> list = [];
    if (data is List) {
      list = data
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
    for (final c in list) {
      c['createRole'] = 1;
    }
    if (_searchKeyword.isNotEmpty) {
      // 兜底: 导出模式理论上无关键词, 保险起见按卡号过滤
      list = list
          .where((c) => (c['card'] ?? '')
              .toString()
              .contains(_searchKeyword))
          .toList();
    }
    final total = list.length;
    final start = (_current - 1) * _pagesSize;
    final page = list.skip(start).take(_pagesSize).toList();
    if (mounted) {
      setState(() {
        _cardList = page;
        _total = total;
        _totalPages = (total / _pagesSize).ceil().clamp(1, 1 << 31);
        if (_current > _totalPages) _current = _totalPages;
      });
      if (total == 0 && _current == 1) showToast('当前没有代理生成的卡密');
    }
  }

  /// 加载卡密列表
  Future<void> _loadCardList() async {
    if (!mounted) return;
    final request = ++_listRequest;
    setState(() => _loading = true);
    try {
      if (_searchField == 'agent' && _appType == 0) {
        await _loadAgentCards(request);
        return;
      }
      final searchData = <String, dynamic>{
        'current': _current,
        // 在线筛选: 服务端「先分页后筛在线」, 每页 20 张只有本页的在线卡会显示,
        // 在线卡在别的页就看不见。改用单页拉满(服务端上限 100)一次扫 100 张,
        // 100 张以内的应用一次就能显示全部在线卡; 更大的应用翻页继续扫
        'pagesSize': _searchField == 'online' ? 100 : _pagesSize,
        'appId': _appId,
        'card': '',
        'agentName': '',
        'expireStatus': 'all',
        'cardType': 9,
        'cardMark': '',
      };
      // 按搜索字段填充对应查询参数（全部走服务端正常分页，不做跨页拉取）：
      // - 卡号：输入关键词 LIKE 搜那张卡
      // - 备注：空关键词传 % 通配筛"带备注的"（LIKE 条件在分页前）
      // - 在线：cardOnline=0，与网页端「在线状态-在线」完全同参数（0=在线/1=离线/3=全部），
      //   服务端逐卡查 redis 判在线并返回 online 字段，本地再按 online 二次过滤
      if (_searchKeyword.isNotEmpty) {
        if (_searchField == 'card' || _searchField == 'online') {
          searchData['card'] = _searchKeyword;
        } else if (_searchField == 'remark') {
          searchData['cardMark'] = _searchKeyword;
        } else if (_searchField == 'agent') {
          searchData['agentName'] = _searchKeyword;
        }
      } else if (_searchField == 'remark') {
        searchData['cardMark'] = '%';
      } else if (_searchField == 'agent') {
        searchData['agentName'] = '%';
      }
      Map<String, dynamic> res;
      if (_appType == 1) {
        // 会员应用
        if (_memberCardType == 0) {
          // 注册码接口的 isDisable 用 -1 表示全部
          searchData['isUsed'] = 3;
          searchData['isDisable'] = -1;
          res = await Api.getVipRegisterList(searchData);
        } else {
          searchData['isUsed'] = 3;
          searchData['isDisable'] = 3;
          res = await Api.getVipCardList(searchData);
        }
      } else {
        // 单码应用
        searchData['cardDisable'] = 3;
        searchData['cardIsUsed'] = 3;
        // 在线筛选: 0=在线(与网页端一致) / 3=全部
        searchData['cardOnline'] = _searchField == 'online' ? 0 : 3;
        res = await Api.getCardList(searchData);
      }

      if (!mounted || request != _listRequest) return;
      dynamic data = res['data'] ?? res;
      List<Map<String, dynamic>> list = [];
      int total = 0;

      if (_appType == 1) {
        if (data is Map && data['list'] is List) {
          list = (data['list'] as List)
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList();
          total = int.tryParse((data['count'] ?? list.length).toString()) ??
              list.length;
        }
      } else {
        if (data is List) {
          list = data
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList();
          total = list.length;
        } else if (data is Map && data['data'] is List) {
          list = (data['data'] as List)
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList();
          total = int.tryParse((data['total'] ?? list.length).toString()) ??
              list.length;
          _onlineCount =
              int.tryParse((data['onlineCount'] ?? 0).toString()) ?? 0;
        }
      }

      // 显示层二次过滤（只用本页数据自带字段，纠正服务端 % 通配误匹配等）
      list = _localFilterPage(list);

      if (mounted) {
        setState(() {
          _cardList = list;
          // 在线模式 total 保持服务端全量数(先分页后筛在线, 与网页端一致),
          // 翻页可继续看其他页的在线卡
          _total = total;
          _totalPages = (_total /
                  (_searchField == 'online' ? 100 : _pagesSize))
              .ceil()
              .clamp(1, 1 << 31);
          if (_current > _totalPages) _current = _totalPages;
        });
        if (_searchField == 'online' && list.isEmpty) {
          showToast(_onlineCount > 0
              ? '本页没有在线卡密，可翻页查看其他页（在线 $_onlineCount 人）'
              : '当前没有在线的卡密（客户端保持登录心跳才会在线）');
        }
      }
    } catch (_) {
      if (!mounted || request != _listRequest) return;
      if (mounted) {
        setState(() {
          _cardList = [];
          _total = 0;
          _totalPages = 0;
        });
      }
      showToast('获取卡密列表失败');
    } finally {
      if (mounted && request == _listRequest) setState(() => _loading = false);
    }
  }

  /// 已补齐详情的卡密ID（代理导出模式展开时按卡拉取完整字段）
  final Set<String> _infoFetched = {};

  /// 切换卡密详情展开/收起
  void _toggleDetail(dynamic cardId) {
    final expanding = !_expandedCards.contains(cardId);
    setState(() {
      if (!expanding) {
        _expandedCards.remove(cardId);
      } else {
        _expandedCards.add(cardId);
      }
    });
    if (expanding) _enrichCardInfo(cardId);
  }

  /// 代理导出的卡缺 fromTime/endTime/lastLoginTime, 展开时按单卡详情接口补齐。
  /// 仅单码应用调用（/single/info 是单码接口）; 会员应用绝不调——会员卡 id 与单码表
  /// 自增 id 可能撞上别人应用的卡, 服务端归属校验失败会抛 -3999, App 被误踢回登录页。
  Future<void> _enrichCardInfo(dynamic cardId) async {
    if (_appType != 0) return;
    final key = cardId.toString();
    final idx = _cardList
        .indexWhere((c) => (c['id'] ?? '').toString() == key);
    if (idx < 0) return;
    final card = _cardList[idx];
    if (_infoFetched.contains(key) ||
        (card['fromTime'] != null && card['endTime'] != null)) {
      return;
    }
    _infoFetched.add(key);
    try {
      final res = await Api.getCardInfo(key);
      final data = res['data'];
      final info = data is Map ? data['card'] : null;
      if (info is Map && mounted) {
        setState(() {
          _cardList[idx].addAll(info.cast<String, dynamic>());
        });
      }
    } catch (_) {}
  }

  /// 切换卡密选中状态
  void _toggleSelect(Map<String, dynamic> card) {
    setState(() {
      card['checked'] = !(card['checked'] ?? false);
      _updateSelectedCardIds();
    });
  }

  /// 更新选中的卡密ID列表
  void _updateSelectedCardIds() {
    _selectedCardIds
      ..clear()
      ..addAll(_cardList
          .where((c) => c['checked'] == true)
          .map((c) => c['id'])
          .toList());
  }

  /// 取消所有选中
  void _clearAllSelected() {
    setState(() {
      for (final card in _cardList) {
        card['checked'] = false;
      }
      _selectedCardIds.clear();
    });
  }

  /// 悬浮批量操作条（对齐代理端样式）：选中卡密后悬浮底部直接操作
  Widget _buildFloatingBatchBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withOpacity(0.3)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.14),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 8,
        children: [
          Text(
            '已选 ${_selectedCardIds.length} 项',
            style: const TextStyle(
                fontSize: 12,
                color: AppColors.textMain,
                fontWeight: FontWeight.w600),
          ),
          if (_appType == 0) ...[
            _floatBatchBtn('下线', _batchLogout),
            _floatBatchBtn('解绑', _batchUnbind),
          ],
          _floatBatchBtn('启用', () => _batchToggleStatus(0, '批量启用成功')),
          _floatBatchBtn('禁用', () => _batchToggleStatus(1, '批量禁用成功')),
          if (_appType == 0) _floatBatchBtn('设置时间', _openAddTimeDialog),
          _floatBatchBtn('删除', _batchDelete, danger: true),
          _floatBatchBtn('取消', _clearAllSelected),
        ],
      ),
    );
  }

  /// 悬浮批量操作按钮
  Widget _floatBatchBtn(String text, VoidCallback onTap, {bool danger = false}) {
    final color = danger ? AppColors.danger : AppColors.primary;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.10),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          style: TextStyle(
              fontSize: 12, color: color, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  /// 打开批量操作对话框
  void _batchAction() {
    if (_selectedCardIds.isEmpty) {
      showToast('请先选择要操作的卡密');
      return;
    }
    _showBatchDialogSheet();
  }

  /// 单卡操作菜单（删除图标）：仅保留「删除卡密」。
  /// 其余操作（添加时间/编辑详情/私有数据/复制/下线）已收敛到展开区与行内按钮，避免重复。
  void _showSingleCardMenu(Map<String, dynamic> card) {
    final cardId = (card['id'] ?? '').toString();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: const BoxDecoration(
                  color: Color(0xFFF8F8F8),
                  border:
                      Border(bottom: BorderSide(color: AppColors.border)),
                ),
                child: Text(
                  '${card['card'] ?? ''}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              _buildDialogItem('删除卡密', () {
                Navigator.of(ctx).pop();
                _singleDelete(cardId);
              }),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  /// 删除单张卡密（三个杠菜单）
  Future<void> _singleDelete(String cardId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认删除'),
        content: const Text('确定要删除该卡密吗？删除后不可恢复。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确定删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      if (_appType == 1) {
        if (_memberCardType == 0) {
          await Api.deleteVipRegisters(_appId, [cardId]);
        } else {
          await Api.deleteVipCards(_appId, [cardId]);
        }
      } else {
        await Api.deleteCards(_appId, [cardId]);
      }
      showToast('删除成功', success: true);
      _loadCardList();
    } catch (_) {
      showToast('删除失败');
    }
  }

  /// 跳转单码卡密详情编辑页。
  /// 详情页修改备注/到期/机器码/IP 等后返回，需刷新列表让备注等字段立即生效。
  Future<void> _gotoCardDetail(String cardId) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => const SingleCardDetailPage(),
      settings: RouteSettings(arguments: {
        'appId': _appId,
        'cardId': cardId,
        'id': cardId,
      }),
    ));
    if (mounted) {
      await _loadCardList();
    }
  }

  /// 私有数据：展示单卡的私有数据字段。
  /// 真实数据源：字段配置 GET /app/app-expand/{appId}（字段定义）
  ///            + 卡密私有数据 GET /app/app-expand/dev/{appId}?markId={cardId}（字段值）。
  /// 未配置自定义字段时提示「未配置私有字段」，配置了但值为空时提示「暂无数据」。
  void _showPrivateData(Map<String, dynamic> card) {
    final cardId = (card['id'] ?? '').toString();
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          bool loading = true;
          String? error;
          final rows = <Map<String, String>>[]; // [{field, remark, value}]
          // 先拉字段定义，再拉卡密私有数据
          Future<void> load() async {
            try {
              final fieldRes = await Api.getAppExpandConfig(_appId);
              final fieldList = _extractFieldList(fieldRes);
              final dataRes = await Api.getCardPrivateData(_appId, cardId);
              final valueList = _extractFieldList(dataRes);
              // 合并：以字段定义为主，取对应值
              final valueMap = <String, String>{
                for (final v in valueList)
                  if ((v['field'] ?? '').isNotEmpty)
                    (v['field'] ?? ''): (v['value'] ?? ''),
              };
              if (fieldList.isEmpty) {
                // 未配置自定义字段：展示接口返回的原始键值（若有）
                if (valueList.isEmpty) {
                  error = '未配置私有字段，请先在「字段配置」中添加自定义字段';
                } else {
                  rows.addAll(valueList);
                }
              } else {
                for (final f in fieldList) {
                  rows.add({
                    'field': f['field'] ?? '',
                    'remark': f['remark'] ?? '',
                    'value': valueMap[f['field'] ?? ''] ?? '',
                  });
                }
              }
            } catch (_) {
              error = '获取失败';
            }
            if (ctx.mounted) {
              setSheetState(() => loading = false);
            }
          }

          load();
          return AlertDialog(
            title: const Text('私有数据'),
            content: SizedBox(
              width: double.maxFinite,
              child: loading
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: CircularProgressIndicator(
                            color: AppColors.primary),
                      ),
                    )
                  : error != null
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 14, color: AppColors.textLight),
                          ),
                        )
                      : rows.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                '暂无数据',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 14,
                                    color: AppColors.textLight),
                              ),
                            )
                          : Container(
                              constraints: const BoxConstraints(maxHeight: 320),
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    for (final r in rows)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 6),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            SizedBox(
                                              width: 90,
                                              child: Text(
                                                r['field'] ?? '',
                                                style: const TextStyle(
                                                    fontSize: 13,
                                                    color:
                                                        AppColors.textSub),
                                              ),
                                            ),
                                            Expanded(
                                              child: SelectableText(
                                                (r['value'] ?? '').isEmpty
                                                    ? '（空）'
                                                    : r['value']!,
                                                style: const TextStyle(
                                                    fontSize: 13,
                                                    height: 1.5,
                                                    color: Color(0xFF303133)),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child:
                    const Text('关闭', style: TextStyle(color: AppColors.textSub)),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 从响应中提取字段/私有数据数组（兼容 {field,value} 与 {field,remark,value}）
  List<Map<String, String>> _extractFieldList(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is Map) {
      if (data['data'] is List) data = data['data'];
      if (data['list'] is List) data = data['list'];
    }
    if (data is List) {
      return data.whereType<Map>().map((e) {
        final m = e.cast<String, dynamic>();
        return {
          'field': (m['field'] ?? m['key'] ?? '').toString(),
          'remark': (m['remark'] ?? '').toString(),
          'value': (m['value'] ?? m['val'] ?? '').toString(),
        };
      }).toList();
    }
    return [];
  }

  /// 批量下线
  Future<void> _batchLogout() async {
    if (_selectedCardIds.isEmpty) {
      showToast('请先选择要下线的卡密');
      return;
    }
    try {
      for (final id in _selectedCardIds) {
        await Api.logoutCard(_appId, id.toString());
      }
      showToast('批量下线成功', success: true);
      _clearAllSelected();
      _loadCardList();
    } catch (_) {
      showToast('批量下线失败');
      _clearAllSelected();
    }
  }

  /// 批量删除
  Future<void> _batchDelete() async {
    if (_selectedCardIds.isEmpty) {
      showToast('请先选择要删除的卡密');
      return;
    }
    try {
      if (_appType == 1) {
        if (_memberCardType == 0) {
          await Api.deleteVipRegisters(_appId, _selectedCardIds);
        } else {
          await Api.deleteVipCards(_appId, _selectedCardIds);
        }
      } else {
        await Api.deleteCards(_appId, _selectedCardIds);
      }
      showToast('批量删除成功', success: true);
      _clearAllSelected();
      _loadCardList();
    } catch (_) {
      showToast('批量删除失败');
      _clearAllSelected();
    }
  }

  /// 批量解绑
  Future<void> _batchUnbind() async {
    if (_selectedCardIds.isEmpty) {
      showToast('请先选择要解绑的卡密');
      return;
    }
    try {
      await Api.unbindCards({
        'appId': _appId,
        'ids': _selectedCardIds,
      });
      showToast('批量解绑成功', success: true);
      _clearAllSelected();
      _loadCardList();
    } catch (_) {
      showToast('批量解绑失败');
      _clearAllSelected();
    }
  }

  /// 批量启用/禁用
  Future<void> _batchToggleStatus(int status, String successMsg) async {
    if (_selectedCardIds.isEmpty) {
      showToast('请先选择要操作的卡密');
      return;
    }
    try {
      if (_appType == 1) {
        final data = {
          'appId': _appId,
          'ids': _selectedCardIds,
          'status': status,
        };
        if (_memberCardType == 0) {
          await Api.toggleVipRegistersStatus(data);
        } else {
          await Api.toggleVipCardsStatus(data);
        }
      } else {
        await Api.toggleCardsStatus({
          'appId': _appId,
          'ids': _selectedCardIds,
          'status': status,
        });
      }
      showToast(successMsg, success: true);
      _clearAllSelected();
      _loadCardList();
    } catch (_) {
      showToast('操作失败');
      _clearAllSelected();
    }
  }

  /// 单卡加时：选中当前卡后打开「批量增减时间」弹层，只对该卡生效
  void _singleAddTime(String cardId) {
    // 仅把当前这张卡设为选中，供弹层计数与提交使用
    setState(() {
      for (final card in _cardList) {
        card['checked'] = false;
      }
      for (final c in _cardList) {
        if ((c['id'] ?? '').toString() == cardId) c['checked'] = true;
      }
      _updateSelectedCardIds();
    });
    _openAddTimeDialog();
  }

  /// 打开批量加时减时对话框
  Future<void> _openAddTimeDialog() async {
    final ids = _selectedCardIds.map((id) => int.parse(id.toString())).toList();
    if (ids.isEmpty) return;
    final change = await showCardTimeSheet(context, ids.length);
    if (!mounted || change == null) return;
    try {
      final response = await Api.addCardTime({
        'appId': int.parse(_appId),
        'ids': ids,
        'doTime': change.seconds,
        'doType': change.doType,
        'doCondition': 2,
      });
      if (!mounted) return;
      showToast(response['msg']?.toString() ?? '时间已更新', success: true);
      _clearAllSelected();
      _loadCardList();
    } on ApiException {
      // The API client displays the error; keep the selection for correction.
    }
  }

  /// 复制卡密
  void _copyCard(String cardNumber) {
    Clipboard.setData(ClipboardData(text: cardNumber));
    showToast('复制成功', success: true);
  }

  /// 获取卡密类型名称
  String _getCardTypeName(dynamic type) {
    final t = int.tryParse(type?.toString() ?? '') ?? -1;
    return _cardTypeMap[t] ?? '未知类型';
  }

  /// 到期时间 + 倒计时：endTime 形如 "2026-08-20 15:20:35"
  String _endTimeWithCountdown(dynamic endTime) {
    final raw = (endTime ?? '').toString();
    if (raw.isEmpty) return '未使用';
    final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (parsed == null) return raw;
    try {
      final remain = parsed.difference(DateTime.now());
      if (remain.isNegative) return '$raw（已到期）';
      final days = remain.inDays;
      final hours = remain.inHours % 24;
      if (days > 0) return '$raw（剩 $days 天 $hours 小时）';
      final mins = remain.inMinutes % 60;
      if (hours > 0) return '$raw（剩 $hours 小时 $mins 分）';
      return '$raw（剩 ${remain.inSeconds} 秒）';
    } catch (_) {
      return raw;
    }
  }

  /// 是否已过期：endTime 非空且早于当前时间（永久卡/未使用无 endTime 视为未过期）
  bool _isExpired(Map<String, dynamic> card) {
    final raw = (card['endTime'] ?? '').toString();
    if (raw.isEmpty) return false;
    final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (parsed == null) return false;
    return parsed.isBefore(DateTime.now());
  }

  /// 是否代理生成的卡: createRole=1 代理 / 0 开发者本人。
  /// 服务端 agentName 联查用 create_id 撞代理表 ID, 开发者卡可能误标代理名,
  /// 所以必须以 createRole 为准(缺该字段时退回 agentName 判断)。
  bool _isAgentCard(Map<String, dynamic> card) {
    final role = card['createRole'];
    // 创建人不是开发者本人的卡都算代理生成的（服务端 create_role:
    // 0=开发者本人制卡, 非 0=代理制卡）
    if (role != null) return role.toString() != '0';
    final agent = (card['agentName'] ??
            card['agent_name'] ??
            '')
        .toString()
        .trim();
    return agent.isNotEmpty;
  }

  /// 创建人名称: 开发者制的卡显示「开发者本人」,
  /// 代理制的卡优先用代理列表映射出的昵称（代理筛选模式走导出接口,
  /// 返回数据可能没有 agentName 字段）, 其次用卡数据自带 agentName,
  /// 再不行用代理账号, 都查不到才显示「未知代理」。
  String _creatorName(Map<String, dynamic> card) {
    final role = card['createRole'];
    if (role != null && role.toString() == '0') return '开发者本人';
    final id = (card['createId'] ?? card['create_id'] ?? '').toString();
    final fromMap = id.isNotEmpty ? _agentMap[id] : null;
    if (fromMap != null && (fromMap['name'] ?? '').isNotEmpty) {
      return fromMap['name']!;
    }
    for (final k in const ['agentName', 'agent_name', 'nickname', 'creator']) {
      final v = (card[k] ?? '').toString().trim();
      if (v.isNotEmpty) return v;
    }
    if (fromMap != null && (fromMap['username'] ?? '').isNotEmpty) {
      return fromMap['username']!;
    }
    if (role != null) return '未知代理';
    return '开发者本人';
  }

  /// 创建人账号: 按 create_id 在代理列表里映射出代理登录账号;
  /// 开发者本人的卡显示当前登录开发者自己的账号。
  String _creatorAccount(Map<String, dynamic> card) {
    final role = card['createRole'];
    if (role != null && role.toString() == '0') {
      final mine = _myUsername;
      return mine.isEmpty ? '--' : mine;
    }
    final id = (card['createId'] ?? card['create_id'] ?? '').toString();
    if (id.isEmpty) return '--';
    return _agentMap[id]?['username'] ?? '--';
  }

  /// 列表行备注概要
  String _buildRowSubtitle(Map<String, dynamic> card) {
    final mark =
        (card['mark'] ?? '').toString().trim();
    final status = (card['isDisable'] ?? 0) == 0 ? '正常' : '禁用';
    final mac = (card['mac'] ?? '').toString().trim();
    final parts = <String>[];
    parts.add('状态:$status');
    if (mark.isNotEmpty) parts.add('备注:$mark');
    if (mac.isNotEmpty) parts.add('设备码:$mac');
    if (_isAgentCard(card)) {
      final name = _creatorName(card);
      final account = _creatorAccount(card);
      parts.add(account.isNotEmpty && account != '--'
          ? '创建人:$name($account)'
          : '创建人:$name');
    }
    return parts.join(' · ');
  }

  // ========== 分页 ==========

  void _goToFirstPage() {
    if (_current != 1) {
      setState(() => _current = 1);
      _loadCardList();
    }
  }

  void _goToPrevPage() {
    if (_current > 1) {
      setState(() => _current--);
      _loadCardList();
    }
  }

  void _goToNextPage() {
    if (_current < _totalPages) {
      setState(() => _current++);
      _loadCardList();
    }
  }

  void _goToLastPage() {
    if (_current != _totalPages) {
      setState(() => _current = _totalPages);
      _loadCardList();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: Text('卡密列表 - $_appName'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
            children: [
              _buildSearchBar(),
              if (_appType == 1) _buildMemberTypeBar(),
              _buildTopActionBar(),
              if (_cardList.isNotEmpty) _buildSelectToolbar(),
              Expanded(child: _buildCardList()),
            ],
          ),
          // 悬浮批量操作条：选中卡密后悬浮底部, 拉到列表任意位置都能直接操作
          if (_selectedCardIds.isNotEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: 12,
              child: _buildFloatingBatchBar(),
            ),
        ],
      ),
    );
  }

  /// 顶部操作栏：卡密在线人数统计 + 批量操作 / 更多操作 / 自定义卡密
  Widget _buildTopActionBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xE6FFFFFF), Color(0xB3FFFFFF)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 卡密在线人数（后台单码列表接口 onlineCount）
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: Color(0xFF22C55E),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              const Text('当前在线',
                  style: TextStyle(
                      fontSize: 13, color: AppColors.textMain)),
              const Spacer(),
              Text('$_onlineCount 人',
                  style: const TextStyle(
                      fontSize: 15,
                      color: Color(0xFF16A34A),
                      fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _buildTopActionBtn('批量操作', () => _batchAction()),
            ],
          ),
        ],
      ),
    );
  }

  /// 顶部操作按钮
  Widget _buildTopActionBtn(String text, VoidCallback onTap) {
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
            style: const TextStyle(fontSize: 13, color: Color(0xFF303133)),
          ),
        ),
      ),
    );
  }

  /// 搜索栏
  Widget _buildMemberTypeBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        radius: 12,
        shadow: false,
        child: Column(
          children: [
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('注册码')),
                  ButtonSegment(value: 1, label: Text('充值码')),
                ],
                selected: {_memberCardType},
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  selectedBackgroundColor:
                      AppColors.primary.withOpacity(0.16),
                  foregroundColor: AppColors.textMain,
                  selectedForegroundColor: AppColors.primary,
                  side: BorderSide(color: Colors.white.withOpacity(0.65)),
                  visualDensity: VisualDensity.compact,
                ),
                onSelectionChanged: (s) {
                  final value = s.first;
                  if (value == _memberCardType) return;
                  setState(() {
                    _memberCardType = value;
                    _searchField = 'card';
                    _searchCtrl.clear();
                    _searchKeyword = '';
                    _current = 1;
                    _cardList = [];
                    _total = 0;
                    _totalPages = 0;
                    _selectedCardIds.clear();
                  });
                  _loadCardList();
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: _openVipUsers,
                  icon: const Icon(Icons.people_outline, size: 18),
                  label: const Text('用户列表', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                TextButton.icon(
                  onPressed: _openVipSignLog,
                  icon: const Icon(Icons.calendar_month_outlined, size: 18),
                  label: const Text('签到日志', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _openVipUsers() {
    Navigator.of(context).pushNamed(
      '/vipUser',
      arguments: {
        'appId': _appId,
        'app': {'id': _appId, 'name': _appName, 'type': _appType},
      },
    );
  }

  void _openVipSignLog() {
    Navigator.of(context).pushNamed(
      '/vipSignLog',
      arguments: {'appId': _appId},
    );
  }

  Widget _buildSearchBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Row(
        children: [
          Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(8),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _searchField,
                isDense: true,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textMain),
                items: [
                  const DropdownMenuItem(value: 'card', child: Text('卡号')),
                  if (_appType == 0 || _memberCardType == 1) ...[
                    const DropdownMenuItem(
                        value: 'remark', child: Text('备注')),
                    const DropdownMenuItem(value: 'agent', child: Text('代理')),
                  ],
                  if (_appType == 0)
                    const DropdownMenuItem(value: 'online', child: Text('在线')),
                ],
                onChanged: (v) {
                  if (v == null || v == _searchField) return;
                  setState(() => _searchField = v);
                  // 切换筛选类型后自动刷新列表（回第 1 页）：
                  // 卡号→全部卡密 / 代理→代理生成的卡密 / 备注→带备注的卡密
                  _doSearch();
                },
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _doSearch(),
              style: const TextStyle(fontSize: 14),
              decoration: InputDecoration(
                hintText: _searchField == 'card'
                    ? '输入卡号搜索'
                    : (_searchField == 'remark'
                        ? '输入备注搜索'
                        : (_searchField == 'online'
                            ? '在线卡密列表（可输卡号过滤）'
                            : '代理卡密列表（可输卡号过滤）')),
                hintStyle: const TextStyle(
                    fontSize: 13, color: AppColors.textLight),
                prefixIcon: const Icon(Icons.search,
                    size: 18, color: AppColors.textLight),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: AppColors.info),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 38,
            child: FilledButton(
              onPressed: _doSearch,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.info,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('搜索',
                  style: TextStyle(fontSize: 13, color: Colors.white)),
            ),
          ),
        ],
      ),
    );
  }

  /// 全选工具条
  Widget _buildSelectToolbar() {
    final selected = _selectedCardIds.length;
    final allChecked =
        _cardList.isNotEmpty && _cardList.every((c) => c['checked'] == true);
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.only(left: 16, right: 16, bottom: 4),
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
            selected > 0 ? '已选 $selected 条' : '本页共 ${_cardList.length} 条',
            style: const TextStyle(
                fontSize: 12, color: AppColors.textLight),
          ),
        ],
      ),
    );
  }

  /// 卡密列表主体
  Widget _buildCardList() {
    if (_loading && _cardList.isEmpty) {
      return const Center(
        child: Text('加载中...', style: TextStyle(color: AppColors.textLight)),
      );
    }
    if (_cardList.isEmpty) {
      return const Center(
        child: Text('暂无卡密数据', style: TextStyle(color: AppColors.textLight)),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (var i = 0; i < _cardList.length; i++) ...[
          _buildCardItem(i),
          if (i < _cardList.length - 1) const SizedBox(height: 10),
        ],
        // 分页条放在列表末尾，滚到当前页底部才出现
        if (_total > 0 && _selectedCardIds.isEmpty) _buildPagination(),
      ],
    );
  }

  /// 单个卡密项
  Widget _buildCardItem(int index) {
    final card = _cardList[index];
    final cardId = card['id'];
    final isExpanded = _expandedCards.contains(cardId);
    final isSelected = card['checked'] == true;
    final expired = _isExpired(card);
    final leadingColor = expired
        ? const Color(0xFFE53935)
        : (isSelected ? AppColors.info : AppColors.textLight);
    final textColor = expired
        ? const Color(0xFFE53935)
        : (isSelected ? AppColors.info : AppColors.textMain);

    return GlassCard(
      padding: EdgeInsets.zero,
      radius: 12,
      child: Column(
        children: [
          // 基本信息行
          InkWell(
            onTap: () => _toggleSelect(card),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Row(
                children: [
                  // 勾选框（对齐代理端：点卡片或勾选框切换选中）
                  Icon(
                    isSelected
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: isSelected ? AppColors.info : AppColors.textLight,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: leadingColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (card['card'] ?? '').toString(),
                                style: TextStyle(
                                  fontSize: 14,
                                  color: textColor,
                                  fontWeight: expired
                                      ? FontWeight.bold
                                      : (isSelected
                                          ? FontWeight.bold
                                          : FontWeight.normal),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _buildRowSubtitle(card),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: expired
                          ? const Color(0xFFFFEBEE)
                          : AppColors.tagBlueBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      expired ? '已过期' : _getCardTypeName(card['type']),
                      style: TextStyle(
                        fontSize: 12,
                        color: expired
                            ? const Color(0xFFE53935)
                            : AppColors.info,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.copy, size: 18, color: AppColors.textLight),
                    onPressed: () => _copyCard((card['card'] ?? '').toString()),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline,
                        size: 20, color: AppColors.textLight),
                    onPressed: () => _showSingleCardMenu(card),
                  ),
                  InkWell(
                    onTap: () => _toggleDetail(cardId),
                    child: Icon(
                      isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                      size: 20,
                      color: AppColors.textLight,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 详情
          if (isExpanded)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: const BoxDecoration(
                color: Color(0xFFFAFAFA),
                border: Border(top: BorderSide(color: AppColors.borderLight)),
              ),
              child: Column(
                children: [
                  _buildDetailRow(
                      '卡密状态',
                      expired
                          ? '已过期'
                          : ((card['isDisable'] ?? 0) == 0 ? '正常' : '禁用中'),
                      valueColor: expired
                          ? const Color(0xFFE53935)
                          : null),
                  _buildDetailRow('卡密类型', _getCardTypeName(card['type'])),
                  _buildDetailRow('卡密备注',
                      (card['mark'] ?? '').toString().isEmpty ? '无' : card['mark'].toString()),
                  _buildDetailRow('创建人', _creatorName(card)),
                  _buildDetailRow('创建人账号', _creatorAccount(card)),
                  _buildDetailRow('绑定设备',
                      (card['mac'] ?? '').toString().isEmpty ? '未绑定' : card['mac'].toString()),
                  _buildDetailRow('创建时间',
                      (card['createTime'] ?? '无').toString()),
                  _buildDetailRow('使用时间',
                      (card['fromTime'] ?? '').toString().isEmpty
                          ? '未使用'
                          : card['fromTime'].toString()),
                  _buildDetailRow('最近登录',
                      (card['lastLoginTime'] ?? '').toString().isEmpty
                          ? '未登录'
                          : card['lastLoginTime'].toString()),
                  _buildDetailRow('到期时间',
                      (card['endTime'] ?? '').toString().isEmpty
                          ? '未使用'
                          : _endTimeWithCountdown(card['endTime'])),
                  if (_appType == 0) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                _gotoCardDetail(cardId.toString()),
                            icon: const Icon(Icons.edit_outlined, size: 15),
                            label: const Text('编辑详情',
                                style: TextStyle(fontSize: 12)),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.primary,
                              side: const BorderSide(
                                  color: AppColors.border),
                              padding: const EdgeInsets.symmetric(
                                  vertical: 6),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _singleAddTime(cardId.toString()),
                            icon: const Icon(Icons.timer_outlined, size: 15),
                            label: const Text('添加时间',
                                style: TextStyle(fontSize: 12)),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.primary,
                              side: const BorderSide(
                                  color: AppColors.border),
                              padding: const EdgeInsets.symmetric(
                                  vertical: 6),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _showPrivateData(card),
                            icon: const Icon(Icons.lock_outline, size: 15),
                            label: const Text('私有数据',
                                style: TextStyle(fontSize: 12)),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.primary,
                              side: const BorderSide(
                                  color: AppColors.border),
                              padding: const EdgeInsets.symmetric(
                                  vertical: 6),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 详情行
  Widget _buildDetailRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: AppColors.textSub),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                color: valueColor ?? AppColors.textMain,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 分页控件
  Widget _buildPagination() {
    return GlassCard(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      radius: 14,
      shadow: false,
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('$_pagesSize条/页',
                  style: const TextStyle(fontSize: 13, color: AppColors.textSub)),
              const SizedBox(width: 20),
              Text('共 $_total 条',
                  style: const TextStyle(fontSize: 13, color: AppColors.textSub)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildPageBtn('首页', _current == 1, _goToFirstPage),
              const SizedBox(width: 8),
              _buildPageBtn('上一页', _current == 1, _goToPrevPage),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  '$_current/$_totalPages',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              _buildPageBtn('下一页', _current >= _totalPages, _goToNextPage),
              const SizedBox(width: 8),
              _buildPageBtn('尾页', _current >= _totalPages, _goToLastPage),
            ],
          ),
        ],
      ),
    );
  }

  /// 分页按钮
  Widget _buildPageBtn(String text, bool disabled, VoidCallback onTap) {
    return GestureDetector(
      onTap: disabled ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: disabled
              ? Colors.white.withOpacity(0.18)
              : Colors.white.withOpacity(0.42),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: Colors.white.withOpacity(disabled ? 0.25 : 0.7),
          ),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            color: disabled ? const Color(0xFFC0C4CC) : AppColors.textSub,
          ),
        ),
      ),
    );
  }

  /// 批量操作对话框
  void _showBatchDialogSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        final items = <Widget>[];
        if (_appType == 0) {
          items.addAll([
            _buildDialogItem('批量下线', () {
              Navigator.of(ctx).pop();
              _batchLogout();
            }),
            _buildDialogItem('批量删除', () {
              Navigator.of(ctx).pop();
              _batchDelete();
            }),
            _buildDialogItem('批量解绑', () {
              Navigator.of(ctx).pop();
              _batchUnbind();
            }),
            _buildDialogItem('批量启用', () {
              Navigator.of(ctx).pop();
              _batchToggleStatus(0, '批量启用成功');
            }),
            _buildDialogItem('批量禁用', () {
              Navigator.of(ctx).pop();
              _batchToggleStatus(1, '批量禁用成功');
            }),
            _buildDialogItem('设置时间', () {
              Navigator.of(ctx).pop();
              _openAddTimeDialog();
            }),
          ]);
        } else {
          items.addAll([
            _buildDialogItem('批量删除', () {
              Navigator.of(ctx).pop();
              _batchDelete();
            }),
            _buildDialogItem('批量启用', () {
              Navigator.of(ctx).pop();
              _batchToggleStatus(0, '批量启用成功');
            }),
            _buildDialogItem('批量禁用', () {
              Navigator.of(ctx).pop();
              _batchToggleStatus(1, '批量禁用成功');
            }),
          ]);
        }
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: const BoxDecoration(
                  color: Color(0xFFF8F8F8),
                  border: Border(bottom: BorderSide(color: AppColors.border)),
                ),
                child: const Text(
                  '批量操作',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              ...items,
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  /// 批量操作菜单项
  Widget _buildDialogItem(String title, VoidCallback onTap,
      {bool bold = false}) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.borderLight)),
        ),
        child: Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            color: AppColors.textMain,
            fontWeight: bold ? FontWeight.bold : FontWeight.w400,
          ),
        ),
      ),
    );
  }

}
