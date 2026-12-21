import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import '../../core/utils/common.dart';

/// 接口扩展（路由 '/apiExtend'，arguments {'appId': ...}）
/// 对应后端 /developer/interface/api_extend：为接口扩展自定义地址、参数映射与 HOOK。
class ApiExtendPage extends StatefulWidget {
  const ApiExtendPage({super.key});

  @override
  State<ApiExtendPage> createState() => _ApiExtendPageState();
}

class _ApiExtendPageState extends State<ApiExtendPage> {
  String _appId = '';
  bool _didInit = false;

  bool _loading = true;
  List<Map<String, dynamic>> _list = [];

  // 可映射的接口（can_use）
  List<Map<String, dynamic>> _canUse = [];

  // 不可映射的加密协议保留字段
  static const _reserved = {
    'appId', 'crypt', 'params', 'signature', 'timestamp', 'safeCode', 'bob',
  };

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
    _load();
  }

  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    dynamic data = res['data'] ?? res;
    if (data is Map) {
      for (final k in ['data', 'records', 'list', 'rows']) {
        if (data[k] is List) {
          data = data[k];
          break;
        }
      }
    }
    if (data is List) {
      return data.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    return [];
  }

  Future<void> _load() async {
    if (_appId.isEmpty) return;
    setState(() => _loading = true);
    try {
      final canUse = await Api.getApiExtendCanUse(_appId);
      final listRes = await Api.getApiExtendList(_appId);
      if (mounted) {
        setState(() {
          _canUse = _extractList(canUse);
          _list = _extractList(listRes);
        });
      }
    } catch (_) {
      showToast('接口扩展加载失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _str(dynamic v) => v?.toString() ?? '';

  void _openEditor([Map<String, dynamic>? item]) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ApiExtendEditorSheet(
        appId: _appId,
        canUse: _canUse,
        reserved: _reserved,
        item: item,
        onSaved: () {
          Navigator.of(ctx).pop();
          _load();
        },
      ),
    );
  }

  void _confirmDelete(Map<String, dynamic> item) {
    final apiId = _str(item['apiId'] ?? item['id']);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除接口扩展'),
        content: Text('确定要删除「${item['apiName'] ?? item['apiId'] ?? ''}」的扩展配置吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () async {
              Navigator.pop(ctx);
              final res = await Api.deleteApiExtend({
                'appId': _appId,
                'apiId': apiId,
              });
              if (res['code'] == 1) {
                showToast(res['msg']?.toString() ?? '删除成功', success: true);
                _load();
              } else {
                showToast(res['msg']?.toString() ?? '删除失败');
              }
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('接口扩展'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _load,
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
                              '暂无接口扩展配置',
                              style: TextStyle(
                                  fontSize: 14, color: AppColors.textLight),
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(12),
                        itemCount: _list.length,
                        itemBuilder: (context, index) =>
                            _buildCard(_list[index]),
                      ),
          ),
          Positioned(
            right: 20,
            bottom: 30,
            child: GestureDetector(
              onTap: () => _openEditor(),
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
        ],
      ),
    );
  }

  Widget _buildCard(Map<String, dynamic> item) {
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
                  color: AppColors.purple.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.extension,
                    color: AppColors.purple, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _str(item['apiName']).isEmpty
                          ? '接口 ${item['apiId'] ?? ''}'
                          : _str(item['apiName']),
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
                      'API_ID: ${item['apiId'] ?? '—'}',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textLight),
                    ),
                  ],
                ),
              ),
            ],
          ),
          _row('原接口地址', _str(item['apiUrl'])),
          _row('自定义地址', _str(item['path'])),
          if (_str(item['hook']).isNotEmpty) _row('HOOK', _str(item['hook'])),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _opBtn('修改', Icons.edit_outlined, () => _openEditor(item)),
              const SizedBox(width: 4),
              _opBtn('删除', Icons.delete_outline, () => _confirmDelete(item),
                  danger: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label：',
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textLight)),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSub),
            ),
          ),
        ],
      ),
    );
  }

  Widget _opBtn(String label, IconData icon, VoidCallback onTap,
      {bool danger = false}) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(label, style: const TextStyle(fontSize: 13)),
      style: TextButton.styleFrom(
        foregroundColor: danger ? AppColors.danger : AppColors.primary,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
    );
  }
}

/// 接口扩展 新增 / 编辑 底部弹窗
class _ApiExtendEditorSheet extends StatefulWidget {
  const _ApiExtendEditorSheet({
    required this.appId,
    required this.canUse,
    required this.reserved,
    this.item,
    this.onSaved,
  });

  final String appId;
  final List<Map<String, dynamic>> canUse;
  final Set<String> reserved;
  final Map<String, dynamic>? item;
  final VoidCallback? onSaved;

  @override
  State<_ApiExtendEditorSheet> createState() => _ApiExtendEditorSheetState();
}

class _ApiExtendEditorSheetState extends State<_ApiExtendEditorSheet> {
  final _pathCtrl = TextEditingController();
  final _hookCtrl = TextEditingController();

  String? _apiId;
  String _origUrl = '';
  final List<_ParamMapRow> _maps = [];
  bool _saving = false;

  bool get _isEdit => widget.item != null;

  @override
  void initState() {
    super.initState();
    final item = widget.item ?? <String, dynamic>{};
    _apiId = (item['apiId'] ?? item['id']).toString();
    final orig = (item['apiUrl'] ?? '').toString();
    _origUrl = orig.startsWith('/') ? orig.substring(1) : orig;
    _pathCtrl.text = (item['path'] ?? '').toString();
    _hookCtrl.text = (item['hook'] ?? '').toString();
    _parseExistingMap((item['paramsMap'] ?? '').toString());
    _maybeLoadSchema();
  }

  @override
  void dispose() {
    _pathCtrl.dispose();
    _hookCtrl.dispose();
    for (final m in _maps) {
      m.toCtrl.dispose();
    }
    super.dispose();
  }

  void _parseExistingMap(String paramsMap) {
    if (paramsMap.isEmpty) return;
    dynamic parsed;
    try {
      parsed = jsonDecode(paramsMap);
    } catch (_) {
      return;
    }
    if (parsed is! List) return;
    final byField = <String, String>{};
    for (final e in parsed.whereType<Map>()) {
      final from = e['from']?.toString();
      final to = e['to']?.toString();
      if (from != null && !widget.reserved.contains(from) && to != null) {
        byField[from] = to;
      }
    }
    _pendingTo = byField;
  }

  Map<String, String> _pendingTo = {};

  /// 拉取参数映射 schema（排除保留字段），并回填已有映射
  Future<void> _maybeLoadSchema() async {
    final apiId = _apiId;
    if (apiId == null || apiId.isEmpty) return;
    try {
      final res = await Api.getApiExtendParamSchema(apiId);
      if (res['code'] != 1) return;
      final rows = (_extractSchema(res['data']) ?? [])
          .where((e) =>
              (e['field']?.toString().isNotEmpty ?? false) &&
              !widget.reserved.contains(e['field']))
          .toList();
      if (!mounted) return;
      setState(() {
        _maps
          ..clear()
          ..addAll(rows.map((e) {
            final field = e['field'].toString();
            final ctrl = TextEditingController(
                text: _pendingTo[field] ?? '');
            return _ParamMapRow(
              field: field,
              label: e['label']?.toString() ?? field,
              toCtrl: ctrl,
            );
          }));
      });
    } catch (_) {
      // 拉取失败不影响新增
    }
  }

  /// 兼容 data 直接是列表 或 {data: [...]}
  List<Map<String, dynamic>>? _extractSchema(dynamic data) {
    if (data is List) {
      return data
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    }
    if (data is Map) {
      for (final k in ['data', 'list', 'rows', 'records']) {
        if (data[k] is List) {
          return (data[k] as List)
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList();
        }
      }
    }
    return null;
  }

  Future<void> _submit() async {
    if (_apiId == null || _apiId!.isEmpty) {
      showToast('请选择接口');
      return;
    }
    if (_pathCtrl.text.trim().isEmpty) {
      showToast('请输入自定义接口地址');
      return;
    }
    setState(() => _saving = true);
    final maps = _maps
        .where((m) => m.toCtrl.text.trim().isNotEmpty)
        .map((m) => {'from': m.field, 'to': m.toCtrl.text.trim()})
        .toList();
    final data = <String, dynamic>{
      'appId': widget.appId,
      'apiId': _apiId,
      'path': _pathCtrl.text.trim(),
      'hook': _hookCtrl.text,
      'paramsMap': jsonEncode(maps),
    };
    final item = widget.item;
    if (item != null && item['id'] != null) {
      data['id'] = item['id'];
    }
    try {
      final res = await Api.saveApiExtend(data);
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '保存成功', success: true);
        widget.onSaved?.call();
      } else {
        showToast(res['msg']?.toString() ?? '保存失败');
      }
    } catch (_) {
      showToast('保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _onApiChanged(String? value) {
    setState(() {
      _apiId = value;
      final api = widget.canUse.firstWhere(
        (e) => '${e['value']}' == value,
        orElse: () => const {},
      );
      final u = (api['apiUrl'] ?? '').toString();
      if (u.isNotEmpty) {
        _origUrl = u.startsWith('/') ? u.substring(1) : u;
      }
      for (final m in _maps) {
        m.toCtrl.dispose();
      }
      _maps.clear();
      _pendingTo = {};
    });
    _maybeLoadSchema();
  }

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
              Center(
                child: Text(
                  _isEdit ? '修改接口配置' : '新增接口配置',
                  style: const TextStyle(
                    fontSize: 17,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _buildField('接口选择',
                  child: DropdownButtonFormField<String>(
                    value: _apiId,
                    isExpanded: true,
                    decoration: _dec('请选择接口'),
                    items: [
                      for (final e in widget.canUse)
                        DropdownMenuItem(
                          value: '${e['value']}',
                          child: Text(
                            '${e['label'] ?? e['value']}'
                            '${e['apiUrl'] != null ? '（${e['apiUrl']}）' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _onApiChanged,
                  )),
              const SizedBox(height: 14),
              _buildField('原接口地址',
                  child: TextField(
                    controller: TextEditingController(text: _origUrl),
                    enabled: false,
                    decoration: _dec(''),
                  )),
              const SizedBox(height: 14),
              _buildField('自定义接口地址',
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _pathCtrl,
                          maxLength: 255,
                          decoration: _dec(
                              '模块(single/member/extend) 下的新地址'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () {
                          setState(() =>
                              _pathCtrl.text = Common.randomString(16));
                        },
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(56, 46),
                        ),
                        child: const Text('随机'),
                      ),
                    ],
                  )),
              const SizedBox(height: 10),
              Text(
                '参数映射：仅在请求走上方「自定义接口地址」时生效；appId 与加密协议字段（crypt、params、signature、timestamp、safeCode、bob）不可映射，已排除。',
                style: const TextStyle(
                    fontSize: 11, color: AppColors.textLight),
              ),
              if (_maps.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final m in _maps)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: Text('${m.label}（${m.field}）',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 12, color: AppColors.textSub)),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: m.toCtrl,
                            decoration: InputDecoration(
                              hintText: '留空表示不映射',
                              isDense: true,
                              filled: true,
                              fillColor: const Color(0xFFF8F9FA),
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ] else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text('请先选择接口类型',
                      style: TextStyle(
                          fontSize: 12, color: AppColors.textLight)),
                ),
              const SizedBox(height: 14),
              _buildField('接口 HOOK（JavaScript）',
                  child: TextField(
                    controller: _hookCtrl,
                    maxLines: 6,
                    minLines: 4,
                    style: const TextStyle(
                        fontFamily: 'monospace', fontSize: 13),
                    decoration: _dec('编写自定义处理逻辑，详情见文档'),
                  )),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _saving ? null : () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text('取消',
                          style: TextStyle(color: AppColors.textMain)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _saving
                        ? SizedBox(
                            height: 46,
                            child: Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primary,
                              ),
                            ),
                          )
                        : GestureDetector(
                            onTap: _submit,
                            child: Container(
                              height: 46,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                gradient: AppColors.primaryGradient,
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withOpacity(0.3),
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: const Text(
                                '保存',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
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

  InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint,
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF8F9FA),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
      );

  Widget _buildField(String label, {required Widget child}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: AppColors.textSub,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  }
}

/// 参数映射行
class _ParamMapRow {
  _ParamMapRow({
    required this.field,
    required this.label,
    required this.toCtrl,
  });
  final String field;
  final String label;
  final TextEditingController toCtrl;
}