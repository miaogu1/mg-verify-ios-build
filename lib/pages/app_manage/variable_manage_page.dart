import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/system.dart';
import '../../widgets/glass.dart';

/// 变量管理页（对应 uni-app 的 variableManage.vue）
/// 后端真实字段：name / content / isDisable(0启1停) / needToken(0/1)
class VariableManagePage extends StatefulWidget {
  const VariableManagePage({super.key});

  @override
  State<VariableManagePage> createState() => _VariableManagePageState();
}

class _VariableManagePageState extends State<VariableManagePage> {
  String _appId = '';
  List<Map<String, dynamic>> _variableList = [];
  bool _loading = false;

  // 新增/编辑对话框状态
  bool _dialogVisible = false;
  bool _isEditMode = false;
  Map<String, dynamic> _editing = {};
  bool _submitting = false;

  final _nameCtrl = TextEditingController();
  final _contentCtrl = TextEditingController();
  int _isDisable = 0; // 0 启用, 1 停用
  int _needToken = 0; // 0 无需登录, 1 需登录
  int _contentType = 0; // 0 普通文本, 1 富文本, 2 代码

  @override
  void initState() {
    super.initState();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (args?['appId'] ?? '').toString();
    _loadVariableList();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  /// 加载变量列表
  Future<void> _loadVariableList() async {
    if (_appId.isEmpty) {
      if (mounted) setState(() => _variableList = []);
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await Api.getVariableList({
        'current': 1,
        'pagesSize': 100,
        'appId': _appId,
      });
      final list = _extractList(res);
      if (mounted) {
        setState(() {
          _variableList = list.map((e) {
            final map = Map<String, dynamic>.from(e);
            map['id'] = map['id']?.toString() ?? '';
            return map;
          }).toList();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _variableList = []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 从响应中提取列表：后端变量接口返回顶层 list
  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    if (res['list'] is List) {
      return (res['list'] as List)
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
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
      return data.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    return [];
  }

  // ---------- 新增/编辑 ----------

  void _openDialog({Map<String, dynamic>? variable}) {
    _isEditMode = variable != null;
    _editing = variable ?? {};
    _nameCtrl.text = _fieldString(variable, 'name');
    _contentCtrl.text = _fieldString(variable, 'content');
    _isDisable = _toInt(variable?['isDisable']) == 1 ? 1 : 0;
    _needToken = _toInt(variable?['needToken']) == 1 ? 1 : 0;
    _contentType = _readContentType(variable);
    setState(() => _dialogVisible = true);
  }

  int _toInt(dynamic value) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final name = _nameCtrl.text.trim();
    final content = _contentCtrl.text.trim();
    if (name.isEmpty) {
      showToast('请输入变量名');
      return;
    }
    if (content.isEmpty) {
      showToast('请输入变量值');
      return;
    }

    setState(() => _submitting = true);
    try {
      final payload = <String, dynamic>{
        'appId': _appId,
        'name': name,
        'content': content,
        'isDisable': _isDisable,
        'needToken': _needToken,
        'contentType': _contentType,
      };
      if (_isEditMode) {
        final id = _editing['id'];
        if (id != null && id.toString().isNotEmpty) payload['id'] = id;
      }
      final res = await (_isEditMode
          ? Api.updateVariable(payload)
          : Api.addVariable(payload));
      if (res['code'] == 1) {
        showToast(_isEditMode ? '修改成功' : '添加成功', success: true);
        if (mounted) setState(() => _dialogVisible = false);
        _loadVariableList();
      }
    } catch (_) {
      // 错误提示由 ApiClient 全局 toast 展示（如 -4030 添加变量失败）
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 删除变量
  Future<void> _delete(Map<String, dynamic> variable) async {
    final id = variable['id']?.toString() ?? '';
    if (id.isEmpty) {
      showToast('变量ID无效');
      return;
    }
    final ok = await _confirmDelete(variable);
    if (ok != true || !mounted) return;
    try {
      final res = await Api.deleteVariable(id);
      if (res['code'] == 1) {
        showToast('删除成功', success: true);
        _loadVariableList();
      }
    } catch (_) {
    }
  }

  Future<bool?> _confirmDelete(Map<String, dynamic> variable) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除确认'),
        content: Text('确定删除变量「${_fieldString(variable, 'name')}」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消',
                style: TextStyle(color: AppColors.textSub)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
  }

  // ---------- 字段取值工具 ----------

  String _fieldString(Map<String, dynamic>? m, String key) {
    if (m == null) return '';
    final v = m[key];
    return v?.toString() ?? '';
  }

  /// 读取内容类型字段（兼容 contentType / content_type / type）
  int _readContentType(Map<String, dynamic>? m) {
    if (m == null) return 0;
    for (final k in ['contentType', 'content_type', 'type']) {
      if (m.containsKey(k)) {
        final v = m[k];
        if (v is int) return v;
        final t = int.tryParse(v?.toString() ?? '');
        if (t != null) return t;
        final s = v?.toString().toLowerCase() ?? '';
        if (s == 'richtext' || s == 'rich' || s == '富文本') return 1;
        if (s == 'code' || s == '代码') return 2;
        return 0;
      }
    }
    return 0;
  }

  String _statusText(Map<String, dynamic> m) {
    return _toInt(m['isDisable']) == 1 ? '停用' : '启用';
  }

  String _needTokenText(Map<String, dynamic> m) {
    return _toInt(m['needToken']) == 1 ? '需登录' : '开放';
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('变量管理'),
        actions: [
          IconButton(
            icon: Icon(Icons.add_circle_outline, color: AppColors.primary),
            onPressed: _appId.isEmpty ? null : () => _openDialog(),
            tooltip: '添加变量',
          ),
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.textSub),
            onPressed: _loadVariableList,
            tooltip: '刷新',
          ),
        ],
      ),
      body: _withDialogOverlay(_appId.isEmpty
          ? _buildEmpty('应用ID无效，请从应用列表进入')
          : RefreshIndicator(
              onRefresh: _loadVariableList,
              child: _loading && _variableList.isEmpty
                  ? Center(
                      child: CircularProgressIndicator(color: AppColors.primary),
                    )
                  : _variableList.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: const [
                            SizedBox(height: 120),
                            Center(
                              child: Text(
                                '暂无变量数据，点击右上角 + 添加',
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
                          itemCount: _variableList.length,
                          itemBuilder: (context, index) {
                            final v = _variableList[index];
                            return _buildVariableCard(v);
                          },
                        ),
            )),
      floatingActionButton: _appId.isEmpty
          ? null
          : FloatingActionButton(
              onPressed: () => _openDialog(),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: const CircleBorder(),
              child: const Icon(Icons.add),
            ),
    );
  }

  Widget _buildEmpty(String text) {
    return Center(
      child: Text(text, style: const TextStyle(color: AppColors.textLight)),
    );
  }

  Widget _buildVariableCard(Map<String, dynamic> v) {
    final name = _fieldString(v, 'name');
    final value = _fieldString(v, 'content');
    final disabled = _toInt(v['isDisable']) == 1;
    final type = _readContentType(v);
    final isCode = type == 2;
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name.isEmpty ? '未命名' : name,
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              _buildTag(_contentTypeName(type),
                  fg: isCode ? AppColors.purple : AppColors.info),
              const SizedBox(width: 6),
              _buildTag(_statusText(v),
                  fg: disabled ? AppColors.warning : AppColors.success),
              const SizedBox(width: 6),
              _buildTag(_needTokenText(v),
                  fg: _toInt(v['needToken']) == 1 ? AppColors.info : AppColors.textLight),
            ],
          ),
          const SizedBox(height: 4),
          // 变量编号（ID）：清晰展示 + 一键复制
          Row(
            children: [
              const Text(
                '变量ID',
                style: TextStyle(fontSize: 11, color: AppColors.textLight),
              ),
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _fieldString(v, 'id'),
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () async {
                  final id = _fieldString(v, 'id');
                  if (id.isEmpty) return;
                  await System.copyToClipboard(id);
                  if (mounted) showToast('变量ID已复制', success: true);
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    '复制',
                    style: TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: isCode ? const EdgeInsets.all(10) : EdgeInsets.zero,
            decoration: isCode
                ? BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(8),
                  )
                : null,
            child: Text(
              value.isEmpty ? '（空值）' : value,
              maxLines: isCode ? null : 2,
              overflow: isCode ? null : TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: isCode ? 12 : 13,
                fontFamily: isCode
                    ? 'monospace'
                    : 'Roboto',
                height: isCode ? 1.5 : null,
                color: isCode ? const Color(0xFFE2E8F0) : AppColors.textSub,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _buildActionBtn('修改',
                  fg: AppColors.primary,
                  bg: AppColors.tagBlueBg,
                  onTap: () => _openDialog(variable: v)),
              const SizedBox(width: 8),
              _buildActionBtn('删除',
                  fg: AppColors.danger,
                  bg: AppColors.tagOrangeBg,
                  onTap: () => _delete(v)),
            ],
          ),
        ],
      ),
    );
  }

  String _contentTypeName(int type) {
    switch (type) {
      case 1:
        return '富文本';
      case 2:
        return '代码';
      default:
        return '普通文本';
    }
  }

  Widget _buildTag(String text, {required Color fg}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: fg.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: fg)),
    );
  }

  Widget _buildActionBtn(String text,
      {required Color fg, required Color bg, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(text, style: TextStyle(fontSize: 12, color: fg)),
      ),
    );
  }

  Widget _typeChip(String label, int type) {
    final selected = _contentType == type;
    return ChoiceChip(
      label: Text(label,
          style: TextStyle(
              fontSize: 12,
              color: selected ? Colors.white : AppColors.textSub)),
      selected: selected,
      showCheckmark: false,
      selectedColor: AppColors.primary,
      onSelected: (_) => setState(() => _contentType = type),
    );
  }

  // ---------- 新增/编辑对话框 ----------

  Widget _buildDialog() {
    return AlertDialog(
      title: Text(_isEditMode ? '修改变量' : '添加变量'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameCtrl,
              enabled: !_isEditMode,
              decoration: InputDecoration(
                labelText: '变量名',
                hintText: '请输入变量名',
                enabledBorder: const OutlineInputBorder(),
                border: const OutlineInputBorder(),
                disabledBorder: const OutlineInputBorder(
                  borderSide: BorderSide(color: AppColors.textLight),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _contentCtrl,
              maxLines: 3,
              minLines: 2,
              decoration: const InputDecoration(
                labelText: '变量值',
                hintText: '请输入变量值',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('类型：', style: TextStyle(fontSize: 14)),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    children: [
                      _typeChip('普通文本', 0),
                      _typeChip('富文本', 1),
                      _typeChip('代码', 2),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _contentType == 2
                  ? '代码形式：内容将以等宽字体展示，适合存储脚本/JSON 等。'
                  : _contentType == 1
                      ? '富文本形式：支持换行、多段文本内容。'
                      : '普通文本：纯文本，一行展示。',
              style: const TextStyle(fontSize: 12, color: AppColors.textLight),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('状态：', style: TextStyle(fontSize: 14)),
                ChoiceChip(
                  label: const Text('启用'),
                  selected: _isDisable == 0,
                  onSelected: (_) => setState(() => _isDisable = 0),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('停用'),
                  selected: _isDisable == 1,
                  onSelected: (_) => setState(() => _isDisable = 1),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('登录校验：', style: TextStyle(fontSize: 14)),
                ChoiceChip(
                  label: const Text('开放'),
                  selected: _needToken == 0,
                  onSelected: (_) => setState(() => _needToken = 0),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('需登录'),
                  selected: _needToken == 1,
                  onSelected: (_) => setState(() => _needToken = 1),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() => _dialogVisible = false),
          child: const Text('取消', style: TextStyle(color: AppColors.textSub)),
        ),
        ElevatedButton(
          onPressed: _submitting ? null : _submit,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : const Text('提交', style: TextStyle(color: Colors.white)),
        ),
      ],
    );
  }

  // 通过叠加层展示对话框，兼容现有栈
  Widget _withDialogOverlay(Widget baseChild) {
    return Stack(
      children: [
        const GlassBackground(),
        baseChild,
        if (_dialogVisible)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black54,
              child: _buildDialog(),
            ),
          ),
      ],
    );
  }
}