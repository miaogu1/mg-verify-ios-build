import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../widgets/glass.dart';
import '../../widgets/gradient_button.dart';
import 'docking_service.dart';

/// 对接收敛页（流程页）
/// 步骤指示器 + 实时滚动过程日志 + 弹窗确认 + 完成跳结果页
class DockingFlowPage extends StatefulWidget {
  const DockingFlowPage({super.key});

  @override
  State<DockingFlowPage> createState() => _DockingFlowPageState();
}

class _DockingFlowPageState extends State<DockingFlowPage> {
  final ScrollController _logController = ScrollController();
  final List<Map<String, String>> _logs = []; // {text, level}
  bool _running = true;
  bool _failed = false;
  String? _error;
  String? _injectionType;
  int? _appId;
  bool _needShopLink = false;
  String _userCode = '';
  String _userCodeName = '';
  String _userCodePath = '';
  bool _userCodeIsZip = false;
  String _h5RedirectUrl = '';
  String _apkPath = '';
  String _iconPath = '';
  // IPA 工具：本地 dylib / 证书信息（仅本次会话传递，不上传服务器）
  String _dylibPaths = '';
  String _p12Path = '';
  String _p12Password = '';
  String _provPath = '';
  // iOS动态库注入：防剥离保护开关
  bool _antiTamper = false;
  // 首页手工模式带入的变量决定（-2 未指定；-1 新建；0 不用；>0 用该变量）
  int _preferNoticeId = -2;
  int _preferShopId = -2;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final args = ModalRoute.of(context)?.settings.arguments;
      if (args is Map) {
        _injectionType = args['injectionType'] as String?;
        _appId = args['appId'] as int?;
        _needShopLink = (args['needShopLink'] as bool?) ?? false;
        _userCode = (args['userCode'] ?? '').toString();
        _userCodeName = (args['userCodeName'] ?? '').toString();
        _userCodePath = (args['userCodePath'] ?? '').toString();
        _userCodeIsZip = (args['userCodeIsZip'] as bool?) ?? false;
        _h5RedirectUrl = (args['h5RedirectUrl'] ?? '').toString();
        _apkPath = (args['apkPath'] ?? '').toString();
        _iconPath = (args['iconPath'] ?? '').toString();
        _dylibPaths = (args['dylibPaths'] ?? '').toString();
        _p12Path = (args['p12Path'] ?? '').toString();
        _p12Password = (args['p12Password'] ?? '').toString();
        _provPath = (args['provPath'] ?? '').toString();
        _antiTamper = (args['antiTamper'] as bool?) ?? false;
        _preferNoticeId = (args['preferNoticeId'] as int?) ?? -2;
        _preferShopId = (args['preferShopId'] as int?) ?? -2;
      }
      _start();
    });
  }

  @override
  void dispose() {
    _logController.dispose();
    super.dispose();
  }

  void _appendLog(String message, {String level = 'info'}) {
    if (mounted) {
      setState(() => _logs.add({'text': message, 'level': level}));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_logController.hasClients) {
          _logController.animateTo(
            _logController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  Color _levelColor(String level) {
    switch (level) {
      case 'success':
        return AppColors.success;
      case 'warn':
        return AppColors.warning;
      case 'err':
        return AppColors.danger;
      default:
        return AppColors.textSub;
    }
  }

  /// logger 实现：把日志实时推到 UI
  DockingLogger get _logger => _FlowLogger((m) => _appendLog(m));

  /// 弹窗确认配置变更
  Future<bool> _confirmChanges(List<String> changes) {
    if (!mounted) return Future.value(false);
    _appendLog('检测到配置不一致，等待用户确认...', level: 'warn');
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认修改加密配置'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '以下配置与所选语言不一致，将进行修改：',
              style: TextStyle(fontSize: 13, color: AppColors.textSub),
            ),
            const SizedBox(height: 10),
            ...changes.map(
              (c) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.sync_alt,
                        size: 14, color: AppColors.warning),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        c,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textMain,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '注意：变更将影响该应用现有客户端的连接',
              style: TextStyle(fontSize: 12, color: AppColors.danger),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消',
                style: TextStyle(color: AppColors.textSub)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
                        '确认修改',
                        style: TextStyle(color: AppColors.primary),
                      ),
          ),
        ],
      ),
    ).then((v) => v ?? false);
  }

  /// 多版本时让用户选择目标版本号。
  /// 返回：
  ///   - 选中的已有版本号；
  ///   - 用户新建输入的版本号（不存在则服务层自动创建）；
  ///   - null：用户取消（整个对接中止，不继续）。
  Future<String?> _resolveVersion(List<String> versions) async {
    if (!mounted) return null;
    final hasVersions = versions.isNotEmpty;
    String? picked;
    await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            decoration: const BoxDecoration(
              color: AppColors.pageBg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(
                  child: Icon(Icons.drag_handle,
                      color: AppColors.textLight, size: 22),
                ),
                const SizedBox(height: 10),
                const Text('选择版本号',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textMain)),
                const SizedBox(height: 4),
                const Text('选择一个已有版本，或手动新建一个版本号',
                    style:
                        TextStyle(fontSize: 12, color: AppColors.textLight)),
                const SizedBox(height: 12),
                if (hasVersions)
                  ...versions.map((v) {
                    return GestureDetector(
                      onTap: () => Navigator.of(ctx).pop(v),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 13),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.6),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.borderLight),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.tag,
                                size: 16, color: AppColors.primary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                v,
                                style: const TextStyle(
                                    fontSize: 14, color: AppColors.textMain),
                              ),
                            ),
                            const Icon(Icons.chevron_right,
                                size: 16, color: AppColors.textLight),
                          ],
                        ),
                      ),
                    );
                  }).toList()
                else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 13),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.6),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.borderLight),
                    ),
                    child: const Text('后台暂无版本号，请新建',
                        style: TextStyle(
                            fontSize: 13, color: AppColors.textSub)),
                  ),
                const SizedBox(height: 8),
                _buildNewVersionRow(ctx),
                const SizedBox(height: 4),
                Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(null),
                    child: const Text('取消',
                        style: TextStyle(
                            color: AppColors.textSub, fontSize: 13)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ).then((v) => picked = v);
    return picked;
  }

  /// 「新建版本」输入行：点开后弹出输入框让用户填一个全新的版本号。
  Widget _buildNewVersionRow(BuildContext ctx) {
    return GestureDetector(
      onTap: () async {
        final ctrl = TextEditingController();
        final result = await showDialog<String>(
          context: ctx,
          builder: (dialogCtx) => AlertDialog(
            title: const Text('新建版本号'),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.text,
              decoration: const InputDecoration(
                hintText: '请输入新版本号，如 1.0.0',
                border: OutlineInputBorder(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(null),
                child: const Text('取消',
                    style: TextStyle(color: AppColors.textSub)),
              ),
              FilledButton(
                onPressed: () {
                  final v = ctrl.text.trim();
                  if (v.isEmpty) return;
                  Navigator.of(dialogCtx).pop(v);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                ),
                child: const Text('确定'),
              ),
            ],
          ),
        );
        if (result != null && result.isNotEmpty) {
          Navigator.of(ctx).pop(result);
        }
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              AppColors.primary.withOpacity(0.12),
              AppColors.primary.withOpacity(0.04),
            ],
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.primary.withOpacity(0.5)),
        ),
        child: Row(
          children: [
            Icon(Icons.add_circle_outline,
                size: 16, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '新建版本号（手动输入）',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary),
              ),
            ),
            const Icon(Icons.chevron_right,
                size: 16, color: AppColors.textLight),
          ],
        ),
      ),
    );
  }

  /// 让用户主动选择「公告变量」与「购卡（店铺）变量」。
  /// 每个下拉可：选已有变量 / 新建（-1）/ 不用（0）。
  /// 返回 [公告, 购卡]；取消返回 null（交由服务层：无匹配则询问创建）。
  Future<List<int>?> _resolveVariables(List<Map<String, dynamic>> vars,
      int savedNoticeId, int savedShopId) async {
    if (!mounted) return null;
    int noticeId =
        vars.isNotEmpty ? (savedNoticeId > 0 ? savedNoticeId : _toInt(vars.first['id'])) : -1;
    int shopId =
        vars.isNotEmpty ? (savedShopId > 0 ? savedShopId : -1) : -1;
    var confirmed = false;

    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  top: 8,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
                ),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  decoration: BoxDecoration(
                    color: AppColors.pageBg,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(24)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Center(
                        child: Icon(Icons.drag_handle,
                            color: AppColors.textLight, size: 22),
                      ),
                      const SizedBox(height: 10),
                      const Text('选择公告 / 购卡变量',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMain)),
                      const SizedBox(height: 4),
                      const Text('从已有变量里指定哪个当公告、哪个当购卡；没有就选「新建」',
                          style: TextStyle(
                              fontSize: 12, color: AppColors.textLight)),
                      const SizedBox(height: 16),
                      _buildVarPicker(ctx, vars, '公告变量', '新建公告变量',
                          noticeId,
                          excludeId: shopId,
                          onChanged: (v) =>
                              setSheetState(() => noticeId = v)),
                      const SizedBox(height: 14),
                      _buildVarPicker(ctx, vars, '购卡变量', '新建购卡变量', shopId,
                          excludeId: noticeId,
                          onChanged: (v) => setSheetState(() => shopId = v)),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () {
                            confirmed = true;
                            Navigator.of(ctx).pop(true);
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text('确定',
                              style: TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w600)),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Center(
                        child: TextButton(
                          onPressed: () => Navigator.of(ctx).pop(false),
                          child: const Text('取消',
                              style: TextStyle(
                                  color: AppColors.textSub, fontSize: 13)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    ).then((v) => confirmed = v ?? false);

    if (!confirmed) return null;
    return [noticeId, shopId];
  }

  Widget _buildVarPicker(BuildContext ctx, List<Map<String, dynamic>> vars,
      String title, String newLabel, int currentId,
      {int excludeId = 0, ValueChanged<int>? onChanged, String? subTitle}) {
    Map<String, dynamic>? current;
    for (final v in vars) {
      if (_toInt(v['id']) == currentId) {
        current = v;
        break;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textMain)),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () async {
            final picked = await showModalBottomSheet<int>(
              context: ctx,
              backgroundColor: Colors.transparent,
              builder: (c) => SafeArea(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  decoration: const BoxDecoration(
                    color: AppColors.pageBg,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(24)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Center(
                        child: Icon(Icons.drag_handle,
                            color: AppColors.textLight, size: 22),
                      ),
                      const SizedBox(height: 10),
                      Text('选择$title',
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMain)),
                      const SizedBox(height: 12),
                      if (vars.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('暂无已有变量',
                              style: TextStyle(
                                  fontSize: 13, color: AppColors.textSub)),
                        )
                      else
                        Flexible(
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: vars.length,
                            itemBuilder: (c, i) {
                              final id = _toInt(vars[i]['id']);
                              final name = _s(vars[i]['name']);
                              final sel = id == currentId;
                              final excluded =
                                  excludeId > 0 && id == excludeId;
                              return GestureDetector(
                                onTap: excluded
                                    ? null
                                    : () => Navigator.of(c).pop(id),
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 13),
                                  decoration: BoxDecoration(
                                    color: sel
                                        ? AppColors.primary.withOpacity(0.10)
                                        : (excluded
                                            ? Colors.grey.withOpacity(0.10)
                                            : Colors.white.withOpacity(0.6)),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                        color: sel
                                            ? AppColors.primary.withOpacity(0.5)
                                            : AppColors.borderLight),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          name.isEmpty
                                              ? '(未命名变量 #$id)'
                                              : name,
                                          style: TextStyle(
                                              fontSize: 14,
                                              color: sel
                                                  ? AppColors.primary
                                                  : AppColors.textMain,
                                              fontWeight: sel
                                                  ? FontWeight.w600
                                                  : FontWeight.normal),
                                        ),
                                      ),
                                      if (sel)
                                        Icon(Icons.check,
                                            size: 16,
                                            color: AppColors.primary)
                                      else if (excluded)
                                        const Text('已选用',
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: AppColors.textLight)),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      const SizedBox(height: 4),
                      // 新建项：弹出输入框让用户填变量名与内容，真正创建后再回填
                      GestureDetector(
                        onTap: () => _createNewVariable(
                            ctx, title, newLabel, onChanged),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 13),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                AppColors.primary.withOpacity(0.12),
                                AppColors.primary.withOpacity(0.04),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: AppColors.primary.withOpacity(0.5)),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.add,
                                  size: 16, color: AppColors.primary),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  newLabel,
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
            if (picked != null) onChanged?.call(picked);
          },
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.6),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.borderLight),
            ),
            child: Row(
              children: [
                Icon(Icons.arrow_drop_down,
                    size: 20, color: AppColors.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    current == null
                        ? '(点击选择)'
                        : (_s(current!['name']).isEmpty
                            ? '(未命名变量 #${_toInt(current!['id'])})'
                            : _s(current!['name'])),
                    style: const TextStyle(
                        fontSize: 14, color: AppColors.textMain),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 弹出「创建变量」输入框，让用户填写变量名称与默认内容后再真正创建。
  /// 创建成功后把新变量 id 通过 [onChanged] 回填给外层。
  Future<void> _createNewVariable(BuildContext ctx, String title,
      String newLabel, ValueChanged<int>? onChanged) async {
    final nameCtrl = TextEditingController();
    final contentCtrl = TextEditingController();
    final defaultName = title.contains('购卡')
        ? '店铺'
        : (title.contains('公告') ? '公告' : '变量');
    nameCtrl.text = defaultName;

    final changed = await showDialog<bool>(
      context: ctx,
      builder: (dialogCtx) => AlertDialog(
        title: Text(newLabel),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('填写变量信息后点击确定，将立即创建',
                  style: TextStyle(fontSize: 13, color: AppColors.textSub)),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                maxLength: 20,
                decoration: const InputDecoration(
                  labelText: '变量名称',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: contentCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '默认内容（可空）',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('取消', style: TextStyle(color: AppColors.textSub)),
          ),
          FilledButton(
            onPressed: () {
              final n = nameCtrl.text.trim();
              if (n.isEmpty) {
                Navigator.of(dialogCtx).pop(false);
                return;
              }
              Navigator.of(dialogCtx).pop(true);
            },
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            child: const Text('创建'),
          ),
        ],
      ),
    );

    if (changed != true) return;
    if (!mounted || _appId == null) return;
    try {
      _toast('正在创建变量…');
      final name = nameCtrl.text.trim();
      final content = contentCtrl.text.trim();
      final newId =
          await DockingService.instance.ensureVariable(_appId!, name, content);
      if (!mounted) return;
      if (newId > 0) {
        onChanged?.call(newId);
        _toast('创建成功，已选择「$name」');
      } else {
        _toast('创建失败，请重试');
      }
    } catch (e) {
      if (mounted) _toast('创建变量失败: ${e.toString()}');
    }
  }

  /// 轻提示（顶部 SnackBar）
  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: AppColors.textMain,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 2000),
      ));
  }

  /// 公告/店铺变量不存在时，询问用户是否创建
  Future<bool> _confirmCreateVariable(String name, String defaultContent) {
    if (!mounted) return Future.value(false);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('创建「$name」变量'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '后台没有「$name」变量，是否自动创建？',
              style: const TextStyle(fontSize: 14, color: AppColors.textMain),
            ),
            if (defaultContent.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '创建后将填入默认内容：$defaultContent',
                style:
                    const TextStyle(fontSize: 13, color: AppColors.textSub),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('不创建', style: TextStyle(color: AppColors.textSub)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('创建'),
          ),
        ],
      ),
    ).then((v) => v ?? false);
  }

  int _toInt(dynamic v) => v is int ? v : int.tryParse(v?.toString() ?? '') ?? 0;
  String _s(dynamic v) => v?.toString() ?? '';

  Future<void> _start() async {
    if (_started) return;
    _started = true;
    try {
      final result = await DockingService.instance.fetchAll(
        _injectionType ?? '',
        _appId ?? 0,
        needShopLink: _needShopLink,
        logger: _logger,
        confirmChanges: _confirmChanges,
        resolveVersion: _resolveVersion,
        resolveVariables: _resolveVariables,
        confirmCreateVariable: _confirmCreateVariable,
        preferNoticeId: _preferNoticeId,
        preferShopId: _preferShopId,
      );
      // 携带用户业务代码 / H5 跳转 URL 到结果页供模板注入
      result.userCode = _userCode;
      result.userCodePath = _userCodePath;
      result.userCodeIsZip = _userCodeIsZip;
      result.h5RedirectUrl = _h5RedirectUrl;
      result.apkPath = _apkPath;
      result.iconPath = _iconPath;
      result.dylibPaths = _dylibPaths;
      result.p12Path = _p12Path;
      result.p12Password = _p12Password;
      result.provPath = _provPath;
      result.antiTamper = _antiTamper;
      _appendLog('━━━ 一键对接完成 ━━━', level: 'success');
      if (!mounted) return;
      setState(() {
        _running = false;
        _failed = false;
      });
      // 稍作停留展示完成日志后跳结果页
      await Future.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed('/dockingResult',
          arguments: {'result': result.toSnapshot()});
    } on DockingCanceledException {
      // 用户主动取消 → 中止流程，不继续、不跳结果页
      _appendLog('已取消对接流程', level: 'warn');
      if (!mounted) return;
      setState(() {
        _running = false;
        _failed = false;
        _started = false;
      });
      Navigator.of(context).maybePop();
    } catch (e) {
      _appendLog('对接失败: ${e.toString()}', level: 'err');
      if (mounted) {
        setState(() {
          _running = false;
          _failed = true;
          _error = e.toString();
        });
      }
    }
  }

  void _reload() {
    setState(() {
      _logs.clear();
      _running = true;
      _failed = false;
      _error = null;
      _started = false;
    });
    _start();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      body: Stack(
        children: [
          const GlassBackground(),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                GlassNavBar(
                  title: '一键对接',
                  leading: _running
                      ? const SizedBox.shrink()
                      : BackButton(
                          color: AppColors.textMain,
                          onPressed: () => Navigator.maybePop(context),
                        ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      _buildStatusHeader(),
                      const SizedBox(height: 14),
                      // 日志终端
                      GlassCard(
                        padding: const EdgeInsets.all(14),
                        radius: 16,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.terminal,
                                    size: 18, color: AppColors.textSub),
                                const SizedBox(width: 8),
                                const Text(
                                  '实时过程日志',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textMain,
                                  ),
                                ),
                                const Spacer(),
                                if (_running)
                                  const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              height: 320,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1E1E2E)
                                    .withOpacity(0.92),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: ListView.builder(
                                controller: _logController,
                                itemCount: _logs.length,
                                itemBuilder: (context, index) {
                                  final log = _logs[index];
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 2),
                                    child: Text(
                                      log['text'] ?? '',
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.4,
                                        fontFamily: 'monospace',
                                        color: _levelColor(
                                            log['level'] ?? 'info'),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_failed) ...[
                        Text(
                          _error ?? '发生错误',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: AppColors.danger, fontSize: 14),
                        ),
                        const SizedBox(height: 12),
                        GradientButton(
                          text: '重试',
                          onPressed: _reload,
                          gradient: LinearGradient(
                            colors: [AppColors.warning, AppColors.danger],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 顶部状态：进行中 / 失败
  Widget _buildStatusHeader() {
    final Widget content;
    final Color color;
    final String text;
    if (_running) {
      content = const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2.5),
      );
      color = AppColors.primary;
      text = '正在一键对接，请稍候...';
    } else if (_failed) {
      content = const Icon(Icons.error,
          color: AppColors.danger, size: 20);
      color = AppColors.danger;
      text = '对接失败';
    } else {
      content = const Icon(Icons.check_circle,
          color: AppColors.success, size: 20);
      color = AppColors.success;
      text = '对接完成';
    }
    return GlassCard(
      padding: const EdgeInsets.all(16),
      radius: 16,
      child: Row(
        children: [
          content,
          const SizedBox(width: 12),
          Text(
            text,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// FlowLogger：把 service 日志转发到 UI
class _FlowLogger implements DockingLogger {
  final void Function(String message) onLog;
  _FlowLogger(this.onLog);
  @override
  void log(String message) {
    if (message.length > 1200) {
      onLog(message.substring(0, 1200));
    } else {
      onLog(message);
    }
  }
}