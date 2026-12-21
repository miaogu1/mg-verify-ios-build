import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../core/constants.dart';
import '../core/network/api.dart';
import '../core/network/api_client.dart';
import '../core/storage/storage.dart';

/// 系统通知栏服务（本地通知）
///
/// 按公司需求，用 Flutter 官方插件 [flutter_local_notifications] 做【本地通知】：
///  - 检测到「新活动」时，在系统通知栏弹一条活动提醒；
///  - 点通知跳转到「最新活动」列表；
///  - 用户可在设置页开关「活动通知」；
///  - 触发时机：App 启动、以及从后台回到前台（resumed）时检测。
///
/// 注意：这是本地通知，App 被彻底杀掉后无法收到「服务器实时推送」，
/// 该能力需要 FCM/厂商通道，与本期范围无关。
class NotificationService with WidgetsBindingObserver {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  static const String _channelId = 'activity_notify';
  static const String _channelName = '活动通知';
  static const String _channelDesc = '最新活动上线提醒';
  static const int _notifyId = 1001;

  /// 设置页开关：默认开启（'1'）
  static const String kEnabledKey = 'activity_notify_enabled';

  /// 上次已通知过的活动 id（避免同一活动反复提醒）
  static const String kLastNotifiedIdKey = 'activity_notified_id';

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  /// 活动通知开关状态（设置页）
  static bool get enabled => (Storage.getString(kEnabledKey) ?? '1') == '1';

  static Future<void> setEnabled(bool value) =>
      Storage.setString(kEnabledKey, value ? '1' : '0');

  /// 初始化插件：创建通知渠道 + 注册点击回调。
  /// 必须在 [Storage.init] 之后调用。
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      );
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: _onTap,
      );
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: _channelDesc,
          importance: Importance.max,
        ),
      );
    } catch (_) {
      // 初始化失败不阻塞 App
    }
  }

  /// 请求系统通知权限（Android 13+ 需运行时授权）。
  Future<void> requestPermission() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
    } catch (_) {
      // 忽略：设置页已有 permission_handler 通知入口
    }
  }

  /// 当前系统通知权限是否已授予（Android 13+ 返回实时状态；低版本视为 true）。
  /// 未授予时不能发通知，也切忌记录“已提醒 id”，否则会永久吞掉首批通知。
  Future<bool> notificationsEnabled() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final r = await android?.areNotificationsEnabled();
      return r ?? true;
    } catch (_) {
      // 查询失败（如低版本）默认放行
      return true;
    }
  }

  /// 检测是否有「新活动」：有则在开关开启且有未通知记录时弹系统通知。
  /// 可安全在启动 / 回前台时重复调用；幂等（同 id 只提醒一次）。
  Future<void> checkAndNotify() async {
    if (!_initialized || !enabled) return;
    // 未登录不发请求：避免残留/无效 token 触发后端 -3999，把用户误踢出并
    // 弹「当前页面已失效」。只有存在登录 token 才做活动检测。
    if (!canCheckActivities) return;
    // 通知权限未授予时不发、也不记录 id：等用户授权后这批「新活动」仍可提醒
    if (!await notificationsEnabled()) return;
    try {
      final res = await Api.getActivities({'current': 1, 'pagesSize': 5});
      if (res['code'] != 1 || res['data'] == null) return;

      List<dynamic> list = [];
      final data = res['data'];
      if (data is Map && data['data'] is List) {
        list = data['data'] as List;
      } else if (data is List) {
        list = data;
      }
      if (list.isEmpty) return;

      // 优先进行中的活动（status==0），否则取第一条
      Map<String, dynamic>? target;
      for (final a in list) {
        if (a is! Map) continue;
        final m = Map<String, dynamic>.from(a);
        final s = int.tryParse((m['status'] ?? 0).toString()) ?? 0;
        if (s == 0) {
          target = m;
          break;
        }
      }
      target ??=
          list.first is Map ? Map<String, dynamic>.from(list.first) : null;
      if (target == null) return;

      final id = (target['id'] ?? '').toString();
      if (id.isEmpty || id == (Storage.getString(kLastNotifiedIdKey) ?? '')) {
        return;
      }

      const title = '最新活动';
      final rawTitle = (target['title'] ?? target['name'] ?? '').toString();
      var body = rawTitle.isNotEmpty ? rawTitle : '有新的平台活动，快来参与';
      final content = (target['content'] ?? '').toString()
          .replaceAll(RegExp(r'<[^>]*>'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (content.isNotEmpty) body = '$body\n$content';

      // 先发通知再记录，避免发送失败时漏提醒
      await showNotification(title: title, body: body);
      await Storage.setString(kLastNotifiedIdKey, id);
    } catch (_) {
      // 静默失败，不打扰
    }
  }

  /// 强制对「当前进行中的活动」弹一条通知，忽略去重。
  /// 供设置页开启开关时确认用：权限已授予时立即能看到效果。
  Future<void> forceNotifyCurrent() async {
    if (!_initialized || !enabled) return;
    // 未登录不发请求，理由同 checkAndNotify
    if (!canCheckActivities) return;
    if (!await notificationsEnabled()) return;
    try {
      final res = await Api.getActivities({'current': 1, 'pagesSize': 5});
      if (res['code'] != 1 || res['data'] == null) return;
      dynamic data = res['data'];
      List<dynamic> list = [];
      if (data is Map && data['data'] is List) {
        list = data['data'] as List;
      } else if (data is List) {
        list = data;
      }
      if (list.isEmpty) return;
      Map<String, dynamic>? target;
      for (final a in list) {
        if (a is! Map) continue;
        final m = Map<String, dynamic>.from(a);
        final s = int.tryParse((m['status'] ?? 0).toString()) ?? 0;
        if (s == 0) {
          target = m;
          break;
        }
      }
      target ??=
          list.first is Map ? Map<String, dynamic>.from(list.first) : null;
      if (target == null) return;
      final id = (target['id'] ?? '').toString();
      final rawTitle = (target['title'] ?? target['name'] ?? '').toString();
      var body = rawTitle.isNotEmpty ? rawTitle : '有新的平台活动，快来参与';
      final content = (target['content'] ?? '').toString()
          .replaceAll(RegExp(r'<[^>]*>'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (content.isNotEmpty) body = '$body\n$content';
      await showNotification(title: '最新活动', body: body);
      // 同步记录，避免此后自动检测重复提醒
      if (id.isNotEmpty) {
        await Storage.setString(kLastNotifiedIdKey, id);
      }
    } catch (_) {
      // 静默
    }
  }

  /// 弹一条系统通知
  Future<void> showNotification({
    required String title,
    required String body,
  }) async {
    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: _channelDesc,
          importance: Importance.max,
          priority: Priority.high,
          category: AndroidNotificationCategory.event,
        ),
      );
      await _plugin.show(
        id: _notifyId,
        title: title,
        body: body,
        notificationDetails: details,
        payload: 'activity',
      );
    } catch (_) {
      // 忽略
    }
  }

  /// 点击通知 → 打开「最新活动」列表
  static void _onTap(NotificationResponse response) {
    if (!canCheckActivities) return;
    final ctx = navigatorKey.currentState;
    if (ctx != null) {
      ctx.pushNamed('/activityList');
    }
  }

  /// 当前是否为持有 token 的开发者。无 token 说明未登录，
  /// 活动通知检测不应发包，避免触发后端 -3999 会话过期误把用户踢出。
  static bool get canCheckActivities {
    final dev = Storage.getString(AppConstants.tokenKey) ?? '';
    return !Storage.getSavedIsAgent() && dev.isNotEmpty;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(checkAndNotify());
    }
  }
}