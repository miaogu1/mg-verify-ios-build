import 'package:flutter/foundation.dart';

import '../core/constants.dart';
import '../core/storage/storage.dart';

/// 全局主题配色状态（配色板切换）
class ThemeProvider extends ChangeNotifier {
  ThemeProvider._internal();

  static final ThemeProvider instance = ThemeProvider._internal();

  static const String _paletteKey = 'theme_palette_id';

  String _currentId = PalettePresets.defaultId;

  /// 当前配色板 id
  String get currentId => _currentId;

  /// 当前配色板
  ThemePalette get palette => PalettePresets.get(_currentId);

  /// 应用启动时从本地恢复配色
  Future<void> load() async {
    final saved = Storage.getString(_paletteKey);
    if (saved != null && saved.isNotEmpty) {
      _currentId = saved;
    }
    AppColors.applyPalette(palette);
    notifyListeners();
  }

  /// 切换配色板并持久化
  Future<void> select(String id) async {
    if (id == _currentId) return;
    _currentId = id;
    AppColors.applyPalette(palette);
    await Storage.setString(_paletteKey, id);
    notifyListeners();
  }
}