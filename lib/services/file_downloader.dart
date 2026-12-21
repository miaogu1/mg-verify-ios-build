import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

import '../core/constants.dart';
import '../core/network/api_client.dart';
import '../core/storage/storage.dart';

/// 通用文件下载服务：把文件下载到公共「喵咕网络验证/<子目录>」目录（用户可见），
/// 支持打开文件、复制路径。用于「对接模板下载」等功能。
///
/// 目录约定（公司要求）：
///   - 更新 APK  → /storage/emulated/0/喵咕网络验证/下载/
///   - 对接模板 → /storage/emulated/0/喵咕网络验证/一键对接/
class FileDownloader {
  FileDownloader._();
  @visibleForTesting
  static Dio? testingTransport;

  static final FileDownloader instance = FileDownloader._();

  /// 与 MainActivity 中注册的原生通道一致
  static const MethodChannel _channel = MethodChannel('cookieweb_save');

  /// 获取公共「喵咕网络验证/<subDir>」目录的绝对路径（不存在则创建）。
  /// 创建失败抛异常由调用方提示。
  static Future<String> getPublicDir(String subDir) async {
    final path = await _channel.invokeMethod<String>('getPublicDir', {
      'subDir': subDir,
    });
    if (path == null || path.isEmpty) {
      throw Exception('目录创建失败');
    }
    return path;
  }

  /// 用系统应用打开文件（根据 MIME 类型）。
  static Future<bool> openFile(String path) async {
    final ok = await _channel.invokeMethod<bool>('openFile', {
      'path': path,
    });
    return ok ?? false;
  }

  /// 检测本应用的无障碍服务是否已开启（一键对接操作对端应用所必需）。
  static Future<bool> isAccessibilityEnabled() async {
    try {
      final enabled =
          await _channel.invokeMethod<bool>('isAccessibilityEnabled');
      return enabled ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 打开系统无障碍设置页，引导用户开启本应用的无障碍服务。
  static Future<bool> openAccessibilitySettings() async {
    try {
      final ok = await _channel.invokeMethod<bool>('openAccessibilitySettings');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 用系统原生 API 精确判断「所有文件访问」权限是否已授权（Android 11+）。
  /// 避免通过解析系统描述或翻译后的权限状态来猜，杜绝"明明有权限却误报没有"。
  static Future<bool> isAllFilesAccessGranted() async {
    try {
      final granted =
          await _channel.invokeMethod<bool>('isAllFilesAccessGranted');
      return granted ?? true; // 未知时按已授权放行，不误拦用户
    } catch (_) {
      return true; // 原生通道异常时不过度拦截，让用户先去选文件
    }
  }

  /// 直接拉起系统「所有文件访问」权限专用设置页，引导用户一键开启。
  /// 返回是否成功拉起设置页。
  static Future<bool> openAllFilesAccessSettings() async {
    try {
      final ok =
          await _channel.invokeMethod<bool>('openAllFilesAccessSettings');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 下载文件到公共「喵咕网络验证/<subDir>」目录。
  /// [url] 相对路径（如 /center/67）或完整 URL；自动带开发者认证头。
  /// [fileName] 保存的文件名（含扩展名）。
  /// [onProgress] 回调下载进度 0~1。
  /// 返回保存后的完整文件路径。
  static Future<String> downloadFile(
    String url,
    String subDir,
    String fileName, {
    void Function(double progress)? onProgress,
  }) async {
    // 获取公共目录（自动创建）
    final dirPath = await getPublicDir(subDir);
    if (fileName.isEmpty ||
        fileName.contains('/') ||
        fileName.contains('\\') ||
        fileName == '.' ||
        fileName == '..') {
      throw ArgumentError('文件名无效');
    }
    final file = File('$dirPath/$fileName');
    final partial =
        File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.part');

    // 组装完整 URL：相对路径用 ApiClient 的基地址
    final fullUrl = url.startsWith('http://') || url.startsWith('https://')
        ? url
        : ApiClient.instance.baseUrl + url;

    // 认证头：开发者用 DEV-Authorization
    final isAgent = Storage.getSavedIsAgent();
    final token = Storage.getString(
            isAgent ? AppConstants.agentTokenKey : AppConstants.tokenKey) ??
        '';
    final authHeader = isAgent ? 'AGENT-Authorization' : 'DEV-Authorization';
    final authValue = token.isEmpty
        ? ''
        : (token.startsWith('Bearer ') ? token : 'Bearer $token');

    final dio = testingTransport ??
        Dio(BaseOptions(
            connectTimeout: const Duration(seconds: 20),
            receiveTimeout: const Duration(minutes: 10)));
    var target = Uri.parse(fullUrl);
    final platformOrigin = Uri.parse(ApiClient.instance.baseUrl).origin;
    try {
      for (var hop = 0; hop < 6; hop++) {
        if (!['http', 'https'].contains(target.scheme) ||
            target.host.isEmpty ||
            target.userInfo.isNotEmpty) throw Exception('下载地址无效');
        final response = await dio.get<ResponseBody>(target.toString(),
            options: Options(
              responseType: ResponseType.stream,
              followRedirects: false,
              validateStatus: (s) => s != null && s >= 200 && s < 400,
              headers: target.origin == platformOrigin
                  ? {authHeader: authValue}
                  : {},
            ));
        if (response.statusCode! >= 300) {
          final location = response.headers.value('location');
          await response.data!.stream.drain<void>();
          if (location == null) throw Exception('下载重定向缺少地址');
          target = target.resolve(location);
          continue;
        }
        final mime = response.headers.value('content-type') ?? '';
        if (mime.contains('json') && !(response.headers.value('content-disposition') ?? '').toLowerCase().contains('attachment')) {
          final chunks = <int>[];
          await for (final chunk in response.data!.stream) {
            chunks.addAll(chunk);
            if (chunks.length > 1024 * 1024) throw Exception('下载响应异常');
          }
          final payload = jsonDecode(utf8.decode(chunks));
          if (payload is! Map ||
              payload['code'] != 1 ||
              payload['data'] is! String ||
              !RegExp(r'^https?://').hasMatch(payload['data'] as String)) {
            throw Exception(
                payload is Map ? (payload['msg'] ?? '未返回下载地址') : '下载响应异常');
          }
          target = Uri.parse(payload['data'] as String);
          continue;
        }
        if (mime.contains('text/html')) {
          await response.data!.stream.drain<void>();
          throw Exception('服务器返回网页，未取得文件');
        }
        final total =
            int.tryParse(response.headers.value('content-length') ?? '') ?? 0;
        var received = 0;
        final sink = partial.openWrite();
        try {
          await for (final chunk in response.data!.stream) {
            sink.add(chunk);
            received += chunk.length;
            if (total > 0) onProgress?.call(received / total);
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        if (received == 0 || (total > 0 && received != total))
          throw Exception('文件下载不完整');
        // 成功后才替换现有文件；中途失败保留上一次下载。
        await partial.rename(file.path);
        return file.path;
      }
      throw Exception('下载跳转次数过多');
    } finally {
      dio.close(force: true);
      if (await partial.exists()) await partial.delete();
    }
  }
}
