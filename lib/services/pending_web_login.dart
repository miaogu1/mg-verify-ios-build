import 'dart:convert';

import '../core/constants.dart';
import '../core/storage/storage.dart';

/// Short-lived authorization state stays in the application sandbox, never URLs.
class PendingWebLogin {
  static const _key = 'pending_web_login_v1';

  static Map<String, dynamic>? read() {
    try {
      final raw = Storage.getString(_key);
      if (raw == null) return null;
      final value = (jsonDecode(raw) as Map).cast<String, dynamic>();
      if (value['server'] != AppConstants.baseUrl ||
          (value['expiresAt'] as int) <=
              DateTime.now().millisecondsSinceEpoch ||
          ![1, 2].contains(value['type']) ||
          value['isAgent'] is! bool ||
          value['task'] is! Map) return null;
      return value;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(Map<String, dynamic> task, bool isAgent, int type,
          DateTime expires) =>
      Storage.setString(
          _key,
          jsonEncode({
            'server': AppConstants.baseUrl,
            'task': task,
            'isAgent': isAgent,
            'type': type,
            'expiresAt': expires.millisecondsSinceEpoch,
          }));

  static Future<void> clear() => Storage.remove(_key);
}
