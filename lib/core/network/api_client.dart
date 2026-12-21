import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../constants.dart';
import '../storage/storage.dart';

/// 统一请求封装（对应 uni-app 的 utils/request.js）
class ApiClient {
  ApiClient._internal() {
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
      ),
    );
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          // 按角色挂认证头：代理用 AGENT-Authorization，开发者用 DEV-Authorization。
          // 用错头后端会返回 -3999「长时间未操作，请重新登录」（即 APP 里的
          // “当前页面信息已失效”），这是代理登录后报错的根因。
          final isAgent = Storage.getSavedIsAgent();
          final token = Storage.getString(isAgent
                  ? AppConstants.agentTokenKey
                  : AppConstants.tokenKey) ??
              '';
          options.extra['requestIsAgent'] = isAgent;
          options.extra['requestToken'] = token;
          final authHeader =
              isAgent ? 'AGENT-Authorization' : 'DEV-Authorization';
          options.headers[authHeader] = token.isEmpty
              ? ''
              : (token.startsWith('Bearer ') ? token : 'Bearer $token');
          final method = (options.method.toUpperCase());
          // multipart 上传（FormData）：content-type 必须交由 dio 自动生成
          //（含 boundary 分隔符），若手动写死 'multipart/form-data' 会把 boundary
          // 覆盖掉，导致后端无法解析 multipart（表现为「选择文件后上传失败」）。
          final isFormData = options.data is FormData;
          if (isFormData) {
            options.headers.remove('content-type');
          } else {
            options.headers['content-type'] =
                (method == 'POST' || method == 'PUT')
                    ? 'application/json'
                    : 'application/x-www-form-urlencoded';
          }
          handler.next(options);
        },
      ),
    );
  }

  static final ApiClient instance = ApiClient._internal();

  late final Dio _dio;
  @visibleForTesting
  Dio get testingTransport => _dio;
  int _domainIndex = 0;

  /// 当前使用的接口域名
  String get _baseUrl =>
      AppConstants.apiDomains[_domainIndex % AppConstants.apiDomains.length];

  /// 对外暴露当前基地址（供代理端地址拼接：去掉 /developer 前缀）
  String get baseUrl => _baseUrl;

  /// 发起请求，返回完整响应 Map（{code, msg, data, ...}）
  /// [common] 为 true 时去掉 URL 中的 /developer 前缀
  /// [isForm] 为 true 时按 multipart（文件上传）发送，不改写 content-type
  /// [headers] 额外请求头（如支付宝下单时强制桌面 UA），会叠加在全局默认头上
  /// 仅 retrySafe 显式允许的幂等请求可重试；写操作默认只发送一次。
  Future<Map<String, dynamic>> request({
    required String url,
    Object? data,
    String method = 'GET',
    bool common = false,
    Map<String, dynamic>? queryParameters,
    bool quiet = false,
    bool isForm = false,
    bool retrySafe = false,
    Map<String, String>? headers,
  }) async {
    Object? lastError;
    for (int attempt = 0;
        attempt <
            (retrySafe && data is! FormData
                ? AppConstants.apiDomains.length
                : 1);
        attempt++) {
      final fullUrl = _buildUrl(url, common);
      try {
        return await _perform(fullUrl, data, method, queryParameters,
            quiet: quiet, isForm: isForm, headers: headers);
      } on DioException catch (e) {
        // HTTP 状态错误（如 404/405/50x）：是服务端拒绝，不是网络断，
        // 切换域名同样会失败。直接抛出带状态码的真实提示，避免误报
        // “网络连接失败，请检查网络”。
        if (e.type == DioExceptionType.badResponse) {
          final msg = _extractHttpError(e);
          if (!quiet) showToast(msg);
          throw ApiException(msg, cause: e);
        }
        // 真正的网络层失败，切换到下一个域名重试
        lastError = e;
        if (retrySafe) {
          _domainIndex = (_domainIndex + 1) % AppConstants.apiDomains.length;
        }
      }
    }
    if (!quiet) showToast('网络连接失败，请检查网络');
    throw ApiException('网络连接失败，请检查网络', cause: lastError);
  }

  /// 拼装完整 URL；只允许已配置的平台地址参与切换。
  String _buildUrl(String url, bool common) {
    if (url.startsWith('http://') || url.startsWith('https://')) {
      final target = Uri.parse(url);
      if (AppConstants.apiDomains
          .any((d) => Uri.parse(d).origin == target.origin)) {
        return Uri.parse(_baseUrl)
            .resolve(target.path)
            .replace(query: target.hasQuery ? target.query : null)
            .toString();
      }
      return url;
    }
    var full = _baseUrl + url;
    if (common) {
      full = full.replaceAll('/developer', '');
    }
    return full;
  }

  /// 真正发起一次请求并解析业务响应（code 校验、会话失效处理）
  Future<Map<String, dynamic>> _perform(
    String fullUrl,
    Object? data,
    String method,
    Map<String, dynamic>? queryParameters, {
    bool quiet = false,
    bool isForm = false,
    Map<String, String>? headers,
  }) async {
    final isGet = method.toUpperCase() == 'GET';
    final isDelete = method.toUpperCase() == 'DELETE';
    // GET / DELETE 请求的 data 转为查询参数（与 uni-app 的 uni.request 行为一致）
    // 后端 DELETE 接口不解析 body，参数必须放 URL query 中
    final useQuery = isGet || isDelete;
    final Map<String, dynamic> mergedQuery = {
      ...?queryParameters,
      if (useQuery && data is Map<String, dynamic>) ...data,
    };
    final response = await _dio.request<dynamic>(
      fullUrl,
      data: useQuery ? null : data,
      queryParameters: mergedQuery,
      options: Options(method: method, headers: headers),
    );

    final res = response.data;
    if (res is Map<String, dynamic>) {
      final code = res['code'];
      if (code == 1) {
        return res;
      } else if (code == -3999) {
        // 会话失效，跳转登录
        await _handleSessionExpired(response.requestOptions.extra['requestIsAgent'] == true, response.requestOptions.extra['requestToken'] as String? ?? '');
        throw ApiException(res['msg']?.toString() ?? '当前页面已失效，请重新登录',
            code: -3999);
      } else {
        final msg = res['msg']?.toString() ?? '系统异常,请重试';
        if (!quiet) showToast(msg);
        throw ApiException(msg, code: code is num ? code.toInt() : null);
      }
    }
    throw ApiException('响应数据格式错误');
  }

  /// 从 HTTP 错误响应中提取用户可读的提示文案
  String _extractHttpError(DioException e) {
    final status = e.response?.statusCode;
    final data = e.response?.data;
    if (data is Map) {
      for (final k in ['msg', 'message', 'error', 'detail']) {
        final v = data[k];
        if (v is String && v.isNotEmpty) return v;
      }
    }
    return '请求失败(HTTP ${status ?? '未知'})';
  }

  /// 会话过期处理：清除对应角色的 token 并跳转登录页
  Future<void> _handleSessionExpired(bool isAgent, String requestToken) async {
    // 按当前角色清除 token：代理清代理键，开发者清开发者键，互不误删
    final key = isAgent ? AppConstants.agentTokenKey : AppConstants.tokenKey;
    if (Storage.getSavedIsAgent() != isAgent || Storage.getString(key) != requestToken) return;
    await Storage.remove(
        isAgent ? AppConstants.agentTokenKey : AppConstants.tokenKey);
    // 延迟确保当前页面关闭
    await Future.delayed(const Duration(milliseconds: 100));
    final nav = navigatorKey.currentState;
    if (nav != null) {
      nav.pushNamedAndRemoveUntil('/login', (route) => false);
      showToast('当前页面已失效，请重新登录');
    }
  }
}

/// 全局导航 key
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// 业务异常
class ApiException implements Exception {
  final String message;
  final Object? cause;
  final int? code;

  ApiException(this.message, {this.cause, this.code});

  @override
  String toString() => message;
}

/// 轻提示（对应 uni.showToast）
void showToast(String message, {bool success = false}) {
  // 直接通过 NavigatorState 获取其内部 Overlay，避免 Overlay.of 向上查找失败
  final overlay = navigatorKey.currentState?.overlay;
  if (overlay == null) return;
  final entry = OverlayEntry(
    builder: (context) => Positioned(
      top: MediaQuery.of(context).padding.top + 60,
      left: 0,
      right: 0,
      child: Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.75),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (success) ...[
                  const Icon(Icons.check_circle, color: Colors.white, size: 18),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    message,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  Future.delayed(const Duration(milliseconds: 2000), () {
    if (entry.mounted) entry.remove();
  });
}
