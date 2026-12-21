import 'dart:convert';
import 'dart:math';

/// 通用工具函数（对应 utils/common.js）
class Common {
  /// 深拷贝
  static T deepClone<T>(T obj) {
    if (obj is Map) {
      return obj.map((k, v) => MapEntry(k, deepClone(v))) as T;
    }
    if (obj is List) {
      return obj.map((e) => deepClone(e)).toList() as T;
    }
    return obj;
  }

  /// 检查是否为手机号
  static bool isPhone(String phone) {
    final reg = RegExp(r'^1[3-9]\d{9}$');
    return reg.hasMatch(phone);
  }

  /// 生成随机字符串
  static String randomString(int length) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final rng = Random();
    return List.generate(
        length, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  /// 从 Map 中安全取值
  static dynamic safeGet(Map<String, dynamic>? map, String key,
      [dynamic defaultValue]) {
    if (map == null) return defaultValue;
    return map[key] ?? defaultValue;
  }

  /// 解析可能为字符串的 JSON 字段
  static dynamic parseJsonField(dynamic value) {
    if (value is String) {
      try {
        return jsonDecodeSafe(value);
      } catch (_) {
        return value;
      }
    }
    return value;
  }
}

/// 安全 JSON 解码
dynamic jsonDecodeSafe(String source) {
  try {
    return jsonDecode(source);
  } catch (_) {
    return source;
  }
}
