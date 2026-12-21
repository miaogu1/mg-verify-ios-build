import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

/// iOS 应用内更新下载器：把 iOS 更新链接的 IPA 下载到 App 文档目录，
/// 下载完成后弹系统分享面板，让用户「存储到文件」或用签名工具打开。
///
/// 为什么不能直接安装：iOS 沙盒禁止 App 安装另一个 App，没有对应系统 API；
/// 未签名 IPA 必须用户自己签名（AltStore / 爱思 / 描述文件等）后才能装。
/// 但「下载」这一步完全可以在 App 内完成，不用跳浏览器。
///
/// 产物路径：Documents/喵咕网络验证/下载/<文件名>.ipa
/// Info.plist 已开 UIFileSharingEnabled + LSSupportsOpeningDocumentsInPlace，
/// 用户也能在「文件」App → 我的 iPhone → 本 App 下直接看到。
class IosIpaDownloader {
  IosIpaDownloader._();

  static final IosIpaDownloader instance = IosIpaDownloader._();

  static const MethodChannel _channel = MethodChannel('cookieweb_save');

  /// 下载 iOS 更新包到文档目录。
  /// [url] 为公告里的「ios更新链接」直链。
  /// [fileName] 保存文件名（默认 喵咕网络验证.ipa）。
  /// [onProgress] 进度回调 0~1。
  /// 返回保存后的绝对路径，供调用方展示 / 再次分享。
  static Future<String> download({
    required String url,
    String fileName = '喵咕网络验证.ipa',
    void Function(double progress)? onProgress,
  }) async {
    if (url.trim().isEmpty) throw Exception('没有可用的 iOS 下载链接');

    // 复用已有原生通道拿文档目录（子目录「下载」），与安卓"喵咕网络验证/下载"一致
    final dirPath = await _channel.invokeMethod<String>('getPublicDir', {
      'subDir': '下载',
    });
    if (dirPath == null || dirPath.isEmpty) {
      throw Exception('无法创建下载目录');
    }
    final file = File('$dirPath/$fileName');
    if (file.existsSync()) file.deleteSync();

    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(minutes: 10),
        followRedirects: true,
        maxRedirects: 5,
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        },
      ),
    );
    try {
      await dio.download(
        url,
        file.path,
        onReceiveProgress: (received, total) {
          if (total > 0 && onProgress != null) onProgress(received / total);
        },
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode ?? 0;
      if (status >= 400 && status < 500) {
        throw Exception('链接不可用，请使用外部下载');
      }
      throw Exception('网络不稳定，下载中断，请检查网络后重试');
    } finally {
      dio.close(force: true);
    }

    if (!file.existsSync() || file.lengthSync() == 0) {
      throw Exception('下载失败：文件为空');
    }
    // IPA 本质是 ZIP，校验魔数 PK + 尾部 EOCD，防止拿到网盘 HTML 页或灰包
    if (!_isIpa(file)) throw Exception('链接不可用，请使用外部下载');
    if (!_isCompleteZip(file)) throw Exception('安装包不完整，请重新下载');
    return file.path;
  }

  /// 弹系统分享面板（存储到文件 / 用签名工具打开）。
  static Future<bool> share(String path) async {
    try {
      final r = await _channel.invokeMethod('shareFile', {'path': path});
      return r == 'ok' || r == true;
    } catch (_) {
      return false;
    }
  }

  static bool _isIpa(File file) {
    try {
      final raf = file.openSync(mode: FileMode.read);
      try {
        final h = raf.readSync(4);
        return h.length == 4 && h[0] == 0x50 && h[1] == 0x4B &&
            (h[2] == 0x03 || h[2] == 0x05 || h[2] == 0x07);
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return false;
    }
  }

  static bool _isCompleteZip(File file) {
    try {
      final len = file.lengthSync();
      if (len < 22) return false;
      final raf = file.openSync(mode: FileMode.read);
      try {
        final scan = len < 65557 ? len : 65557;
        raf.setPositionSync(len - scan);
        final tail = raf.readSync(scan);
        for (var i = tail.length - 22; i >= 0; i--) {
          if (tail[i] == 0x50 && tail[i + 1] == 0x4B &&
              tail[i + 2] == 0x05 && tail[i + 3] == 0x06) return true;
        }
        return false;
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return false;
    }
  }
}
