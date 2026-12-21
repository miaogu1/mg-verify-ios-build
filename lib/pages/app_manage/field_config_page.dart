import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 字段配置页（对应 uni-app 的 fieldConfig.vue）
/// 后端真实模型：字段数组 [{id?, field, canRead, canWrite, remark}]
/// 保存 body 为数组：带 id 更新、无 id 新增（后端不支持删除）
class FieldConfigPage extends StatefulWidget {
  const FieldConfigPage({super.key});

  @override
  State<FieldConfigPage> createState() => _FieldConfigPageState();
}

class _FieldConfigPageState extends State<FieldConfigPage> {
  String _appId = '';
  bool _loading = false;
  bool _saving = false;

  /// 字段列表：[{id?, field, canRead, canWrite, remark}]
  List<Map<String, dynamic>> _fields = [];

  // 新增/编辑对话框
  bool _dialogVisible = false;
  bool _isEditMode = false;
  int _editIndex = -1;
  bool _submitting = false;
  final _fieldCtrl = TextEditingController();
  final _remarkCtrl = TextEditingController();
  int _canRead = 0;
  int _canWrite = 0;

  @override
  void initState() {
    super.initState();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (args?['appId'] ?? '').toString();
    _loadConfig();
  }

  @override
  void dispose() {
    _fieldCtrl.dispose();
    _remarkCtrl.dispose();
    super.dispose();
  }

  /// 加载字段配置（GET 返回 data 数组）
  Future<void> _loadConfig() async {
    if (_appId.isEmpty) {
      if (mounted) setState(() => _fields = []);
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await Api.getAppExpandConfig(_appId);
      final list = _extractList(res);
      if (mounted) {
        setState(() {
          _fields = list.map((e) {
            final map = Map<String, dynamic>.from(e);
            map['id'] = map['id']?.toString() ?? '';
            map['field'] = map['field']?.toString() ?? '';
            map['remark'] = map['remark']?.toString() ?? '';
            map['canRead'] = _intVal(map['canRead']);
            map['canWrite'] = _intVal(map['canWrite']);
            return map;
          }).toList();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _fields = []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 从响应提取字段数组
  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is Map) {
      if (data['data'] is List) {
        data = data['data'];
      } else if (data['list'] is List) {
        data = data['list'];
      } else if (data['records'] is List) {
        data = data['records'];
      }
    }
    if (data is List) {
      return data.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    return [];
  }

  int _intVal(dynamic v) {
    if (v is int) return v;
    return int.tryParse(v?.toString() ?? '') ?? 0;
  }

  /// 保存配置（覆盖式 POST 整数组到后端，带 id 更新、无 id 新增；空数组即清空全部字段）
  /// [successMsg] 用于区分删除/编辑/新增的提示文案
  Future<void> _save({String successMsg = '保存成功'}) async {
    if (_saving) return;
    final payload = <Map<String, dynamic>>[
      for (final f in _fields)
        if (f['field'].toString().isNotEmpty)
          {
            if (f['id'].toString().isNotEmpty) 'id': f['id'],
            'field': f['field'],
            'canRead': _intVal(f['canRead']),
            'canWrite': _intVal(f['canWrite']),
            'remark': f['remark'] ?? '',
          },
    ];
    setState(() => _saving = true);
    try {
      await Api.saveAppExpandConfig(_appId, payload);
      showToast(successMsg, success: true);
      _loadConfig();
    } on ApiException catch (e) {
      showToast(e.message.isEmpty ? '保存失败' : e.message);
    } catch (_) {
      showToast('保存失败');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showAddDialog() {
    _isEditMode = false;
    _editIndex = -1;
    _fieldCtrl.clear();
    _remarkCtrl.clear();
    _canRead = 1;
    _canWrite = 1;
    setState(() => _dialogVisible = true);
  }

  void _showEditDialog(int index) {
    final f = _fields[index];
    _isEditMode = true;
    _editIndex = index;
    _fieldCtrl.text = f['field']?.toString() ?? '';
    _remarkCtrl.text = f['remark']?.toString() ?? '';
    _canRead = _intVal(f['canRead']);
    _canWrite = _intVal(f['canWrite']);
    setState(() => _dialogVisible = true);
  }

  void _hideDialog() {
    if (_submitting) return;
    setState(() => _dialogVisible = false);
  }

  Future<void> _submitDialog() async {
    if (_submitting) return;
    final field = _fieldCtrl.text.trim();
    if (field.isEmpty) {
      showToast('请输入字段名');
      return;
    }
    setState(() => _submitting = true);
    if (_isEditMode && _editIndex >= 0 && _editIndex < _fields.length) {
      _fields[_editIndex] = {
        ..._fields[_editIndex],
        'field': field,
        'canRead': _canRead,
        'canWrite': _canWrite,
        'remark': _remarkCtrl.text.trim(),
      };
    } else {
      _fields.add({
        'id': '',
        'field': field,
        'canRead': _canRead,
        'canWrite': _canWrite,
        'remark': _remarkCtrl.text.trim(),
      });
    }
    setState(() => _dialogVisible = false);
    // 编辑/新增立即提交到后端并回读，保证刷新后数据一致
    await _save();
    if (mounted) setState(() => _submitting = false);
  }

  /// 删除字段：弹确认框 → 从本地移除 → 覆盖式提交数组持久化删除
  Future<void> _removeField(int index) async {
    if (index < 0 || index >= _fields.length) return;
    final f = _fields[index];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认删除'),
        content: Text('确定要删除字段「${f['field'] ?? ''}」吗？'),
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
    // 后端无独立删除端点，通过「覆盖式 POST 整数组」实现删除：
    // 从本地移除后立即重提不含该字段的数组即生效（最后一个字段删空同样支持）
    setState(() => _fields.removeAt(index));
    await _save(successMsg: '删除成功');
  }

  void _toggleRead(int index, bool v) {
    setState(() => _fields[index]['canRead'] = v ? 1 : 0);
    _save();
  }

  void _toggleWrite(int index, bool v) {
    setState(() => _fields[index]['canWrite'] = v ? 1 : 0);
    _save();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('字段配置'),
        actions: [
          IconButton(
            icon: Icon(Icons.add_circle_outline, color: AppColors.primary),
            onPressed: _appId.isEmpty ? null : _showAddDialog,
            tooltip: '添加字段',
          ),
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.textSub),
            onPressed: _loadConfig,
            tooltip: '刷新',
          ),
        ],
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
            children: [
              Expanded(
                child: _appId.isEmpty
                    ? const Center(
                        child: Text(
                          '应用ID无效，请从应用列表进入',
                          style:
                              TextStyle(fontSize: 14, color: AppColors.textLight),
                        ),
                      )
                    : _loading && _fields.isEmpty
                        ? Center(
                            child: CircularProgressIndicator(
                                color: AppColors.primary),
                          )
                        : RefreshIndicator(
                            onRefresh: _loadConfig,
                            child: _fields.isEmpty
                                ? ListView(
                                    physics:
                                        const AlwaysScrollableScrollPhysics(),
                                    children: const [
                                      SizedBox(height: 120),
                                      Center(
                                        child: Column(
                                          children: [
                                            Icon(Icons.view_column_outlined,
                                                size: 56,
                                                color: AppColors.textLight),
                                            SizedBox(height: 12),
                                            Text(
                                              '暂无字段配置，点击右上角 + 新增',
                                              style: TextStyle(
                                                fontSize: 14,
                                                color: AppColors.textLight,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  )
                                : ListView.builder(
                                    physics:
                                        const AlwaysScrollableScrollPhysics(),
                                    padding: const EdgeInsets.all(12),
                                    itemCount: _fields.length,
                                    itemBuilder: (context, index) =>
                                        _buildFieldCard(index),
                                  ),
                          ),
              ),
              if (_appId.isNotEmpty)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: _saving
                          ? const Center(
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : ElevatedButton(
                              onPressed: _save,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: const Text('保存配置'),
                            ),
                    ),
                  ),
                ),
            ],
          ),
          if (_dialogVisible) _buildDialog(),
        ],
      ),
    );
  }

  /// 字段配置卡片
  Widget _buildFieldCard(int index) {
    final f = _fields[index];
    final field = f['field']?.toString() ?? '';
    final remark = f['remark']?.toString() ?? '';
    final read = _intVal(f['canRead']) == 1;
    final write = _intVal(f['canWrite']) == 1;
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  field.isEmpty ? '（未设置字段名）' : field,
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => _editFieldMenu(index),
                child: const Icon(Icons.more_vert, size: 20, color: AppColors.textLight),
              ),
            ],
          ),
          if (remark.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              remark,
              style: const TextStyle(fontSize: 12, color: AppColors.textLight),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.visibility_outlined,
                  size: 16, color: AppColors.textLight),
              const SizedBox(width: 4),
              const Text('可读',
                  style: TextStyle(fontSize: 13, color: AppColors.textSub)),
              Transform.scale(
                scale: 0.75,
                child: Switch(
                  value: read,
                  activeTrackColor: AppColors.primary,
                  onChanged: (v) => _toggleRead(index, v),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.edit_outlined,
                  size: 16, color: AppColors.textLight),
              const SizedBox(width: 4),
              const Text('可写',
                  style: TextStyle(fontSize: 13, color: AppColors.textSub)),
              Transform.scale(
                scale: 0.75,
                child: Switch(
                  value: write,
                  activeTrackColor: AppColors.primary,
                  onChanged: (v) => _toggleWrite(index, v),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _editFieldMenu(int index) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.edit, color: AppColors.primary),
              title: const Text('编辑字段'),
              onTap: () {
                Navigator.of(ctx).pop();
                _showEditDialog(index);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: AppColors.danger),
              title: const Text('删除字段'),
              onTap: () {
                Navigator.of(ctx).pop();
                _removeField(index);
              },
            ),
          ],
        ),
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
              margin: const EdgeInsets.symmetric(vertical: 40),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SingleChildScrollView(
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
                        _isEditMode ? '编辑字段' : '添加字段',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          color: AppColors.textMain,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextField(
                            controller: _fieldCtrl,
                            decoration: _inputDecoration('请输入字段名，如 phone、nickname'),
                          ),
                          const SizedBox(height: 14),
                          _buildSwitchRow('可读', _canRead == 1,
                              (v) => setState(() => _canRead = v ? 1 : 0)),
                          _buildSwitchRow('可写', _canWrite == 1,
                              (v) => setState(() => _canWrite = v ? 1 : 0)),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _remarkCtrl,
                            decoration: _inputDecoration('备注说明（可选）'),
                          ),
                        ],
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
                                  right: BorderSide(
                                      color: AppColors.borderLight),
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
                            onTap: _submitDialog,
                            child: Container(
                              height: 48,
                              alignment: Alignment.center,
                              decoration: const BoxDecoration(
                                border: Border(
                                    top: BorderSide(
                                        color: AppColors.borderLight)),
                              ),
                              child: _submitting
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Text(
                                      '确定',
                                      style: TextStyle(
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
      ),
    );
  }

  Widget _buildSwitchRow(String label, bool value, ValueChanged<bool> onChanged) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 14, color: AppColors.textMain),
          ),
        ),
        Switch(
          value: value,
          activeTrackColor: AppColors.primary,
          onChanged: onChanged,
        ),
      ],
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13, color: AppColors.textLight),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      isDense: true,
    );
  }
}