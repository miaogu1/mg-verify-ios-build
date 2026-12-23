import '../../core/network/api.dart';

/// 代理端价格缓存：进程内复用，避免反复打开生成页时重复请求接口。
/// 打开 App 会重新建缓存；代理列表下拉刷新时调用 clear() 清缓存拿最新价格。
class AgentPriceCache {
  AgentPriceCache._();

  static final Map<String, _Entry> _single = {};
  static final Map<String, _Entry> _register = {};
  static final Map<String, _Entry> _recharge = {};

  static Future<Map<String, dynamic>?> single(String appId,
          {bool force = false}) =>
      _get(_single, appId, Api.agentSinglePrice, force: force);

  static Future<Map<String, dynamic>?> register(String appId,
          {bool force = false}) =>
      _get(_register, appId, Api.agentRegisterPrice, force: force);

  static Future<Map<String, dynamic>?> recharge(String appId,
          {bool force = false}) =>
      _get(_recharge, appId, Api.agentRechargePrice, force: force);

  static Future<Map<String, dynamic>?> _get(
    Map<String, _Entry> cache,
    String appId,
    Future<Map<String, dynamic>> Function(String) request, {
    bool force = false,
  }) async {
    final key = appId.trim();
    if (key.isEmpty) return null;
    final old = cache[key];
    if (!force && old != null) {
      return old.data;
    }
    try {
      final res = await request(key);
      if (res['code'] == 1 && res['data'] is Map) {
        final data = Map<String, dynamic>.from(res['data'] as Map);
        cache[key] = _Entry(data);
        return data;
      }
    } catch (_) {
      // 网络失败时使用旧缓存，避免页面无法打开
    }
    return old?.data;
  }

  static void clear([String? appId]) {
    if (appId == null) {
      _single.clear();
      _register.clear();
      _recharge.clear();
      return;
    }
    _single.remove(appId);
    _register.remove(appId);
    _recharge.remove(appId);
  }
}

class _Entry {
  _Entry(this.data);
  final Map<String, dynamic> data;
}
