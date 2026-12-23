import 'package:flutter/foundation.dart';

import '../pages/agent_portal/agent_price_cache.dart';

import '../core/constants.dart';
import '../core/network/api.dart';
import '../core/network/api_client.dart';
import '../core/storage/storage.dart';
import '../models/user_model.dart';

/// 全局认证状态（对应 uni-app 的 vuex store）
class AuthProvider extends ChangeNotifier {
  String _token = '';
  int _avatarRevision = 0;
  int get avatarRevision => _avatarRevision;
  void refreshAvatar() {
    _avatarRevision++;
    notifyListeners();
  }

  UserInfo? _userInfo;

  String get token => _token;
  UserInfo? get userInfo => _userInfo;
  bool get isAuthenticated => _token.isNotEmpty;

  /// 当前角色对应的 token 存储键（代理用代理键，开发者用开发者键）
  static String _tokenKey() => Storage.getSavedIsAgent()
      ? AppConstants.agentTokenKey
      : AppConstants.tokenKey;

  /// 应用启动时恢复登录状态
  Future<void> init() async {
    final saved = Storage.getString(_tokenKey()) ?? '';
    if (saved.isNotEmpty) {
      _token = saved;
      notifyListeners();
      await restoreUserInfo();
    }
  }

  /// 设置 token 并持久化（按角色写入对应键）。
  /// [isAgent] 缺省时按当前登录身份判断。
  Future<void> setToken(String token, {bool? isAgent}) async {
    _token = token;
    final key = (isAgent ?? Storage.getSavedIsAgent())
        ? AppConstants.agentTokenKey
        : AppConstants.tokenKey;
    await Storage.setString(key, token);
    notifyListeners();
  }

  /// 设置用户信息
  void setUserInfo(UserInfo? info) {
    _userInfo = info;
    notifyListeners();
  }

  /// 通过 token 恢复用户信息（代理走 /agent/common/details，开发者走 /center/details）
  Future<void> restoreUserInfo() async {
    try {
      final isAgent = Storage.getSavedIsAgent();
      final res =
          isAgent ? await Api.agentGetUserInfo() : await Api.getUserInfo();
      if (res['code'] == 1) {
        _userInfo = UserInfo.fromJson(
          (res['data'] as Map?)?.cast<String, dynamic>() ?? {},
        );
        notifyListeners();
      }
    } on ApiException catch (e) {
      if (e.code == -3999) await clearToken();
    } catch (_) {
      // 网络或响应异常不等于凭证失效，保留登录态以便重试。
    }
  }

  /// 退出登录
  Future<void> clearToken() async {
    AgentPriceCache.clear();
    _token = '';
    _userInfo = null;
    await Storage.remove(_tokenKey());
    notifyListeners();
  }
}
