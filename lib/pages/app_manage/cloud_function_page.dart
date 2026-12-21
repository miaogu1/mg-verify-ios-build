import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 云端函数页（对应 uni-app 的 cloudFunction.vue）
class CloudFunctionPage extends StatefulWidget {
  const CloudFunctionPage({super.key});

  @override
  State<CloudFunctionPage> createState() => _CloudFunctionPageState();
}

class _CloudFunctionPageState extends State<CloudFunctionPage> {
  String _appId = '';
  List<Map<String, dynamic>> _funcList = [];
  bool _loading = false;

  // 对话框状态
  bool _showDialog = false;
  bool _isEditMode = false;
  Map<String, dynamic> _editing = {};
  bool _saving = false;

  // 表单
  final _nameCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _remarkCtrl = TextEditingController();
  int _status = 1; // 1 启用, 0 停用

  @override
  void initState() {
    super.initState();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (args?['appId'] ?? '').toString();
    _loadFuncList();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _remarkCtrl.dispose();
    super.dispose();
  }

  /// 加载云函数列表
  Future<void> _loadFuncList() async {
    if (_appId.isEmpty) {
      if (mounted) setState(() => _funcList = []);
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await Api.getFuncList(_appId);
      final list = _extractList(res);
      if (mounted) {
        setState(() {
          _funcList = list.map((e) {
            final map = Map<String, dynamic>.from(e);
            map['id'] = map['id']?.toString() ?? '';
            return map;
          }).toList();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _funcList = []);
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
      } else if (data['rows'] is List) {
        data = data['rows'];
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

  int _toInt(dynamic value, [int fallback = 0]) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  /// 显示新增对话框
  void _showAddDialog() {
    _isEditMode = false;
    _editing = {};
    _nameCtrl.clear();
    _codeCtrl.clear();
    _remarkCtrl.clear();
    _status = 1;
    setState(() => _showDialog = true);
  }

  /// 显示编辑对话框
  void _showEditDialog(Map<String, dynamic> func) {
    _isEditMode = true;
    _editing = func;
    _nameCtrl.text = func['name']?.toString() ?? '';
    _codeCtrl.text = func['content']?.toString() ?? func['code']?.toString() ?? '';
    _remarkCtrl.text = func['remark']?.toString() ?? func['desc']?.toString() ?? '';
    _status = _toInt(func['status'], 2) == 1 ? 1 : 0;
    setState(() => _showDialog = true);
  }

  void _hideDialog() {
    if (_saving) return;
    setState(() => _showDialog = false);
  }

  /// 保存云函数
  Future<void> _saveFunc() async {
    if (_saving) return;
    final name = _nameCtrl.text.trim();
    final content = _codeCtrl.text.trim();
    if (name.isEmpty) {
      showToast('请输入函数名称');
      return;
    }
    if (content.isEmpty) {
      showToast('请输入函数代码');
      return;
    }
    setState(() => _saving = true);
    try {
      final payload = <String, dynamic>{
        'appId': _appId,
        'name': name,
        'content': content,
        'status': _status,
      };
      final remark = _remarkCtrl.text.trim();
      if (remark.isNotEmpty) payload['remark'] = remark;
      if (_isEditMode) {
        final id = _editing['id'];
        if (id != null && id.toString().isNotEmpty) payload['id'] = id;
      }
      if (_isEditMode) {
        await Api.updateFunc(payload);
      } else {
        await Api.saveFunc(payload);
      }
      showToast('已提交，等待管理员审核', success: true);
      setState(() => _showDialog = false);
      _loadFuncList();
    } catch (_) {
      showToast(_isEditMode ? '修改失败' : '提交失败');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 切换启用/停用
  Future<void> _toggleFunc(Map<String, dynamic> func, bool enabled) async {
    final id = func['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final content =
        func['content']?.toString() ?? func['code']?.toString() ?? '';
    if (content.trim().isEmpty) {
      showToast('函数内容待管理员审核，暂无法切换状态');
      _loadFuncList();
      return;
    }
    final newStatus = enabled ? 1 : 0;
    try {
      await Api.updateFunc({
        'id': id,
        'appId': _appId,
        'name': func['name']?.toString() ?? '',
        'content': content,
        'status': newStatus,
      });
      showToast('状态变更已提交，等待管理员审核', success: true);
      _loadFuncList();
    } catch (_) {
      showToast('状态切换失败');
      _loadFuncList();
    }
  }

  /// 删除云函数
  Future<void> _deleteFunc(Map<String, dynamic> func) async {
    final id = func['id']?.toString() ?? '';
    if (id.isEmpty) {
      showToast('函数ID无效');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认删除'),
        content: Text('确定要删除云函数 ${func['name'] ?? '未知'} 吗？'),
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
      await Api.deleteFunc(id);
      showToast('删除成功', success: true);
      _loadFuncList();
    } catch (_) {
      showToast('删除失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('云端函数'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.textSub),
            onPressed: _loadFuncList,
            tooltip: '刷新',
          ),
        ],
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _loadFuncList,
            child: _appId.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [
                      SizedBox(height: 120),
                      Center(
                        child: Text(
                          '应用ID无效，请从应用列表进入',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textLight,
                          ),
                        ),
                      ),
                    ],
                  )
                : _loading && _funcList.isEmpty
                    ? Center(
                        child: CircularProgressIndicator(color: AppColors.primary),
                      )
                    : _funcList.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: const [
                              SizedBox(height: 120),
                              Center(
                                child: Text(
                                  '暂无云函数数据',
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
                            itemCount: _funcList.length,
                            itemBuilder: (context, index) =>
                                _buildFuncCard(_funcList[index]),
                          ),
          ),
          if (_appId.isNotEmpty)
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

  /// 云函数卡片
  Widget _buildFuncCard(Map<String, dynamic> func) {
    final enabled = _toInt(func['status'], 2) == 1;
    final code = func['content']?.toString() ?? func['code']?.toString() ?? '';
    final remark = func['remark']?.toString() ?? func['desc']?.toString() ?? '';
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
                  color: enabled ? AppColors.success : AppColors.danger,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  func['name']?.toString() ?? '未命名函数',
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                enabled ? '运行中' : '已停用',
                style: TextStyle(
                  fontSize: 12,
                  color: enabled ? AppColors.success : AppColors.danger,
                ),
              ),
              const SizedBox(width: 4),
              Transform.scale(
                scale: 0.8,
                child: Switch(
                  value: enabled,
                  activeTrackColor: AppColors.primary,
                  onChanged: (v) => _toggleFunc(func, v),
                ),
              ),
            ],
          ),
          if (code.isEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '（内容待管理员审核）',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.warning,
              ),
            ),
          ] else ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFFF8F8F8),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                code,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSub,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
          if (remark.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              remark,
              style: const TextStyle(fontSize: 12, color: AppColors.textLight),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              GestureDetector(
                onTap: () => _showEditDialog(func),
                child: const Text(
                  '编辑',
                  style: TextStyle(fontSize: 13, color: AppColors.textMain),
                ),
              ),
              const SizedBox(width: 24),
              GestureDetector(
                onTap: () => _deleteFunc(func),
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
              constraints: const BoxConstraints(maxHeight: 520),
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
                      _isEditMode ? '编辑云函数' : '新增云函数',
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
                            label: '函数名称',
                            child: TextField(
                              controller: _nameCtrl,
                              decoration: _inputDecoration('请输入函数名称'),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildFormItem(
                            label: '函数代码',
                            child: TextField(
                              controller: _codeCtrl,
                              maxLines: 6,
                              decoration: _inputDecoration('请输入函数代码内容'),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildFormItem(
                            label: '备注说明',
                            child: TextField(
                              controller: _remarkCtrl,
                              decoration: _inputDecoration('请输入备注说明'),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildFormItem(
                            label: '函数状态',
                            child: _buildSelectBox(
                              value: _status == 1 ? '启用' : '停用',
                              options: const ['启用', '停用'],
                              onSelected: (index) =>
                                  setState(() => _status = index),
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
                          onTap: _saveFunc,
                          child: Container(
                            height: 48,
                            alignment: Alignment.center,
                            child: _saving
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : Text(
                                    _isEditMode ? '保存' : '确定',
                                    style: const TextStyle(
                                        fontSize: 15,
                                        color: AppColors.textMain),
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
      onTap: () => _showPickerDialog(value, options, onSelected),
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
            const Icon(Icons.arrow_drop_down, color: AppColors.textLight),
          ],
        ),
      ),
    );
  }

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