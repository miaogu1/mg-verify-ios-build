import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../models/app_model.dart';
import '../../widgets/glass.dart';
import '../dev/docking_template_page.dart';

/// 应用列表页（对应 uni-app 的 appList.vue）
class AppListPage extends StatefulWidget {
  const AppListPage({super.key});

  @override
  State<AppListPage> createState() => _AppListPageState();
}

class _AppListPageState extends State<AppListPage> {
  List<AppModel> _appList = [];
  bool _loading = false;

  // 顶部搜索 + 类型筛选（本地过滤，保证单码/会员切换与搜索稳定可用）
  final _searchCtrl = TextEditingController();
  int _typeFilter = 0; // 0 全部, 1 单码应用, 2 会员应用
  List<AppModel> _filteredList = [];

  // 新增应用表单
  bool _isSubmitting = false;
  final _appNameCtrl = TextEditingController();
  int _appType = 0; // 0 单码应用, 1 会员应用
  int _keyType = 0; // 0 纯数字, 1 大小写字母, 2 小写字母加数字, 3 大写字母加数字
  int _keyLength = 0; // 0 16位, 1 32位

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_applyFilter);
    _loadAppList();
  }

  @override
  void dispose() {
    _appNameCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 本地筛选：按关键词 + 类型过滤
  void _applyFilter() {
    final kw = _searchCtrl.text.trim().toLowerCase();
    setState(() {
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

  /// 从响应中提取应用列表（兼容多种数据结构）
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

  /// 显示新增应用对话框
  void _showAddDialog() {
    _appNameCtrl.clear();
    _appType = 0;
    _keyType = 0;
    _keyLength = 0;
    _showAddDialogSheet();
  }

  /// 新增应用
  Future<void> _addApp() async {
    if (_isSubmitting) return;
    final name = _appNameCtrl.text.trim();
    if (name.isEmpty) {
      showToast('请输入应用名称');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final res = await Api.addApp({
        'name': name,
        'type': _appType,
        'keyType': _keyType,
        'keyLength': _keyLength,
      });
      if (res['code'] == 1) {
        showToast('添加成功', success: true);
        _loadAppList();
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// 跳转应用详情
  void _goToAppDetail(AppModel app) {
    Navigator.of(context).pushNamed(
      '/appDetail',
      arguments: {'app': app.raw},
    );
  }

  /// 跳转功能页面
  void _goToFunction(String route, AppModel app,
      {Map<String, dynamic>? extra}) {
    final appId = app.displayId;
    if (appId.isEmpty) {
      showToast('应用ID无效');
      return;
    }
    Navigator.of(context).pushNamed(
      route,
      arguments: {'appId': appId, 'app': app.raw, ...?extra},
    );
  }

  /// 打开接口文档（内嵌 WebView 加载 yzwendan.blyfw.cn 文档站）
  void _openApiDoc() {
    Navigator.of(context).pushNamed(
      '/webview',
      arguments: {
        'url': AppConstants.apiDocUrl,
        'title': '接口文档',
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('应用管理'),
        actions: [
          // 对接模板下载入口（系统工具-对接模板）
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const DockingTemplatePage(),
              ),
            ),
            icon: const Icon(Icons.download, size: 18),
            label: const Text('对接模板'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
        children: [
          // 顶部搜索框 + 类型筛选
          _buildToolbar(),
          Expanded(
            child: Stack(
              children: [
                RefreshIndicator(
                  onRefresh: _loadAppList,
                  child: _loading && _appList.isEmpty
                      ? Center(
                          child: CircularProgressIndicator(
                              color: AppColors.primary),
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
                              itemCount: _filteredList.length,
                              itemBuilder: (context, index) =>
                                  _buildAppCard(_filteredList[index]),
                            ),
                ),
                // 悬浮新增按钮
                Positioned(
                  right: 20,
                  bottom: 30,
                  child: GestureDetector(
                    onTap: _showAddDialog,
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        gradient: AppColors.primaryGradient,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primary.withOpacity(0.4),
                            blurRadius: 16,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child:
                          const Icon(Icons.add, color: Colors.white, size: 30),
                    ),
                  ),
                ),
              ],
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
                    Icons.apps,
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
                  onTap: () => _goToAppDetail(app),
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
                      '设置',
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
            child: Column(
              children: [
                Row(
                  children: [
                    _buildActionBtn(
                        app.type == 1 ? '用户安全配置' : '安全配置',
                        () => _goToFunction('/keyConfig', app)),
                    const SizedBox(width: 8),
                    _buildActionBtn('接口安全',
                        () => _goToFunction('/securityConfig', app)),
                    const SizedBox(width: 8),
                    _buildActionBtn('版本管理',
                        () => _goToFunction('/versionManage', app)),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _buildActionBtn('变量管理',
                        () => _goToFunction('/variableManage', app)),
                    const SizedBox(width: 8),
                    _buildActionBtn('字段配置',
                        () => _goToFunction('/fieldConfig', app)),
                    const SizedBox(width: 8),
                    _buildActionBtn('云端函数',
                        () => _goToFunction('/cloudFunction', app)),
                  ],
                ),
                if (app.type == 1) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _buildActionBtn('签到日志',
                          () => _goToFunction('/vipLevel', app,
                              extra: {'tab': 2})),
                      const SizedBox(width: 8),
                      _buildActionBtn('等级配置',
                          () => _goToFunction('/vipLevel', app)),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                // 接口扩展 / 接口文档（接口文档内嵌加载 yzwendan.blyfw.cn 文档站）
                Row(
                  children: [
                    _buildActionBtn('接口扩展',
                        () => _goToFunction('/apiExtend', app)),
                    const SizedBox(width: 8),
                    _buildActionBtn('接口文档', _openApiDoc),
                  ],
                ),
                const SizedBox(height: 8),
                // 返回码（含自定义响应码，已合并为一处）/ 应用主体变更
                Row(
                  children: [
                    _buildActionBtn('返回码',
                        () => _goToFunction('/apiResponseCode', app)),
                    const SizedBox(width: 8),
                    _buildActionBtn('应用主体变更',
                        () => _goToFunction('/appSubjectChange', app)),
                    const SizedBox(width: 8),
                    _buildActionBtn('应用主页',
                        () => _goToFunction('/appConfigHome', app)),
                  ],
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

  /// 操作按钮；fullWidth=true 时为整行按钮（不包 Expanded）
  Widget _buildActionBtn(String text, VoidCallback onTap,
      {bool fullWidth = false}) {
    final btn = GestureDetector(
      onTap: onTap,
      child: Container(
        width: fullWidth ? double.infinity : null,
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
    );
    if (fullWidth) return btn;
    return Expanded(child: btn);
  }

  /// 新增应用对话框
  void _showAddDialogSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _AddAppSheet(
        nameCtrl: _appNameCtrl,
        appType: _appType,
        keyType: _keyType,
        keyLength: _keyLength,
        submitting: _isSubmitting,
        onAppTypeChanged: (v) => setState(() => _appType = v),
        onKeyTypeChanged: (v) => setState(() => _keyType = v),
        onKeyLengthChanged: (v) => setState(() => _keyLength = v),
        onCancel: () => Navigator.of(ctx).pop(),
        onSubmit: () async {
          await _addApp();
          if (ctx.mounted && !_isSubmitting) Navigator.of(ctx).pop();
        },
      ),
    );
  }
}

/// 新增应用底部弹窗
class _AddAppSheet extends StatefulWidget {
  final TextEditingController nameCtrl;
  final int appType;
  final int keyType;
  final int keyLength;
  final bool submitting;
  final ValueChanged<int> onAppTypeChanged;
  final ValueChanged<int> onKeyTypeChanged;
  final ValueChanged<int> onKeyLengthChanged;
  final VoidCallback onCancel;
  final VoidCallback onSubmit;

  const _AddAppSheet({
    required this.nameCtrl,
    required this.appType,
    required this.keyType,
    required this.keyLength,
    required this.submitting,
    required this.onAppTypeChanged,
    required this.onKeyTypeChanged,
    required this.onKeyLengthChanged,
    required this.onCancel,
    required this.onSubmit,
  });

  @override
  State<_AddAppSheet> createState() => _AddAppSheetState();
}

class _AddAppSheetState extends State<_AddAppSheet> {
  static const _keyTypeOptions = ['纯数字', '大小写字母', '小写字母加数字', '大写字母加数字'];
  static const _keyLengthOptions = ['16位', '32位'];

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(
                child: Text(
                  '新增应用',
                  style: TextStyle(
                    fontSize: 17,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: widget.nameCtrl,
                decoration: const InputDecoration(
                  labelText: '应用名称',
                  hintText: '请输入应用名称',
                ),
              ),
              const SizedBox(height: 16),
              _buildSelectRow(
                label: '应用类型',
                value: widget.appType == 0 ? '单码应用' : '会员应用',
                options: const ['单码应用', '会员应用'],
                onSelected: (index) => widget.onAppTypeChanged(index),
              ),
              const SizedBox(height: 16),
              _buildSelectRow(
                label: 'APP密钥类型',
                value: _keyTypeOptions[widget.keyType],
                options: _keyTypeOptions,
                onSelected: (index) => widget.onKeyTypeChanged(index),
              ),
              const SizedBox(height: 16),
              _buildSelectRow(
                label: 'APP密钥长度',
                value: _keyLengthOptions[widget.keyLength],
                options: _keyLengthOptions,
                onSelected: (index) => widget.onKeyLengthChanged(index),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: widget.submitting ? null : widget.onCancel,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        '取消',
                        style: TextStyle(color: AppColors.textMain),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: widget.submitting
                        ? SizedBox(
                            height: 46,
                            child: Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primary,
                              ),
                            ),
                          )
                        : ElevatedButton(
                            onPressed: widget.onSubmit,
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size.fromHeight(46),
                              backgroundColor: AppColors.primary,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text(
                              '确定',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 下拉选择行
  Widget _buildSelectRow({
    required String label,
    required String value,
    required List<String> options,
    required ValueChanged<int> onSelected,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 100,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textMain,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Expanded(
          child: GestureDetector(
            onTap: () => _showSelectDialog(label, options, onSelected),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8F9FA),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.borderLight),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.textMain,
                    ),
                  ),
                  const Icon(Icons.arrow_drop_down,
                      color: AppColors.textLight),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 选择对话框
  Future<void> _showSelectDialog(
    String title,
    List<String> options,
    ValueChanged<int> onSelected,
  ) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        children: [
          for (var i = 0; i < options.length; i++)
            SimpleDialogOption(
              onPressed: () {
                onSelected(i);
                Navigator.of(ctx).pop();
              },
              child: Text(options[i]),
            ),
        ],
      ),
    );
  }
}
