import 'dart:convert';

/// 本地凭据简易加密（混淆级）
///
/// 说明：
///  - 仅用于把登录账号/密码在本地做混淆存储，避免明文直存；
///  - key 由固定盐 + 简单置换构成，本质是对称混淆，配合应用沙盒的不可见性使用；
///  - 如需更高强度，可替换为 crypto 包的 AES（此处保持一致，不引入额外依赖）。
class LocalCrypto {
  LocalCrypto._();

  static const String _salt = 'cookieweb_v1_salt#7f3a';

  /// 加密字符串 -> base64
  static String encrypt(String plain) {
    if (plain.isEmpty) return '';
    final bytes = utf8.encode(plain);
    final key = _salt.codeUnits;
    final out = <int>[];
    for (var i = 0; i < bytes.length; i++) {
      out.add(bytes[i] ^ key[i % key.length]);
    }
    return base64Encode(out);
  }

  /// 解密 base64 -> 原字符串；失败返回 null（数据损坏或 key 不匹配）
  static String? decrypt(String base64Str) {
    if (base64Str.isEmpty) return null;
    try {
      final bytes = base64Decode(base64Str);
      final key = _salt.codeUnits;
      final out = <int>[];
      for (var i = 0; i < bytes.length; i++) {
        out.add(bytes[i] ^ key[i % key.length]);
      }
      return utf8.decode(out);
    } catch (_) {
      return null;
    }
  }
}