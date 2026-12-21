import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';
import 'repository_audit_page.dart';
import 'repository_detail_page.dart';

/// 应用大厅 / 应用仓库页（对应 uni-app 的 hall.vue / repositoryList）
/// 路由：/hall，arguments：{'appId': xxx} 或 {'app': {...}}
///
/// 编辑功能（对应 web 管理端「仓库管理」）：
///  - 新增：显示空表单，POST /repository/create
///  - 编辑：回填当前仓库，PUT /repository/update（需带 id）
///  - 删除：二次确认后 DELETE /repository/{id}
class HallPage extends StatefulWidget {
  const HallPage({super.key});

  @override
  State<HallPage> createState() => _HallPageState();
}

class _HallPageState extends State<HallPage> {
  bool _loading = false;

  // 应用仓库/大厅列表
  List<Map<String, dynamic>> _repoList = [];

  // 顶部搜索（按仓库名称 / 应用ID / 仓库ID 本地过滤）
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _filteredList = [];

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_applyFilter);
    _loadList();
  }

  @override
  void dispose() {
    _searchCtrl.removeListener(_applyFilter);
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 本地搜索过滤（对齐 web 端仓库管理页的「搜索」功能）
  void _applyFilter() {
    final kw = _searchCtrl.text.trim().toLowerCase();
    setState(() {
      if (kw.isEmpty) {
        _filteredList = List.from(_repoList);
      } else {
        _filteredList = _repoList.where((it) {
          final name = _str(it, ['name', 'title', 'appName']).toLowerCase();
          final id = (it['id'] ?? '').toString();
          final appId = (it['appId'] ?? it['app_id'] ?? '').toString();
          return name.contains(kw) || id.contains(kw) || appId.contains(kw);
        }).toList();
      }
    });
  }

  /// 打开审核记录页
  void _openAudit() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const RepositoryAuditPage()));
  }

  /// 打开仓库详情/应用管理页（对应 web 端 /dev/hall/repository_details?id=）
  Future<void> _openRepositoryDetail(Map<String, dynamic> item) async {
    final id = item['id'];
    if (id == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => RepositoryDetailPage(repositoryId: id, initial: item),
      ),
    );
    // 详情页内可能删除/编辑了仓库，返回后刷新列表
    if (changed == true && mounted) _loadList();
  }

  /// 从响应中提取列表数组（兼容多种数据层级）
  List<Map<String, dynamic>> _extractList(Map<String, dynamic> res) {
    final data = res['data'];
    if (data is Map) {
      if (data['list'] is List) {
        return (data['list'] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      }
      if (data['records'] is List) {
        return (data['records'] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      }
    }
    if (data is List) {
      return data.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    return [];
  }

  /// 安全读取字符串字段（空值回退）
  String _str(Map<String, dynamic> map, List<String> keys, [String fallback = '']) {
    for (final k in keys) {
      final v = map[k];
      if (v != null && '$v'.isNotEmpty && '$v' != 'null') return '$v';
    }
    return fallback;
  }

  /// 加载应用仓库/大厅列表
  Future<void> _loadList() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final res = await Api.getRepositoryList({'current': 1, 'pagesSize': 20});
      if (mounted) {
        setState(() {
          _repoList = _extractList(res);
          _applyFilter();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _repoList = []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 标题：name 或 title
  String _title(Map<String, dynamic> item) {
    return _str(item, ['name', 'title', 'appName']);
  }

  /// 介绍：intro / desc / description / remark
  String _intro(Map<String, dynamic> item) {
    return _str(item, ['intro', 'desc', 'description', 'remark', 'detail']);
  }

  /// 类型展示
  String _type(Map<String, dynamic> item) {
    final t = _str(item, ['type', 'category', 'appType'], '');
    if (t.isNotEmpty) return t;
    final busy = int.tryParse((item['typeId'] ?? item['isOfficial'] ?? '').toString());
    return busy != null ? '类型$busy' : '';
  }

  /// 图标色（依据标题/类型简单取色，装饰用）
  LinearGradient _iconGradient(int index) {
    const grads = [
      [Color(0xFF5AC8FA), Color(0xFF007AFF)],
      [Color(0xFFC9795B), Color(0xFFE0A878)],
      [Color(0xFF2E8B7B), Color(0xFF5BC3AE)],
      [Color(0xFF723FA8), Color(0xFFA97BD6)],
      [Color(0xFFB0627E), Color(0xFFE092A8)],
    ];
    final g = grads[index % grads.length];
    return LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: g);
  }

  /// 新增仓库（空表单）
  void _createRepo() {
    final map = <String, dynamic>{
      'id': null,
      'name': '',
      'remark': '',
      'logo': '',
      'sort': 0,
      'status': 2,
    };
    _openEdit(map);
  }

  /// 编辑仓库（回填）
  void _editRepo(Map<String, dynamic> item) {
    _openEdit({
      ...item,
    });
  }

  /// 打开仓库编辑弹窗（新增/编辑共用）
  Future<void> _openEdit(Map<String, dynamic> initial) async {
    final isEdit = initial['id'] != null;
    final nameCtrl = TextEditingController(text: (initial['name'] ?? '').toString());
    final remarkCtrl = TextEditingController(text: (initial['remark'] ?? '').toString());
    final logoCtrl = TextEditingController(text: (initial['logo'] ?? '').toString());
    final sortCtrl = TextEditingController(text: (initial['sort'] ?? 0).toString());
    final status = int.tryParse('${initial['status'] ?? 2}') ?? 2;
    final selectedStatus = await showDialog<int>(
      context: context,
      builder: (ctx) => _RepoEditDialog(
        title: isEdit ? '编辑仓库' : '新建仓库',
        nameCtrl: nameCtrl,
        remarkCtrl: remarkCtrl,
        logoCtrl: logoCtrl,
        sortCtrl: sortCtrl,
        status: status,
      ),
    );
    if (selectedStatus == null || !mounted) return;

    final sort = int.tryParse(sortCtrl.text) ?? 0;
    final body = <String, dynamic>{
      if (isEdit) 'id': initial['id'],
      'name': nameCtrl.text.trim(),
      'remark': remarkCtrl.text.trim(),
      'logo': logoCtrl.text.trim(),
      'sort': sort,
      'status': selectedStatus,
    };
    try {
      setState(() => _loading = true);
      if (isEdit) {
        await Api.updateRepository(body);
      } else {
        await Api.createRepository(body);
      }
      showToast(isEdit ? '修改成功' : '创建成功');
      await _loadList();
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '保存失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 删除仓库（二次确认）
  Future<void> _deleteRepo(Map<String, dynamic> item) async {
    final id = item['id'];
    final name = _title(item);
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFF7F8FB),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('删除仓库', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        content: Text('确定要删除仓库「${name.isEmpty ? '未命名仓库' : name}」吗？删除后无法恢复。',
            style: const TextStyle(fontSize: 14, color: AppColors.textSub)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      setState(() => _loading = true);
      await Api.deleteRepository(id);
      showToast('删除成功');
      await _loadList();
    } catch (e) {
      if (mounted) showToast(e is ApiException ? e.message : '删除失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 应用卡片
  Widget _buildItemCard(Map<String, dynamic> item, int index) {
    final title = _title(item);
    final intro = _intro(item);
    final type = _type(item);
    final auditLabel = _auditLabel(item);
    final logo = AppConstants.resolveFileUrl(_str(item, ['logo', 'icon', 'img']));

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      radius: 14,
      onTap: () => _openRepositoryDetail(item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 仓库 Logo：有图片显示图片，否则显示占位图标
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: logo.isEmpty ? _iconGradient(index) : null,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: logo.isEmpty
                      ? const Icon(Icons.apps, color: Colors.white, size: 28)
                      : Image.network(
                          logo,
                          width: 52,
                          height: 52,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            decoration: BoxDecoration(
                              gradient: _iconGradient(index),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(Icons.apps, color: Colors.white, size: 28),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title.isEmpty ? '未命名仓库' : title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textMain),
                          ),
                        ),
                        if (auditLabel != null) _auditBadge(auditLabel),
                        if (type.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.tagBlueBg,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.tagBlueBorder, width: 0.6),
                            ),
                            child: Text(
                              type,
                              style: const TextStyle(fontSize: 11, color: AppColors.info),
                            ),
                          ),
                      ],
                    ),
                    if (intro.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        intro,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: AppColors.textSub, height: 1.4),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // 操作按钮：编辑 / 删除
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _actionBtn(Icons.edit_outlined, '编辑', AppColors.primary, () => _editRepo(item)),
              const SizedBox(width: 10),
              _actionBtn(Icons.delete_outline, '删除', AppColors.danger, () => _deleteRepo(item)),
            ],
          ),
        ],
      ),
    );
  }

  /// 审核状态文案（对齐 web 端：等待审核/未通过/已通过），无字段时返回 null
  (String, Color)? _auditLabel(Map<String, dynamic> item) {
    final raw = item['auditStatus'] ?? item['audit_status'] ?? item['status'];
    final status = raw == null ? -1 : int.tryParse('$raw') ?? -1;
    switch (status) {
      case 0:
        return ('等待审核', const Color(0xFFE6A23C));
      case 1:
        return ('未通过', AppColors.danger);
      case 2:
        return ('已通过', AppColors.success);
      default:
        return null;
    }
  }

  /// 审核状态徽标
  Widget _auditBadge((String, Color) label) {
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: label.$2.withOpacity(0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: label.$2.withOpacity(0.6), width: 0.6),
      ),
      child: Text(label.$1, style: TextStyle(fontSize: 11, color: label.$2)),
    );
  }

  Widget _actionBtn(IconData icon, String label, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 13, color: color)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('应用大厅'),
        actions: [
          IconButton(
            onPressed: _openAudit,
            icon: const Icon(Icons.fact_check_outlined),
            tooltip: '审核列表',
          ),
          IconButton(
            onPressed: _loadList,
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _createRepo,
        backgroundColor: AppColors.primary,
        shape: const CircleBorder(),
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          Column(
            children: [
              // 顶部搜索（对齐 web 端「搜索/重置」筛选）
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  controller: _searchCtrl,
                  style: const TextStyle(fontSize: 14),
                  decoration: InputDecoration(
                    hintText: '搜索仓库名称 / 仓库ID / 应用ID',
                    hintStyle: const TextStyle(fontSize: 13, color: AppColors.textLight),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () => _searchCtrl.clear(),
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: AppColors.primary),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _loadList,
                  child: _loading && _filteredList.isEmpty
                      ? Center(child: CircularProgressIndicator(color: AppColors.primary))
                      : _filteredList.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: const [
                                SizedBox(height: 120),
                                Center(
                                  child: Column(
                                    children: [
                                      Icon(Icons.inventory_2_outlined, size: 56, color: AppColors.textLight),
                                      SizedBox(height: 12),
                                      Text(
                                        '暂无仓库，点击右下角「新建仓库」创建，或点击右上角「审核」查看审核记录',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(fontSize: 14, color: AppColors.textLight),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                              itemCount: _filteredList.length,
                              itemBuilder: (context, index) =>
                                  _buildItemCard(_filteredList[index], index),
                            ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 仓库编辑弹窗（新增/编辑共用表单）
class _RepoEditDialog extends StatefulWidget {
  final String title;
  final TextEditingController nameCtrl;
  final TextEditingController remarkCtrl;
  final TextEditingController logoCtrl;
  final TextEditingController sortCtrl;
  final int status;

  const _RepoEditDialog({
    required this.title,
    required this.nameCtrl,
    required this.remarkCtrl,
    required this.logoCtrl,
    required this.sortCtrl,
    required this.status,
  });

  @override
  State<_RepoEditDialog> createState() => _RepoEditDialogState();
}

class _RepoEditDialogState extends State<_RepoEditDialog> {
  final _formKey = GlobalKey<FormState>();
  bool _uploading = false;
  late int _status;

  @override
  void initState() {
    super.initState();
    _status = widget.status;
  }

  /// 选择图片并上传仓库 Logo（对应 web 端 AncFileUpload：选图→POST /config/upload→回填 downloadUrl）
  Future<void> _pickAndUploadLogo() async {
    if (_uploading) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('拍照'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('从相册选择'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final picker = ImagePicker();
    try {
      final picked = await picker.pickImage(source: source, maxWidth: 400);
      if (picked == null) return;
      setState(() => _uploading = true);
      showToast('Logo 上传中...');
      final res = await Api.uploadRepositoryLogo(picked.path);
      if (!mounted) return;
      if (res['code'] == 1) {
        // 上传成功：data.downloadUrl（兼容 path/url）回填到 logo 字段
        final data = res['data'];
        String? url;
        if (data is Map) {
          url = (data['downloadUrl'] ?? data['path'] ?? data['url'] ?? '').toString();
        } else if (data is String) {
          url = data;
        }
        if (url != null && url.isNotEmpty) {
          // 上传返回的 downloadUrl 是相对路径（/api/common/file/download/xxx），
          // 转成完整 URL 再回填，否则 Image.network 无法加载
          widget.logoCtrl.text = AppConstants.resolveFileUrl(url);
          showToast('Logo 上传成功', success: true);
        } else {
          showToast('上传成功但未返回地址');
        }
      } else {
        showToast(res['msg']?.toString() ?? 'Logo 上传失败');
      }
    } catch (_) {
      if (mounted) showToast('Logo 上传失败，请重试');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.title,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
                const SizedBox(height: 18),
                TextFormField(
                  controller: widget.nameCtrl,
                  decoration: const InputDecoration(
                    labelText: '仓库名称',
                    hintText: '请输入仓库名称',
                    prefixIcon: Icon(Icons.store_outlined),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? '请输入仓库名称' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: widget.remarkCtrl,
                  decoration: const InputDecoration(
                    labelText: '仓库介绍',
                    hintText: '请输入仓库介绍（可选）',
                    prefixIcon: Icon(Icons.description_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                // 仓库 Logo：文件上传（对齐 web 端 AncFileUpload，支持 jpg/png/gif，建议 200x200）
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Logo 预览
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 56,
                        height: 56,
                        color: AppColors.pageBg,
                        child: widget.logoCtrl.text.isEmpty
                            ? const Icon(Icons.image_outlined, color: AppColors.textLight, size: 28)
                            : Image.network(
                                AppConstants.resolveFileUrl(widget.logoCtrl.text),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Icon(
                                    Icons.broken_image_outlined,
                                    color: AppColors.textLight,
                                    size: 28),
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _uploading ? null : _pickAndUploadLogo,
                            icon: _uploading
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.upload_file_outlined, size: 18),
                            label: Text(_uploading ? '上传中...' : '选择图片上传'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.primary,
                              side: BorderSide(color: AppColors.primary.withOpacity(0.6)),
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            '支持 jpg、png、gif 格式图片，建议尺寸 200x200',
                            style: TextStyle(fontSize: 11, color: AppColors.textLight),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: widget.sortCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '排序值',
                    hintText: '数字越小越靠前',
                    prefixIcon: Icon(Icons.sort),
                  ),
                ),
                const SizedBox(height: 14),
                // 显示状态（对齐 web 端：status 1隐藏 2显示）
                const Text('显示状态', style: TextStyle(fontSize: 13, color: AppColors.textSub)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _statusRadio('隐藏', 1),
                    const SizedBox(width: 18),
                    _statusRadio('显示', 2),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                      onPressed: () {
                        if (_formKey.currentState!.validate()) {
                          Navigator.pop(context, _status);
                        }
                      },
                      child: const Text('保存', style: TextStyle(color: Colors.white)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 显示状态单选
  Widget _statusRadio(String label, int value) {
    return InkWell(
      onTap: () => setState(() => _status = value),
      borderRadius: BorderRadius.circular(6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _status == value ? Icons.radio_button_checked : Icons.radio_button_off,
            size: 18,
            color: _status == value ? AppColors.primary : AppColors.textLight,
          ),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  color: _status == value ? AppColors.textMain : AppColors.textSub)),
        ],
      ),
    );
  }
}