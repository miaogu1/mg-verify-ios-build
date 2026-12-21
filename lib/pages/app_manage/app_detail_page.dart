import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/system.dart';
import '../../widgets/info_card.dart';
import '../../widgets/glass.dart';

/// 应用详情页（对应 uni-app 的 appDetail.vue）
class AppDetailPage extends StatefulWidget {
  const AppDetailPage({super.key});

  @override
  State<AppDetailPage> createState() => _AppDetailPageState();
}

class _AppDetailPageState extends State<AppDetailPage> {
  String _appId = '';
  final _nameCtrl = TextEditingController();
  int _status = 0; // 0 开启, 1 关闭
  int _mode = 0; // 0 收费, 1 免费
  String _appKey = '';

  bool _isLoading = false;

  // 重置密钥对话框
  int _selectedKeyType = 0;
  int _selectedKeyLength = 0;

  static const _statusOptions = [
    {'text': '开启', 'value': 0},
    {'text': '关闭', 'value': 1},
  ];
  static const _modeOptions = [
    {'text': '免费', 'value': 1},
    {'text': '收费', 'value': 0},
  ];
  static const _keyTypeOptions = ['纯数字', '大小写字母', '小写字母加数字', '大写字母加数字'];
  static const _keyLengthOptions = ['16位', '32位'];

  @override
  void initState() {
    super.initState();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final app = args?['app'];
    if (app is Map) {
      final map = app.cast<String, dynamic>();
      _appId = (map['id'] ?? map['appId'] ?? '').toString();
      _nameCtrl.text = (map['name'] ?? map['appName'] ?? '').toString();
      _status = (map['isDisable'] ?? map['status'] ?? 0) is int
          ? (map['isDisable'] ?? map['status'] ?? 0) as int
          : int.tryParse((map['isDisable'] ?? map['status'] ?? 0).toString()) ??
              0;
      _mode = (map['mode'] ?? map['isFree'] ?? 0) is int
          ? (map['mode'] ?? map['isFree'] ?? 0) as int
          : int.tryParse((map['mode'] ?? map['isFree'] ?? 0).toString()) ?? 0;
      _appKey = (map['appKey'] ?? '').toString();
    } else {
      _appId = (args?['appId'] ?? '').toString();
    }
    _refreshAppInfo();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  /// 刷新应用信息
  Future<void> _refreshAppInfo() async {
    if (_appId.isEmpty) return;
    try {
      final res = await Api.getAppList({
        'current': 1,
        'pagesSize': 100,
        'appName': '',
        'appId': 0,
        'appType': 3,
      });
      final list = _extractList(res);
      final match = list.where((e) {
        final id = (e['id'] ?? e['appId'] ?? '').toString();
        return id == _appId;
      }).toList();
      if (match.isNotEmpty && mounted) {
        final map = match.first;
        setState(() {
          _nameCtrl.text = (map['name'] ?? map['appName'] ?? '').toString();
          _status = (map['isDisable'] ?? map['status'] ?? _status) is int
              ? (map['isDisable'] ?? map['status'] ?? _status) as int
              : int.tryParse(
                      (map['isDisable'] ?? map['status'] ?? _status)
                          .toString()) ??
                  _status;
          _mode = (map['mode'] ?? map['isFree'] ?? _mode) is int
              ? (map['mode'] ?? map['isFree'] ?? _mode) as int
              : int.tryParse(
                      (map['mode'] ?? map['isFree'] ?? _mode).toString()) ??
                  _mode;
          _appKey = (map['appKey'] ?? _appKey).toString();
        });
      }
    } catch (_) {
      // 获取失败不影响使用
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

  /// 更新应用状态
  Future<void> _onStatusChange(int value) async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      await Api.updateAppStatus(_appId, value);
      if (mounted) {
        setState(() => _status = value);
        showToast('状态更新成功', success: true);
      }
    } catch (_) {
      showToast('更新失败');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// 更新应用模式
  Future<void> _onModeChange(int value) async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      await Api.updateAppMode(_appId, value);
      if (mounted) {
        setState(() => _mode = value);
        showToast('模式更新成功', success: true);
      }
    } catch (_) {
      showToast('更新失败');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// 保存应用信息
  Future<void> _saveAppInfo() async {
    if (_isLoading) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      showToast('请输入应用名称');
      return;
    }
    setState(() => _isLoading = true);
    try {
      await Api.renameApp(_appId, {'name': name});
      showToast('保存成功', success: true);
    } catch (_) {
      showToast('保存失败');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// 确认重置密钥
  Future<void> _confirmResetAppKey() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final res = await Api.resetAppKey(
          _appId, _selectedKeyType, _selectedKeyLength);
      if (res['code'] == 1) {
        await _refreshAppInfo();
        showToast('重置成功', success: true);
      }
    } catch (_) {
      showToast('重置失败，请重试');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// 删除应用
  Future<void> _deleteApp() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除应用'),
        content: const Text('确定要删除此应用吗？删除后将无法恢复！'),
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

    setState(() => _isLoading = true);
    try {
      await Api.deleteApp(_appId);
      showToast('删除成功', success: true);
      await Future.delayed(const Duration(milliseconds: 1200));
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      showToast('删除失败');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('应用设置'),
      ),
      body: Stack(
        children: [
          const GlassBackground(),
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // 应用信息卡片
                InfoCard(
                  child: Column(
                    children: [
                      _buildInfoRow(
                        label: '应用ID',
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Flexible(
                              child: Text(
                                _appId,
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                  fontSize: 15,
                                  color: AppColors.textMain,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            GestureDetector(
                              onTap: () async {
                                await System.copyToClipboard(_appId);
                                if (mounted) {
                                  showToast('应用ID已复制', success: true);
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 6),
                                decoration: BoxDecoration(
                                  gradient: AppColors.primaryGradient,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: const Text(
                                  '复制',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 12),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 24, color: AppColors.borderLight),
                      _buildInfoRow(
                        label: '应用名称',
                        child: TextField(
                          controller: _nameCtrl,
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: 15,
                            color: AppColors.textMain,
                            fontWeight: FontWeight.w500,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: '请输入应用名称',
                            hintStyle: TextStyle(
                                fontSize: 14, color: AppColors.textLight),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                // 设置卡片
                InfoCard(
                  child: Column(
                    children: [
                      _buildInfoRow(
                        label: '应用开关',
                        child: _buildPickerRow(
                          text: _status == 0 ? '开启' : '关闭',
                          onTap: () => _showPickerDialog(
                            '应用开关',
                            _statusOptions
                                .map((e) => e['text'].toString())
                                .toList(),
                            (index) {
                              final value = _statusOptions[index]['value'] as int;
                              _onStatusChange(value);
                            },
                          ),
                        ),
                      ),
                      const Divider(height: 24, color: AppColors.borderLight),
                      _buildInfoRow(
                        label: '应用模式',
                        child: _buildPickerRow(
                          text: _mode == 1 ? '免费' : '收费',
                          onTap: () => _showPickerDialog(
                            '应用模式',
                            _modeOptions
                                .map((e) => e['text'].toString())
                                .toList(),
                            (index) {
                              final value = _modeOptions[index]['value'] as int;
                              _onModeChange(value);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                // 密钥卡片
                InfoCard(
                  child: _buildInfoRow(
                    label: 'APP密钥',
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Flexible(
                          child: Text(
                            _appKey.isEmpty ? '暂无密钥' : _appKey,
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textLight,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        GestureDetector(
                          onTap: () async {
                            if (_appKey.isEmpty) {
                              showToast('暂无密钥，请先重置生成');
                              return;
                            }
                            await System.copyToClipboard(_appKey);
                            if (mounted) {
                              showToast('APP密钥已复制', success: true);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              gradient: AppColors.primaryGradient,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Text(
                              '复制',
                              style: TextStyle(
                                  color: Colors.white, fontSize: 12),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () {
                            _selectedKeyType = 0;
                            _selectedKeyLength = 0;
                            _showResetDialogSheet();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              gradient: AppColors.primaryGradient,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Text(
                              '重置',
                              style: TextStyle(
                                  color: Colors.white, fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                // 保存按钮
                _buildActionButton(
                  text: '保存配置',
                  gradient: AppColors.primaryGradient,
                  onTap: _saveAppInfo,
                ),
                const SizedBox(height: 14),
                // 删除按钮
                _buildActionButton(
                  text: '删除应用',
                  gradient: AppColors.dangerGradient,
                  onTap: _deleteApp,
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
          if (_isLoading)
            Positioned.fill(
              child: ColoredBox(
                color: Color(0x33000000),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 信息行
  Widget _buildInfoRow({required String label, required Widget child}) {
    return Row(
      children: [
        SizedBox(
          width: 90,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textSub,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }

  /// 选择行
  Widget _buildPickerRow({required String text, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            text,
            style: const TextStyle(
              fontSize: 15,
              color: AppColors.textMain,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right, size: 20, color: AppColors.textLight),
        ],
      ),
    );
  }

  /// 选择对话框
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

  /// 操作按钮
  Widget _buildActionButton({
    required String text,
    required Gradient gradient,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: _isLoading ? null : onTap,
      child: Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withOpacity(0.3),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  /// 重置密钥对话框
  void _showResetDialogSheet() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重置APP密钥'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildDialogSelect(
              label: '密钥类型',
              value: _keyTypeOptions[_selectedKeyType],
              options: _keyTypeOptions,
              onSelected: (index) =>
                  setState(() => _selectedKeyType = index),
            ),
            const SizedBox(height: 16),
            _buildDialogSelect(
              label: '密钥长度',
              value: _keyLengthOptions[_selectedKeyLength],
              options: _keyLengthOptions,
              onSelected: (index) =>
                  setState(() => _selectedKeyLength = index),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _confirmResetAppKey();
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  /// 对话框内选择行
  Widget _buildDialogSelect({
    required String label,
    required String value,
    required List<String> options,
    required ValueChanged<int> onSelected,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textMain,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Expanded(
          child: GestureDetector(
            onTap: () => _showPickerDialog(label, options, onSelected),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8F9FA),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.borderLight),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(value,
                      style: const TextStyle(
                          fontSize: 14, color: AppColors.textMain)),
                  const Icon(Icons.arrow_drop_down,
                      color: AppColors.textLight),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
