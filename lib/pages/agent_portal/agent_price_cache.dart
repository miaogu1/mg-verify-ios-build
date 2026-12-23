import '../../core/network/api.dart';

/// 代理端价格短期缓存：同一应用 15 秒内复用最近一次价格结果，
/// 避免每次打开生成页都重复请求价格接口；接口失败时回退到旧缓存。
class AgentPriceCache {
  AgentPriceCache._();

  static const Duration _ttl = Duration(seconds: 15);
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
    if (!force && old != null && DateTime.now().difference(old.time) < _ttl) {
      return old.data;
    }
    try {
      final res = await request(key);
      if (res['code'] == 1 && res['data'] is Map) {
        final data = Map<String, dynamic>.from(res['data'] as Map);
        cache[key] = _Entry(data, DateTime.now());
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
  _Entry(this.data, this.time);
  final Map<String, dynamic> data;
  final DateTime time;
}
