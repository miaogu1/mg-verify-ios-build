import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../widgets/glass.dart';

/// 应用主页配置页（对应后端 web 后台 dev 中心 的 app-config-home）
/// 用于配置应用主页展示内容：基本信息 / 下载与使用 / 应用介绍 / 功能特色 /
/// 应用截图 / 多平台下载 / 更新日志 / 常见问题 / 联系方式。
/// 接口：GET|POST /app/home-config/{appId}
class AppConfigHomePage extends StatefulWidget {
  const AppConfigHomePage({super.key});

  @override
  State<AppConfigHomePage> createState() => _AppConfigHomePageState();
}

/// 应用主页配置的数据模型
class _HomeConfig {
  String name = '';
  String slogan = '';
  String logo = '';
  String version = '';
  String category = '';
  String downloadUrl = '';
  String useUrl = '';
  String description = '';
  String contact = '';
  List<String> features = [];
  List<String> screenshots = [];
  List<_Platform> platforms = [];
  List<_Changelog> changelog = [];
  List<_Faq> faq = [];
}

class _Platform {
  String name = '';
  String desc = '';
  String url = '';
}

class _Changelog {
  String version = '';
  String date = '';
  List<String> items = [];
}

class _Faq {
  String question = '';
  String answer = '';
}

class _AppConfigHomePageState extends State<AppConfigHomePage> {
  String _appId = '';
  bool _loading = false;
  bool _saving = false;

  /// 预览模式：false=编辑配置，true=实时预览
  bool _previewMode = false;

  final _cfg = _HomeConfig();

  // 标量字段输入控制器
  final _nameCtrl = TextEditingController();
  final _sloganCtrl = TextEditingController();
  final _logoCtrl = TextEditingController();
  final _versionCtrl = TextEditingController();
  final _categoryCtrl = TextEditingController();
  final _downloadUrlCtrl = TextEditingController();
  final _useUrlCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();

  // 动态列表编辑控制器（随增删重建，保证索引稳定）
  late final List<TextEditingController> _featureCtrls;
  late final List<TextEditingController> _shotCtrls;
  late final List<List<TextEditingController>> _platformCtrls; // 每项 [name,desc,url]
  late final List<_ChangelogCtrls> _changelogCtrls;
  late final List<List<TextEditingController>> _faqCtrls; // 每项 [question,answer]

  @override
  void initState() {
    super.initState();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    _appId = (args?['appId'] ?? '').toString();
    _featureCtrls = [];
    _shotCtrls = [];
    _platformCtrls = [];
    _changelogCtrls = [];
    _faqCtrls = [];
    // 监听标量输入，预览模式下实时刷新
    for (final c in [
      _nameCtrl, _sloganCtrl, _logoCtrl, _versionCtrl, _categoryCtrl,
      _downloadUrlCtrl, _useUrlCtrl, _descCtrl, _contactCtrl,
    ]) {
      _watch(c);
    }
    _loadConfig();
  }

  /// 预览模式下监听输入变化实时刷新预览
  void _watch(TextEditingController c) {
    c.addListener(() {
      if (_previewMode && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _sloganCtrl.dispose();
    _logoCtrl.dispose();
    _versionCtrl.dispose();
    _categoryCtrl.dispose();
    _downloadUrlCtrl.dispose();
    _useUrlCtrl.dispose();
    _descCtrl.dispose();
    _contactCtrl.dispose();
    _disposeDynamic();
    super.dispose();
  }

  void _disposeDynamic() {
    for (final c in [..._featureCtrls, ..._shotCtrls]) {
      c.dispose();
    }
    for (final g in _platformCtrls) {
      for (final c in g) {
        c.dispose();
      }
    }
    for (final g in _changelogCtrls) {
      g.dispose();
    }
    for (final g in _faqCtrls) {
      for (final c in g) {
        c.dispose();
      }
    }
  }

  /// 加载配置（GET 返回 data 为配置对象，code===1）
  Future<void> _loadConfig() async {
    if (_appId.isEmpty) {
      if (mounted) setState(() {});
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await Api.getAppHomeConfig(_appId);
      final data = res['data'];
      if (data is Map<String, dynamic>) {
        _cfg.name = _str(data['name']);
        _cfg.slogan = _str(data['slogan']);
        _cfg.logo = _str(data['logo']);
        _cfg.version = _str(data['version']);
        _cfg.category = _str(data['category']);
        _cfg.downloadUrl = _str(data['downloadUrl']);
        _cfg.useUrl = _str(data['useUrl']);
        _cfg.description = _str(data['description']);
        _cfg.contact = _str(data['contact']);
        _cfg.features = List<String>.from(
            (data['features'] is List ? data['features'] : []).map(_str));
        _cfg.screenshots = List<String>.from(
            (data['screenshots'] is List ? data['screenshots'] : []).map(_str));
        _cfg.platforms = (data['platforms'] is List ? data['platforms'] : [])
            .whereType<Map>()
            .map((e) {
          final m = e.cast<String, dynamic>();
          return _Platform()
            ..name = _str(m['name'])
            ..desc = _str(m['desc'])
            ..url = _str(m['url']);
        }).toList();
        _cfg.changelog = (data['changelog'] is List ? data['changelog'] : [])
            .whereType<Map>()
            .map((e) {
          final m = e.cast<String, dynamic>();
          final items = m['items'] is List
              ? List<String>.from((m['items'] as List).map(_str))
              : <String>[];
          return _Changelog()
            ..version = _str(m['version'])
            ..date = _str(m['date'])
            ..items = items;
        }).toList();
        _cfg.faq = (data['faq'] is List ? data['faq'] : [])
            .whereType<Map>()
            .map((e) {
          final m = e.cast<String, dynamic>();
          return _Faq()
            ..question = _str(m['question'])
            ..answer = _str(m['answer']);
        }).toList();
      }
      if (!mounted) return;
      _syncCtrls();
      setState(() {});
    } catch (_) {
      if (mounted) _syncCtrls();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _str(dynamic v) => v?.toString() ?? '';

  /// 将数据模型同步到控制器，供编辑
  void _syncCtrls() {
    _nameCtrl.text = _cfg.name;
    _sloganCtrl.text = _cfg.slogan;
    _logoCtrl.text = _cfg.logo;
    _versionCtrl.text = _cfg.version;
    _categoryCtrl.text = _cfg.category;
    _downloadUrlCtrl.text = _cfg.downloadUrl;
    _useUrlCtrl.text = _cfg.useUrl;
    _descCtrl.text = _cfg.description;
    _contactCtrl.text = _cfg.contact;
    _rebuildDynamic();
  }

  void _rebuildDynamic() {
    _disposeDynamic();
    _featureCtrls
      ..clear()
      ..addAll(_cfg.features.map((s) => TextEditingController(text: s)));
    if (_featureCtrls.isEmpty) _featureCtrls.add(TextEditingController());
    _shotCtrls
      ..clear()
      ..addAll(_cfg.screenshots.map((s) => TextEditingController(text: s)));
    _platformCtrls.clear();
    if (_cfg.platforms.isEmpty) _cfg.platforms.add(_Platform());
    for (final p in _cfg.platforms) {
      _platformCtrls.add([TextEditingController(text: p.name),
        TextEditingController(text: p.desc), TextEditingController(text: p.url)]);
    }
    _changelogCtrls.clear();
    if (_cfg.changelog.isEmpty) {
      _cfg.changelog.add(_Changelog()..items = [''],);
    }
    for (final c in _cfg.changelog) {
      if (c.items.isEmpty) c.items = [''];
      _changelogCtrls
          .add(_ChangelogCtrls(version: TextEditingController(text: c.version),
              date: TextEditingController(text: c.date),
              items: c.items.map((s) => TextEditingController(text: s)).toList()));
    }
    _faqCtrls.clear();
    for (final f in _cfg.faq) {
      _faqCtrls.add([TextEditingController(text: f.question),
        TextEditingController(text: f.answer)]);
    }
    // 动态列表也监听，预览实时刷新
    for (final c in [..._featureCtrls, ..._shotCtrls]) {
      _watch(c);
    }
    for (final g in _platformCtrls) {
      for (final c in g) {
        _watch(c);
      }
    }
    for (final g in _changelogCtrls) {
      g.version.addListener(_previewRefresh);
      g.date.addListener(_previewRefresh);
      for (final c in g.items) {
        c.addListener(_previewRefresh);
      }
    }
    for (final g in _faqCtrls) {
      for (final c in g) {
        _watch(c);
      }
    }
  }

  void _previewRefresh() {
    if (_previewMode && mounted) setState(() {});
  }

  /// 从控制器收集为提交对象
  Future<bool> _submit() async {
    if (_saving) return false;
    _cfg.name = _nameCtrl.text.trim();
    _cfg.slogan = _sloganCtrl.text.trim();
    _cfg.logo = _logoCtrl.text.trim();
    _cfg.version = _versionCtrl.text.trim();
    _cfg.category = _categoryCtrl.text.trim();
    _cfg.downloadUrl = _downloadUrlCtrl.text.trim();
    _cfg.useUrl = _useUrlCtrl.text.trim();
    _cfg.description = _descCtrl.text.trim();
    _cfg.contact = _contactCtrl.text.trim();
    _cfg.features = _featureCtrls.map((c) => c.text.trim()).where((s) => s.isNotEmpty).toList();
    _cfg.screenshots =
        _shotCtrls.map((c) => c.text.trim()).where((s) => s.isNotEmpty).toList();
    _cfg.platforms = _platformCtrls.map((g) {
      return _Platform()
        ..name = g[0].text.trim()
        ..desc = g[1].text.trim()
        ..url = g[2].text.trim();
    }).where((p) => p.name.isNotEmpty || p.url.isNotEmpty).toList();
    _cfg.changelog = _changelogCtrls.map((g) {
      return _Changelog()
        ..version = g.version.text.trim()
        ..date = g.date.text.trim()
        ..items = g.items.map((c) => c.text.trim()).where((s) => s.isNotEmpty).toList();
    }).where((c) => c.version.isNotEmpty || c.items.isNotEmpty).toList();
    _cfg.faq = _faqCtrls.map((g) {
      return _Faq()
        ..question = g[0].text.trim()
        ..answer = g[1].text.trim();
    }).where((f) => f.question.isNotEmpty || f.answer.isNotEmpty).toList();

    final payload = <String, dynamic>{
      'name': _cfg.name.isNotEmpty ? _cfg.name : null,
      'slogan': _cfg.slogan.isNotEmpty ? _cfg.slogan : null,
      'logo': _cfg.logo.isNotEmpty ? _cfg.logo : null,
      'version': _cfg.version.isNotEmpty ? _cfg.version : null,
      'category': _cfg.category.isNotEmpty ? _cfg.category : null,
      'downloadUrl': _cfg.downloadUrl.isNotEmpty ? _cfg.downloadUrl : null,
      'useUrl': _cfg.useUrl.isNotEmpty ? _cfg.useUrl : null,
      'description': _cfg.description.isNotEmpty ? _cfg.description : null,
      'features': _cfg.features,
      'screenshots': _cfg.screenshots,
      'platforms': [
        for (final p in _cfg.platforms)
          {
            if (p.name.isNotEmpty) 'name': p.name,
            if (p.desc.isNotEmpty) 'desc': p.desc,
            'url': p.url.isEmpty ? '#' : p.url,
          }
      ],
      'changelog': [
        for (final c in _cfg.changelog)
          {
            if (c.version.isNotEmpty) 'version': c.version,
            if (c.date.isNotEmpty) 'date': c.date,
            'items': c.items,
          }
      ],
      'faq': [
        for (final f in _cfg.faq)
          {
            if (f.question.isNotEmpty) 'question': f.question,
            if (f.answer.isNotEmpty) 'answer': f.answer,
          }
      ],
      'contact': _cfg.contact.isNotEmpty ? _cfg.contact : null,
    };

    setState(() => _saving = true);
    try {
      final res = await Api.saveAppHomeConfig(_appId, payload);
      final code = res['code'];
      final ok = code == 1;
      showToast(ok ? (res['msg']?.toString().isNotEmpty == true
          ? res['msg'].toString()
          : '保存成功') : (res['msg']?.toString() ?? '保存失败'),
          success: ok);
      return ok;
    } on ApiException catch (e) {
      showToast(e.message.isEmpty ? '保存失败' : e.message);
      return false;
    } catch (_) {
      showToast('保存失败');
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('应用主页'),
        actions: [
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
              _buildInfoBanner(),
              _buildModeSwitch(),
              Expanded(
                child: _appId.isEmpty
                    ? const Center(
                        child: Text('应用ID无效，请从应用列表进入',
                            style: TextStyle(
                                fontSize: 14, color: AppColors.textLight)),
                      )
                    : _loading
                        ? Center(
                            child: CircularProgressIndicator(
                                color: AppColors.primary))
                        : _previewMode
                            ? _buildPreview()
                            : ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.all(12),
                                children: [
                                  _section('基本信息', ''),
                                  _fieldCtl(_nameCtrl, '应用名称', '如：智能工具箱'),
                                  _fieldCtl(_sloganCtrl, '一句话介绍', '简短描述应用用途'),
                                  _fieldCtl(_logoCtrl, '应用 Logo', '图片 URL，留空则显示默认图标'),
                                  _rowField(
                                    [_versionCtrl, _categoryCtrl],
                                    ['当前版本', '应用分类'],
                                    ['如：v1.0.0', '如：效率工具'],
                                  ),
                                  _section('下载与使用', ''),
                                  _fieldCtl(_downloadUrlCtrl, '默认下载链接', '主下载地址，如无则留空'),
                                  _fieldCtl(_useUrlCtrl, '在线使用链接', 'Web 版或在线入口，如无则留空'),
                                  _section('应用介绍', ''),
                                  _fieldMultiline(_descCtrl, '详细介绍', '分段介绍应用，每行一段', 5),
                                  _section('功能特色', '动态列表'),
                                  _dynamicTextList(_featureCtrls, '功能描述',
                                      addLabel: '+ 添加一项',
                                      onAdd: () => setState(() => _featureCtrls.add(TextEditingController()))),
                                  _section('应用截图', '动态列表'),
                                  _dynamicTextList(_shotCtrls, '图片 URL',
                                      addLabel: '+ 添加一张',
                                      onAdd: () => setState(() => _shotCtrls.add(TextEditingController()))),
                                  _section('多平台下载', '动态列表'),
                                  _platformEditor(),
                                  _section('更新日志', '动态列表'),
                                  _changelogEditor(),
                                  _section('常见问题', '动态列表'),
                                  _faqEditor(),
                                  _section('其他', ''),
                                  _fieldMultiline(_contactCtrl, '联系方式', '客服 QQ、邮箱、官网等，留空则不显示', 2),
                                  const SizedBox(height: 8),
                                ],
                              ),
              ),
              if (_appId.isNotEmpty && !_previewMode)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: _saving
                          ? const Center(
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : ElevatedButton(
                              onPressed: () => _submit(),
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
        ],
      ),
    );
  }

  /// 顶部说明横幅：说明该页用途与访问地址
  Widget _buildInfoBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F5FF),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFD6E4FF)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, size: 16, color: AppColors.info),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '配置应用主页展示内容，用户访问 /common/developer_app_home?appId=$_appId 时将看到您填写的内容。右侧实时预览。',
              style: const TextStyle(fontSize: 12, height: 1.5, color: Color(0xFF3B5BDB)),
            ),
          ),
        ],
      ),
    );
  }

  /// 编辑 / 实时预览 切换
  Widget _buildModeSwitch() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F1F3),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          _buildModeBtn('编辑配置', false),
          _buildModeBtn('实时预览', true),
        ],
      ),
    );
  }

  Widget _buildModeBtn(String text, bool isPreview) {
    final active = _previewMode == isPreview;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _previewMode = isPreview),
        child: Container(
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            boxShadow: active
                ? [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 6)]
                : null,
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              color: active ? AppColors.primary : AppColors.textSub,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }

  /// 实时预览：从当前表单控制器读取数据，渲染用户访问主页时看到的内容
  Widget _buildPreview() {
    final name = _nameCtrl.text.trim();
    final slogan = _sloganCtrl.text.trim();
    final logo = _logoCtrl.text.trim();
    final version = _versionCtrl.text.trim();
    final category = _categoryCtrl.text.trim();
    final downloadUrl = _downloadUrlCtrl.text.trim();
    final useUrl = _useUrlCtrl.text.trim();
    final description = _descCtrl.text.trim();
    final contact = _contactCtrl.text.trim();
    final features = _featureCtrls
        .map((c) => c.text.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final screenshots = _shotCtrls
        .map((c) => c.text.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final platforms = _platformCtrls
        .map((g) => _Platform()
          ..name = g[0].text.trim()
          ..desc = g[1].text.trim()
          ..url = g[2].text.trim())
        .where((p) => p.name.isNotEmpty || p.url.isNotEmpty)
        .toList();
    final changelog = _changelogCtrls
        .map((g) => _Changelog()
          ..version = g.version.text.trim()
          ..date = g.date.text.trim()
          ..items = g.items.map((c) => c.text.trim()).where((s) => s.isNotEmpty).toList())
        .where((c) => c.version.isNotEmpty || c.items.isNotEmpty)
        .toList();
    final faq = _faqCtrls
        .map((g) => _Faq()
          ..question = g[0].text.trim()
          ..answer = g[1].text.trim())
        .where((f) => f.question.isNotEmpty || f.answer.isNotEmpty)
        .toList();

    final hasContent = name.isNotEmpty ||
        description.isNotEmpty ||
        features.isNotEmpty ||
        screenshots.isNotEmpty ||
        platforms.isNotEmpty ||
        changelog.isNotEmpty ||
        faq.isNotEmpty;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(12),
      children: [
        if (!hasContent)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.borderLight),
            ),
            child: Column(
              children: [
                const Icon(Icons.description_outlined,
                    size: 44, color: AppColors.textLight),
                const SizedBox(height: 12),
                const Text('应用主页尚未配置',
                    style: TextStyle(
                        fontSize: 15,
                        color: AppColors.textMain,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text('开发者可在后台配置应用名称、介绍、下载链接等内容',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textLight)),
              ],
            ),
          )
        else ...[
          _previewHero(name, slogan, logo, version, category, downloadUrl, useUrl),
          if (description.isNotEmpty)
            _previewBlock('01', '应用介绍', _previewDescription(description)),
          if (features.isNotEmpty)
            _previewBlock('02', '功能特色', _previewFeatures(features)),
          if (screenshots.isNotEmpty)
            _previewBlock('03', '应用截图', _previewScreenshots(screenshots)),
          if (platforms.isNotEmpty)
            _previewBlock('04', '下载', _previewPlatforms(platforms)),
          if (changelog.isNotEmpty)
            _previewBlock('05', '更新日志', _previewChangelog(changelog)),
          if (faq.isNotEmpty)
            _previewBlock('06', '常见问题', _previewFaq(faq)),
          if (contact.isNotEmpty)
            _previewBlock('07', '联系我们', _previewContact(contact)),
          if (downloadUrl.isNotEmpty)
            _previewCta(downloadUrl),
        ],
      ],
    );
  }

  /// 预览 Hero 区
  Widget _previewHero(String name, String slogan, String logo, String version,
      String category, String downloadUrl, String useUrl) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(18, 26, 18, 22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF6B5CE7), Color(0xFF4A90E2)],
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          if (logo.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                AppConstants.resolveFileUrl(logo),
                width: 64,
                height: 64,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _previewLogoPlaceholder(),
              ),
            )
          else
            _previewLogoPlaceholder(),
          const SizedBox(height: 14),
          Text(
            name.isEmpty ? '应用名称' : name,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 20,
                color: Colors.white,
                fontWeight: FontWeight.bold),
          ),
          if (slogan.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              slogan,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Colors.white70),
            ),
          ],
          if (version.isNotEmpty || category.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (version.isNotEmpty)
                  _previewTag(version),
                if (category.isNotEmpty)
                  _previewTag(category),
              ],
            ),
          ],
          if (downloadUrl.isNotEmpty || useUrl.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (downloadUrl.isNotEmpty)
                  _previewBtn('立即下载', filled: true),
                if (downloadUrl.isNotEmpty && useUrl.isNotEmpty)
                  const SizedBox(width: 10),
                if (useUrl.isNotEmpty)
                  _previewBtn('在线使用', filled: false),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _previewLogoPlaceholder() {
    return Container(
      width: 64,
      height: 64,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Icon(Icons.apps, size: 32, color: Colors.white),
    );
  }

  Widget _previewTag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.18),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text,
          style: const TextStyle(fontSize: 12, color: Colors.white)),
    );
  }

  Widget _previewBtn(String text, {required bool filled}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      decoration: BoxDecoration(
        color: filled ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        border: filled ? null : Border.all(color: Colors.white),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          color: filled ? const Color(0xFF6B5CE7) : Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// 预览内容块
  Widget _previewBlock(String num, String title, Widget child) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(num,
                    style: const TextStyle(
                        fontSize: 12, color: Colors.white, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 8),
              Text(title,
                  style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.textMain,
                      fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _previewDescription(String description) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in description.split('\n').where((s) => s.trim().isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(line,
                style: const TextStyle(
                    fontSize: 13, height: 1.6, color: Color(0xFF4A4A4A))),
          ),
      ],
    );
  }

  Widget _previewFeatures(List<String> features) {
    return Column(
      children: [
        for (var i = 0; i < features.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (i + 1).toString().padLeft(2, '0'),
                  style: TextStyle(
                      fontSize: 14,
                      color: AppColors.primary,
                      fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(features[i],
                      style: const TextStyle(
                          fontSize: 13, height: 1.5, color: Color(0xFF4A4A4A))),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _previewScreenshots(List<String> screenshots) {
    return SizedBox(
      height: 120,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: screenshots.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.network(
            AppConstants.resolveFileUrl(screenshots[i]),
            width: 160,
            height: 120,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              width: 160,
              height: 120,
              color: const Color(0xFFF0F1F3),
              child: const Icon(Icons.image_not_supported_outlined,
                  color: AppColors.textLight),
            ),
          ),
        ),
      ),
    );
  }

  Widget _previewPlatforms(List<_Platform> platforms) {
    return Column(
      children: [
        for (final p in platforms)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F5FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.download,
                      size: 18, color: AppColors.info),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name.isEmpty ? '未命名平台' : p.name,
                          style: const TextStyle(
                              fontSize: 14,
                              color: AppColors.textMain,
                              fontWeight: FontWeight.w600)),
                      if (p.desc.isNotEmpty)
                        Text(p.desc,
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.textLight)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right,
                    size: 18, color: AppColors.textLight),
              ],
            ),
          ),
      ],
    );
  }

  Widget _previewChangelog(List<_Changelog> changelog) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final c in changelog)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(top: 5),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(c.version.isEmpty ? '新版本' : c.version,
                              style: const TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textMain,
                                  fontWeight: FontWeight.w600)),
                          if (c.date.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Text(c.date,
                                style: const TextStyle(
                                    fontSize: 12, color: AppColors.textLight)),
                          ],
                        ],
                      ),
                      if (c.items.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        for (final item in c.items)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text('· $item',
                                style: const TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF4A4A4A))),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _previewFaq(List<_Faq> faq) {
    return Column(
      children: [
        for (final f in faq)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFAFAFA),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.borderLight),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.question,
                      style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textMain,
                          fontWeight: FontWeight.w600)),
                  if (f.answer.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(f.answer,
                        style: const TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: Color(0xFF4A4A4A))),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _previewContact(String contact) {
    return Text(contact,
        style: const TextStyle(fontSize: 13, height: 1.6, color: Color(0xFF4A4A4A)));
  }

  Widget _previewCta(String downloadUrl) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 22),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          const Text('准备好开始使用了吗？',
              style: TextStyle(
                  fontSize: 15,
                  color: Colors.white,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
            ),
            child: const Text('立即下载',
                style: TextStyle(
                    fontSize: 14,
                    color: Color(0xFF6B5CE7),
                    fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  /// 分区标题卡片
  Widget _section(String title, String subtitle) {
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 10, top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      radius: 12,
      child: Row(
        children: [
          Container(
            width: 4,
            height: 16,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(title,
              style: const TextStyle(
                  fontSize: 15,
                  color: AppColors.textMain,
                  fontWeight: FontWeight.w600)),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(subtitle,
                style: const TextStyle(fontSize: 12, color: AppColors.textLight)),
          ],
        ],
      ),
    );
  }

  Widget _fieldCtl(TextEditingController c, String label, String hint) {
    return _card([
      _label(label),
      _input(c, hint),
    ]);
  }

  Widget _fieldMultiline(TextEditingController c, String label, String hint, int rows) {
    return _card([
      _label(label),
      TextField(
        controller: c,
        maxLines: rows,
        style: const TextStyle(fontSize: 13, color: AppColors.textMain),
        decoration: InputDecoration(hintText: hint, border: InputBorder.none),
      ),
    ]);
  }

  Widget _rowField(List<TextEditingController> cs, List<String> labels, List<String> hints) {
    return _card([
      for (var i = 0; i < cs.length; i++)
        Padding(
          padding: EdgeInsets.only(bottom: i == cs.length - 1 ? 0 : 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [_label(labels[i]), _input(cs[i], hints[i])],
          ),
        ),
    ]);
  }

  Widget _card(List<Widget> children) {
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      radius: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text,
          style: const TextStyle(fontSize: 13, color: AppColors.textSub)),
    );
  }

  TextField _input(TextEditingController c, String hint) {
    return TextField(
      controller: c,
      style: const TextStyle(fontSize: 13, color: AppColors.textMain),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 12, color: AppColors.textLight),
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF5F6F8),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _iconBtn(String text, VoidCallback onTap) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: Size.zero,
        backgroundColor: AppColors.primary.withOpacity(0.08),
        foregroundColor: AppColors.primary,
      ),
      child: Text(text, style: const TextStyle(fontSize: 12)),
    );
  }

  /// 单行字符串动态列表（功能/截图）
  Widget _dynamicTextList(
    List<TextEditingController> ctrls,
    String hint, {
    required String addLabel,
    required VoidCallback onAdd,
  }) {
    return _card([
      for (var i = 0; i < ctrls.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(child: _input(ctrls[i], hint)),
              IconButton(
                icon: const Icon(Icons.close, size: 18, color: AppColors.textLight),
                onPressed: () => setState(() {
                  ctrls[i].dispose();
                  ctrls.removeAt(i);
                }),
              ),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: _iconBtn(addLabel, onAdd),
      ),
    ]);
  }

  /// 多平台下载编辑器（name / desc / url）
  Widget _platformEditor() {
    return _card([
      for (var i = 0; i < _platformCtrls.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _input(_platformCtrls[i][0], '平台名'),
                    const SizedBox(height: 6),
                    _input(_platformCtrls[i][1], '说明'),
                    const SizedBox(height: 6),
                    _input(_platformCtrls[i][2], '下载链接'),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 18, color: AppColors.textLight),
                onPressed: () => setState(() {
                  for (final c in _platformCtrls[i]) {
                    c.dispose();
                  }
                  _platformCtrls.removeAt(i);
                }),
              ),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: _iconBtn('+ 添加平台', () => setState(() {
          _platformCtrls.add([
            TextEditingController(),
            TextEditingController(),
            TextEditingController(text: '#'),
          ]);
        })),
      ),
    ]);
  }

  /// 更新日志编辑器（version / date / items[]）
  Widget _changelogEditor() {
    return _card([
      for (var i = 0; i < _changelogCtrls.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(child: _input(_changelogCtrls[i].version, '版本号')),
                        const SizedBox(width: 6),
                        Expanded(child: _input(_changelogCtrls[i].date, '日期')),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18, color: AppColors.textLight),
                    onPressed: () => setState(() {
                      _changelogCtrls[i].dispose();
                      _changelogCtrls.removeAt(i);
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (var k = 0; k < _changelogCtrls[i].items.length; k++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Expanded(child: _input(_changelogCtrls[i].items[k], '更新内容')),
                      IconButton(
                        icon: const Icon(Icons.close,
                            size: 16, color: AppColors.textLight),
                        onPressed: () => setState(() {
                          _changelogCtrls[i].items[k].dispose();
                          _changelogCtrls[i].items.removeAt(k);
                        }),
                      ),
                    ],
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(
                      () => _changelogCtrls[i].items.add(TextEditingController())),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    foregroundColor: AppColors.primary,
                  ),
                  child: const Text('+ 添加', style: TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: _iconBtn('+ 添加版本',
            () => setState(() => _changelogCtrls.add(_ChangelogCtrls(
                version: TextEditingController(),
                date: TextEditingController(),
                items: [TextEditingController()])))),
      ),
    ]);
  }

  /// 常见问题编辑器（question / answer）
  Widget _faqEditor() {
    return _card([
      for (var i = 0; i < _faqCtrls.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: _input(_faqCtrls[i][0], '问题')),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18, color: AppColors.textLight),
                    onPressed: () => setState(() {
                      for (final c in _faqCtrls[i]) {
                        c.dispose();
                      }
                      _faqCtrls.removeAt(i);
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _input(_faqCtrls[i][1], '回答'),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: _iconBtn('+ 添加问题', () => setState(() {
          _faqCtrls.add([
            TextEditingController(),
            TextEditingController(),
          ]);
        })),
      ),
    ]);
  }
}

/// 更新日志的一组控制器
class _ChangelogCtrls {
  final TextEditingController version;
  final TextEditingController date;
  final List<TextEditingController> items;

  _ChangelogCtrls(
      {required this.version, required this.date, required this.items});

  void dispose() {
    version.dispose();
    date.dispose();
    for (final c in items) {
      c.dispose();
    }
  }
}