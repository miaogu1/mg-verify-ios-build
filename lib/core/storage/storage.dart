import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/local_crypto.dart';

/// 本地存储封装（对应 uni.setStorageSync / uni.getStorageSync）
class Storage {
  static SharedPreferences? _prefs;

  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    await restorePublicCredentialBackup();
  }

  // 公共目录备份：卸载重装后 SharedPreferences 会被清空，但公共目录文件保留。
  // 只保存已加密的凭据值，不保存明文密码。
  static String get _publicBackupPath =>
      '/storage/emulated/0/喵咕网络验证/.mg_login_backup.json';

  /// 公共目录权限可用后恢复卸载前保存的加密账号密码。
  static Future<void> restorePublicCredentialBackup() async {
    try {
      final prefs = _instance;
      final hasLocal = (prefs.getString(kLoginUserName) ?? '').isNotEmpty ||
          (prefs.getString(kLoginAgentUserName) ?? '').isNotEmpty;
      if (hasLocal) return;
      final f = File(_publicBackupPath);
      if (!await f.exists()) return;
      final data = jsonDecode(await f.readAsString());
      if (data is! Map) return;
      for (final key in const [
        kLoginUserName,
        kLoginPassword,
        kLoginAgentUserName,
        kLoginAgentPassword,
        kLoginIsAgent,
      ]) {
        final v = data[key];
        if (v is String && v.isNotEmpty) {
          await prefs.setString(key, v);
        }
      }
    } catch (_) {
      // 无公共目录权限或文件不存在时忽略
    }
  }

  static Future<void> _backupPublicCredentials() async {
    try {
      final prefs = _instance;
      final data = <String, String>{};
      for (final key in const [
        kLoginUserName,
        kLoginPassword,
        kLoginAgentUserName,
        kLoginAgentPassword,
        kLoginIsAgent,
      ]) {
        final v = prefs.getString(key);
        if (v != null && v.isNotEmpty) data[key] = v;
      }
      final f = File(_publicBackupPath);
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(data), flush: true);
    } catch (_) {
      // 无公共目录权限时忽略，系统 Auto Backup 仍可恢复
    }
  }

  static SharedPreferences get _instance {
    assert(_prefs != null, 'Storage 尚未初始化，请先调用 Storage.init()');
    return _prefs!;
  }

  static String? getString(String key) => _instance.getString(key);

  static Future<void> setString(String key, String value) =>
      _instance.setString(key, value);

  static int? getInt(String key) => _instance.getInt(key);

  static Future<void> setInt(String key, int value) =>
      _instance.setInt(key, value);

  static Future<void> remove(String key) => _instance.remove(key);

  static Future<void> clear() => _instance.clear();

  // ====== 登录凭据（加密存储，实现下次登录自动回填）======

  // 开发者凭据键
  static const String kLoginUserName = 'login_username_enc';
  static const String kLoginPassword = 'login_password_enc';
  // 代理凭据键（与开发者完全独立，切换登录类型时自动填充互不串用）
  static const String kLoginAgentUserName = 'login_agent_username_enc';
  static const String kLoginAgentPassword = 'login_agent_password_enc';
  static const String kLoginIsAgent = 'login_is_agent';
  // 记住密码开关（开发者/代理分开保存，互不影响）
  static const String kRememberDev = 'login_remember_dev';
  static const String kRememberAgent = 'login_remember_agent';

  /// 保存登录凭据（加密后写入本地）。
  /// [isAgent] 为 true 时写入代理专用键，否则写入开发者专用键，互不覆盖。
  static Future<void> saveLoginCredentials({
    required String username,
    required String password,
    required bool isAgent,
  }) async {
    final userKey = isAgent ? kLoginAgentUserName : kLoginUserName;
    final pwdKey = isAgent ? kLoginAgentPassword : kLoginPassword;
    await setString(userKey, LocalCrypto.encrypt(username));
    await setString(pwdKey, LocalCrypto.encrypt(password));
    await setString(kLoginIsAgent, isAgent ? '1' : '0');
    await _backupPublicCredentials();
  }

  /// 读取解密后的账号；无记录返回 null。
  /// [isAgent] 指定读取开发者还是代理凭据；缺省按上次登录身份读取。
  static String? getSavedUserName({bool? isAgent}) {
    final agent = isAgent ?? getSavedIsAgent();
    final v = getString(agent ? kLoginAgentUserName : kLoginUserName);
    if (v == null || v.isEmpty) return null;
    return LocalCrypto.decrypt(v);
  }

  /// 读取解密后的密码；无记录返回 null。
  /// [isAgent] 指定读取开发者还是代理凭据；缺省按上次登录身份读取。
  static String? getSavedPassword({bool? isAgent}) {
    final agent = isAgent ?? getSavedIsAgent();
    final v = getString(agent ? kLoginAgentPassword : kLoginPassword);
    if (v == null || v.isEmpty) return null;
    return LocalCrypto.decrypt(v);
  }

  /// 读取该角色是否记住密码；未设置时默认按是否已有保存密码判断。
  static bool getRememberPassword({required bool isAgent}) {
    final key = isAgent ? kRememberAgent : kRememberDev;
    final v = getString(key);
    if (v != null) return v == '1';
    return getSavedPassword(isAgent: isAgent) != null;
  }

  /// 保存该角色的记住密码开关。
  static Future<void> setRememberPassword({
    required bool isAgent,
    required bool remember,
  }) async {
    await setString(isAgent ? kRememberAgent : kRememberDev, remember ? '1' : '0');
  }

  /// 只清除某个角色保存的账号密码。
  static Future<void> clearSavedCredentials({required bool isAgent}) async {
    await remove(isAgent ? kLoginAgentUserName : kLoginUserName);
    await remove(isAgent ? kLoginAgentPassword : kLoginPassword);
    await _backupPublicCredentials();
  }

  /// 上次是否为代理登录
  static bool getSavedIsAgent() =>
      (getString(kLoginIsAgent) ?? '') == '1';

  /// 清除登录凭据（开发者 + 代理 + 身份标记一并清除）
  static Future<void> clearLoginCredentials() async {
    await remove(kLoginUserName);
    await remove(kLoginPassword);
    await remove(kLoginAgentUserName);
    await remove(kLoginAgentPassword);
    await remove(kLoginIsAgent);
  }
}
