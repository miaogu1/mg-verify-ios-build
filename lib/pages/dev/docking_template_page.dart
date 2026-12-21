import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../services/file_downloader.dart';

/// 对接模板下载页（对应 web 端 系统工具-对接模板 /dev/markdown）
/// 路由：/dockingTemplates
///
/// 功能（公司要求）：
///   - 列表展示：插件编号 / 名称 / 描述 / 大小 / MD5
///   - 点击下载：下载到 /storage/emulated/0/喵咕网络验证/一键对接/ 目录
///   - 下载完成弹窗：打开文件 / 复制路径
class DockingTemplatePage extends StatefulWidget {
  const DockingTemplatePage({super.key});

  @override
  State<DockingTemplatePage> createState() => _DockingTemplatePageState();
}

class _DockingTemplatePageState extends State<DockingTemplatePage>
    with WidgetsBindingObserver {
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<Map<String, dynamic>> _list = [];
  int _total = 0;
  int _current = 1;
  static const int _pageSize = 100;

  // 搜索
  final TextEditingController _searchCtrl = TextEditingController();
  String _keyword = '';

  /// 展示列表：始终按关键词真实过滤（本地过滤兜底，保证搜索稳定生效）
  List<Map<String, dynamic>> get _shown {
    final kw = _keyword.trim().toLowerCase();
    if (kw.isEmpty) return _list;
    return _list.where((m) {
      final name = (m['fileName'] ?? '').toString().toLowerCase();
      final tips = (m['fileTips'] ?? '').toString().toLowerCase();
      return name.contains(kw) || tips.contains(kw);
    }).toList();
  }

  // 列表滚动监听：滚动到底部触发加载更多
  final ScrollController _scrollCtrl = ScrollController();

  // 正在下载的 id（用于显示进度）
  int? _downloadingId;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollCtrl.addListener(_onScroll);
    _loadList();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 因缺少「所有文件访问」权限被引导去设置页的下载任务；
  /// 用户授权返回本页时自动继续下载，无需再点一次。
  Map<String, dynamic>? _pendingDownload;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state != AppLifecycleState.resumed) return;
    final pending = _pendingDownload;
    if (pending == null) return;
    _pendingDownload = null;
    _resumePendingDownload(pending);
  }

  /// 从权限设置页返回后：已授权则自动继续下载，未授权则提示（不循环弹设置页）。
  Future<void> _resumePendingDownload(Map<String, dynamic> item) async {
    final granted = await FileDownloader.isAllFilesAccessGranted();
    if (!mounted) return;
    if (!granted) {
      showToast('未获得“所有文件访问”权限，无法下载到公共目录');
      return;
    }
    _download(item);
  }

  /// 滚动接近底部时加载下一页
  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 80) {
      _loadMore();
    }
  }

  Future<void> _loadList({bool refresh = false}) async {
    if (refresh) {
      setState(() {
        _loading = true;
        _error = null;
        _current = 1;
      });
    }
    try {
      final res = await Api.getDockingTemplates(
        current: _current,
        pagesSize: _pageSize,
        fileName: _searchCtrl.text.trim(),
      );
      if (!mounted) return;
      final data = res['data'];
      if (data is Map) {
        final items = data['data'];
        setState(() {
          _total = (data['total'] ?? 0) is num
              ? (data['total'] as num).toInt()
              : 0;
          if (refresh || _current == 1) {
            _list = items is List
                ? items.cast<Map<String, dynamic>>()
                : <Map<String, dynamic>>[];
          } else {
            _list.addAll(items is List
                ? items.cast<Map<String, dynamic>>()
                : <Map<String, dynamic>>[]);
          }
          _loading = false;
          _loadingMore = false;
          _error = null;
        });
      } else {
        setState(() {
          _loading = false;
          _loadingMore = false;
          _error = '数据格式错误';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = e.toString();
      });
    }
  }

  /// 搜索
  void _onSearch() {
    setState(() => _keyword = _searchCtrl.text.trim());
    _current = 1;
    _loadList(refresh: true);
  }

  /// 加载更多：已加载完或正在加载时直接返回
  void _loadMore() {
    if (_loading || _loadingMore) return;
    if (_list.length >= _total) return;
    _loadingMore = true;
    _current++;
    _loadList();
  }

  /// 下载模板到「一键对接」目录
  Future<void> _download(Map<String, dynamic> item) async {
    final id = item['id'];
    if (id == null) return;
    // 下载目标是公共目录「喵咕网络验证/一键对接」，Android 11+ 必须先有
    // 「所有文件访问」权限；未授权时直接拉起系统权限设置页，引导一键开启。
    if (!await FileDownloader.isAllFilesAccessGranted()) {
      _pendingDownload = item;
      final opened = await FileDownloader.openAllFilesAccessSettings();
      if (!opened) _pendingDownload = null;
      if (mounted) {
        showToast(opened
            ? '请开启“所有文件访问”权限后返回，将自动继续下载'
            : '请到系统设置中开启“所有文件访问”权限后重试');
      }
      return;
    }
    final fileName = (item['fileName'] ?? 'template_$id').toString();
    setState(() {
      _downloadingId = id;
      _progress = 0;
    });
    try {
      final path = await FileDownloader.downloadFile(
        Api.dockingTemplateDownloadUrl(id),
        '一键对接',
        fileName,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() => _downloadingId = null);
      _showDownloadedDialog(fileName, path);
    } catch (e) {
      if (!mounted) return;
      setState(() => _downloadingId = null);
      showToast('下载失败：${e.toString()}');
    }
  }

  /// 下载完成弹窗：打开 / 复制路径
  void _showDownloadedDialog(String fileName, String path) {
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        title: const Text('下载完成'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$fileName 已保存到「喵咕网络验证/一键对接」目录'),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.grey.withOpacity(0.1),
                borderRadius: BorderRadius.circular(6),
              ),
              child: SelectableText(
                path,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await Clipboard.setData(ClipboardData(text: path));
              showToast('路径已复制', success: true);
            },
            child: const Text('复制路径'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              final ok = await FileDownloader.openFile(path);
              if (!ok) showToast('没有可打开该文件的应用');
            },
            child: const Text('打开'),
          ),
        ],
      ),
    );
  }

  String _str(Map<String, dynamic> m, String key, [String def = '-']) {
    final v = m[key];
    return v == null ? def : v.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('对接模板')),
      body: Column(
        children: [
          // 搜索栏
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: const InputDecoration(
                      hintText: '搜索模板名称',
                      isDense: true,
                      prefixIcon: Icon(Icons.search, size: 20),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() {
                      _keyword = v;
                      _current = 1;
                    }),
                    onSubmitted: (_) => _onSearch(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _onSearch,
                  child: const Text('搜索'),
                ),
              ],
            ),
          ),
          // 列表
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _list.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _list.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => _loadList(refresh: true),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (_list.isEmpty) {
      return const Center(child: Text('暂无模板'));
    }
    if (_shown.isEmpty) {
      return Center(
        child: Text('未找到匹配的模板「${_keyword.trim()}」',
            style: const TextStyle(color: Colors.grey)),
      );
    }
    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.all(12),
      itemCount: _shown.length + (_loadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _shown.length) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return _buildItem(_shown[index]);
      },
    );
  }

  Widget _buildItem(Map<String, dynamic> item) {
    final id = _str(item, 'id');
    final name = _str(item, 'fileName');
    final tips = _str(item, 'fileTips', '');
    final size = _str(item, 'fileSize', '');
    final md5 = _str(item, 'fileMd5', '');
    final downloading = _downloadingId == item['id'];

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (downloading)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  FilledButton(
                    onPressed: () => _download(item),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      minimumSize: const Size(0, 36),
                    ),
                    child: const Text('下载'),
                  ),
              ],
            ),
            if (tips.isNotEmpty && tips != '-') ...[
              const SizedBox(height: 4),
              Text(tips, style: TextStyle(color: Colors.grey[600], fontSize: 13)),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _tag('编号 $id'),
                if (size.isNotEmpty && size != '-') _tag('大小 $size'),
                if (md5.isNotEmpty && md5 != '-') _tag('MD5 $md5'),
              ],
            ),
            if (downloading) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: _progress),
              const SizedBox(height: 4),
              Text(
                '下载中 ${(_progress * 100).toStringAsFixed(0)}%',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.grey.withOpacity(0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: const TextStyle(fontSize: 12)),
    );
  }
}
