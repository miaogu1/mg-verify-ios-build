import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';
import '../../services/pending_web_login.dart';
import '../../core/storage/storage.dart';

/// The browser receives only the authorization URL, never the claim secret/token.
class WebLoginPage extends StatefulWidget {
  @visibleForTesting
  static Widget Function(String url)? authorizationViewBuilder;
  @visibleForTesting
  static Future<bool> Function(Uri)? browserLauncher;
  final bool isAgent;
  final int type;
  const WebLoginPage({super.key, required this.isAgent, required this.type});
  @override
  State<WebLoginPage> createState() => _WebLoginPageState();
}

class _WebLoginPageState extends State<WebLoginPage>
    with WidgetsBindingObserver {
  Map<String, dynamic>? _task;
  Timer? _timer;
  DateTime? _expires;
  bool _busy = false, _finished = false, _foreground = true;
  String _message = '正在创建授权任务…';
  bool _terminal = false;
  bool _opening = false;
  bool _launchFailed = false;
  bool _resuming = false;
  static const _channel = MethodChannel('cookieweb_save');
  String get _role => widget.isAgent ? 'agent' : 'dev';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'qqLoginResult') await _resumeAuthorization();
    });
    _start();
  }

  Future<void> _start() async {
    try {
      final saved = PendingWebLogin.read();
      final canRestore = saved != null &&
          saved['isAgent'] == widget.isAgent &&
          saved['type'] == widget.type;
      final task = canRestore
          ? (saved['task'] as Map).cast<String, dynamic>()
          : await Api.createWebLogin(_role, widget.type == 1 ? 'qq' : 'wx');
      if (!mounted) {
        await Api.webLoginAction(task, _role, 'cancel');
        return;
      }
      _task = task;
      _expires = canRestore
          ? DateTime.fromMillisecondsSinceEpoch(saved['expiresAt'] as int)
          : DateTime.now()
              .add(Duration(seconds: (task['expiresIn'] as num).toInt()));
      await PendingWebLogin.save(task, widget.isAgent, widget.type, _expires!);
      if (!mounted) return;
      setState(() => _message = '请完成授权，验证成功后自动进入 APP');
      _timer = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
      await _poll();
      if (mounted && !_finished && !_terminal && !canRestore) await _open();
    } catch (e) {
      if (mounted)
        setState(() {
          _message = e is ApiException ? e.message : '无法创建授权任务，请检查网络或后端是否已更新';
          _terminal = true;
        });
    }
  }

  Future<void> _open() async {
    if (_opening || _finished || _terminal) return;
    final uri = Uri.tryParse(_task?['url']?.toString() ?? '');
    _opening = true;
    try {
      if (uri == null ||
          !['https', 'http'].contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw StateError('Invalid authorization URL');
      }
      if (WebLoginPage.authorizationViewBuilder != null) return;
      final opened = await (WebLoginPage.browserLauncher?.call(uri) ??
          launchUrl(uri, mode: LaunchMode.externalApplication));
      if (mounted)
        setState(() {
          _launchFailed = !opened;
          _message = opened ? '请在浏览器完成授权，然后返回 APP' : '浏览器打开失败，请重试';
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _launchFailed = true;
          _message = '浏览器打开失败，请重试';
        });
    } finally {
      _opening = false;
    }
  }

  Future<void> _poll() async {
    if (!mounted ||
        !_foreground ||
        _busy ||
        _finished ||
        _terminal ||
        _task == null) return;
    if (DateTime.now().isAfter(_expires!)) {
      setState(() {
        _terminal = true;
        _message = '授权已过期，请返回登录页重新发起';
      });
      _timer?.cancel();
      await PendingWebLogin.clear();
      return;
    }
    _busy = true;
    try {
      final data = await Api.webLoginAction(_task!, _role, 'status');
      if (!mounted || _finished) return;
      final status = data['status'];
      if (status == 'ready') {
        final result = await Api.webLoginAction(_task!, _role, 'claim');
        if (!mounted || _finished) return;
        final access = result['accessToken']?.toString() ?? '';
        if (access.isEmpty) throw StateError('Missing token');
        _finished = true;
        _timer?.cancel();
        final kind = result['tokenType']?.toString() ?? 'Bearer';
        // Persist before clearing the task so an activity/process restart can
        // recover a successfully claimed login even before Navigator returns.
        await Storage.setString(
            widget.isAgent ? AppConstants.agentTokenKey : AppConstants.tokenKey,
            '$kind $access');
        await Storage.setString(
            Storage.kLoginIsAgent, widget.isAgent ? '1' : '0');
        await PendingWebLogin.clear();
        if (!mounted) return;
        Navigator.of(context).pop({'success': true, 'token': '$kind $access'});
      } else if (['failed', 'needs_binding', 'cancelled', 'claimed']
          .contains(status)) {
        _timer?.cancel();
        await PendingWebLogin.clear();
        if (!mounted) return;
        setState(() {
          _terminal = true;
          _message = data['message']?.toString().isNotEmpty == true
              ? data['message'].toString()
              : '登录任务已结束，请返回重新登录';
        });
      } else {
        final message = status == 'processing'
            ? '正在验证授权，请稍候…'
            : _launchFailed
                ? '浏览器打开失败，请重试'
                : '请在浏览器完成授权，然后返回 APP';
        if (_message != message) setState(() => _message = message);
      }
    } catch (_) {
      if (mounted) setState(() => _message = '暂时无法获取登录结果，正在重试；也可返回重新登录');
    } finally {
      _busy = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _resumeAuthorization();
  }

  Future<void> _resumeAuthorization() async {
    if (_resuming || _task == null) return;
    _resuming = true;
    try {
      await _poll();
    } finally {
      _resuming = false;
    }
  }

  Future<void> _cancel() async {
    _finished = true;
    _timer?.cancel();
    await PendingWebLogin.clear();
    if (_task != null) {
      unawaited(Api.webLoginAction(_task!, _role, 'cancel')
          .catchError((_) => <String, dynamic>{}));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _channel.setMethodCallHandler(null);
    _timer?.cancel();
    _finished = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop && !_finished) unawaited(_cancel());
      },
      child: Scaffold(
        appBar: AppBar(title: Text('${widget.type == 1 ? 'QQ' : '微信'}登录')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(_terminal ? Icons.info_outline : Icons.open_in_browser,
                  size: 56, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 24),
              Text(_message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 17, height: 1.6)),
              const SizedBox(height: 24),
              if (!_terminal && _task != null) ...[
                if (WebLoginPage.authorizationViewBuilder != null)
                  WebLoginPage
                      .authorizationViewBuilder!(_task!['url'].toString()),
                FilledButton(onPressed: _open, child: const Text('重新打开浏览器')),
                TextButton(
                    onPressed: _resumeAuthorization, child: const Text('我已授权')),
              ],
              TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(_terminal ? '返回登录页' : '取消登录')),
            ]),
          ),
        ),
      ));
}
