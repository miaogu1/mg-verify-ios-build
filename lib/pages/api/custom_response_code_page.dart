import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 返回码管理页（路由 '/apiResponseCode'，arguments {'appId': ...}）
/// 已与「自定义响应码」合并：统一在同一个列表里查看/编辑所有返回码。
/// 对应网页版 /dev/response-code。
/// 真实数据源（已抓包核实）：
///   GET /interface/response-code {appId,current,pagesSize}
///        data.total             返回码总数
///        data.data[] 元素: originalCode / originalMsg / customCode / customMsg
///   POST /interface/response-code {appId,originalCode,customCode,customMsg}
///        为原始错误码设置自定义错误码与提示；customCode 必须为负数。
/// 说明：后端不再单独维护「业务成功状态码」，统一在列表内编辑即可。
class CustomResponseCodePage extends StatefulWidget {
  const CustomResponseCodePage({super.key});

  @override
  State<CustomResponseCodePage> createState() => _CustomResponseCodePageState();
}

class _CustomResponseCodePageState extends State<CustomResponseCodePage> {
  String _appId = '';
  bool _didInit = false;

  List<Map<String, dynamic>> _list = [];
  bool _loading = false;

  // 业务逻辑成功码（GET /interface/response-ok/{appId} 读取）
  int? _successCode;
  bool _loadingSuccessCode = false;

  // 搜索过滤
  final _searchCtrl = TextEditingController();
  String _keyword = '';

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
    _loadSuccessCode();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    if (_appId.isEmpty) return;
    setState(() => _loading = true);
    try {
      final res = await Api.getCustomResponseCode({
        'appId': _appId,
        'current': 1,
        'pagesSize': 200,
      });
      final list = _extractList(res);
      if (mounted) setState(() => _list = list);
    } catch (_) {
      showToast('返回码列表加载失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 加载业务逻辑成功码（GET /interface/response-ok/{appId}）
  Future<void> _loadSuccessCode() async {
    if (_appId.isEmpty) return;
    setState(() => _loadingSuccessCode = true);
    try {
      final res = await Api.getResponseOk(_appId);
      if (!mounted) return;
      if (res['code'] == 1) {
        final v = res['data'];
        setState(() => _successCode = v is num ? v.toInt() : int.tryParse('$v'));
      }
    } catch (_) {
      // 读取失败不阻塞列表
    } finally {
      if (mounted) setState(() => _loadingSuccessCode = false);
    }
  }

  /// 弹出「设置业务逻辑成功码」输入框，读取当前值并支持修改
  Future<void> _editSuccessCode() async {
    if (_appId.isEmpty) return;
    // 先刷新当前值
    int? cur = _successCode;
    try {
      final res = await Api.getResponseOk(_appId);
      final v = res['data'];
      cur = v is num ? v.toInt() : int.tryParse('$v');
    } catch (_) {}
    final ctrl = TextEditingController(text: cur != null ? '$cur' : '');
    final newCode = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('设置业务逻辑成功码'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('请输入您要更改的业务逻辑成功码（当前值：${cur ?? '未设置'}）',
                style: const TextStyle(fontSize: 13, height: 1.5)),
            const SizedBox(height: 14),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                hintText: '请输入业务成功码（如 200 / 0）',
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text('确定', style: TextStyle(color: AppColors.primary)),
          ),
        ],
      ),
    );
    if (newCode == null || newCode.isEmpty) return;
    final code = int.tryParse(newCode);
    if (code == null) {
      showToast('请输入正确的数字成功码');
      return;
    }
    setState(() => _loadingSuccessCode = true);
    try {
      final res = await Api.saveResponseOk(appId: _appId, code: code);
      if (!mounted) return;
      if (res['code'] == 1) {
        setState(() => _successCode = code);
        showToast(res['msg']?.toString() ?? '更新成功', success: true);
      } else {
        showToast(res['msg']?.toString() ?? '更新失败');
      }
    } catch (_) {
      showToast('更新失败，请重试');
    } finally {
      if (mounted) setState(() => _loadingSuccessCode = false);
    }
  }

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

  String _str(dynamic v) => v?.toString() ?? '';

  List<Map<String, dynamic>> get _filtered {
    if (_keyword.isEmpty) return _list;
    final kw = _keyword.toLowerCase();
    return _list.where((e) {
      final code = _str(e['originalCode']).toLowerCase();
      final msg = _str(e['originalMsg']).toLowerCase();
      final cCode = _str(e['customCode']).toLowerCase();
      final cMsg = _str(e['customMsg']).toLowerCase();
      return code.contains(kw) ||
          msg.contains(kw) ||
          cCode.contains(kw) ||
          cMsg.contains(kw);
    }).toList();
  }

  /// 打开编辑弹窗
  void _openEdit(Map<String, dynamic> item) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _CustomCodeEditorSheet(
        appId: _appId,
        item: item,
        onSaved: () {
          Navigator.of(ctx).pop();
          _load();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('返回码管理'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
            children: [
              _buildSuccessCodeBar(),
              _buildSearchBar(),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: _loading && _list.isEmpty
                      ? Center(
                          child: CircularProgressIndicator(color: AppColors.primary),
                        )
                      : _filtered.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: const [
                                SizedBox(height: 120),
                                Center(
                                  child: Text(
                                    '暂无返回码数据',
                                    style: TextStyle(
                                        fontSize: 14, color: AppColors.textLight),
                                  ),
                                ),
                              ],
                            )
                          : ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(12),
                              itemCount: _filtered.length,
                              itemBuilder: (context, index) =>
                                  _buildCodeCard(_filtered[index]),
                            ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSuccessCodeBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.tagGreenBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle_outline, color: AppColors.success, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('业务逻辑成功码',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textMain)),
                Text(
                  _loadingSuccessCode && _successCode == null
                      ? '加载中…'
                      : '当前：${_successCode ?? '未设置'}',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSub),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _loadingSuccessCode ? null : _editSuccessCode,
            style: TextButton.styleFrom(foregroundColor: AppColors.primary),
            child: Text(_loadingSuccessCode ? '保存中…' : '设置'),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: TextField(
        controller: _searchCtrl,
        onChanged: (v) => setState(() => _keyword = v.trim()),
        decoration: InputDecoration(
          hintText: '搜索错误码或错误提示',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _keyword.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear, color: AppColors.textLight),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _keyword = '');
                  },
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
    );
  }

  /// 返回码卡片
  Widget _buildCodeCard(Map<String, dynamic> item) {
    final originalCode = _str(item['originalCode']);
    final originalMsg = _str(item['originalMsg']);
    final customCode = _str(item['customCode']);
    final customMsg = _str(item['customMsg']);
    final hasCustom = customCode.isNotEmpty || customMsg.isNotEmpty;

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: (hasCustom ? AppColors.warning : AppColors.info)
                      .withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  hasCustom ? Icons.tune : Icons.code,
                  color: hasCustom ? AppColors.warning : AppColors.info,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      originalCode.isEmpty ? '未设置代码' : originalCode,
                      style: const TextStyle(
                        fontSize: 18,
                        color: AppColors.textMain,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: 4),
                    _buildTag(
                      hasCustom ? '已自定义' : '原始错误码',
                      bg: hasCustom
                          ? AppColors.tagOrangeBg
                          : AppColors.tagBlueBg,
                      fg: hasCustom ? AppColors.warning : AppColors.info,
                      border: hasCustom
                          ? AppColors.tagOrangeBorder
                          : AppColors.tagBlueBorder,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _infoRow('原始错误信息', originalMsg),
          if (hasCustom) ...[
            const Divider(height: 20, color: AppColors.borderLight),
            if (customCode.isNotEmpty) _infoRow('错误码', customCode),
            if (customMsg.isNotEmpty) _infoRow('错误码提示', customMsg),
          ],
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => _openEdit(item),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(hasCustom ? '修改' : '自定义',
                    style: const TextStyle(fontSize: 13)),
                style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(horizontal: 8)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label：',
              style:
                  const TextStyle(fontSize: 12, color: AppColors.textLight)),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSub, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTag(String text,
      {required Color bg, required Color fg, required Color border}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: fg)),
    );
  }
}

/// 自定义返回码编辑弹窗
class _CustomCodeEditorSheet extends StatefulWidget {
  const _CustomCodeEditorSheet({
    required this.appId,
    required this.item,
    this.onSaved,
  });

  final String appId;
  final Map<String, dynamic> item;
  final VoidCallback? onSaved;

  @override
  State<_CustomCodeEditorSheet> createState() =>
      _CustomCodeEditorSheetState();
}

class _CustomCodeEditorSheetState extends State<_CustomCodeEditorSheet> {
  final _customCodeCtrl = TextEditingController();
  final _customMsgCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _customCodeCtrl.text =
        (widget.item['customCode'] ?? '').toString().replaceAll('null', '');
    _customMsgCtrl.text =
        (widget.item['customMsg'] ?? '').toString().replaceAll('null', '');
  }

  @override
  void dispose() {
    _customCodeCtrl.dispose();
    _customMsgCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _customCodeCtrl.text.trim();
    final msg = _customMsgCtrl.text.trim();
    if (code.isEmpty && msg.isEmpty) {
      showToast('请填写错误码或错误码提示');
      return;
    }
    setState(() => _saving = true);
    final data = <String, dynamic>{
      'appId': widget.appId,
      'originalCode': widget.item['originalCode'],
      'customCode': code.isEmpty ? null : int.tryParse(code),
      'customMsg': msg,
    };
    try {
      final res = await Api.saveCustomResponseCode(data);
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
                  '编辑错误码',
                  style: TextStyle(
                    fontSize: 17,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  '原始错误码：${widget.item['originalCode']}',
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textLight),
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _customCodeCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '错误码',
                  hintText: '请输入错误码（负数，如 -9001）',
                  helperText: '留空则保持原始错误码',
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _customMsgCtrl,
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(
                  labelText: '错误码提示',
                  hintText: '请输入错误码对应的提示信息',
                  helperText: '留空则保持原始错误提示',
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(),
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
}
