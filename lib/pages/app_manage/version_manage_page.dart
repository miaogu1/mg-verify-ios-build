import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 版本管理页（对应 uni-app 的 versionManage.vue）
class VersionManagePage extends StatefulWidget {
  const VersionManagePage({super.key});

  @override
  State<VersionManagePage> createState() => _VersionManagePageState();
}

class _VersionManagePageState extends State<VersionManagePage> {
  String _appId = '';
  List<Map<String, dynamic>> _versionList = [];
  bool _loading = false;

  // 对话框状态
  bool _showDialog = false;
  bool _isEditMode = false;
  String? _currentVersionId;

  // 表单
  final _nameCtrl = TextEditingController();
  final _numCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _contentCtrl = TextEditingController();
  int _isDisable = 0; // 0 启用, 1 禁用
  int _forced = 0; // 0 不强制, 1 强制

  @override
  void initState() {
    super.initState();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (args?['appId'] ?? '').toString();
    _loadVersionList();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _numCtrl.dispose();
    _addrCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  /// 加载版本列表
  Future<void> _loadVersionList() async {
    if (_appId.isEmpty) return;
    setState(() => _loading = true);
    try {
      final res = await Api.getVersionList({
        'current': 1,
        'pagesSize': 100,
        'appId': _appId,
      });
      final list = _extractList(res);
      if (mounted) {
        setState(() {
          _versionList = list.map((e) {
            final map = Map<String, dynamic>.from(e);
            map['id'] = map['id']?.toString() ?? '';
            return map;
          }).toList();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _versionList = []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 从响应中提取列表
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

  /// 显示新增对话框
  void _showAddDialog() {
    _isEditMode = false;
    _currentVersionId = null;
    _nameCtrl.clear();
    _numCtrl.clear();
    _addrCtrl.clear();
    _contentCtrl.clear();
    _isDisable = 0;
    _forced = 0;
    setState(() => _showDialog = true);
  }

  /// 显示编辑对话框
  void _showEditDialog(Map<String, dynamic> version) {
    _isEditMode = true;
    _currentVersionId = version['id']?.toString();
    _nameCtrl.text = version['name']?.toString() ?? '';
    _numCtrl.text = version['num']?.toString() ?? '';
    _addrCtrl.text = version['addr']?.toString() ?? '';
    _contentCtrl.text = version['content']?.toString() ?? '';
    _isDisable = _toInt(version['isDisable']);
    _forced = _toInt(version['forced']);
    setState(() => _showDialog = true);
  }

  /// 隐藏对话框
  void _hideDialog() {
    setState(() => _showDialog = false);
  }

  int _toInt(dynamic value, [int fallback = 0]) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  /// 保存版本
  Future<void> _saveVersion() async {
    final name = _nameCtrl.text.trim();
    final num = _numCtrl.text.trim();
    if (name.isEmpty) {
      showToast('请输入版本名');
      return;
    }
    if (num.isEmpty) {
      showToast('请输入版本号');
      return;
    }

    final versionData = <String, dynamic>{
      'name': name,
      'num': num,
      'appId': _appId,
      'isDisable': _isDisable,
      'forced': _forced,
    };
    final content = _contentCtrl.text.trim();
    final addr = _addrCtrl.text.trim();
    if (content.isNotEmpty) versionData['content'] = content;
    if (addr.isNotEmpty) versionData['addr'] = addr;

    try {
      final res = _isEditMode && _currentVersionId != null
          ? await Api.updateVersion({...versionData, 'id': _currentVersionId})
          : await Api.addVersion(versionData);
      showToast(
        res['msg']?.toString() ??
            (_isEditMode ? '更新成功' : '添加成功'),
        success: true,
      );
      _hideDialog();
      _loadVersionList();
    } catch (_) {
      showToast(_isEditMode ? '更新失败' : '添加失败');
    }
  }

  /// 删除版本
  Future<void> _deleteVersion(Map<String, dynamic> version) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认删除'),
        content: Text('确定要删除版本 ${version['name'] ?? '未知版本'} 吗？'),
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
      final res = await Api.deleteVersion(version['id']?.toString() ?? '');
      showToast(res['msg']?.toString() ?? '删除成功', success: true);
      _loadVersionList();
    } catch (_) {
      showToast('删除失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('版本管理'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _loadVersionList,
            child: _loading && _versionList.isEmpty
                ? Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  )
                : _versionList.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 120),
                          Center(
                            child: Text(
                              '暂无版本数据',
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
                        itemCount: _versionList.length,
                        itemBuilder: (context, index) =>
                            _buildVersionCard(_versionList[index]),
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
                child: const Icon(Icons.add, color: Colors.white, size: 30),
              ),
            ),
          ),
          if (_showDialog) _buildDialog(),
        ],
      ),
    );
  }

  /// 版本卡片
  Widget _buildVersionCard(Map<String, dynamic> version) {
    final isEnabled = _toInt(version['isDisable']) == 0;
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: isEnabled ? AppColors.success : AppColors.danger,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  version['name']?.toString() ?? '未知版本',
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                'V${version['num'] ?? '0.0.0'}',
                style: const TextStyle(
                  fontSize: 14,
                  color: AppColors.textSub,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                isEnabled ? '已启用' : '已禁用',
                style: TextStyle(
                  fontSize: 12,
                  color: isEnabled ? AppColors.success : AppColors.danger,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '更新于：${version['updateTime'] ?? '未知时间'}',
            style: const TextStyle(fontSize: 12, color: AppColors.textLight),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              GestureDetector(
                onTap: () => _showEditDialog(version),
                child: const Text(
                  '编辑',
                  style: TextStyle(fontSize: 13, color: AppColors.textMain),
                ),
              ),
              const SizedBox(width: 24),
              GestureDetector(
                onTap: () => _deleteVersion(version),
                child: const Text(
                  '删除',
                  style: TextStyle(fontSize: 13, color: AppColors.danger),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 新增/编辑对话框
  Widget _buildDialog() {
    return Positioned.fill(
      child: GestureDetector(
        onTap: _hideDialog,
        child: Container(
          color: Colors.black.withOpacity(0.5),
          alignment: Alignment.center,
          child: GestureDetector(
            onTap: () {},
            child: Container(
              width: MediaQuery.of(context).size.width - 60,
              constraints: const BoxConstraints(maxHeight: 500),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF8F8F8),
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(12)),
                    ),
                    child: Text(
                      _isEditMode ? '编辑版本' : '新增版本',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        color: AppColors.textMain,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          _buildFormItem(
                            label: '版本名称',
                            child: TextField(
                              controller: _nameCtrl,
                              enabled: !_isEditMode,
                              decoration: _inputDecoration('请输入版本名称'),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildFormItem(
                            label: '版本号',
                            child: TextField(
                              controller: _numCtrl,
                              enabled: !_isEditMode,
                              decoration: _inputDecoration('请输入版本号'),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildFormItem(
                            label: '下载地址',
                            child: TextField(
                              controller: _addrCtrl,
                              decoration: _inputDecoration('请输入下载地址'),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildFormItem(
                            label: '更新内容',
                            child: TextField(
                              controller: _contentCtrl,
                              maxLines: 3,
                              decoration: _inputDecoration('请输入更新内容'),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildFormItem(
                            label: '版本状态',
                            child: _buildSelectBox(
                              value: _isDisable == 0 ? '启用' : '禁用',
                              options: const ['启用', '禁用'],
                              onSelected: (index) =>
                                  setState(() => _isDisable = index),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildFormItem(
                            label: '是否强制更新',
                            child: _buildSelectBox(
                              value: _forced == 0 ? '不强制更新' : '强制更新',
                              options: const ['不强制更新', '强制更新'],
                              onSelected: (index) =>
                                  setState(() => _forced = index),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: _hideDialog,
                          child: Container(
                            height: 48,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              border: Border(
                                top: BorderSide(color: AppColors.borderLight),
                                right:
                                    BorderSide(color: AppColors.borderLight),
                              ),
                            ),
                            child: const Text(
                              '取消',
                              style: TextStyle(
                                  fontSize: 15, color: AppColors.textMain),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: GestureDetector(
                          onTap: _saveVersion,
                          child: Container(
                            height: 48,
                            alignment: Alignment.center,
                            child: Text(
                              _isEditMode ? '保存' : '确定',
                              style: const TextStyle(
                                  fontSize: 15, color: AppColors.textMain),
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
        ),
      ),
    );
  }

  /// 表单项
  Widget _buildFormItem({
    required String label,
    required Widget child,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            color: AppColors.textMain,
          ),
        ),
        const SizedBox(height: 8),
        child,
      ],
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13, color: AppColors.textLight),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      isDense: true,
    );
  }

  /// 选择框
  Widget _buildSelectBox({
    required String value,
    required List<String> options,
    required ValueChanged<int> onSelected,
  }) {
    return GestureDetector(
      onTap: () => _showPickerDialog(
        value,
        options,
        onSelected,
      ),
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 14, color: AppColors.textMain),
            ),
            const Icon(Icons.arrow_drop_down,
                color: AppColors.textLight),
          ],
        ),
      ),
    );
  }

  /// 选择对话框
  Future<void> _showPickerDialog(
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
