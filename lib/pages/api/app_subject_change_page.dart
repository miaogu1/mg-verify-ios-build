import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import '../../widgets/info_card.dart';

/// 应用主体变更页（路由 '/appSubjectChange'，arguments {'appId': ...}）
/// 对应网页版 /dev/app-config/change：将应用权限全部转移到另一名开发者名下。
/// 接口：
///   GET  /transfer          {current,pagesSize}  转移历史
///   POST /transfer/req      {appId,code}         转移方设置转移密码
///   POST /transfer/res      {code}               接收方填写转移密码
class AppSubjectChangePage extends StatefulWidget {
  const AppSubjectChangePage({super.key});

  @override
  State<AppSubjectChangePage> createState() => _AppSubjectChangePageState();
}

class _AppSubjectChangePageState extends State<AppSubjectChangePage> {
  String _appId = '';
  bool _didInit = false;

  // 转移历史
  List<Map<String, dynamic>> _history = [];
  bool _loading = false;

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
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final res = await Api.getTransferList({'current': 1, 'pagesSize': 50});
      final list = _extractList(res);
      if (mounted) setState(() => _history = list);
    } catch (_) {
      showToast('转移历史加载失败');
    } finally {
      if (mounted) setState(() => _loading = false);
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

  /// 打开发起转移弹窗
  void _openTransfer() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _TransferSheet(
        appId: _appId,
        onDone: () {
          Navigator.of(ctx).pop();
          _loadHistory();
        },
      ),
    );
  }

  /// 打开接收转移弹窗
  void _openReceive() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ReceiveSheet(
        onDone: () {
          Navigator.of(ctx).pop();
          _loadHistory();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('应用主体变更'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          RefreshIndicator(
            onRefresh: _loadHistory,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              children: [
                // 顶部说明卡片
                InfoCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: AppColors.warning.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.swap_horiz,
                                color: AppColors.warning, size: 20),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              '应用主体变更',
                              style: TextStyle(
                                fontSize: 15,
                                color: AppColors.textMain,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        '将您的应用权限全部转移到另一名开发者名下，该软件不再受您控制，您的卡密 / 代理 / 用户 / 版本 / 云变量 / 云函数等将被全部继承。该操作为不可逆转操作，请谨慎操作！',
                        style: TextStyle(
                            fontSize: 12, color: AppColors.textSub, height: 1.5),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '操作流程：\n1、转移方选择转移应用\n2、转移方设置转移密码\n3、接收方填写转移密码\n完成后请自行确认',
                        style: TextStyle(
                            fontSize: 12, color: AppColors.textSub, height: 1.5),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '提示：您和对象需要保证同时具备1个空余的应用余额，转移将扣除双方的应用额度1个',
                        style: TextStyle(
                            fontSize: 12, color: AppColors.warning, height: 1.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // 操作按钮
                Row(
                  children: [
                    Expanded(
                      child: _buildActionBtn('我要转移', Icons.send, () => _openTransfer()),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildActionBtn('我要接收', Icons.call_received,
                          () => _openReceive()),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // 转移历史标题
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    '转移历史',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textLight,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _buildHistoryArea(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionBtn(String text, IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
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
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white, size: 18),
            const SizedBox(width: 6),
            Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryArea() {
    if (_loading && _history.isEmpty) {
      return SizedBox(
        height: 120,
        child: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }
    if (_history.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 40),
        alignment: Alignment.center,
        child: const Text(
          '暂无转移记录',
          style: TextStyle(fontSize: 13, color: AppColors.textLight),
        ),
      );
    }
    return Column(
      children: [
        for (final item in _history) _buildHistoryCard(item),
      ],
    );
  }

  Widget _buildHistoryCard(Map<String, dynamic> item) {
    final id = _str(item['id']);
    final appId = _str(item['appId']);
    final appName = _str(item['appName']);
    final status = int.tryParse((item['status'] ?? 0).toString()) ?? 0;
    final code = _str(item['code']);
    final time = _str(item['time']);

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: (status == 0 ? AppColors.warning : AppColors.success)
                      .withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  status == 0 ? Icons.hourglass_top : Icons.check_circle,
                  color: status == 0 ? AppColors.warning : AppColors.success,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      appName.isNotEmpty ? appName : '应用转移',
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
                      status == 0 ? '等待接收' : '已被接收',
                      style: TextStyle(
                        fontSize: 12,
                        color: status == 0
                            ? AppColors.warning
                            : AppColors.success,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (id.isNotEmpty) _infoRow('申请编号', id),
          if (appId.isNotEmpty) _infoRow('应用编号', appId),
          if (code.isNotEmpty) _infoRow('转移密码', code),
          if (time.isNotEmpty) _infoRow('时间', time),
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
}

/// 发起转移弹窗（转移方设置转移密码）
class _TransferSheet extends StatefulWidget {
  const _TransferSheet({required this.appId, this.onDone});

  final String appId;
  final VoidCallback? onDone;

  @override
  State<_TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends State<_TransferSheet> {
  final _codeCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _codeCtrl.text.trim();
    if (code.length < 16 || code.length > 32) {
      showToast('转移密码长度需在16-32位之间');
      return;
    }
    setState(() => _saving = true);
    try {
      final res = await Api.transferReq({'appId': widget.appId, 'code': code});
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '转移提交成功', success: true);
        widget.onDone?.call();
      } else {
        showToast(res['msg']?.toString() ?? '转移提交失败');
      }
    } catch (_) {
      showToast('转移提交失败，请重试');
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
                  '我要转移',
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
                  '当前应用编号：${widget.appId}',
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textLight),
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _codeCtrl,
                maxLength: 32,
                decoration: const InputDecoration(
                  labelText: '设置转移密码',
                  hintText: '请输入16-32位转移密码',
                  helperText: '该转移密码设置完成后请复制给接收方',
                ),
              ),
              const SizedBox(height: 16),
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
                                '确定',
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

/// 接收转移弹窗（接收方填写转移密码）
class _ReceiveSheet extends StatefulWidget {
  const _ReceiveSheet({this.onDone});

  final VoidCallback? onDone;

  @override
  State<_ReceiveSheet> createState() => _ReceiveSheetState();
}

class _ReceiveSheetState extends State<_ReceiveSheet> {
  final _codeCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) {
      showToast('请输入接收密码');
      return;
    }
    setState(() => _saving = true);
    try {
      final res = await Api.transferRes({'code': code});
      if (res['code'] == 1) {
        showToast(res['msg']?.toString() ?? '接收成功', success: true);
        widget.onDone?.call();
      } else {
        showToast(res['msg']?.toString() ?? '接收失败');
      }
    } catch (_) {
      showToast('接收失败，请重试');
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
                  '我要接收',
                  style: TextStyle(
                    fontSize: 17,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Center(
                child: Text(
                  '请填写转移方提供的转移密码',
                  style: TextStyle(fontSize: 13, color: AppColors.textLight),
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _codeCtrl,
                maxLength: 32,
                decoration: const InputDecoration(
                  labelText: '填写接收密码',
                  hintText: '请输入转移方提供的转移密码',
                ),
              ),
              const SizedBox(height: 16),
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
                                '确定',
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
